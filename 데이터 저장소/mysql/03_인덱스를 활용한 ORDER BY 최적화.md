# ORDER BY Optimization with Indexes

`ORDER BY`의 열과 방향이 인덱스의 읽기 순서에 맞으면 MySQL은 정렬된 행을 인덱스에서 가져올 수 있다. 복합 인덱스의 선행 열을 각각 같은 값으로 고정하면 나머지 열의 순서가 결과 전체에 적용된다. 선행
열 중 하나가 여러 값을 가지면 그 뒤의 열은 각 값 그룹 안에서만 정렬되어 있다.

![허브와 상태를 고정하면 복합 인덱스의 리프 순서로 최신순을 얻으며, 여러 상태를 읽으면 전체 최신순을 만들어야 하는 이유](image/03_order_by_optimization_with_indexes.png)

## 실습 · 선행 열을 고정한 경우와 여러 값을 읽는 경우

실습 환경은 MySQL 8.4(InnoDB)다. `mysql_lab_dispatches` 출고 테이블을 사용한다. 인덱스에 정렬 보조 키를 명시해 같은 시각의 행 순서도
결정한다.

<details markdown="1">
<summary>빈 실습 스키마에서 테이블과 예제 데이터 준비</summary>

```sql
CREATE TABLE mysql_lab_dispatches (
    dispatch_id BIGINT PRIMARY KEY,
    hub_id INT NOT NULL,
    status VARCHAR(12) NOT NULL,
    dispatched_at DATETIME NOT NULL,
    notes VARCHAR(255) NOT NULL,
    INDEX idx_hub_status_time (hub_id, status, dispatched_at)
) ENGINE = InnoDB;

INSERT INTO mysql_lab_dispatches (dispatch_id, hub_id, status, dispatched_at, notes)
WITH RECURSIVE digit(n) AS (
    SELECT 0 UNION ALL SELECT n + 1 FROM digit WHERE n < 9
),
ids AS (
    SELECT 1 + a.n + 10 * b.n + 100 * c.n AS id
    FROM digit a CROSS JOIN digit b CROSS JOIN digit c
)
SELECT id, 1 + MOD(id, 20),
       IF(MOD(id DIV 20, 4) = 0, 'RETRY', 'SENT'),
       TIMESTAMPADD(HOUR, id, '2025-01-01 00:00:00'), CONCAT('Dispatch ', id)
FROM ids;

ANALYZE TABLE mysql_lab_dispatches;
```

</details>

```sql
CREATE INDEX idx_hub_status_latest ON mysql_lab_dispatches
    (hub_id, status, dispatched_at DESC, dispatch_id DESC);

EXPLAIN FORMAT=TRADITIONAL
SELECT dispatch_id, dispatched_at
FROM mysql_lab_dispatches
WHERE hub_id = 2 AND status = 'SENT'
ORDER BY dispatched_at DESC, dispatch_id DESC
LIMIT 20;

EXPLAIN FORMAT=TRADITIONAL
SELECT dispatch_id, dispatched_at
FROM mysql_lab_dispatches
WHERE hub_id = 2 AND status IN ('SENT', 'RETRY')
ORDER BY dispatched_at DESC, dispatch_id DESC
LIMIT 20;

DROP INDEX idx_hub_status_latest ON mysql_lab_dispatches;
```

첫 조회는 허브와 상태를 고정해 한 구간의 정렬을 재사용할 수 있다. 두 번째 조회는 상태가 서로 다른 두 구간에서 전체 최신순을 만들어야 한다. `key`와 `Extra`에서 실제로 선택한 접근 경로와
`Using filesort` 여부를 확인한다.

복합 키의 정렬 방향이 모두 반대이면 역방향 스캔도 사용할 수 있다. `DESC, ASC`처럼 방향이 섞이면 인덱스의 방향 조합이나 그 전체를 뒤집은 조합이 맞아야
한다.

![실습 · 선행 열을 고정한 경우와 여러 값을 읽는 경우 · 허브와 상태가 고정된 조회의 ORDER BY 계획 확인. key와 Using filesort 유무를 두 계획에서 비교.](image/03_check_suffix_order_with_fixed_leading_keys.png)

> **공식
>
> 문서** [ORDER BY Optimization](https://dev.mysql.com/doc/refman/8.4/en/order-by-optimization.html) · [내림차순 키](https://dev.mysql.com/doc/refman/8.4/en/descending-indexes.html) · [Descending Indexes](https://dev.mysql.com/doc/refman/8.4/en/descending-indexes.html)
