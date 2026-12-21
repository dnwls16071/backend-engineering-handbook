# Optimizing CRUD Queries in MySQL

CRUD의 Create는 `INSERT`로 행을 추가하는 작업이다. `CREATE TABLE`은 테이블 구조를 정의하는 DDL이다. CRUD를 튜닝할 때는 읽기 범위와 반환량, 쓰기가 변경하는 행의 수와 트랜잭션
범위를 확인한다. 실습 환경은 MySQL 8.4(InnoDB)이며 주문과 주문 항목 테이블(`mysql_lab_service_orders`, `mysql_lab_service_order_lines`)을 사용한다.

![주문 CRUD에서 다중 행 쓰기, 월간 범위 읽기, 주문 단위 순위와 집계, 기본 키 및 이전 상태로 조건을 지정한 갱신과 삭제](image/14_optimizing_crud_queries_in_mysql.png)

## 1. INSERT · 필요한 행을 한 번에 기록

함께 저장되어야 하는 주문과 주문 항목은 같은 트랜잭션으로 묶는다. 같은 테이블에 여러 행을 넣을 때 다중 행 INSERT로 문장 전송과 처리 횟수를 줄일 수 있다. 큰 배치는 트랜잭션과 롤백 비용도 함께 늘어나는지
측정한다.

<details markdown="1">
<summary>빈 실습 스키마에서 주문과 주문 항목 테이블 만들기</summary>

```sql
CREATE TABLE mysql_lab_service_orders (
    order_id BIGINT PRIMARY KEY,
    customer_id BIGINT NOT NULL,
    order_state VARCHAR(16) NOT NULL,
    ordered_at DATETIME NOT NULL,
    version INT NOT NULL DEFAULT 0,
    INDEX idx_customer_order_history (customer_id, ordered_at DESC, order_id DESC)
) ENGINE = InnoDB;

CREATE TABLE mysql_lab_service_order_lines (
    order_id BIGINT NOT NULL,
    line_no INT NOT NULL,
    sku VARCHAR(32) NOT NULL,
    quantity INT NOT NULL CHECK (quantity > 0),
    unit_price DECIMAL(12, 2) NOT NULL CHECK (unit_price >= 0),
    PRIMARY KEY (order_id, line_no),
    FOREIGN KEY (order_id) REFERENCES mysql_lab_service_orders (order_id)
) ENGINE = InnoDB;
```

</details>

```sql
START TRANSACTION;
INSERT INTO mysql_lab_service_orders (order_id, customer_id, order_state, ordered_at)
VALUES (501, 8, 'PENDING', '2025-06-15 09:00:00'),
       (502, 8, 'PAID',    '2025-06-16 10:00:00'),
       (503, 9, 'PAID',    '2025-06-16 10:00:00');
INSERT INTO mysql_lab_service_order_lines (order_id, line_no, sku, quantity, unit_price)
VALUES (501, 1, 'MUG', 2, 12.00), (501, 2, 'TEA', 1, 8.00),
       (502, 1, 'TEA', 3, 8.00), (503, 1, 'MUG', 1, 12.00);
COMMIT;
```

![INSERT · 필요한 행을 한 번에 기록 · 같이 저장할 주문 행과 필요한 열을 정함. 삽입된 행과 기본값을 확인.](image/14_group_insert_rows_and_verify_values.png)

## 2. SELECT · 조회 범위와 반환량 줄이기

```sql
EXPLAIN FORMAT=TREE
SELECT order_id, order_state, ordered_at
FROM mysql_lab_service_orders
WHERE customer_id = 8 AND ordered_at >= '2025-06-01' AND ordered_at < '2025-07-01'
ORDER BY ordered_at DESC, order_id DESC
LIMIT 20;
```

월별 조회 조건을 시작 시각 이상, 다음 달 시작 미만으로 표현하면 원본 시각을 범위로 탐색할 수 있다. 목록에서 쓰는 열만 선택하고, 시각이 같은 행의 순서는 주문 번호로 결정한다. 데이터가 많은 환경에서는 비용에
따라 인덱스 선택이 달라지므로 접근 경로와 읽는 행 수를 확인한다.

![SELECT · 조회 범위와 반환량 줄이기 · 시작은 포함하고 끝은 제외하는 월간 범위로 조회. 실제 읽은 행과 반환량을 확인.](image/14_bound_date_range_and_project_needed_columns.png)

## 3. 복합 조회 · 집계와 윈도 함수

특정 기간의 주문에 고객별 최신순 순위를 매긴 뒤 항목을 조인하고 주문별 금액을 합산한다. 순위를 주문 단위에서 먼저 계산하므로 항목이 여러 개인 주문도 한 순위만 차지한다.

```sql
WITH ranked_orders AS (
    SELECT order_id, customer_id, ordered_at,
           ROW_NUMBER() OVER (
               PARTITION BY customer_id ORDER BY ordered_at DESC, order_id DESC
           ) AS position_in_history
    FROM mysql_lab_service_orders
    WHERE ordered_at >= '2025-06-01' AND ordered_at < '2025-07-01'
)
SELECT r.customer_id, r.order_id, r.ordered_at, SUM(l.quantity * l.unit_price) AS total
FROM ranked_orders AS r
JOIN mysql_lab_service_order_lines AS l ON l.order_id = r.order_id
WHERE r.position_in_history <= 2
GROUP BY r.customer_id, r.order_id, r.ordered_at
ORDER BY r.customer_id, r.ordered_at DESC, r.order_id DESC;
```

![복합 조회 · 집계와 윈도 함수 · 조회할 행의 단위를 선택하고 주문을 고객별로 나눔. 묶인 행 수와 개별 행 순위가 각각 기대와 맞는지 확인.](image/14_group_order_rows_and_rank_within_customer.png)

## 4. UPDATE와 DELETE · 바꿀 행을 명확히 지정

```sql
UPDATE mysql_lab_service_orders
SET order_state = 'PAID', version = version + 1
WHERE order_id = 501 AND order_state = 'PENDING' AND version = 0;

DELETE FROM mysql_lab_service_order_lines
WHERE order_id = 501 AND line_no = 2;
```

UPDATE의 영향 행 수가 0이면 ID, 이전 상태, 버전 중 하나가 맞지 않은 경우다. 서비스는 다시 읽어 처리할 조건을 확인한다. DELETE는 데이터 정리 예시이며 실제 주문의 수정 또는 삭제 가능 여부는
업무 규칙에 따라 정한다. 외래 키로 연결된 주문을 정리할 때는 자식 행 처리 순서와 삭제 정책을 먼저 정한다. 대량 삭제는 키 범위별로 나누고 트랜잭션 크기, 잠금, 복제 지연을 확인한다.

![UPDATE와 DELETE · 바꿀 행을 명확히 지정 · SELECT에서 기본 키와 기존 상태로 대상 행을 확인. 영향 행 수와 최종 상태를 확인하고 트랜잭션을 종료.](image/14_target_updates_and_deletes_with_explicit_predicates.png)

> **공식
>
> 문서** [SQL Statements](https://dev.mysql.com/doc/refman/8.4/en/sql-statements.html) · [다중 행 INSERT](https://dev.mysql.com/doc/refman/8.4/en/insert-optimization.html) · [범위 읽기](https://dev.mysql.com/doc/refman/8.4/en/range-optimization.html) · [순위와 파티션](https://dev.mysql.com/doc/refman/8.4/en/window-functions-usage.html) · [UPDATE 대상과 변경 건수](https://dev.mysql.com/doc/refman/8.4/en/update.html) · [DELETE의 대상 조건](https://dev.mysql.com/doc/refman/8.4/en/delete.html) · [Optimizing INSERT Statements](https://dev.mysql.com/doc/refman/8.4/en/insert-optimization.html) · [Range Optimization](https://dev.mysql.com/doc/refman/8.4/en/range-optimization.html) · [LIMIT Query Optimization](https://dev.mysql.com/doc/refman/8.4/en/limit-optimization.html) · [Window Functions](https://dev.mysql.com/doc/refman/8.4/en/window-functions.html) · [MySQL 집계 함수](https://dev.mysql.com/doc/refman/8.4/en/aggregate-functions.html) · [UPDATE Statement](https://dev.mysql.com/doc/refman/8.4/en/update.html) · [DELETE Statement](https://dev.mysql.com/doc/refman/8.4/en/delete.html)
