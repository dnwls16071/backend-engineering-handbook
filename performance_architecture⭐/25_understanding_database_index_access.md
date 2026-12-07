# DB 인덱스는 어디까지 읽어야 빨라질까

인덱스는 정렬된 키와 탐색 경로를 유지해 읽는 페이지와 행을 줄인다. MySQL 8.4의 InnoDB에서 인덱스가 있어도 옵티마이저가 예상 비용을 비교해 테이블 전체 읽기를 선택할 수 있다. [MySQL 8.4 · InnoDB 인덱스 구조](https://dev.mysql.com/doc/refman/8.4/en/innodb-physical-structure.html) · [MySQL 8.4 · 인덱스 비용](https://dev.mysql.com/doc/refman/8.4/en/optimization-indexes.html)

## 1. B+트리는 범위를 좁혀 리프 페이지로 간다

루트에서 경계 키를 비교하고 내부 페이지를 거쳐 리프에 도달한다. 한 페이지에서 여러 갈래로 나뉠 수 있어 트리 높이를 낮출 수 있다. 범위 조회는 시작 위치를 찾은 뒤 정렬된 리프에서 필요한 부분을 읽는다. 버퍼 풀에 있는 페이지는 메모리에서 다시 읽고, 디스크 읽기는 버퍼 풀 미스 등의 영향을 받는다. [MySQL 8.4 · InnoDB 인덱스 구조](https://dev.mysql.com/doc/refman/8.4/en/innodb-physical-structure.html) · [MySQL 8.4 · 범위 최적화](https://dev.mysql.com/doc/refman/8.4/en/range-optimization.html) · [MySQL 8.4 · 버퍼 풀](https://dev.mysql.com/doc/refman/8.4/en/innodb-buffer-pool.html)

![키 135는 루트 경계 100 이상 200 미만을 따라 가운데 리프에 도달한다. 범위 조회는 시작 위치부터 필요한 리프를 정렬 순서로 이어서 읽는다.](image/25_b_plus_tree_point_and_range_access.png)

## 2. 보조 인덱스는 필요한 열에 따라 원본 행을 다시 읽는다

클러스터형 인덱스의 리프에는 행 데이터가 있다. 보조 인덱스의 레코드에는 보조 키와 기본 키 열이 있어, 인덱스에 없는 열이 필요하면 기본 키로 원본 행을 다시 찾는다. email 보조 인덱스에서 id만 조회하는 경로처럼 필요한 열이 인덱스에 모두 있으면 커버링이 가능하다. EXPLAIN의 Extra에 나오는 Using index로 확인할 수 있다. [MySQL 8.4 · 클러스터형·보조 인덱스](https://dev.mysql.com/doc/refman/8.4/en/innodb-index-types.html) · [MySQL 8.4 · EXPLAIN 출력](https://dev.mysql.com/doc/refman/8.4/en/explain-output.html)

![email 보조 인덱스에서 display_name을 얻으려면 리프의 id로 원본 행을 찾는다. id만 필요한 조회는 같은 보조 인덱스의 리프에서 응답할 수 있다.](image/25_secondary_index_lookup_and_covering_access.png)

## 3. 인덱스가 있어도 전체 읽기가 선택되는 이유를 확인한다

카디널리티는 서로 다른 값의 수다. 실제 선택도는 조건에 일치하는 행의 비율로 보고, 값이 적은 상태 열에서도 드문 값을 찾는 조건은 효과가 있을 수 있다. 조건이 너무 많은 행에 맞아 원본 행 재탐색이 늘면 전체 읽기가 더 저렴할 수 있다. OR나 IS NULL도 가능한 범위 경로와 예상 비용을 실행 계획에서 확인한다. [MySQL 8.4 · 범위 최적화](https://dev.mysql.com/doc/refman/8.4/en/range-optimization.html) · [MySQL 8.4 · EXPLAIN 출력](https://dev.mysql.com/doc/refman/8.4/en/explain-output.html)

일반 created_at 인덱스를 쓸 때 YEAR(created_at) = 2024는 2024-01-01 이상 2025-01-01 미만의 반열린 범위로 바꿔 검토한다. 문자열 열은 문자열 값과 비교하고, 접두사를 찾을 때는 LIKE '김%'처럼 시작점을 지정한다. LIKE '%김'은 같은 방식으로 범위 시작점을 정하기 어렵다. [MySQL 8.4 · 범위 최적화](https://dev.mysql.com/doc/refman/8.4/en/range-optimization.html) · [MySQL 8.4 · 타입 변환](https://dev.mysql.com/doc/refman/8.4/en/type-conversion.html)

## 4. 복합 키 순서, 실행 계획과 쓰기 비용을 함께 본다

(user_id, created_at)은 user_id 동등 조건으로 범위를 먼저 좁히고, 해당 회원의 날짜 범위나 정렬을 처리할 수 있다. 키 순서는 자주 쓰는 동등·범위 조건과 정렬에 맞춘다. 선두 열 조건이 빠지면 보통 직접 범위를 좁히기 어렵고, 조건을 충족하면 MySQL의 Skip Scan이 선택될 수 있다. [MySQL 8.4 · 복합 인덱스](https://dev.mysql.com/doc/refman/8.4/en/multiple-column-indexes.html) · [MySQL 8.4 · 범위 최적화](https://dev.mysql.com/doc/refman/8.4/en/range-optimization.html) · [MySQL 8.4 · ORDER BY 최적화](https://dev.mysql.com/doc/refman/8.4/en/order-by-optimization.html)

EXPLAIN에서 type·key·rows·Extra를 함께 본다. type이 index면 인덱스 전체 스캔일 수 있고, Using filesort는 별도 정렬이다. EXPLAIN ANALYZE로 실제 실행의 행 수·시간·반복을 비교한다. 인덱스를 추가하면 저장 공간과 쓰기 유지 비용이 늘므로, 겹치는 인덱스도 고유 제약이나 기존 조회 목적을 확인한 뒤 정리한다. [MySQL 8.4 · EXPLAIN 출력](https://dev.mysql.com/doc/refman/8.4/en/explain-output.html) · [MySQL 8.4 · EXPLAIN ANALYZE](https://dev.mysql.com/doc/refman/8.4/en/explain.html) · [MySQL 8.4 · 인덱스 비용](https://dev.mysql.com/doc/refman/8.4/en/optimization-indexes.html)
