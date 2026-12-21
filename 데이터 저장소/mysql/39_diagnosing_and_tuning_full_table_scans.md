# Diagnosing and Tuning Full Table Scans

`EXPLAIN FORMAT=TRADITIONAL`에서 접근 유형 `ALL`은 전체 테이블 스캔, `index`는 전체 인덱스 스캔을 뜻한다. `range`는 인덱스에서 정해진 구간을 탐색한다.
`possible_keys`는 탐색 후보, `key`는 실제로 선택한 인덱스, `rows`는 검사할 행 수의 추정치다.

## 전체 스캔이 선택되는 이유

- 테이블이 작거나 조건에 맞는 행이 많으면 전체를 읽는 편이 저렴할 수 있다. 예를 들어 주문 대부분이 `PAID`라면 상태 인덱스에서 각 주문의 원본 행을 다시 읽는 비용이 크다. 예상 행 수가 실제 분포와 크게
  다르면 `ANALYZE TABLE`로 인덱스 통계를 갱신한 뒤 계획을 비교한다.
- 조건에 맞는 인덱스가 있는지 확인한다. 인덱스 컬럼을 `DATE()`로 감싸거나 `CAST()`로 타입을 바꾸면 일반 인덱스로 탐색할 구간을 만들기 어려울 수 있다. 문자열 컬럼을 숫자와 비교하는 암시적 변환도
  문자열 인덱스를 통한 탐색을 막는다. 입력값 타입을 컬럼과 맞추고, 함수가 필요한 조건은 범위 조건이나 함수 기반 인덱스를
  검토한다.

![DATE로 감싼 조건과 DATETIME의 반개방 범위 조건이 같은 24행을 반환하면서 서로 다른 읽기 경로를 가질 수 있음을 비교](image/39_diagnosing_and_tuning_full_table_scans.png)

## 날짜 조건 전후의 실제 읽기 비교

`mysql_lab_dispatches` 실습 데이터에서
`DATETIME` 컬럼을 비교한다. 두 쿼리는 같은 날짜에 출고한 행을 반환하며, `notes`를 조회하므로 시각 인덱스만으로 결과를 만들 수 없다.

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
CREATE INDEX ix_dispatches_time_demo ON mysql_lab_dispatches (dispatched_at);

EXPLAIN ANALYZE FORMAT=TREE
SELECT dispatch_id, notes
FROM mysql_lab_dispatches
WHERE DATE(dispatched_at) = '2025-02-01';

EXPLAIN ANALYZE FORMAT=TREE
SELECT dispatch_id, notes
FROM mysql_lab_dispatches
WHERE dispatched_at >= '2025-02-01'
  AND dispatched_at < '2025-02-02';

DROP INDEX ix_dispatches_time_demo ON mysql_lab_dispatches;
```

`EXPLAIN ANALYZE`는 쿼리를 실행한다. 이 데이터에서는 두 조건 모두 24행에 해당한다. 두 계획의 테이블 스캔 또는 인덱스 범위 스캔 단계에서 예상치와 실제 `rows`, `loops`, 실행 시간을
대조하면 같은 결과를 얻기 위해 읽는 범위가 달라졌는지 확인할 수
있다.

![날짜 조건 전후의 실제 읽기 비교 · 날짜 함수를 적용한 조건의 실행 계획과 읽은 행을 기록. 실측 스캔 행과 반환 결과를 비교.](image/39_measure_scan_before_and_after_date_range_rewrite.png)

> **공식
> 문서** [MySQL EXPLAIN 출력](https://dev.mysql.com/doc/refman/8.4/en/explain-output.html) · [MySQL 전체 테이블 스캔](https://dev.mysql.com/doc/refman/8.4/en/table-scan-avoidance.html) · [MySQL ANALYZE TABLE](https://dev.mysql.com/doc/refman/8.4/en/analyze-table.html) · [MySQL 범위 최적화](https://dev.mysql.com/doc/refman/8.4/en/range-optimization.html) · [MySQL 표현식 타입 변환](https://dev.mysql.com/doc/refman/8.4/en/type-conversion.html) · [실행 시 수집하는 지표](https://dev.mysql.com/doc/refman/8.4/en/explain.html#explain-analyze) · [MySQL EXPLAIN ANALYZE](https://dev.mysql.com/doc/refman/8.4/en/explain.html#explain-analyze) · [실행 계획과 실측](https://dev.mysql.com/doc/refman/8.4/en/explain.html) · [Range Optimization](https://dev.mysql.com/doc/refman/8.4/en/range-optimization.html)
