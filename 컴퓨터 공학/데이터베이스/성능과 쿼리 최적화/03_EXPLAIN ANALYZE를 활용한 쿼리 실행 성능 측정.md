# Measuring Query Execution with EXPLAIN ANALYZE

실행 계획의 추정치가 틀리면 옵티마이저가 비효율적인 접근 경로를 고를 수 있다. MySQL 8.4의 `EXPLAIN ANALYZE`는 쿼리를 실행하고, TREE 형식에서 연산자별 추정치와 측정치를 함께 보여 준다.
조회라도 처리량이 클 수 있으므로 먼저 일반 `EXPLAIN`으로 범위를 확인한다.

## 1. 연산자별 실측값

| 항목                 | 의미                                                                                         |
|----------------------|----------------------------------------------------------------------------------------------|
| `cost`, 예상 `rows`  | 옵티마이저가 계산한 비교용 비용과 반환 행 수다. 비용과 밀리초는 단위가 다르다.               |
| `actual time=a..b`   | 첫 행을 반환하기까지 걸린 시간과 전체 행을 반환하기까지 걸린 시간이다. 단위는 밀리초다.      |
| 실측 `rows`, `loops` | 반환 행 수와 연산자 실행 횟수다. 반복 실행된 연산자는 시간과 행 수를 반복당 평균으로 읽는다. |

조인의 내부 연산자가 반복당 3행을 반환하고 500회 실행됐다면 전체 반환량은 약 1,500행이다. 상위 연산자의 시간에는 하위 연산자에서 행을 받아 오는 시간이 포함되므로, 트리의 시간을 모두 합산하면 중복된다.

## 2. 실습 · 추정치와 실측치 대조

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
EXPLAIN FORMAT=TREE
SELECT order_id, ordered_at
FROM perf5_orders
WHERE status = 'RETURNED'
ORDER BY ordered_at DESC, order_id DESC
LIMIT 10;

EXPLAIN ANALYZE FORMAT=TREE
SELECT order_id, ordered_at
FROM perf5_orders
WHERE status = 'RETURNED'
ORDER BY ordered_at DESC, order_id DESC
LIMIT 10;
```

`LIMIT` 노드가 반환한 10행과 그 아래 필터와 스캔에서 처리한 행 수를 구분한다. 일부 연산자는 행을 읽는 즉시 상위로 보낼 수 있다. 별도 정렬이 필요하면 상위 10개만 유지하는 최적화가 적용되더라도 어떤
행이 상위 10개인지 판단할 후보는 읽어야 한다. 인덱스 순서로 곧바로 반환할 수 있을 때 하위 읽기도 일찍 끝날 수 있다.

![EXPLAIN ANALYZE의 실행 트리에서 반환 행과 읽은 후보 행을 구분하는 예](image/03_mysql_explain_analyze_operator_work.png)

그림의
근거 · [EXPLAIN ANALYZE](https://dev.mysql.com/doc/refman/8.4/en/explain.html#explain-analyze) · [LIMIT 최적화](https://dev.mysql.com/doc/refman/8.4/en/limit-optimization.html)

> **공식
>
> 문서** [EXPLAIN ANALYZE](https://dev.mysql.com/doc/refman/8.4/en/explain.html#explain-analyze) · [LIMIT Query Optimization](https://dev.mysql.com/doc/refman/8.4/en/limit-optimization.html) · [LIMIT 최적화](https://dev.mysql.com/doc/refman/8.4/en/limit-optimization.html)
