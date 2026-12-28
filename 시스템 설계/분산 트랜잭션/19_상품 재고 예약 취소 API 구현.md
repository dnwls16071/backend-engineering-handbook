# 상품 재고 예약 취소 API 구현

O17의 포인트가 부족해 주문이 취소됐다. 재고 Try가 성공했는지, 도중에 지연됐는지 조정자는 아직 모른다. 재고 서비스에 전달할 Cancel은 두 경우 모두 같은 키와 상품, 수량을 갖는다. 하지만 첫 경우에는
수량을 한 개 돌려줘야 하고 두 번째 경우에는 하나도 늘리면 안 된다.

## 1. 분기가 없을 때도 취소 사실을 남긴다

Try가 아직 도착하지 않은 상황을 빈 취소라고 부른다. 취소 요청을 무시하면 나중에 도착한 Try가 예약을 만들 수 있다. 반대로 항상 요청 수량을 돌려주면 예약한 적 없는 한 개가 재고에 더해진다. 이 예에서는
분기가 없을 때 `CANCELED`만 저장해 두 문제를 함께 피한다.

| 두 요청이 처리된 순서    | 첫 처리 직후 가용 / 예약 | 두 번째 처리 직후 | 최종 분기 |
|--------------------------|-------------------------:|------------------:|-----------|
| Try 후 Cancel            |                    4 / 1 |             5 / 0 | CANCELED  |
| Cancel 후 Try            |                    5 / 0 |             5 / 0 | CANCELED  |
| 빈 Cancel 후 중복 Cancel |                    5 / 0 |             5 / 0 | CANCELED  |

각 행은 재고 5개에서 따로 시작한다. 둘이 동시에 도착할 때도 첫 트랜잭션이 커밋하거나 롤백한 뒤 다른 요청이 같은 분기의 상태를 다시 판단해야 한다.

> [!NOTE]
> **근거** [Apache Seata · 재시도와 빈 취소](https://seata.apache.org/blog/seata-tcc-fence/)

## 2. 취소 표시와 수량 반환을 한 번에 처리한다

MySQL 8.4의 16편 상품 테이블을 재사용한다. 새 실습 DB에서는 아래 준비 단계를 먼저 실행한다. 호출 시 외부 트랜잭션은 열지 않는다.

<details markdown="1">
<summary>빈 실습 스키마에서 상품 재고와 예약 테이블 만들기</summary>

```sql
CREATE TABLE product_stock (
    product_id BIGINT PRIMARY KEY,
    available INT NOT NULL CHECK (available >= 0),
    reserved INT NOT NULL CHECK (reserved >= 0)
) ENGINE=InnoDB;

CREATE TABLE product_branch (
    branch_id VARBINARY(64) PRIMARY KEY,
    product_id BIGINT NOT NULL CHECK (product_id > 0),
    quantity INT NOT NULL CHECK (quantity > 0),
    phase ENUM('NEW', 'TRIED', 'REJECTED', 'CONFIRMED', 'CANCELED') NOT NULL
) ENGINE=InnoDB;
```

</details>

```sql
DELIMITER //
CREATE PROCEDURE product_cancel(
    IN p_branch VARBINARY(64), IN p_product BIGINT, IN p_qty INT
)
BEGIN
    DECLARE v_product BIGINT;
    DECLARE v_qty INT;
    DECLARE v_state VARCHAR(16) DEFAULT NULL;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    IF p_branch IS NULL OR LENGTH(p_branch) = 0
       OR p_product IS NULL OR p_product < 1 OR p_qty IS NULL OR p_qty < 1 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'invalid branch payload';
    END IF;

    START TRANSACTION;
    INSERT INTO product_branch (branch_id, product_id, quantity, phase)
    VALUES (p_branch, p_product, p_qty, 'CANCELED')
    ON DUPLICATE KEY UPDATE branch_id = product_branch.branch_id;

    SELECT product_id, quantity, phase INTO v_product, v_qty, v_state
    FROM product_branch WHERE branch_id = p_branch FOR UPDATE;
    IF v_state IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'unknown branch';
    END IF;
    IF v_product <> p_product OR v_qty <> p_qty THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'branch payload mismatch';
    END IF;

    IF v_state = 'TRIED' THEN
        UPDATE product_stock
        SET available = available + p_qty, reserved = reserved - p_qty
        WHERE product_id = p_product AND reserved >= p_qty;
        IF ROW_COUNT() <> 1 THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'reserved stock mismatch';
        END IF;
    ELSEIF v_state NOT IN ('CANCELED', 'REJECTED') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'branch cannot be canceled';
    END IF;

    SET v_state = 'CANCELED';
    UPDATE product_branch SET phase = v_state WHERE branch_id = p_branch;
    COMMIT;
    SELECT v_state AS phase;
END//
DELIMITER ;
```

기존 분기를 발견했을 때 바로 `CANCELED`로 덮어쓰면 직전 상태가 예약인지 확정인지 판별할 수 없다. 중복 키 경로에서는 원래 상태를 보존한다. 잠근 행의 상품·수량을 비교한 다음 `TRIED`일 때만 수량을
움직인다. `REJECTED`는 이미 예약이 거절됐으므로 상태만 바꾼다. `CONFIRMED`는 충돌로 남긴다.

> [!NOTE]
>
**근거** [MySQL 8.4 · INSERT ... ON DUPLICATE KEY UPDATE](https://dev.mysql.com/doc/refman/8.4/en/insert-on-duplicate.html) · [MySQL 8.4 · Locking Reads](https://dev.mysql.com/doc/refman/8.4/en/innodb-locking-reads.html) · [MySQL 8.4 · ROW_COUNT()](https://dev.mysql.com/doc/refman/8.4/en/information-functions.html)

## 3. 취소 직후 응답이 사라진 상황을 재현한다

새 스키마에서 16편의 `product_try`와 위 `product_cancel`을 함께 설치한다. 아래 호출은 O17에는 빈 취소, O18에는 실제 자원 반환을 수행한다.

```sql
INSERT INTO product_stock VALUES (7, 5, 0);
CALL product_cancel('O17:stock', 7, 1);
CALL product_try('O17:stock', 7, 1);
SELECT available, reserved FROM product_stock WHERE product_id = 7;

CALL product_try('O18:stock', 7, 2);
CALL product_cancel('O18:stock', 7, 2);
CALL product_cancel('O18:stock', 7, 2);
SELECT available, reserved FROM product_stock WHERE product_id = 7;
SELECT branch_id, phase FROM product_branch ORDER BY branch_id;
```

O17의 늦은 Try는 `CANCELED`를 반환하고 첫 조회는 5 / 0이다. O18의 예약으로 3 / 2가 된 뒤 첫 취소가 5 / 0을 복원한다. 첫 취소 응답을 잃어 다시 보낸 두 번째 취소 뒤에도 5 /
0이다. 마지막 조회에서 두 분기 모두 `CANCELED`여야 한다.

> [!NOTE]
>
**근거** [Apache Seata · 재시도와 빈 취소](https://seata.apache.org/blog/seata-tcc-fence/) · [MySQL 8.4 · START TRANSACTION, COMMIT, and ROLLBACK](https://dev.mysql.com/doc/refman/8.4/en/commit.html)

## 4. 오래된 취소 표시를 언제 지울 수 있을까?

예를 들어 온라인 호출은 30초 동안만 재시도하지만 장애 큐에 있던 요청을 운영자가 다음 날 다시 보낼 수 있다고 하자. 취소 기록을 한 시간 뒤에 지우면 다음 날의 지연 Try는 이 시스템에서 새 예약처럼 보인다.
키를 보존할 기간은 자동 재시도뿐 아니라 수동 재전송, 오래된 큐 복구 경로까지 포함해 결정한다.

재전송 가능 기한을 제한할 수 없다면 만료 시간만 믿고 취소 흔적을 버리지 않는다. 늦은 요청을 거절할 수 있는 별도 주문 이력이나 장기 보관한 분기 키를 확인하게 한다. 보관 정책을 바꿀 때는 가장 오래된 재전송
경로에서 취소된 키를 다시 보내 재고가 그대로인지 시험한다.

> [!NOTE]
>
**근거** [AWS · 멱등 API](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/) · [Apache Seata · 재시도와 빈 취소](https://seata.apache.org/blog/seata-tcc-fence/)
