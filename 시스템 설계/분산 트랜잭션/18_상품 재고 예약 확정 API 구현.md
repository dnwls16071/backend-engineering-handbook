# 상품 재고 예약 확정 API 구현

주문 O17이 S7 한 개를 예약했다. 원래 5개 중 가용 4개, 예약 1개다. 포인트 예약까지 성공해 주문 조정자가 확정을 결정했다. 이때 재고의 Confirm은 **한 개를 더 가져가는 작업이 아니라 O17이
맡아 둔 한 개를 소비하는 작업**이다.

## 1. 확정할 수 있는 분기를 먼저 찾는다

아래 프로시저는 16편의 MySQL 8.4 상품 테이블을 사용한다. 이미 테이블이 있으면 접힌 준비 단계는 건너뛴다. 프로시저가 트랜잭션을 직접 시작하고 끝내므로 외부 트랜잭션을 열어 두지 않는다.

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

| 저장된 상태            | 처리                                   | 이유                                            |
|------------------------|----------------------------------------|-------------------------------------------------|
| TRIED                  | 예약 수량을 줄이고 CONFIRMED로 바꾼다. | 이번 분기의 자원이 확보돼 있다.                 |
| CONFIRMED              | 기존 결과를 반환한다.                  | 직전 호출이 커밋 후 응답을 잃었을 수 있다.      |
| REJECTED 또는 CANCELED | 충돌로 보고 중단한다.                  | 소비할 몫이 없다.                               |
| 분기 없음              | 키와 조정 기록을 대조한다.             | 지금 가용량이 충분해도 기존 예약의 증거가 없다. |

다른 주문이 남은 가용 재고를 모두 가져간 경우에도 O17이 예약한 수량은 유지된다. 반대로 가용 재고가 100개여도 O17의 분기가 없으면 확정할 근거가 없다. `reserved >= 1`만 검사하면 O18이 잡아
둔 예약을 소비할 수 있다.

> [!NOTE]
>
**근거** [Apache Seata 2.4 · TCC](https://seata.apache.org/docs/v2.4/user/mode/tcc/) · [Apache Seata · 재시도와 빈 취소](https://seata.apache.org/blog/seata-tcc-fence/) · [MySQL 8.4 · Locking Reads](https://dev.mysql.com/doc/refman/8.4/en/innodb-locking-reads.html)

## 2. 예약 수량과 상태를 한 트랜잭션에서 바꾼다

```sql
DELIMITER //
CREATE PROCEDURE product_confirm(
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
    SELECT product_id, quantity, phase INTO v_product, v_qty, v_state
    FROM product_branch WHERE branch_id = p_branch FOR UPDATE;
    IF v_state IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'unknown branch';
    END IF;
    IF v_product <> p_product OR v_qty <> p_qty THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'branch payload mismatch';
    END IF;

    IF v_state = 'TRIED' THEN
        UPDATE product_stock SET reserved = reserved - p_qty
        WHERE product_id = p_product AND reserved >= p_qty;
        IF ROW_COUNT() <> 1 THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'reserved stock mismatch';
        END IF;

        SET v_state = 'CONFIRMED';
        UPDATE product_branch SET phase = v_state WHERE branch_id = p_branch;
    ELSEIF v_state <> 'CONFIRMED' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'branch cannot be confirmed';
    END IF;
    COMMIT;
    SELECT v_state AS phase;
END//
DELIMITER ;
```

상품과 수량을 먼저 비교하므로 이미 확정된 키로 다른 수량을 청구해도 기존 성공으로 응답하지 않는다. 분기가 `TRIED`인데 해당 상품 행이 없거나 예약 총량이 부족하다면 갱신 건수가 0이다. 이 경우 프로시저는
분기를 확정하지 않고 롤백한다.

> [!NOTE]
>
**근거** [MySQL 8.4 · Locking Reads](https://dev.mysql.com/doc/refman/8.4/en/innodb-locking-reads.html) · [MySQL 8.4 · ROW_COUNT()](https://dev.mysql.com/doc/refman/8.4/en/information-functions.html) · [MySQL 8.4 · DECLARE ... HANDLER](https://dev.mysql.com/doc/refman/8.4/en/declare-handler.html)

## 3. 다른 예약이 남은 상태에서 응답 유실을 시험한다

16편의 데이터와 분리된 새 실습 스키마에서 위 테이블과 프로시저를 준비한다. 아래 값은 O17이 한 개, O18이 두 개를 예약한 직후다. 첫 Confirm이 성공했지만 응답을 얻지 못했다고 가정하고 곧바로 같은
호출을 보낸다.

```sql
INSERT INTO product_stock VALUES (7, 2, 3);
INSERT INTO product_branch VALUES
    ('O17:stock', 7, 1, 'TRIED'),
    ('O18:stock', 7, 2, 'TRIED');
CALL product_confirm('O17:stock', 7, 1);
CALL product_confirm('O17:stock', 7, 1);
SELECT available, reserved FROM product_stock WHERE product_id = 7;
SELECT branch_id, phase FROM product_branch ORDER BY branch_id;
```

두 응답은 모두 `CONFIRMED`다. 첫 호출로 예약 수량이 3에서 2로 바뀌고 두 번째 호출은 2를 유지한다. 가용량은 처음부터 끝까지 2다. O18은 계속 `TRIED`여야 한다. O17만 존재하는
테스트에서는 중복 차감이 단순히 잔량 부족으로 막힐 수도 있다. 다른 주문의 예약을 남겨 두면 **중복 호출이 남의 예약을 침범하는지**까지 검증할 수 있다.

> [!NOTE]
>
**근거** [Apache Seata · 재시도와 빈 취소](https://seata.apache.org/blog/seata-tcc-fence/) · [MySQL 8.4 · START TRANSACTION, COMMIT, and ROLLBACK](https://dev.mysql.com/doc/refman/8.4/en/commit.html)

## 4. 이미 확정하기로 한 주문이 멈추는 경우

재고의 분기와 카운터가 맞지 않아 오류가 났다면 같은 명령을 계속 보내기 전에 분기별 예약 합계를 대조한다. 조정자는 `COMMIT_DECIDED`를 보존한다. 포인트가 이미 확정됐을 가능성이 있기 때문이다. 원래
예약 기록을 근거로 불일치를 해소한 뒤 같은 분기의 Confirm을 재개한다. 확정된 거래를 되돌려야 하는 새 업무 요청은 별도 반품 절차로 추적한다.

> [!NOTE]
> **근거** [Apache Seata · 재시도와 빈 취소](https://seata.apache.org/blog/seata-tcc-fence/)
