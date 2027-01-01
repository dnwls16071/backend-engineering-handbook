# 주문 Saga의 포인트 차감 보상 구현

재고와 포인트는 이미 차감됐지만 주문 서비스가 판매 종료를 이유로 O17 생성을 최종 거절했다. 지연된 같은 생성 요청도 거절된다는 사실을 확인한 뒤 조정자는 포인트를 먼저 돌려주고 재고를 복원한다. 이때 포인트
원장에서 차감 한 줄을 지우면 고객이 본 사용 내역과 이후의 반환 내역을 설명하기 어렵다.

## 1. 반환할 수 있는 금액을 원본에서 구한다

31편의 `point_op`에 `O17:points`가 `APPLIED`, 잔액이 2,000점, 원장에 `DEBIT -1000`이 남아 있다고 하자. 반환 명령은 `O17:refund`와 원본 키
`O17:points`만 지정한다. 계정은 원본 작업에서 읽고 금액은 차감 원장과 대조한다. 이 실습에서 원본 한 건은 전액 한 번만 반환할 수 있다.

| 원본 조사 결과                                     | 조치                                                        |
|----------------------------------------------------|-------------------------------------------------------------|
| `APPLIED`, 차감 한 건, 반환 없음                   | 원본에서 읽은 계정으로 반환한다.                            |
| `APPLIED`, 동일한 키와 금액의 반환 존재            | 저장해 둔 반환 결과를 돌려준다.                             |
| `REJECTED`, 차감 없음                              | 반환하지 않는다. 포인트 거절 경로에서는 재고 복원만 남는다. |
| `APPLIED`인데 차감 없음, 금액 불일치, 반환 키 충돌 | 잔액을 변경하지 않고 대사를 요청한다.                       |

작업 자체가 보이지 않는 경우에는 지연된 차감 가능성이 있다. 이 설계는 차감을 확인하기 전에는 반환을 지시하지 않는다. 확인되지 않은 주문을 즉시 취소해야 하는 시스템은 참가자도 취소 사실을 보존해 늦게 도착한
차감을 막을 수 있어야 한다.

> [!NOTE]
> **공식
문서** [AWS · 요청 키와 멱등성](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/) · [Microsoft · 보상 트랜잭션](https://learn.microsoft.com/en-us/azure/architecture/patterns/compensating-transaction)

## 2. 반환 이력을 먼저 확인하는 트랜잭션

MySQL 8.4 InnoDB에서 31편의 성공 데이터를 이어 쓴다. 원본 작업부터 잠그고 해당 원장의 차감·반환 이력을 확인한다. 별도 복구 워커와 수동 처리 도구도 이 순서를 지킨다는 가정이다.

```sql
START TRANSACTION;
SELECT account_id, amount, result FROM point_op
WHERE operation_id = 'O17:points' FOR UPDATE;
SELECT entry_id, kind, delta FROM point_entry
WHERE debit_id = 'O17:points' FOR UPDATE;
```

첫 번째 결과가 M9, 1,000점, `APPLIED`이고 두 번째가 원본과 일치하는 차감 한 건일 때만 다음을 실행한다. 이미 같은 반환이 있으면 트랜잭션을 종료하고 재사용한다. 조사 대상이면 롤백한다.

```sql
INSERT INTO point_entry (entry_id, debit_id, kind, delta)
SELECT 'O17:refund', debit_id, 'REFUND', -delta
FROM point_entry WHERE debit_id = 'O17:points' AND kind = 'DEBIT';

UPDATE point_account AS a
JOIN point_op AS p ON p.account_id = a.account_id
SET a.balance = a.balance + p.amount
WHERE p.operation_id = 'O17:points' AND p.result = 'APPLIED';
COMMIT;
```

두 변경은 각각 한 행이어야 한다. 애플리케이션은 각 문장 직후 결과를 확인하고 오류나 0행 갱신이면 남은 처리를 중단해 전체를 롤백한다. 예를 들어 계정이 폐쇄돼 잔액 갱신이 0행이면 반환 원장만 남겨서는 안
된다. 계정 처리 방침을 확인할 때까지 주문은 `COMPENSATING`으로 남긴다.

> [!NOTE]
> **공식
문서** [MySQL 8.4 · 잠금 읽기](https://dev.mysql.com/doc/refman/8.4/en/innodb-locking-reads.html) · [MySQL 8.4 · 로컬 커밋과 롤백](https://dev.mysql.com/doc/refman/8.4/en/commit.html) · [MySQL 8.4 · 오류별 롤백 범위](https://dev.mysql.com/doc/refman/8.4/en/innodb-error-handling.html) · [MySQL 8.4 · 조건부 갱신](https://dev.mysql.com/doc/refman/8.4/en/update.html)

## 3. 다른 거래가 끼어든 상태에서 검산한다

M9가 O17에서 1,000점을 쓴 뒤 O18에서 400점을 더 썼다고 하자. 현재 잔액은 1,600점이다. O17의 반환 직후 값은 2,600점이어야 한다. 처음의 3,000점으로 맞추면 O18에서 쓴 400점까지
돌려주는 셈이다.

```sql
SELECT debit_id, COUNT(*) AS entry_count, SUM(delta) AS net_delta
FROM point_entry
WHERE debit_id = 'O17:points'
GROUP BY debit_id;
```

차감과 반환이 각각 한 건이면 행 수는 2, 합계는 0이다. 합계만 보면 잘못된 중복 차감과 중복 반환이 상쇄될 수 있어서 건수도 본다. O18이 없는 기본 실습에서는 잔액이 3,000점이다.

### 반환 이후 원장과 조정자의 기록이 다르면

원장 합계가 0인데 조정자에는 아직 반환 대기라고 적혀 있을 수 있다. 금액부터 다시 더하지 말고 반환 ID와 원본 차감 ID가 정확히 대응하는지 확인한다. 원래 1,000점을 쓴 계정과 반환을 요청한 계정이
다르거나, 같은 금액의 다른 주문에 찍힌 반환 이력이라면 O17의 반환을 입증하지 못한다.

반환 커밋 직후 응답을 유실시키고 조정자를 재시작한다. `O17:refund`를 다시 보내도 원장 행 수와 잔액은 그대로여야 한다. 반환 확인을 저장하고 `O17:restore`를 준비한 뒤 재고 복원까지 확인해야
취소가 끝난다. 재고 서비스가 멈춘 동안 이미 돌려준 포인트를 다시 차감하지 않는다.

> [!NOTE]
> **공식
문서** [Microsoft · 보상 트랜잭션](https://learn.microsoft.com/en-us/azure/architecture/patterns/compensating-transaction) · [AWS · 요청 키와 멱등성](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/)
