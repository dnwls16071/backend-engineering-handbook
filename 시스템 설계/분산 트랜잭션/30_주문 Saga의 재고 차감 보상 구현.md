# 주문 Saga의 재고 차감 보상 구현

O17이 S7 한 개를 차감한 뒤 포인트가 부족해 주문을 계속할 수 없다. 차감 전 수량은 5개였지만 그사이 O18도 두 개를 사 갔다. O17의 보상에서 5개를 그대로 써 버리면 O18의 판매 이력이 수량에
반영되지 않는다. 보상은 **O17이 줄인 한 개만 현재 수량에 더하는 새 거래**다.

## 1. 복원 명령이 참조하는 원본

복원 요청은 `operationId=O17:restore`와 `originalId=O17:stock`을 전달한다. 상품과 수량은 원본에서 읽는다. 본문에 `qty=2`를 넣는 것으로 복원량을 늘릴 수 없게 한다. 이
실습은 전량 복원만 허용하므로 원본 한 건에 복원 한 건이다. 부분 반품이 필요하다면 반품 건별 키와 누적 반환 한도를 설계해야 한다.

29편의 `stock`과 `stock_op`에서 O17이 성공한 상태로 시작한다. 아래에서 O18도 같은 차감 절차로 이미 성공했다고 가정하려면 두 번째 주문의 키를 `O18:stock`으로 바꾸고 요청량과 갱신량,
하한을 모두 2로 맞춰 먼저 실행한다. 그러면 S7은 2개다. O18을 생략한 경우에는 4개다.

```sql
CREATE TABLE stock_restore (
    original_id VARBINARY(64) PRIMARY KEY,
    restore_id VARBINARY(64) NOT NULL UNIQUE,
    qty INT NOT NULL CHECK (qty > 0)
) ENGINE=InnoDB;
```

원본 키와 복원 키를 각각 제한한 이유가 다르다. 실수로 `O17:restore-2`를 만들어도 같은 원본을 두 번 복원할 수 없고, `O17:restore`를 다른 주문 복원에 돌려쓰는 것도 허용하지 않는다. 키
충돌은 반드시 두 키의 쌍을 대조해 해석한다.

> [!NOTE]
> **공식
문서** [Microsoft · 보상 트랜잭션](https://learn.microsoft.com/en-us/azure/architecture/patterns/compensating-transaction) · [AWS · 요청 키와 멱등성](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/) · [MySQL 8.4 · 로컬 커밋과 롤백](https://dev.mysql.com/doc/refman/8.4/en/commit.html)

## 2. 처음 온 요청과 재전송의 실행 경로

재고 서비스는 원본 작업 행을 먼저 잠근다. 두 워커가 동시에 복원하려 해도 이 원본을 잠근 워커가 끝난 뒤 다른 워커가 최신 복원 이력을 확인할 수 있다. 모든 복원 경로가 같은 순서로 잠근다는 전제다.

```sql
START TRANSACTION;
SELECT product_id, qty, result FROM stock_op
WHERE operation_id = 'O17:stock' FOR UPDATE;
SELECT restore_id, qty FROM stock_restore
WHERE original_id = 'O17:stock' FOR UPDATE;
```

원본이 `APPLIED`이고 복원 이력이 없을 때만 같은 트랜잭션에서 아래 두 변경을 수행한다. 요청자의 권한과 원본의 소속 주문도 확인한다. 이미 같은 키 쌍으로 복원했다면 변경 없이 트랜잭션을 끝내고 첫 결과를
반환한다. 원본이 `REJECTED`이면 되돌릴 차감이 없으므로 수량을 그대로 두고 명령이 만들어진 이유를 확인한다.

```sql
INSERT INTO stock_restore (original_id, restore_id, qty)
SELECT operation_id, 'O17:restore', qty
FROM stock_op WHERE operation_id = 'O17:stock' AND result = 'APPLIED';

UPDATE stock AS s
JOIN stock_op AS o ON o.product_id = s.product_id
SET s.available = s.available + o.qty
WHERE o.operation_id = 'O17:stock' AND o.result = 'APPLIED';
COMMIT;
```

위 코드는 최초 성공 분기다. 각 문장 직후 변경 행 수가 1인지 검사하고, 오류나 행 수 불일치가 있으면 남은 문장을 실행하지 않고 롤백한다. 특히 복원 이력 삽입이 중복 키 오류로 끝났는데 재고 증가를 계속하면
한 건의 이력으로 여러 번 증가할 수 있다. InnoDB에서 일반 중복 키 오류는 해당 문장만 롤백할 수 있다.

> [!NOTE]
> **공식
문서** [MySQL 8.4 · 잠금 읽기](https://dev.mysql.com/doc/refman/8.4/en/innodb-locking-reads.html) · [MySQL 8.4 · 로컬 커밋과 롤백](https://dev.mysql.com/doc/refman/8.4/en/commit.html) · [MySQL 8.4 · 조건부 갱신](https://dev.mysql.com/doc/refman/8.4/en/update.html) · [MySQL 8.4 · 오류별 롤백 범위](https://dev.mysql.com/doc/refman/8.4/en/innodb-error-handling.html)

## 3. 보상 응답을 잃었을 때

| 시점                            | 재고 | 복원 이력 수 | 조정자가 본 상태        |
|---------------------------------|-----:|-------------:|-------------------------|
| O18 차감 후 O17의 포인트 거절   |    2 |            0 | `COMPENSATING`          |
| 재고 서비스 커밋 직후 응답 유실 |    3 |            1 | `COMPENSATING`          |
| 같은 복원 키로 재시도           |    3 |            1 | 복원 확인 후 `CANCELED` |

첫 실행이 이력만 삽입한 채 커밋 전에 롤백됐다면 재고는 2개이고 이력도 없다. 다음 실행에서 둘을 함께 변경한다. 반대로 복원 이후에 O17의 원래 차감 요청이 다시 와도 기존 차감 기록을 지우지 않았기 때문에
같은 차감이 반복되지 않는다. 조정자도 이미 종료된 주문에 뒤늦은 성공을 반영하지 않는다.

원본을 전혀 찾지 못하면 자동 복원을 중단한다. 이 흐름에서는 차감을 확인한 뒤에만 복원 명령을 만들므로 원본 누락은 키 오류나 보존 기간 문제를 의심할 신호다. 차감보다 취소가 먼저 올 수 있는 다른 계약이라면
같은 작업 키에 취소를 먼저 기록하고 후발 차감을 차단하는 규칙까지 필요하다. 단순히 빈 조회를 취소 완료로 취급하면 지연 도착한 차감이 그대로 남을 수 있다.

> [!NOTE]
> **공식
문서** [Microsoft · 보상 트랜잭션](https://learn.microsoft.com/en-us/azure/architecture/patterns/compensating-transaction) · [AWS · 요청 키와 멱등성](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/)
