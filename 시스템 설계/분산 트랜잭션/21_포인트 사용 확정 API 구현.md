# 포인트 사용 확정 API 구현

주문 O17의 포인트를 보류한 뒤 가용액은 2,000점, 보류액은 1,000점이다. 주문 서비스가 재고와 포인트의 예약 성공을 확인하고 `COMMIT_DECIDED`를 저장했다. 포인트 서비스가 할 일은 보류액
1,000점을 소비하고 **누가 어떤 주문에 얼마를 썼는지** 남기는 것이다.

## 1. 잔액만 보고 확정 여부를 판단할 수 없는 이유

O17의 Confirm을 처리한 직후 응답이 사라졌다. 이때 다른 주문이 1,000점을 새로 보류하면 계정에는 다시 보류액 1,000점이 보인다. 보류액이 충분하다는 이유로 O17을 다시 차감하면 다른 주문의 몫까지
사라진다. 이 API는 먼저 O17 분기 상태를 읽고, 사용 기록에도 같은 분기 키를 남긴다.

20편의 MySQL 8.4 실습을 끝낸 상태에서 다음 테이블을 추가한다. 여기서는 분기 하나의 금액 전부를 한 번에 확정하므로 사용 원장의 기본 키를 분기 ID로 정한다. 여러 차례의 부분 사용을 지원하려면 별도의
사용 ID와 남은 보류액 규칙이 필요하다.

```sql
CREATE TABLE point_usage (
    branch_id VARBINARY(64) PRIMARY KEY,
    account_id BIGINT NOT NULL,
    amount BIGINT NOT NULL CHECK (amount > 0)
) ENGINE=InnoDB;
```

> [!NOTE]
>
**근거** [Apache Seata 2.4 · TCC](https://seata.apache.org/docs/v2.4/user/mode/tcc/) · [MySQL 8.4 · START TRANSACTION, COMMIT, and ROLLBACK](https://dev.mysql.com/doc/refman/8.4/en/commit.html) · [Apache Seata · 재시도와 빈 취소](https://seata.apache.org/blog/seata-tcc-fence/)

## 2. 보류액·사용 기록·분기 상태의 커밋 지점을 일치시킨다

`TRIED`인 경우에만 세 변경을 수행한다. 이미 `CONFIRMED`라면 앞서 성공한 결과를 다시 반환한다. 분기 키가 존재하지 않거나 금액이 다르면 자동으로 새 예약을 만들지 않는다.

```sql
DELIMITER //
CREATE PROCEDURE point_confirm(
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
    SELECT account_id, amount, phase INTO v_account, v_amount, v_phase
    FROM point_branch WHERE branch_id = p_branch FOR UPDATE;
    IF v_phase IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'unknown point branch';
    END IF;
    IF v_account <> p_account OR v_amount <> p_amount THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'point payload mismatch';
    END IF;

    IF v_phase = 'TRIED' THEN
        UPDATE point_balance SET held = held - v_amount
        WHERE account_id = v_account AND held >= v_amount;
        IF ROW_COUNT() <> 1 THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'held amount mismatch';
        END IF;
        INSERT INTO point_usage (branch_id, account_id, amount)
        VALUES (p_branch, v_account, v_amount);
        SET v_phase = 'CONFIRMED';
        UPDATE point_branch SET phase = v_phase WHERE branch_id = p_branch;
    ELSEIF v_phase <> 'CONFIRMED' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'point branch not confirmable';
    END IF;
    COMMIT;
    SELECT v_phase AS phase;
END//
DELIMITER ;
```

잔액을 줄인 다음 원장 삽입이 실패하면 분기도 확정되지 않아야 한다. 예외 처리기가 전체 트랜잭션을 롤백한다. 이 경로에서는 원장의 중복 키 오류를 무조건 성공으로 바꾸지 않는다. `TRIED`인데 이미 사용 기록이
있다는 관측 자체가, 여기서 정의한 한 번의 커밋으로는 생길 수 없는 상태이기 때문이다.

> [!NOTE]
>
**근거** [MySQL 8.4 · Locking Reads](https://dev.mysql.com/doc/refman/8.4/en/innodb-locking-reads.html) · [MySQL 8.4 · ROW_COUNT()](https://dev.mysql.com/doc/refman/8.4/en/information-functions.html) · [MySQL 8.4 · DECLARE ... HANDLER](https://dev.mysql.com/doc/refman/8.4/en/declare-handler.html) · [MySQL 8.4 · START TRANSACTION, COMMIT, and ROLLBACK](https://dev.mysql.com/doc/refman/8.4/en/commit.html)

## 3. 응답 유실 뒤 재호출해 원장 건수를 검증한다

```sql
CALL point_confirm('O17:points', 42, 1000);
CALL point_confirm('O17:points', 42, 1000);

SELECT available, held FROM point_balance WHERE account_id = 42;
SELECT phase FROM point_branch WHERE branch_id = 'O17:points';
SELECT COUNT(*) AS entries, SUM(amount) AS spent
FROM point_usage WHERE branch_id = 'O17:points';
```

| 관찰 지점                              |   가용 / 보류 | 분기      | 사용 건수 |
|----------------------------------------|--------------:|-----------|----------:|
| 20편 종료 시점                         | 2,000 / 1,000 | TRIED     |         0 |
| 원장 삽입 전에 오류를 내고 롤백한 경우 | 2,000 / 1,000 | TRIED     |         0 |
| 첫 커밋 후 응답을 잃은 경우            |     2,000 / 0 | CONFIRMED |         1 |
| 같은 요청을 재전송한 뒤                |     2,000 / 0 | CONFIRMED |         1 |

마지막 조회는 한 건, 합계 1,000점이다. 첫 번째와 두 번째 호출 모두 `CONFIRMED`를 반환한다. 가용액이 1,000점으로 줄었다면 Try에서 이미 제외한 금액을 Confirm에서 다시 제외한 셈이다.

> [!NOTE]
>
**근거** [Apache Seata · 재시도와 빈 취소](https://seata.apache.org/blog/seata-tcc-fence/) · [AWS · 멱등 API](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/)

## 4. 커밋 전 실패와 커밋 후 실패를 분리해 시험한다

새 실습 DB에 20편 데이터를 다시 준비하고 위 프로시저를 만들 때 `INSERT INTO point_usage` 바로 앞에
`SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'stop before usage';`를 임시로 넣는다. 첫 호출이 실패하면 잔액과 분기를 다시 조회한다. 앞 표 두 번째 행과 같아야
한다.

실제 복구에서는 오류 원인을 해소한 뒤 같은 키의 Confirm을 재개한다. 원장의 계정이나 금액이 분기와 다르면 재시도를 멈추고 두 기록을 대조한다. 이미 확정 결정을 저장했으므로 일시 장애를 이유로 주문을
취소하거나 반대 방향으로 잔액을 움직이지 않는다.

> [!NOTE]
>
**근거** [MySQL 8.4 · DECLARE ... HANDLER](https://dev.mysql.com/doc/refman/8.4/en/declare-handler.html) · [MySQL 8.4 · START TRANSACTION, COMMIT, and ROLLBACK](https://dev.mysql.com/doc/refman/8.4/en/commit.html)
