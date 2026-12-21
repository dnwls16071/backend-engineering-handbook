# Cost-Based Optimization and Histograms

비용 기반 옵티마이저는 후보 계획마다 읽을 페이지와 처리할 행 수 등을 추정한다. 행 수를 크게 잘못 추정하면 인덱스 선택과 조인 순서에도 영향을 줄 수 있다. 한 열의 값이 균등하게 분포하지 않을 때 히스토그램은
조건을 통과할 비율을 추정하는 데 쓰인다.

## 1. 인덱스 통계와 열 히스토그램

MySQL에서 일반 `ANALYZE TABLE`은 키 분포를 분석한다. 열 히스토그램은 `UPDATE HISTOGRAM`으로 지정해 생성하며, 특히 인덱스에 없는 열의 상수 비교 조건을 추정할 때 유용하다. 범위
옵티마이저가 행 수를 추정할 수 있으면 그 추정이 히스토그램보다 우선할 수 있다. 히스토그램은 열 단위이므로 두 조건의 값이 함께 나타나는 빈도까지 표현하지 않는다.

![키 통계 및 히스토그램이 행 수와 후보 비용 추정에 연결되는 과정](image/10_mysql_histograms_and_cost_estimates.png)

그림의 근거 · [옵티마이저 통계](https://dev.mysql.com/doc/refman/8.4/en/optimizer-statistics.html) · [비용 모델](https://dev.mysql.com/doc/refman/8.4/en/cost-model.html) · [EXPLAIN ANALYZE](https://dev.mysql.com/doc/refman/8.4/en/explain.html#explain-analyze)

## 2. 실습 · 자주 나오는 값과 드문 값

실습 환경은 MySQL 8.4(InnoDB)다. `perf5_customers`와 `perf5_orders`의 고객·주문 예제 데이터를 사용한다. `status`에 별도 인덱스가 없는 상태에서 비교한다.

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
SELECT status, COUNT(*) AS orders FROM perf5_orders GROUP BY status;

EXPLAIN ANALYZE FORMAT=TREE SELECT order_id FROM perf5_orders WHERE status = 'RETURNED';

ANALYZE TABLE perf5_orders UPDATE HISTOGRAM ON status WITH 16 BUCKETS;

SELECT JSON_PRETTY(HISTOGRAM)
FROM INFORMATION_SCHEMA.COLUMN_STATISTICS
WHERE SCHEMA_NAME = DATABASE()
  AND TABLE_NAME = 'perf5_orders' AND COLUMN_NAME = 'status';

EXPLAIN ANALYZE FORMAT=TREE SELECT order_id FROM perf5_orders WHERE status = 'RETURNED';
EXPLAIN ANALYZE FORMAT=TREE SELECT order_id FROM perf5_orders WHERE status = 'PAID';

ANALYZE TABLE perf5_orders DROP HISTOGRAM ON status;
```

스캔 방식이 같아도 필터의 예상 행 수는 달라질 수 있다. 필터가 예상한 행 수와 실제로 통과한 행 수 사이의 오차를 비교한다. 조인 계획에서는 이런 차이가 다음 단계로 이어지므로 각 입력과 조인 노드의 행 수를
함께 읽는다.

> **공식
> 문서** [The Optimizer Cost Model](https://dev.mysql.com/doc/refman/8.4/en/cost-model.html) · [Optimizer Statistics](https://dev.mysql.com/doc/refman/8.4/en/optimizer-statistics.html) · [ANALYZE TABLE](https://dev.mysql.com/doc/refman/8.4/en/analyze-table.html) · [옵티마이저 통계](https://dev.mysql.com/doc/refman/8.4/en/optimizer-statistics.html) · [비용 모델](https://dev.mysql.com/doc/refman/8.4/en/cost-model.html) · [EXPLAIN ANALYZE](https://dev.mysql.com/doc/refman/8.4/en/explain.html#explain-analyze)
