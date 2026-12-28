# 포인트 사용 예약 API 구현

고객의 보유 포인트는 3,000점이다. O17에서 1,000점을 쓰고 싶다는 요청과 O18에서 2,500점을 쓰고 싶다는 요청이 연달아 들어온다. O17이 결제 대기 중일 때 두 번째 주문 화면에 얼마를 쓸 수
있다고 보여줘야 할까? 이 설계는 먼저 예약한 1,000점을 보류하고, 다른 주문에는 2,000점만 사용할 수 있다고 응답한다.

## 1. 보유액과 당장 쓸 수 있는 금액을 구분한다

고객 계정 42에는 가용액 `available`과 보류액 `held`가 있다. 적립이나 소멸이 없는 실습에서 Try는 두 칸 사이의 이동이다. 가용액이 1,000점 줄면서 보류액이 그만큼 늘기 때문에 두 값의 합은
그대로다. 실제 사용은 21편의 Confirm에서 원장 한 건을 남길 때 확정한다.

분기 키 `O17:points`는 이 주문에서 이 계정의 포인트를 한 번 사용하는 작업을 가리킨다. 단위는 정수 점수다. 원래 금액을 바꾸고 싶다면 기존 키로 다른 금액을 전송하지 않는다. 아직 확정 전이라면 원래
주문의 취소를 확인하고 새 주문을 접수하는 정책을 쓴다.

MySQL 8.4의 빈 실습 DB에서 시작한다. 이 스키마는 21편과 22편에서 함께 쓴다.

```sql
CREATE TABLE point_balance (
    account_id BIGINT PRIMARY KEY,
    available BIGINT NOT NULL CHECK (available >= 0),
    held BIGINT NOT NULL CHECK (held >= 0)
) ENGINE=InnoDB;

CREATE TABLE point_branch (
    branch_id VARBINARY(64) PRIMARY KEY,
    account_id BIGINT NOT NULL CHECK (account_id > 0),
    amount BIGINT NOT NULL CHECK (amount > 0),
    phase ENUM('NEW','TRIED','REJECTED','CONFIRMED','CANCELED') NOT NULL
) ENGINE=InnoDB;
```

> [!NOTE]
>
**근거** [Apache Seata 2.4 · TCC](https://seata.apache.org/docs/v2.4/user/mode/tcc/) · [Apache Seata · 재시도와 빈 취소](https://seata.apache.org/blog/seata-tcc-fence/) · [MySQL 8.4 · CHECK Constraints](https://dev.mysql.com/doc/refman/8.4/en/create-table-check-constraints.html)

## 2. 분기별 최초 요청에서만 잔액을 이동한다

먼저 분기 행을 확보한다. 이미 처리한 키로 다시 들어오면 계정과 금액을 비교하고 현재 상태를 돌려준다. 다른 키로 같은 계정에 접근하는 요청은 계정 행에서 경쟁한다. 이때 가용액 확인과 이동을 하나의 조건부 갱신에
넣는다.

아래 프로시저와 21~22편의 프로시저는 로컬 트랜잭션을 직접 제어한다. 열린 애플리케이션 트랜잭션 밖에서 호출한다.

```sql
DELIMITER //
CREATE PROCEDURE point_try(
    IN p_branch VARBINARY(64), IN p_account BIGINT, IN p_amount BIGINT
)
BEGIN
    DECLARE v_account, v_amount BIGINT;
    DECLARE v_phase VARCHAR(16) DEFAULT NULL;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;
    IF p_branch IS NULL OR LENGTH(p_branch) = 0
       OR p_account IS NULL OR p_account < 1 OR p_amount IS NULL OR p_amount < 1 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'invalid point request';
    END IF;

    START TRANSACTION;
    INSERT INTO point_branch (branch_id, account_id, amount, phase)
    VALUES (p_branch, p_account, p_amount, 'NEW')
    ON DUPLICATE KEY UPDATE branch_id = point_branch.branch_id;

    SELECT account_id, amount, phase INTO v_account, v_amount, v_phase
    FROM point_branch WHERE branch_id = p_branch FOR UPDATE;
    IF v_phase IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'unknown point branch';
    END IF;
    IF v_account <> p_account OR v_amount <> p_amount THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'point payload mismatch';
    END IF;

    IF v_phase = 'NEW' THEN
        UPDATE point_balance
        SET available = available - p_amount, held = held + p_amount
        WHERE account_id = p_account AND available >= p_amount;
        IF ROW_COUNT() = 1 THEN
            SET v_phase = 'TRIED';
        ELSE
            SET v_phase = 'REJECTED';
        END IF;
        UPDATE point_branch SET phase = v_phase WHERE branch_id = p_branch;
    END IF;
    COMMIT;
    SELECT v_phase AS phase;
END//
DELIMITER ;
```

이 실습에서 계정 없음과 가용액 부족은 모두 `REJECTED`다. 계정 개설 지연을 재시도 대상으로 분류하는 제품이라면 이 둘을 구분하는 결과 코드가 필요하다. DB 오류가 난 실행은 오류 처리기가 롤백하므로
정상적인 거절 상태를 저장한 실행과 구별할 수 있다.

> [!NOTE]
>
**근거** [MySQL 8.4 · INSERT ... ON DUPLICATE KEY UPDATE](https://dev.mysql.com/doc/refman/8.4/en/insert-on-duplicate.html) · [MySQL 8.4 · Locking Reads](https://dev.mysql.com/doc/refman/8.4/en/innodb-locking-reads.html) · [MySQL 8.4 · ROW_COUNT()](https://dev.mysql.com/doc/refman/8.4/en/information-functions.html) · [MySQL 8.4 · DECLARE ... HANDLER](https://dev.mysql.com/doc/refman/8.4/en/declare-handler.html)

## 3. 한 계정에서 재전송과 별도 주문을 시험한다

```sql
INSERT INTO point_balance VALUES (42, 3000, 0);
CALL point_try('O17:points', 42, 1000);
CALL point_try('O17:points', 42, 1000);
CALL point_try('O18:points', 42, 2500);

SELECT available, held, available + held AS total
FROM point_balance WHERE account_id = 42;
SELECT branch_id, amount, phase FROM point_branch ORDER BY branch_id;
```

첫 호출 뒤 결과를 버린 다음 재전송해도 `TRIED`가 두 번 반환된다. O18은 2,500점이 필요하지만 사용할 수 있는 포인트가 2,000점이므로 `REJECTED`다. 잔액은 가용 2,000점과 보류
1,000점으로 합계 3,000점이다. O17의 보류 1,000점은 `TRIED`인 분기 하나와 대응한다.

O17 요청의 응답만 유실된 상황에서 조정자가 새 키로 1,000점을 다시 보류하면 가용 1,000점과 보류 2,000점이 된다. 합계는 여전히 3,000점이다. **금액 보존만 확인하면 중복 예약을 발견하지
못한다.** 주문 ID와 참가자 작업마다 발급한 분기 키가 하나인지, 보류된 분기 수와 금액까지 일치하는지 대조한다.

조정자가 중단을 결정하면 응답을 받지 못한 분기에도 같은 키로 Cancel을 보낸다. 예약이 실제로 처리됐다면 보류를 풀고, 아직 처리되지 않았다면 22편의 취소 표시가 늦게 도착할 Try를 막는다.

> [!NOTE]
>
**근거** [Apache Seata · 재시도와 빈 취소](https://seata.apache.org/blog/seata-tcc-fence/) · [AWS · 멱등 API](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/)
