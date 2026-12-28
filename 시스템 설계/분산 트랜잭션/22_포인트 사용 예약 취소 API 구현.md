# 포인트 사용 예약 취소 API 구현

포인트를 돌려줘야 한다는 요청이 두 종류 들어왔다. 첫 고객은 재고가 부족해 주문을 완료하지 못했고, 둘째 고객은 결제까지 마친 뒤 반품했다. 화면에서 두 고객 모두 “1,000점 반환”을 기대해도 포인트 DB가
따라야 할 경로는 다르다. 먼저 그 1,000점이 보류 중인지, 이미 사용 원장에 기록됐는지 확인한다.

## 1. 보류 해제와 사용 취소가 갈리는 지점

| 분기 상태 | 이 Cancel의 동작                      | 사용 원장           |
|-----------|---------------------------------------|---------------------|
| 없음      | 같은 키의 취소 표시만 만든다.         | 없음                |
| REJECTED  | 잔액 이동 없이 취소 상태로 닫는다.    | 없음                |
| TRIED     | 그 분기의 보류액만 가용액으로 옮긴다. | 없음                |
| CANCELED  | 기존 취소 결과를 반환한다.            | 없음                |
| CONFIRMED | 충돌을 반환하고 확정 이력을 유지한다. | 원래 사용 내역 유지 |

보류 해제는 가용액과 보류액의 합을 보존한다. 반품에 따른 반환은 사용한 금액을 다시 적립하므로 그 합이 증가한다. 이 예에서는 반환 ID와 원본 사용 분기 ID를 연결한 별도 거래로 기록한다. 부분 반환이
가능하다면 같은 반환의 재전송 여부와 누적 반환액이 원래 사용액을 넘지 않는지도 따로 판단해야 한다.

> [!NOTE]
> **근거** [Apache Seata · 재시도와 빈 취소](https://seata.apache.org/blog/seata-tcc-fence/)

## 2. 예약을 받지 못했어도 취소된 키를 기록한다

20편에 만든 MySQL 8.4 테이블을 사용한다. 아직 분기가 없다면 계정·금액을 포함해 `CANCELED`를 만든다. 이미 분기가 있다면 이전 값을 그대로 두고 잠근 상태에서 읽는다. 이렇게 해야 실제로 반환할
금액이 있는지 알 수 있다.

```sql
DELIMITER //
CREATE PROCEDURE point_cancel(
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
    VALUES (p_branch, p_account, p_amount, 'CANCELED')
    ON DUPLICATE KEY UPDATE branch_id = point_branch.branch_id;

    SELECT account_id, amount, phase INTO v_account, v_amount, v_phase
    FROM point_branch WHERE branch_id = p_branch FOR UPDATE;
    IF v_phase IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'unknown point branch';
    END IF;
    IF v_account <> p_account OR v_amount <> p_amount THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'point payload mismatch';
    END IF;

    IF v_phase = 'TRIED' THEN
        UPDATE point_balance
        SET available = available + v_amount, held = held - v_amount
        WHERE account_id = v_account AND held >= v_amount;
        IF ROW_COUNT() <> 1 THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'held amount mismatch';
        END IF;
    ELSEIF v_phase NOT IN ('REJECTED', 'CANCELED') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'point branch not cancelable';
    END IF;
    SET v_phase = 'CANCELED';
    UPDATE point_branch SET phase = v_phase WHERE branch_id = p_branch;
    COMMIT;
    SELECT v_phase AS phase;
END//
DELIMITER ;
```

보류액이 원래 분기의 금액보다 작으면 다른 주문을 포함한 전체 보류 내역을 대조해야 한다. 예를 들어 O17에서 1,000점을 잡았는데 계정 전체 보류가 600점이라면 600점만 돌려주고 성공으로 응답할 근거도,
부족한 400점을 새로 만들어 낼 근거도 없다. 프로시저는 변경을 롤백하고 확인이 필요한 오류를 반환한다.

> [!NOTE]
>
**근거** [MySQL 8.4 · INSERT ... ON DUPLICATE KEY UPDATE](https://dev.mysql.com/doc/refman/8.4/en/insert-on-duplicate.html) · [MySQL 8.4 · Locking Reads](https://dev.mysql.com/doc/refman/8.4/en/innodb-locking-reads.html) · [MySQL 8.4 · ROW_COUNT()](https://dev.mysql.com/doc/refman/8.4/en/information-functions.html) · [MySQL 8.4 · DECLARE ... HANDLER](https://dev.mysql.com/doc/refman/8.4/en/declare-handler.html)

## 3. 정상 취소와 늦은 Try를 같은 계정에서 재현한다

20편과 21편을 순서대로 실행한 DB에서 별도의 계정 43을 쓴다. O19의 Cancel 응답을 잃고 같은 명령을 다시 보내는 상황과, O20에서 취소 뒤에 Try가 도착하는 상황을 비교한다.

```sql
INSERT INTO point_balance VALUES (43, 3000, 0);
CALL point_try('O19:points', 43, 1000);
CALL point_cancel('O19:points', 43, 1000);
CALL point_cancel('O19:points', 43, 1000);

CALL point_cancel('O20:points', 43, 1000);
CALL point_try('O20:points', 43, 1000);

SELECT available, held FROM point_balance WHERE account_id = 43;
SELECT branch_id, phase FROM point_branch WHERE account_id = 43 ORDER BY branch_id;
SELECT COUNT(*) AS entries FROM point_usage WHERE account_id = 43;
```

O19의 보류 1,000점은 첫 Cancel에서만 반환된다. O20의 늦은 Try도 `CANCELED`를 돌려준다. 계정 43에서 가용 3,000점, 보류 0점, 취소 상태 두 건, 사용 원장 0건이 보여야 한다.
잔액만 검사하면 늦은 요청을 차단할 취소 표시가 빠져 있어도 발견하지 못한다.

> [!NOTE]
>
**근거** [Apache Seata · 재시도와 빈 취소](https://seata.apache.org/blog/seata-tcc-fence/) · [AWS · 멱등 API](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/)

## 4. 이미 확정된 거래와 충돌하면 자동 복구를 멈춘다

21편에서 확정한 계정 42에 `CALL point_cancel('O17:points', 42, 1000);`을 별도로 실행하면 `point branch not cancelable`이 발생해야 한다. 이전 사용 원장
한 건과 가용 2,000점은 그대로다.

운영자는 해당 Cancel을 보낸 주체와 주문 결정을 먼저 살핀다. 조정자에게 확정 결정이 남아 있으면 잘못 보낸 취소 명령의 출처를 조사한다. 실제 주문 기록이 취소 결정인데 참가자는 확정이라면 두 결정이 갈라진
이유를 먼저 대조한다. 이 예제에서 어느 경우도 금액을 자동으로 덧셈하는 근거가 되지 않는다.

> [!NOTE]
> **근거** [Apache Seata · 재시도와 빈 취소](https://seata.apache.org/blog/seata-tcc-fence/)
