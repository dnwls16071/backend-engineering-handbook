# 상품 재고 예약 API 구현

재고 서비스가 O17의 한 개를 예약하고 응답을 보내기 직전에 멈췄다. 주문 서비스가 같은 요청을 다시 보내면 재고가 5개에서 3개로 줄어들까? 이 API에서는 최초 요청과 재전송을 같은 분기 행에 연결한다. 한
분기를 다시 읽었을 때 **처음에 어떤 수량을 요청했고, 그 요청이 이미 반영됐는지** 알 수 있어야 한다.

## 1. 주문 서비스가 재사용할 키를 먼저 정한다

주문 서비스가 `O17:stock`을 요청 전에 저장하고 재고 서비스에 보낸다. 예제의 상품 S7은 DB에서 `product_id = 7`이다. 호출자가 보낸 상품과 수량은 다음 호출에서도 같아야 한다. 분기 키에
재시도 횟수를 붙이면 두 번째 호출을 새 주문과 구분할 수 없다.

MySQL 8.4의 빈 실습 스키마에서 다음 두 테이블을 만든다. 상품이 없어도 거절 이력을 남기고, Try 전에 Cancel이 도착해도 취소 표시를 만들어야 한다. 그래서 이 예제에서는 분기 테이블에서 상품 행을
참조하는 외래 키를 두지 않는다.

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

`CHECK`는 음수 재고나 0개짜리 예약 같은 행 단위 오류를 막는다. 한 상품의 예약 합계가 분기별 예약 수량의 합과 일치하는지는 이 조건만으로 판별할 수 없다. 갱신 경로를 한곳으로 제한하고 12편의 대조
쿼리로 두 기록을 함께 확인한다.

> [!NOTE]
>
**근거** [MySQL 8.4 · CHECK Constraints](https://dev.mysql.com/doc/refman/8.4/en/create-table-check-constraints.html) · [Apache Seata · 재시도와 빈 취소](https://seata.apache.org/blog/seata-tcc-fence/)

## 2. 처음 받은 분기만 재고를 움직인다

아래 프로시저는 트랜잭션의 시작과 종료를 직접 관리한다. 애플리케이션 트랜잭션 밖에서 MySQL 클라이언트로 실행한다. 먼저 분기 키를 확보하고 상품 행은 나중에 수정한다. 18편과 19편의 확정·취소도 같은 순서로
접근한다.

```sql
DELIMITER //
CREATE PROCEDURE product_try(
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
    VALUES (p_branch, p_product, p_qty, 'NEW')
    ON DUPLICATE KEY UPDATE branch_id = product_branch.branch_id;

    SELECT product_id, quantity, phase INTO v_product, v_qty, v_state
    FROM product_branch WHERE branch_id = p_branch FOR UPDATE;
    IF v_state IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'unknown branch';
    END IF;
    IF v_product <> p_product OR v_qty <> p_qty THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'branch payload mismatch';
    END IF;

    IF v_state = 'NEW' THEN
        UPDATE product_stock
        SET available = available - p_qty, reserved = reserved + p_qty
        WHERE product_id = p_product AND available >= p_qty;

        IF ROW_COUNT() = 1 THEN
            SET v_state = 'TRIED';
        ELSE
            SET v_state = 'REJECTED';
        END IF;

        UPDATE product_branch SET phase = v_state WHERE branch_id = p_branch;
    END IF;
    COMMIT;
    SELECT v_state AS phase;
END//
DELIMITER ;
```

중복 키 처리는 기존 행을 그대로 둔다. 이 문장의 영향 행 수로 신규 요청을 추측하지 않는다. 분기 행을 잠근 뒤 `NEW`인 경우에만 상품을 갱신한다. `NEW`는 트랜잭션 도중에만 존재한다. 정상적으로 종료한
첫 Try의 결과는 `TRIED` 또는 `REJECTED`다.

여기서 `ROW_COUNT()`를 읽는 시점이 중요하다. 상품을 갱신한 직후에 읽어야 한다. 수량은 양수이므로 한 행이 바뀌었다면 그만큼 예약됐다. 0건이면 상품이 없거나 가용량이 부족하다. 두 사유를 고객에게
구별해서 보여줘야 한다면 별도 사유를 분기에 저장하는 계약이 필요하다.

> [!NOTE]
>
**근거** [MySQL 8.4 · INSERT ... ON DUPLICATE KEY UPDATE](https://dev.mysql.com/doc/refman/8.4/en/insert-on-duplicate.html) · [MySQL 8.4 · Locking Reads](https://dev.mysql.com/doc/refman/8.4/en/innodb-locking-reads.html) · [MySQL 8.4 · ROW_COUNT()](https://dev.mysql.com/doc/refman/8.4/en/information-functions.html) · [MySQL 8.4 · DECLARE ... HANDLER](https://dev.mysql.com/doc/refman/8.4/en/declare-handler.html)

## 3. 커밋 직후 응답 유실을 재현한다

첫 호출의 결과를 버리고 동일한 호출을 한 번 더 실행한다. 아래 예는 네트워크 자체를 끊는 대신 커밋된 응답을 호출자가 사용하지 못한 상황을 재현한다.

```sql
INSERT INTO product_stock VALUES (7, 5, 0);
CALL product_try('O17:stock', 7, 1);
CALL product_try('O17:stock', 7, 1);
CALL product_try('O18:stock', 7, 5);

SELECT available, reserved FROM product_stock WHERE product_id = 7;
SELECT branch_id, quantity, phase FROM product_branch ORDER BY branch_id;
```

| 호출           | 반환 상태 | 가용 / 예약 | 다음 판단             |
|----------------|-----------|-------------|-----------------------|
| O17 첫 요청    | TRIED     | 4 / 1       | 포인트 예약 진행      |
| O17 재전송     | TRIED     | 4 / 1       | 같은 예약임을 확인    |
| O18이 5개 요청 | REJECTED  | 4 / 1       | 이 분기의 예약을 중단 |

이어서 O17의 수량만 2로 바꾸면 `branch payload mismatch`가 발생해야 한다. 실패 뒤 다시 조회하면 O17의 수량은 1이다. 반대로 O18이 거절된 뒤 재고가 늘어도 같은 분기를 다시 보내면
원래의 거절 결과를 돌려준다. 고객이 새로 구매를 시도한 경우에만 별도의 주문과 분기를 만든다.

> [!NOTE]
>
**근거** [AWS · 멱등 API](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/) · [Apache Seata · 재시도와 빈 취소](https://seata.apache.org/blog/seata-tcc-fence/)

## 4. 첫 요청이 커밋 전에 끊긴 경우

재고를 갱신한 직후 분기 상태 저장에 실패하면 오류 처리기가 로컬 트랜잭션을 롤백한다. 재고와 분기 기록 모두 남지 않으므로 재요청이 최초 실행을 맡는다. 커밋 후 응답만 유실된 경우에는 앞서 만든 분기가 남아 있어
재요청이 기존 결과를 읽는다. 두 경우 모두 호출자의 행동은 같다. 원래 키와 본문을 보존한 채 다시 호출한다.

> [!NOTE]
>
**근거** [MySQL 8.4 · START TRANSACTION, COMMIT, and ROLLBACK](https://dev.mysql.com/doc/refman/8.4/en/commit.html) · [MySQL 8.4 · DECLARE ... HANDLER](https://dev.mysql.com/doc/refman/8.4/en/declare-handler.html)
