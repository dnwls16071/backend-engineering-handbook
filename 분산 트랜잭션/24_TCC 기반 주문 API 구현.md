# TCC 기반 주문 API 구현

고객이 주문 버튼을 눌렀는데 응답이 없다. 주문 DB에 아무 기록도 없을 수도 있고 O17이 접수된 뒤 응답만 유실됐을 수도 있다. 클라이언트가 두 상황을 구분할 수 없으므로 **처음부터 같은 구매 의도를 알아볼 수
있는 값**을 보낸다.

## 1. 주문 번호를 받기 전에 사용할 키가 필요하다

아래 요청에서 `purchase-17`은 클라이언트가 첫 전송 전에 고른 키다. 서버는 인증된 호출자 42의 주문 생성 범위에서 이 값을 해석한다. 네트워크 오류로 다시 보낼 때는 그대로 쓰고, 같은 상품을 한 번
더 구매하려는 새 주문에는 다른 키를 쓴다.

```http
POST /orders HTTP/1.1
Host: shop.example
Idempotency-Key: purchase-17
Content-Type: application/json

{"productId":7,"quantity":1,"points":1000}
```

이 예에서 상품, 수량, 사용할 포인트가 구매 의도를 구성한다. 본문의 공백이나 JSON 필드 순서가 달라져도 같은 값으로 해석한다. 배송지와 통화가 구매 결과를 바꾸는 서비스라면 그 필드도 비교 대상에 넣는다.
다른 사람의 키를 알더라도 주문을 읽거나 변경할 수 없도록 상태 조회에도 소유자 확인을 적용한다.

> [!NOTE]
> **근거** [AWS · 멱등 API](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/)

## 2. 접수 기록과 첫 작업을 원자적으로 남긴다

MySQL 8.4의 빈 실습 DB에 23편의 `tcc_progress` 테이블만 먼저 만든다. 그 편의 초기 행과 결정 갱신은 실행하지 않는다. 아래 테이블은 주문과 최초 요청을 한 행에 보관한다. 주문 ID 17은
이 실습에서 첫 발급 값이다. API에서는 이를 O17로 표시한다.

```sql
CREATE TABLE order_receipt (
    order_id BIGINT PRIMARY KEY AUTO_INCREMENT,
    caller_id BIGINT NOT NULL,
    request_key VARBINARY(64) NOT NULL,
    product_id BIGINT NOT NULL,
    quantity INT NOT NULL CHECK (quantity > 0),
    points BIGINT NOT NULL CHECK (points > 0),
    UNIQUE (caller_id, request_key)
) ENGINE=InnoDB AUTO_INCREMENT=17;
```

서비스에서 형식과 범위를 검증한 값을 아래 프로시저에 전달한다. 실습에서는 요청 키가 비어 있지 않고 모든 수량과 식별자가 양수라고 가정한다. 이 트랜잭션은 HTTP 처리와 분리해 접수 결과만 반환한다.

```sql
DELIMITER //
CREATE PROCEDURE accept_order(
    IN p_caller BIGINT, IN p_key VARBINARY(64),
    IN p_product BIGINT, IN p_qty INT, IN p_points BIGINT
)
BEGIN
    DECLARE v_order, v_product, v_points BIGINT;
    DECLARE v_qty INT;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    START TRANSACTION;
    INSERT INTO order_receipt (caller_id, request_key, product_id, quantity, points)
    VALUES (p_caller, p_key, p_product, p_qty, p_points)
    ON DUPLICATE KEY UPDATE order_id = order_receipt.order_id;
    SELECT order_id, product_id, quantity, points
    INTO v_order, v_product, v_qty, v_points
    FROM order_receipt
    WHERE caller_id = p_caller AND request_key = p_key FOR UPDATE;

    IF v_product <> p_product OR v_qty <> p_qty OR v_points <> p_points THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'order payload mismatch';
    END IF;
    INSERT INTO tcc_progress VALUES (v_order, 'PREPARING', 'UNKNOWN', 'UNKNOWN', 0)
    ON DUPLICATE KEY UPDATE order_id = tcc_progress.order_id;
    COMMIT;
    SELECT v_order AS order_id;
END//
DELIMITER ;
```

진행 행에는 최초 상태와 함께 두 분기가 아직 확인되지 않았다는 사실을 기록한다. 주문 번호와 역할로 `O17:stock`, `O17:points`를 항상 똑같이 만들 수 있게 했다. 이 예에서는 접수 행과 진행
행을 함께 보존하며, 재접수 시 기존 진행 상태를 초기화하지 않는다. 보존 기간을 분리한다면 이미 종료한 주문에 진행 행을 새로 생성하지 않도록 완료 이력을 먼저 확인해야 한다.

> [!NOTE]
>
**근거** [MySQL 8.4 · INSERT ... ON DUPLICATE KEY UPDATE](https://dev.mysql.com/doc/refman/8.4/en/insert-on-duplicate.html) · [MySQL 8.4 · Locking Reads](https://dev.mysql.com/doc/refman/8.4/en/innodb-locking-reads.html) · [MySQL 8.4 · START TRANSACTION, COMMIT, and ROLLBACK](https://dev.mysql.com/doc/refman/8.4/en/commit.html)

## 3. 동시에 두 번 들어온 요청을 추적한다

요청 A가 접수 행을 삽입한 뒤 아직 커밋하지 않았다. 같은 키의 B는 그 키에 대한 A의 변경이 끝나기를 기다린다. A가 커밋하면 B는 기존 O17을 읽고, A가 롤백하면 B가 최초 접수를 맡을 수 있다. 아래는
A가 커밋한 뒤 B가 같은 키를 읽은 상황을 순서대로 재현한다. 프로시저 밖에서는 트랜잭션을 열지 않는다.

```sql
CALL accept_order(42, 'purchase-17', 7, 1, 1000);
CALL accept_order(42, 'purchase-17', 7, 1, 1000);
SELECT r.order_id, r.quantity, r.points, p.stage, p.revision
FROM order_receipt AS r JOIN tcc_progress AS p USING (order_id)
WHERE r.caller_id = 42 AND r.request_key = 'purchase-17';
```

별도 워커가 없는 실습에서는 `17, 1, 1000, PREPARING, 0` 한 행만 나온다. 이어서 `CALL accept_order(42, 'purchase-17', 7, 2, 1000);`을 단독으로 실행하면
저장된 수량과 달라 `order payload mismatch`로 실패한다. 서비스는 기존 주문을 바꾸지 않고 이 업무 오류에 대해서는 `409 Conflict`와 충돌한 필드 이름을 반환한다. 클라이언트는 이름만
다른 새 키로 자동 재주문하지 않고 고객이 의도한 수량을 확인한다.

> [!NOTE]
>
**근거** [AWS · 멱등 API](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/) · [RFC 9110 · 409](https://www.rfc-editor.org/rfc/rfc9110.html#name-409-conflict)

## 4. 접수 응답은 구매 완료를 의미하지 않는다

주문과 처리 의도를 커밋한 뒤 비동기 작업이 남아 있다면 다음처럼 응답한다. 202는 HTTP에서 처리를 받아들였지만 아직 완료되지 않았음을 뜻한다. 상태 URL과 표시 상태는 이 서비스가 정한 계약이다.

```http
HTTP/1.1 202 Accepted
Location: /orders/O17
Content-Type: application/json

{"orderId":"O17","status":"PENDING","statusUrl":"/orders/O17"}
```

접수 응답을 잃은 고객은 같은 키로 POST를 다시 보낸다. 이미 O17을 받았다면 `GET /orders/O17`으로 진행 상황을 확인한다. 이 예에서는 결정까지만 저장된 주문도 `PENDING`으로 보여 주고,
참가자 처리가 모두 끝난 뒤 `COMPLETED` 또는 `CANCELED`를 반환한다. 응답 대기 시간이 끝났다는 이유로 구매 실패 화면을 먼저 보여주면 고객이 새 구매를 시도할 수 있다.

> [!NOTE]
> **근거** [RFC 9110 · 202](https://www.rfc-editor.org/rfc/rfc9110.html#name-202-accepted)
