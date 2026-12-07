# 읽기가 느릴 때 분산할까, 미리 계산할까, 모델을 나눌까

읽기 복제본은 조회를 나눠 원본 대기를 줄이고, 구체화 뷰는 반복 계산을 갱신 시점으로 옮긴다. CQRS는 쓰기와 읽기가 각각 요구하는 모델을 분리한다. 실행 계획과 인덱스로 한 건의 처리 비용을 확인하고, 원본 경합이나 반복 계산, 모델 요구 차이 중 어디가 문제인지 판단한다. [MySQL 8.4 · 복제본으로 읽기 분산](https://dev.mysql.com/doc/refman/8.4/en/replication-solutions-scaleout.html) · [Microsoft · 구체화 뷰](https://learn.microsoft.com/en-us/azure/architecture/patterns/materialized-view) · [Microsoft · CQRS](https://learn.microsoft.com/en-us/azure/architecture/patterns/cqrs)

## 1. 읽기 복제본으로 원본의 대기를 줄인다

쓰기와 쓰기 직후의 최신 조회는 원본에 보내고, 지연을 허용할 수 있는 목록·검색은 복제본으로 나눈다. MySQL 8.4의 기본 복제는 비동기라 최신 변경이 바로 보이지 않을 수 있다. 복제본을 늘려도 한 쿼리의 조인·정렬 비용은 줄지 않을 수 있다. 가상의 게시판은 피크 1,000건/초의 읽기를 복제본 두 대로 일부 분산한 뒤 목록의 서버 측 p95가 900 ms에서 240 ms로 줄었다. [MySQL 8.4 · 비동기 복제](https://dev.mysql.com/doc/refman/8.4/en/replication.html) · [MySQL 8.4 · 복제본으로 읽기 분산](https://dev.mysql.com/doc/refman/8.4/en/replication-solutions-scaleout.html)

## 2. 구체화 뷰로 조회 때의 반복 계산을 옮긴다

일반 뷰는 조회 정의를 제공하고, 구체화 뷰는 계산 결과를 저장해 읽을 수 있게 한다. 가상 음악 차트는 최근 24시간 재생 수를 조회마다 약 3초에 걸쳐 집계하던 대신, 상위 100곡을 10분마다 계산해 결과를 약 30 ms에 읽는다. 허용할 데이터 지연이 15분이라면 갱신 주기 외에 실행 시간, 실패 후 복구, 데이터 기준 시각도 확인한다. [Microsoft · 구체화 뷰](https://learn.microsoft.com/en-us/azure/architecture/patterns/materialized-view) · [PostgreSQL 18 · 구체화 뷰의 동작](https://www.postgresql.org/docs/18/rules-materializedviews.html)

PostgreSQL 18의 REFRESH MATERIALIZED VIEW는 결과를 다시 계산한다. CONCURRENTLY를 쓰려면 뷰에 데이터가 채워져 있고 모든 행을 포함하며 일반 열만 사용하는 고유 인덱스가 있어야 한다. 배치나 이벤트로 집계 테이블을 직접 유지할 수도 있으며, 증분 갱신을 선택하면 재처리와 누락 확인까지 설계한다. [PostgreSQL 18 · 동시 조회를 허용하는 갱신](https://www.postgresql.org/docs/18/sql-refreshmaterializedview.html) · [Microsoft · 구체화 뷰](https://learn.microsoft.com/en-us/azure/architecture/patterns/materialized-view)

## 3. 쓰기와 읽기의 요구가 다르면 CQRS를 검토한다

명령 모델은 주문 취소나 부분 환불의 업무 규칙을 검증하고, 조회 모델은 주문·결제·배송을 화면에 맞는 구조로 제공한다. 모델은 같은 DB에 둘 수 있고, 저장소도 분리할 수 있다. 읽기 모델을 비동기로 채우면 변경이 보일 때까지 시간 차이가 생기므로 재시도, 중복 반영 방지, 누락 감지가 필요하다. [Microsoft · CQRS](https://learn.microsoft.com/en-us/azure/architecture/patterns/cqrs)

![공유 저장소형 CQRS에서는 명령의 쓰기 모델과 운영자 조회의 읽기 모델이 같은 DB를 사용한다. 별도 저장소형의 예에서는 쓰기 DB의 변경을 비동기로 읽기 DB에 반영한다.](image/27_cqrs_shared_and_separate_data_stores.png)

가상 사례는 같은 DB에 조회용 모델을 두고 비동기로 갱신해 운영자 화면 p95를 2.5초에서 0.4초로 낮췄다. 주문 생성 p95가 180 ms에서 130 ms로 줄어든 변화는 쓰기 경로에 있던 조회용 인덱스를 정리했다는 가정이 함께 적용된 결과다. [Microsoft · CQRS](https://learn.microsoft.com/en-us/azure/architecture/patterns/cqrs) · [Google SRE · 지연 집계와 측정 범위](https://sre.google/sre-book/service-level-objectives/#aggregation)

## 4. 지연과 최신성, 새 비용을 같은 부하에서 본다

복제본은 조회 p95, 원본 부하와 복제 지연을 본다. 구체화 뷰는 데이터 기준 시각, 갱신 실패와 원본 집계 부하를 본다. CQRS는 읽기·쓰기 p95, 변경이 읽기 모델에 도달하기까지의 시간과 누락·중복을 함께 본다. 조회용 모델에 구체화 뷰를 두거나 읽기 저장소에 복제본을 두는 조합도 가능하다. [MySQL 8.4 · 복제본으로 읽기 분산](https://dev.mysql.com/doc/refman/8.4/en/replication-solutions-scaleout.html) · [Microsoft · 구체화 뷰](https://learn.microsoft.com/en-us/azure/architecture/patterns/materialized-view) · [Microsoft · CQRS](https://learn.microsoft.com/en-us/azure/architecture/patterns/cqrs) · [Google SRE · 지연 집계와 측정 범위](https://sre.google/sre-book/service-level-objectives/#aggregation)
