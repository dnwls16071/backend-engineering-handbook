# 팔로우 처리에 적합한 PostgreSQL과 MySQL 선택 기준

준의 팔로워 목록을 읽는 동안 민지가 새로 팔로우했다. 같은 트랜잭션에서 두 번째로 목록을 읽었을 때 민지가 보여야 할까? 엔진별 기본 설정과 애플리케이션이 요구하는 동작을 나눠 비교한다.

이 SNS의 기준 저장소는 PostgreSQL 18이며, MySQL 8.4 InnoDB를 비교 후보로 둔다. 팔로우 방향별 인덱스, 실제 관계 변경을 감지하는 방법, 인기 계정에 쓰기가 몰릴 때의 잠금 대기를 같은
조건에서 확인한다.

![동일한 팔로우 데이터와 읽기·쓰기 부하를 PostgreSQL 18과 MySQL 8.4 InnoDB에 적용한다. 격리 수준과 중복 쓰기 처리 차이를 기록하고 실행 계획, 요청 지연과 잠금 대기를 비교한다.](image/07_follow_database_selection_experiment.png)

## 1. 기본 격리 수준과 잠금 범위를 확인한다

PostgreSQL의 기본 `READ COMMITTED`에서 일반 조회는 문장 시작 시점의 스냅샷을 사용한다. MySQL InnoDB의 기본 `REPEATABLE READ`에서 일반적인 일관 읽기는 트랜잭션의 첫
일관 읽기가 설정한 스냅샷을 재사용한다. InnoDB에서 잠금 읽기나 갱신을 할 때는 유일 인덱스로 매칭된 단건과 범위 탐색의 잠금 범위가 달라질 수 있다.

준의 팔로워가 3명인 데이터에서 시작한다. 연결 A와 B는 분리하고 A의 두 조회는 모두 잠금 절이 없는 일반 `SELECT count(*)`다. 이 실험에서는 민지의 관계가 아직 없다고 가정한다.

| 순서 | 연결 A                               | 연결 B                    |
|------|--------------------------------------|---------------------------|
| 1    | 트랜잭션 시작, 준의 팔로워 수 3 확인 | 대기                      |
| 2    | 트랜잭션 유지                        | `(101, 202)` 삽입 후 커밋 |
| 3    | 같은 조건으로 다시 집계              | 대기                      |
| 4    | 커밋 후 새 트랜잭션에서 집계         | 대기                      |

3단계의 기대값은 PostgreSQL 기본 설정에서 4, InnoDB 기본 설정에서 3이다. 4단계에서는 양쪽 모두 4다. 격리 수준을 애플리케이션에서 변경했거나 잠금 읽기를 사용하면 비교 조건이 달라진다.

> [!NOTE]
> **공식
문서** [PostgreSQL 18 · 격리 수준](https://www.postgresql.org/docs/18/transaction-iso.html) · [MySQL 8.4 · InnoDB 격리 수준](https://dev.mysql.com/doc/refman/8.4/en/innodb-transaction-isolation-levels.html) · [MySQL 8.4 · SQL별 InnoDB 잠금](https://dev.mysql.com/doc/refman/8.4/en/innodb-locks-set.html)

## 2. 팔로우 변경 성공을 엔진별로 검증한다

PostgreSQL의 `ON CONFLICT DO NOTHING RETURNING`은 실제 삽입 행을 기준으로 카운터 갱신을 결정하기 쉽다. MySQL의 `ON DUPLICATE KEY UPDATE`는 행별로 삽입
1, 갱신 2, 값이 같은 갱신 0을 반환하며, `CLIENT_FOUND_ROWS`가 있으면 값이 같은 갱신도 1이 된다. 커넥터가 쓰는 설정을 확인하고, 중복 요청에서 애플리케이션이 관측한 값으로 카운터 분기가
맞는지 테스트한다.

이미 `(101, 202)`가 있고 기존 생성 시각도 그대로 유지하는 재요청을 보자. 다음 두 SQL은 각각 해당 엔진에서 독립적으로 실행한다.

```sql
-- PostgreSQL 18
INSERT INTO follow (follower_id, followee_id)
VALUES (101, 202)
ON CONFLICT (follower_id, followee_id) DO NOTHING
RETURNING follower_id;
```

```sql
-- MySQL 8.4 InnoDB
INSERT INTO follow (follower_id, followee_id)
VALUES (101, 202)
ON DUPLICATE KEY UPDATE created_at = created_at;
```

MySQL 예제는 같은 복합 기본 키와 기본 생성 시각을 둔 테이블을 가정한다. 값이 그대로인 중복 요청을 커넥터가 1로 보고하면 `affectedRows == 1` 분기에서 카운터를 잘못 올린다. 대안으로 신규
관계는 일반 INSERT 성공 경로에서만 집계하고, 중복 키 오류가 해당 관계의 중복인지 확인한 뒤 기존 상태를 반환하는 구현을 시험한다.

> [!NOTE]
> **공식
문서** [PostgreSQL 18 · INSERT](https://www.postgresql.org/docs/18/sql-insert.html) · [MySQL 8.4 · 중복 키 갱신](https://dev.mysql.com/doc/refman/8.4/en/insert-on-duplicate.html) · [PostgreSQL 18 · 트랜잭션](https://www.postgresql.org/docs/18/tutorial-transactions.html) · [PostgreSQL 18 · 행 잠금](https://www.postgresql.org/docs/18/explicit-locking.html)

## 3. 같은 팔로우 부하에서 계획과 정합성을 비교한다

관계 데이터의 크기와 분포, 읽기·쓰기 비율, 같은 관계의 중복률, 커넥션 풀 크기를 고정한다. 팔로워·팔로잉 목록과 인기 계정의 동시 쓰기를 나눠 성공·중복 건수, 지연, 잠금 대기, 두 카운터의 정합성을
확인한다. 두 엔진의 `EXPLAIN ANALYZE`로 실제 계획을 확인하며, 쓰기를 실행하는 PostgreSQL `EXPLAIN ANALYZE`는 검증용 데이터와 롤백 가능한 트랜잭션을 사용한다.

### 비교 실험의 입력을 고정한다

예를 들어 관계 100만 건, 요청 1만 건, 풀 크기 20으로 시작한다. 목록 조회 8천 건과 팔로우 요청 2천 건을 두 엔진에 같은 순서로 넣는다. 팔로우 요청 중 500건은 이미 존재하는 관계로 만들고 나머지
1500건은 서로 다른 새 관계로 준비한다. 취소 요청과 실패가 없다면 종료 시 관계 수는 100만 1500건이어야 한다.

첫 회차에는 쓰기 대상을 여러 계정으로 나눈다. 두 번째는 같은 초기 데이터에서 새 관계를 한 인기 계정에 집중시킨다. 목록 조회의 실제 스캔 행 수, 갱신 지연의 p95, 잠금 대기와 카운터 불일치 수를 나란히
기록한다. 두 엔진 모두 특정 카운터 행에서 대기가 늘어난다면 그 행을 동기로 갱신해야 하는지부터 검토한다.

> [!NOTE]
> **공식
문서** [PostgreSQL 18 · 복합 인덱스](https://www.postgresql.org/docs/18/indexes-multicolumn.html) · [PostgreSQL 18 · 실행 계획](https://www.postgresql.org/docs/18/using-explain.html) · [MySQL 8.4 · EXPLAIN](https://dev.mysql.com/doc/refman/8.4/en/explain.html) · [MySQL 8.4 · 잠금 대기](https://dev.mysql.com/doc/refman/8.4/en/performance-schema-data-lock-waits-table.html) · [PostgreSQL 18 · 활동 통계](https://www.postgresql.org/docs/18/monitoring-stats.html#MONITORING-PG-STAT-ACTIVITY-VIEW) · [Spring Boot 3.5 · Testcontainers](https://docs.spring.io/spring-boot/3.5/reference/testing/testcontainers.html)
