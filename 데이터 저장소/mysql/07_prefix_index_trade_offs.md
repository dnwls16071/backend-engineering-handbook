# Prefix Index Trade-Offs

MySQL의 접두어 인덱스는 문자열 또는 바이너리 열의 앞부분을 키로 저장한다. 긴 값의 앞부분만으로도 후보를 충분히 줄일 수 있다면 인덱스 공간을 절약할 수 있다. 같은 접두어가 자주 반복되면 후보를 많이 읽고
원래 값으로 다시 비교해야 한다.

## 키 길이를 정할 때 살필 점

- `VARCHAR`의 접두어 길이는 문자 수다. 인덱스의 최대 키 길이는 바이트 기준이므로 멀티바이트 문자 집합의 영향을 받는다.
- 전체 열을 반환해야 할 때 접두어만 담은 인덱스로는 그 값을 재구성할 수 없다. 접두어 이후의 문자에 따라 달라지는 전체 값의 정렬 순서도 제공할 수 없다.
- 유일 접두어 인덱스는 접두어 자체의 유일성을 강제한다. 서로 다른 전체 값이라도 접두어가 같으면 함께 저장할 수 없다.

![문자열 앞 11자가 같은 출고 행을 접두어 세컨더리 인덱스에서 찾고, 클러스터드 리프의 전체 값으로 일치 여부를 검사하는 과정](image/07_prefix_index_trade_offs.png)

## 실습 · 길이별로 구별되는 값의 비율 비교

실습 환경은 MySQL 8.4(InnoDB)다. `mysql_lab_dispatches` 출고 테이블에서 `notes`를 예로 사용한다.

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
SELECT COUNT(DISTINCT LEFT(notes, 9)) / NULLIF(COUNT(*), 0) AS prefix_9_ratio,
       COUNT(DISTINCT LEFT(notes, 11)) / NULLIF(COUNT(*), 0) AS prefix_11_ratio,
       COUNT(DISTINCT notes) / NULLIF(COUNT(*), 0) AS full_value_ratio
FROM mysql_lab_dispatches;

CREATE INDEX idx_dispatch_notes_prefix ON mysql_lab_dispatches (notes(11));

EXPLAIN FORMAT=TRADITIONAL
SELECT dispatch_id, notes FROM mysql_lab_dispatches WHERE notes = 'Dispatch 540';

DROP INDEX idx_dispatch_notes_prefix ON mysql_lab_dispatches;
```

전체 비율과 접두어 비율을 비교하고, 실제로 자주 검색하는 값에서 후보가 얼마나 겹치는지도 확인한다. 특정 접두어에 값이 몰려 있으면 전체 비율이 높아도 그 구간의 조회 비용은 커질 수 있다.

![실습 · 길이별로 구별되는 값의 비율 비교 · 전체 값과 서로 다른 길이의 LEFT 값에 대해 COUNT DISTINCT 실행. 전체 구별값 대비 접두어별 구별값 비율과 키 크기 비교.](image/07_compare_distinct_prefix_lengths.png)

> **공식
> 문서** [Column Indexes](https://dev.mysql.com/doc/refman/8.4/en/column-indexes.html) · [CREATE INDEX](https://dev.mysql.com/doc/refman/8.4/en/create-index.html) · [ORDER BY Optimization](https://dev.mysql.com/doc/refman/8.4/en/order-by-optimization.html) · [PK로 원본 행 탐색](https://dev.mysql.com/doc/refman/8.4/en/innodb-index-types.html) · [NULL을 제외하는 COUNT](https://dev.mysql.com/doc/refman/8.4/en/aggregate-functions.html#function_count)
