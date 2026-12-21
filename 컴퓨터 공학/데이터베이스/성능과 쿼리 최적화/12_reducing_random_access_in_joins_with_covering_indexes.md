# Reducing Random Access in Joins with Covering Indexes

조인 키 인덱스를 타더라도, 결과 계산에 필요한 열이 인덱스 밖에 있으면 일치하는 각 행을 추가로 조회할 수 있다. 반복 조회가 여러 클러스터드 페이지에 흩어지면 버퍼 풀에 페이지가 있는지에 따라 비용 차이가
커진다. 커버링 인덱스는 조인 조건과 집계에 사용하는 열을 같은 인덱스에서 제공해 이런 조회를 줄일 수 있다.

## 1. VIP 고객별 주문 통계의 인덱스 설계

- 고객 인덱스 `(tier, customer_name)`은 등급 조건과 이름을 제공한다. InnoDB의 세컨더리 키에는 기본 키인 `customer_id`도 포함된다.
- 주문 인덱스 `(customer_id)`는 고객별 주문을 찾을 수 있다. `(customer_id, total_amount)`는 합계 계산에 필요한 금액도 제공한다.
- 집계 결과에 대한 정렬은 별도의 작업이다. 원본 행 조회를 줄인 뒤에도 그룹 수와 최종 정렬 비용을 확인한다.

![VIP 주문 집계에서 커버링 인덱스가 원본 행 조회 비용을 줄이는 예](image/12_mysql_covering_join_access.png)

그림의 근거 · [클러스터드·세컨더리 인덱스](https://dev.mysql.com/doc/refman/8.4/en/innodb-index-types.html) · [EXPLAIN 출력](https://dev.mysql.com/doc/refman/8.4/en/explain-output.html)

## 2. 실습 · 조인 키 인덱스와 커버링 인덱스

실습 환경은 MySQL 8.4(InnoDB)다. `perf5_customers`와 `perf5_orders`의 고객·주문 예제 데이터를 사용한다.

<details markdown="1">
<summary>빈 실습 스키마에서 테이블과 예제 데이터 준비</summary>

```sql
CREATE TABLE perf5_customers (
    customer_id INT PRIMARY KEY,
    customer_name VARCHAR(40) NOT NULL,
    tier VARCHAR(10) NOT NULL
) ENGINE = InnoDB;

CREATE TABLE perf5_orders (
    order_id INT PRIMARY KEY,
    customer_id INT NOT NULL,
    status VARCHAR(12) NOT NULL,
    ordered_at DATETIME NOT NULL,
    total_amount DECIMAL(10, 2) NOT NULL,
    note VARCHAR(255) NOT NULL
) ENGINE = InnoDB;

INSERT INTO perf5_customers (customer_id, customer_name, tier)
WITH RECURSIVE digit(n) AS (
    SELECT 0 UNION ALL SELECT n + 1 FROM digit WHERE n < 9
),
ids AS (
    SELECT 1 + a.n + 10 * b.n + 100 * c.n AS id
    FROM digit a CROSS JOIN digit b CROSS JOIN digit c
)
SELECT id, CONCAT('Customer ', id), IF(MOD(id, 17) = 0, 'VIP', 'STANDARD')
FROM ids;

INSERT INTO perf5_orders (order_id, customer_id, status, ordered_at, total_amount, note)
WITH RECURSIVE digit(n) AS (
    SELECT 0 UNION ALL SELECT n + 1 FROM digit WHERE n < 9
),
ids AS (
    SELECT 1 + a.n + 10 * b.n + 100 * c.n + 1000 * d.n AS id
    FROM digit a CROSS JOIN digit b CROSS JOIN digit c CROSS JOIN digit d
)
SELECT id,
       1 + MOD(id * 73 + (id DIV 1000) * 11, 1000),
       CASE
           WHEN MOD(id * 7 + (id DIV 100), 37) = 0 THEN 'RETURNED'
           WHEN MOD(id, 4) = 0 THEN 'PENDING'
           ELSE 'PAID'
       END,
       TIMESTAMPADD(MINUTE, id, '2025-01-01 00:00:00'),
       (MOD(id * 137, 50000) + 100) / 100,
       CONCAT('Order ', id)
FROM ids;

ANALYZE TABLE perf5_customers, perf5_orders;
```

</details>

```sql
CREATE INDEX perf5_report_tier_name ON perf5_customers (tier, customer_name);
CREATE INDEX perf5_report_customer ON perf5_orders (customer_id);

EXPLAIN ANALYZE FORMAT=TREE
SELECT c.customer_id, c.customer_name, COUNT(*) AS order_count,
       SUM(o.total_amount) AS total_spent
FROM perf5_customers AS c
JOIN perf5_orders AS o ON o.customer_id = c.customer_id
WHERE c.tier = 'VIP'
GROUP BY c.customer_id, c.customer_name
ORDER BY total_spent DESC, c.customer_id ASC
LIMIT 20;

DROP INDEX perf5_report_customer ON perf5_orders;
CREATE INDEX perf5_report_customer_amount ON perf5_orders (customer_id, total_amount);
```

위 `EXPLAIN ANALYZE`를 다시 실행해 주문 접근이 커버링으로 바뀌는지 확인한다. 중첩 루프의 조회 반복 횟수가 비슷해도 각 반복의 원본 행 조회 비용은 줄 수 있다. 계획의 연산자 시간만으로 물리 디스크
읽기 횟수를 단정할 수 없으므로 물리 I/O가 조사 대상이라면 저장 엔진과 파일 I/O 지표를 함께 본다.

```sql
DROP INDEX perf5_report_customer_amount ON perf5_orders;
DROP INDEX perf5_report_tier_name ON perf5_customers;
```

> **공식
> 문서** [Clustered and Secondary Indexes](https://dev.mysql.com/doc/refman/8.4/en/innodb-index-types.html) · [클러스터드·세컨더리 인덱스](https://dev.mysql.com/doc/refman/8.4/en/innodb-index-types.html) · [EXPLAIN 출력](https://dev.mysql.com/doc/refman/8.4/en/explain-output.html) · [EXPLAIN Output Format](https://dev.mysql.com/doc/refman/8.4/en/explain-output.html) · [Performance Schema File I/O Summary Tables](https://dev.mysql.com/doc/refman/8.4/en/performance-schema-file-summary-tables.html)
