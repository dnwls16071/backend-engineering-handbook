# 주문 Saga의 재고 차감 구현

S7이 5개일 때 주문 O17의 재고 차감 요청이 두 번 도착했다. `available >= 1`만 검사하면 두 요청이 모두 통과해 3개가 남을 수 있다. 반대로 주문별 중복만 막으면 서로 다른 두 주문이 마지막 한
개를 동시에 사려는 상황을 해결하지 못한다. **같은 요청을 식별하는 작업 키와 남은 수량을 확인하는 갱신 조건**이 각각 필요하다.

## 1. 원래 요청과 처리 결과를 보관한다

실습은 MySQL 8.4 InnoDB의 빈 실습 스키마에서 시작한다. 이 예에서 재고 차감은 곧바로 판매 가능 수량을 줄인다. 나중에 보상하면 최초 성공 기록은 그대로 두고 별도 복원 이력을 남긴다. 주문당 재고
차감은 한 번이며 조정자는 요청을 재전송해도 같은 `operation_id`를 사용한다.

```sql
CREATE TABLE stock (
    product_id VARBINARY(32) PRIMARY KEY,
    available INT NOT NULL CHECK (available >= 0)
) ENGINE=InnoDB;

CREATE TABLE stock_op (
    operation_id VARBINARY(64) PRIMARY KEY,
    product_id VARBINARY(32) NOT NULL,
    qty INT NOT NULL CHECK (qty > 0),
    result ENUM('NEW','APPLIED','REJECTED') NOT NULL
) ENGINE=InnoDB;

INSERT INTO stock VALUES ('S7', 5);
```

`qty`에 0이나 음수를 허용하면 ‘차감’ 호출이 재고를 늘리거나 수량을 그대로 둘 수 있다. API에서 양의 정수인지 먼저 검사하고 테이블에도 같은 제한을 둔다. 상품이 없을 때도 거절 결과를 남길 수 있게 작업
행은 독립적으로 저장한다.

다음은 고객이 주문 화면에서 수량을 바꾸는 경우다. `O17:stock`으로 한 개를 이미 차감한 뒤 같은 키로 두 개를 요청하면 단순 중복이 아니다. 이전 성공을 그대로 반환하면 고객은 두 개를 확보했다고
오해하고, 다시 두 개를 빼면 세 개가 사라진다. 변경 주문은 기존 주문의 상태를 확인하고 별도의 업무 규칙에 따라 접수한다. 키를 유지한 채 입력만 바꾼 요청에는 충돌을 반환한다.

> [!NOTE]
> **공식
문서** [MySQL 8.4 · CHECK 제약](https://dev.mysql.com/doc/refman/8.4/en/create-table-check-constraints.html) · [MySQL 8.4 · 로컬 커밋과 롤백](https://dev.mysql.com/doc/refman/8.4/en/commit.html)

## 2. 두 세션에서 같은 요청을 실행한다

다음 SQL을 세션 A에서 실행한다. `ON DUPLICATE KEY UPDATE`에서 기존 행의 키를 그대로 유지한다. 같은 ID로 다른 상품이나 수량을 보냈을 때 첫 요청을 덮어쓰면 두 요청이 달랐다는 증거를
잃기 때문이다.

```sql
START TRANSACTION;
INSERT INTO stock_op VALUES ('O17:stock', 'S7', 1, 'NEW')
ON DUPLICATE KEY UPDATE operation_id = stock_op.operation_id;

SELECT product_id, qty, result FROM stock_op
WHERE operation_id = 'O17:stock' FOR UPDATE;
```

InnoDB의 `SELECT ... FOR UPDATE`는 최신 가용 데이터를 읽고 읽은 행에 배타 잠금을 건다. 이 잠금은 트랜잭션을 커밋하거나 롤백할 때 해제된다. A의 트랜잭션을 열어 둔 채 세션 B에서 같은
블록을 실행하면, B는 A가 확보한 동일 키에서 대기할 수 있다. 오래 기다려 시간 초과가 나면 B를 롤백하고 다시 시작한다.

조회 결과를 보고 **같은 세션**에서 다음 중 하나만 실행한다. 실습의 `NEW`는 미커밋 상태로만 존재한다. 아래 SQL은 입력이 일치하고 결과가 `NEW`인 분기 전용이다. 애플리케이션에서는 이 분기 판단까지
하나의 트랜잭션 함수에 둔다.

| 잠긴 행                              | 처리                                      |
|--------------------------------------|-------------------------------------------|
| 상품 또는 수량 불일치                | 롤백하고 키 충돌을 알린다.                |
| 동일 입력, `APPLIED` 또는 `REJECTED` | 트랜잭션을 종료하고 기존 결과를 반환한다. |
| 동일 입력, `NEW`                     | 아래 차감과 결과 저장을 진행한다.         |

```sql
UPDATE stock SET available = available - 1
WHERE product_id = 'S7' AND available >= 1;
SET @changed = ROW_COUNT();
UPDATE stock_op
SET result = CASE WHEN @changed = 1 THEN 'APPLIED' ELSE 'REJECTED' END
WHERE operation_id = 'O17:stock' AND result = 'NEW';
COMMIT;
```

`ROW_COUNT()`는 직전 차감문 다음에 바로 읽는다. 상품 키는 유일하고 요청량은 양수라 성공 시 정확히 한 행이 바뀐다. 0행이면 상품 없음과 수량 부족을 이 예에서는 모두 거절로 처리한다. 작업 결과를
쓰는 두 번째 갱신도 한 행인지 확인하고, 예상과 다르거나 SQL 오류가 발생하면 커밋하지 않고 전체를 롤백한다.

> [!NOTE]
> **공식
문서** [MySQL 8.4 · 키 중복 시 갱신](https://dev.mysql.com/doc/refman/8.4/en/insert-on-duplicate.html) · [MySQL 8.4 · 잠금 읽기](https://dev.mysql.com/doc/refman/8.4/en/innodb-locking-reads.html) · [MySQL 8.4 · 명령별 잠금](https://dev.mysql.com/doc/refman/8.4/en/innodb-locks-set.html) · [MySQL 8.4 · 조건부 갱신](https://dev.mysql.com/doc/refman/8.4/en/update.html) · [MySQL 8.4 · 변경 행 수](https://dev.mysql.com/doc/refman/8.4/en/information-functions.html) · [MySQL 8.4 · 오류별 롤백 범위](https://dev.mysql.com/doc/refman/8.4/en/innodb-error-handling.html)

## 3. 중단 지점과 경쟁 대상을 바꿔 본다

- **같은 주문, 응답 유실**. A가 커밋하고 응답을 보내지 못한다. B는 `APPLIED`를 읽어 재고 갱신을 건너뛴다. 남은 수량 4, 성공 기록 한 건이 기대값이다.
- **같은 주문, 커밋 전 중단**. 별도 초기 데이터로 A가 재고만 바꾼 뒤 `ROLLBACK`한다. B가 새 작업으로 처리할 수 있다. 둘 중 한 트랜잭션만 성공해도 수량은 4다.
- **서로 다른 주문, 마지막 상품**. 재고 1개를 준비해 O18과 O19가 서로 다른 키로 한 개씩 차감한다. 먼저 갱신한 트랜잭션이 커밋하면 나머지 주문은 차감 조건을 만족하지 못한다. 최종 수량 0, 성공
  한 건, 거절 한 건을 확인한다.

나중에 재입고해도 같은 키의 거절을 성공으로 바꾸지 않는다. 조정자가 이미 거절을 근거로 주문을 취소했을 수 있기 때문이다. 재입고 뒤 다시 구매하려는 의사는 새 주문으로 접수한다.

> [!NOTE]
> **공식
문서** [AWS · 요청 키와 멱등성](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/) · [MySQL 8.4 · 명령별 잠금](https://dev.mysql.com/doc/refman/8.4/en/innodb-locks-set.html)
