# 테이블 파티션과 샤드는 언제 나눌까

테이블 파티셔닝은 하나의 논리 테이블을 같은 DB 안에서 나눠 읽거나 삭제할 범위를 줄인다. 샤딩은 데이터를 여러 DB로 나누고 요청을 해당 샤드로 보내 전체 저장·쓰기 용량을 늘릴 수 있는 방식이다. 인덱스·쿼리
개선, 원본 증설과 읽기 분산 뒤에도 병목이 남는지
확인한다. [PostgreSQL 18 · 테이블 파티셔닝](https://www.postgresql.org/docs/18/ddl-partitioning.html) · [Microsoft · 샤딩 패턴](https://learn.microsoft.com/en-us/azure/architecture/patterns/sharding)

## 1. 기간 조회와 삭제에는 파티션 프루닝을 검토한다

12개월을 보관하는 게임 로그는 log_date로 월별 범위 파티션을 둘 수 있다. 3월 1일 이상 4월 1일 미만 조건이면 프루닝을 통해 다른 달을 제외할 수 있다. 보존 기간이 끝난 달은 파티션을 분리하거나
삭제하고, 다음 달은 미리 만든다. 실제 프루닝 여부와 파티션 유지보수에 필요한 락을
점검한다. [PostgreSQL 18 · 테이블 파티셔닝](https://www.postgresql.org/docs/18/ddl-partitioning.html)

PostgreSQL 18의 파티션 테이블에 기본 키나 고유 제약을 만들면 파티션 키 열을 포함해야 한다. MySQL 8.4에서도 파티셔닝 표현식에 사용한 열은 각 고유 키에 들어가야 한다. 사용자 파티셔닝한
InnoDB 테이블의 외래 키 제약도
확인한다. [PostgreSQL 18 · 테이블 파티셔닝](https://www.postgresql.org/docs/18/ddl-partitioning.html) · [MySQL 8.4 · 파티션 키와 고유 키](https://dev.mysql.com/doc/refman/8.4/en/partitioning-limitations-partitioning-keys-unique-keys.html) · [MySQL 8.4 · 파티션과 외래 키 제약](https://dev.mysql.com/doc/refman/8.4/en/partitioning-limitations-storage-engines.html)

![월별 게임 로그는 같은 DB의 논리 테이블에 있으며 3월 조회 시 해당 파티션을 읽는다. 샤딩한 주문은 여러 물리 DB에 있고 user_id 102의 주문은 가상 샤드 B로 보낸다.](image/29_table_partitioning_and_physical_sharding.png)

## 2. 원본 쓰기 한계와 주요 요청의 키를 확인한다

가상의 주문 DB는 약 6 TB를 저장하고 월 약 0.3 TB가 늘어난다. 피크 쓰기 2,400건/초에서 서버 측 주문 생성 p95가 350 ms로 목표 200 ms를 넘고, 커밋 대기와 디스크 쓰기를 확인해 원본의
쓰기 처리가 주 병목이라고 가정한다. 고객의 주문 생성과 내 주문 조회에 user_id가 있어 이 사례에서는 이 값을 샤드 키로
택한다. [Microsoft · 샤딩 패턴](https://learn.microsoft.com/en-us/azure/architecture/patterns/sharding) · [Google Cloud · 부하 테스트](https://docs.cloud.google.com/load-balancing/docs/backend-service-load-testing#capacity-planning-versus-overload-testing)

| 키 후보        | 잘 맞는 접근            | 확인할 쏠림과 조회 비용                                                                                                                                             |
|----------------|-------------------------|---------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| user_id        | 고객의 주문 생성과 목록 | 주문이 많은 고객 하나에 트래픽이 몰릴 수 있다. [Microsoft · 샤딩 패턴](https://learn.microsoft.com/en-us/azure/architecture/patterns/sharding)                      |
| seller_id      | 판매자 주문 관리        | 대형 판매자에 부하가 집중되고 고객 조회가 여러 샤드로 퍼질 수 있다. [Microsoft · 샤딩 패턴](https://learn.microsoft.com/en-us/azure/architecture/patterns/sharding) |
| 주문번호 해시  | 주문 한 건 조회         | 고객의 주문 목록을 찾으려면 별도 조회 경로가 필요하다. [Microsoft · 샤딩 패턴](https://learn.microsoft.com/en-us/azure/architecture/patterns/sharding)              |
| 주문 일시 범위 | 기간 조회               | 최근 범위에 새 쓰기가 집중될 수 있다. [Microsoft · 샤딩 패턴](https://learn.microsoft.com/en-us/azure/architecture/patterns/sharding)                               |

## 3. 샤드 키와 물리 배치 방식을 고른다

자주 바뀌지 않고 값의 종류가 충분한 키를 고른 뒤, 데이터와 실제 요청량이 고르게 나뉘는지 본다. 범위 기반은 연속된 키 조회에 유리하다. 해시 기반은 키를 분산하기 쉽지만 범위 조회가 여러 샤드에 걸칠 수 있다.
매핑 방식은 키나 논리 샤드의 물리 위치를 표로 관리해 배치를 조정할 수 있고, 매핑 조회와 데이터 이동을 운영해야
한다. [Microsoft · 샤딩 패턴](https://learn.microsoft.com/en-us/azure/architecture/patterns/sharding)
