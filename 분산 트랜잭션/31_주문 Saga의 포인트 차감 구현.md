# 주문 Saga의 포인트 차감 구현

잔액 3,000점에서 두 요청이 각각 1,000점씩 차감되어 1,000점이 남았다. 두 주문이 따로 들어온 것인지 한 주문이 재전송된 것인지는 잔액으로 판별할 수 없다. 계정의 현재 잔액, 차감 명령의 결과, 실제
증감을 기록한 원장은 서로 다른 질문에 답한다.

## 1. 거절 기록과 차감 원장을 나눠 두는 이유

주문 O17이 계정 M9에서 1,000점을 쓴다. 이 예에서는 만료나 적립처 구분이 없는 정수 포인트를 전제로 한다. MySQL 8.4 InnoDB의 빈 실습 스키마에서 아래 테이블을 준비한다.
`point_entry`는 차감과 전액 반환만 기록한다. 시작 잔액 3,000점은 실습의 기초 잔액이다.

```sql
CREATE TABLE point_account (
    account_id VARBINARY(32) PRIMARY KEY,
    balance BIGINT NOT NULL CHECK (balance >= 0)
) ENGINE=InnoDB;
CREATE TABLE point_op (
    operation_id VARBINARY(64) PRIMARY KEY,
    account_id VARBINARY(32) NOT NULL,
    amount BIGINT NOT NULL CHECK (amount > 0),
    result ENUM('NEW','APPLIED','REJECTED') NOT NULL
) ENGINE=InnoDB;
CREATE TABLE point_entry (
    entry_id VARBINARY(64) PRIMARY KEY,
    debit_id VARBINARY(64) NOT NULL,
    kind ENUM('DEBIT','REFUND') NOT NULL,
    delta BIGINT NOT NULL,
    UNIQUE (debit_id, kind),
    CHECK ((kind = 'DEBIT' AND delta < 0)
        OR (kind = 'REFUND' AND delta > 0))
) ENGINE=InnoDB;
INSERT INTO point_account VALUES ('M9', 3000);
```

계정 행과 다른 두 테이블을 함께 두는 비용은 요청 한 번에 여러 행을 써야 한다는 점이다. 대신 ‘이 주문의 차감이 성공했는가?’는 `point_op`, ‘고객의 포인트가 실제로 얼마나 움직였는가?’는
`point_entry`로 답한다. 예를 들어 반환까지 끝난 직후에도 최초 차감은 `APPLIED`다. 그 이력이 있어야 늦게 온 같은 차감 요청이 다시 잔액을 바꾸지 않는다.

잔액 부족으로 1,000점을 쓰지 못했다면 `point_op`에는 거절 한 건, `point_entry`에는 0건이 남는다. 거절을 보존하지 않으면 나중에 고객이 충전한 뒤 지연된 같은 요청이 차감에 성공할 수
있다. 그때는 조정자가 이미 재고를 복원했을 수도 있다. 반대로 거절을 실제 차감 원장에 넣으면 원장 합계가 잔액과 맞지 않는다.

> [!NOTE]
> **공식
문서** [AWS · 요청 키와 멱등성](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/) · [MySQL 8.4 · 로컬 커밋과 롤백](https://dev.mysql.com/doc/refman/8.4/en/commit.html) · [MySQL 8.4 · CHECK 제약](https://dev.mysql.com/doc/refman/8.4/en/create-table-check-constraints.html)

## 2. 잔액 차감과 원장 추가를 한 번에 처리한다

첫 호출과 재전송이 같은 작업 행을 통해 진행하도록 한다. `ON DUPLICATE KEY UPDATE`에서는 기존 입력을 유지한다. 잠긴 행의 계정과 금액이 요청과 다르면 롤백하고 충돌로 돌려준다. 같고 결과가
이미 확정됐다면 트랜잭션을 끝내고 저장된 결과만 반환한다.

```sql
START TRANSACTION;
INSERT INTO point_op VALUES ('O17:points', 'M9', 1000, 'NEW')
ON DUPLICATE KEY UPDATE operation_id = point_op.operation_id;
SELECT account_id, amount, result FROM point_op
WHERE operation_id = 'O17:points' FOR UPDATE;
```

같은 입력의 `NEW`인 경우에만 아래를 이어 실행한다. 사전 조회에서 잔액이 충분했어도 다른 주문이 먼저 사용할 수 있으므로 차감문의 조건으로 하한을 검사한다. 여기서는 계정이 없거나 잔액이 부족한 경우 모두
거절한다. 이 SQL만으로 두 사유를 구별할 수 없다. 호출자에게 `INSUFFICIENT_POINTS`까지 제공하는 API라면 같은 트랜잭션에서 계정의 존재와 잔액을 먼저 잠금 읽기로 확인하고, 거절 사유도 작업
결과와 함께 저장한다. 재시도 시점의 현재 잔액을 보고 과거의 거절 사유를 새로 추론하면 충전 후에는 서로 다른 답을 주게 된다.

```sql
UPDATE point_account SET balance = balance - 1000
WHERE account_id = 'M9' AND balance >= 1000;
SET @debited = ROW_COUNT();
INSERT INTO point_entry (entry_id, debit_id, kind, delta)
SELECT 'O17:points', 'O17:points', 'DEBIT', -1000
WHERE @debited = 1;
UPDATE point_op
SET result = CASE WHEN @debited = 1 THEN 'APPLIED' ELSE 'REJECTED' END
WHERE operation_id = 'O17:points' AND result = 'NEW';
COMMIT;
```

이 블록은 SQL 실행 오류가 없는 경로다. 차감과 원장 추가 건수가 같고 작업 결과 갱신은 한 건이어야 한다. 각 문장 직후 확인해 조건이 맞지 않으면 커밋 전에 전체를 롤백한다. 성공 응답은 커밋이 확인된 뒤
내보낸다.

> [!NOTE]
> **공식
문서** [MySQL 8.4 · 잠금 읽기](https://dev.mysql.com/doc/refman/8.4/en/innodb-locking-reads.html) · [MySQL 8.4 · 키 중복 시 갱신](https://dev.mysql.com/doc/refman/8.4/en/insert-on-duplicate.html) · [MySQL 8.4 · 조건부 갱신](https://dev.mysql.com/doc/refman/8.4/en/update.html) · [MySQL 8.4 · 변경 행 수](https://dev.mysql.com/doc/refman/8.4/en/information-functions.html) · [MySQL 8.4 · 로컬 커밋과 롤백](https://dev.mysql.com/doc/refman/8.4/en/commit.html)

## 3. 같은 타임아웃이 서로 다른 기록을 남긴다

InnoDB에서 교착 상태는 트랜잭션 전체를 롤백하지만 기본 설정의 잠금 대기 시간 초과는 대기하던 문장만 롤백한다. 예제의 처리기는 SQL 예외가 나면 진행 중인 트랜잭션 전체를 중단하고 롤백한다. 차감 이후 원장
쓰기가 실패했는데 앞부분만 커밋되는 일을 피하기 위해서다.

| 실습 조건                        | 재개 직전 확인할 값            | 같은 작업 키를 다시 보낸 결과       |
|----------------------------------|--------------------------------|-------------------------------------|
| 잔액 갱신 뒤 원장 삽입 전에 롤백 | 3,000점, 작업과 원장 모두 없음 | 처음부터 실행해 2,000점, 차감 한 건 |
| 커밋 직후 응답을 유실            | 2,000점, `APPLIED`, 차감 한 건 | 기존 성공을 반환해 2,000점 유지     |
| 시작 잔액을 600점으로 변경       | 600점, `REJECTED`, 원장 없음   | 거절을 다시 반환하고 재고만 보상    |

첫 행은 `SET @debited` 다음에 `ROLLBACK`을 실행하고 나머지 문장을 건너뛰어 재현한다. 두 번째는 끝까지 커밋한 뒤 호출자가 응답을 받지 못했다고 가정한다. 마지막은 새 스키마에서 초기값만 바꾼
독립 실행이다. 각 경우에 같은 키로 조회한 차감 원장 수와 계정 잔액을 함께 검사한다.

> [!NOTE]
> **공식
문서** [MySQL 8.4 · 오류별 롤백 범위](https://dev.mysql.com/doc/refman/8.4/en/innodb-error-handling.html) · [AWS · 요청 키와 멱등성](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/)
