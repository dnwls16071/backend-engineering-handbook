# 샤딩한 주문은 어디로 보내고 어떻게 옮길까

user_id가 102인 고객의 주문 생성과 내 주문 조회는 같은 규칙으로 샤드 B를 찾는다. orders, order_items, payment_status를 같은 분산 키로 공동 배치하면 한 사용자 주문의 조인과 필요한 트랜잭션을 샤드 안에서 처리할 수 있다. 결제 원장은 별도 서비스가 관리한다는 가정이다. Citus 13.0에서는 공통 분산 열과 공동 배치 그룹으로 이 구조를 구성할 수 있다. 상품 카테고리처럼 작은 참조 데이터는 각 노드에 복제할 수 있고, 변경을 모든 복사본에 반영하는 비용이 생긴다. [Microsoft · 샤딩 패턴](https://learn.microsoft.com/en-us/azure/architecture/patterns/sharding) · [Citus 13.0 · 분산 열 선택과 공동 배치](https://docs.citusdata.com/en/v13.0/sharding/data_modeling.html)

## 1. 샤드 키와 보조 조회 경로를 설계한다

대상이 확인되면 필요한 샤드만 조회한다. 주문번호만 있고 매핑도 없으면 여러 샤드에 질의를 보내 결과를 합쳐야 할 수 있다. 모든 결과가 필요하면 가장 느린 샤드가 전체 지연에 영향을 주고, 라우터에는 취합·정렬 작업이 생긴다. [Microsoft · 샤딩 패턴](https://learn.microsoft.com/en-us/azure/architecture/patterns/sharding) · [Vitess 24.0 · Vindexes](https://vitess.io/docs/24.0/reference/features/vindexes/)

![user_id 102가 있는 요청은 샤드 B만 조회한다. 주문번호만 있고 매핑이 없으면 여러 샤드에 질의하고 결과를 취합한다.](image/30_targeted_and_scatter_gather_queries.png)

주문번호만 들어오는 결제·배송 요청은 전역 고유 주문번호에 논리 샤드 식별자를 포함하거나 주문번호 → 샤드 매핑을 따로 유지할 수 있다. 매핑을 사용하면 주문 생성과 매핑의 저장 실패를 다뤄야 한다. 판매자별 목록은 seller_id 기준 조회 모델로, 전체 통계는 분석 저장소로 보낼 수 있다. 이 경우 원본 변경이 새 모델에 반영되기까지의 시간을 확인한다. [Microsoft · 조회용 매핑](https://learn.microsoft.com/en-us/azure/architecture/patterns/index-table) · [Vitess 24.0 · Vindexes](https://vitess.io/docs/24.0/reference/features/vindexes/) · [Microsoft · CQRS](https://learn.microsoft.com/en-us/azure/architecture/patterns/cqrs)

## 2. 물리 DB가 늘 때 논리 샤드의 위치를 바꾼다

물리 DB 수로 곧바로 해시 나머지를 구하면 4대에서 5대로 늘릴 때 같은 DB에 남는 것은 20개 나머지 경우 중 4개다. 해시가 균등하고 기존 번호가 유지되면 약 80%가 이동한다. 논리 샤드 수를 고정하고 물리 위치를 별도 맵으로 유지하면 새 DB에 필요한 몫, 균등 배치 예에서는 약 20%만 골라 옮길 수 있다. 논리 샤드의 크기나 부하가 고르지 않으면 실제 이동량도 달라진다. [Microsoft · 샤딩 패턴](https://learn.microsoft.com/en-us/azure/architecture/patterns/sharding)

![균등 해시에서 물리 DB 4대를 5대로 늘리면 직접 나머지를 쓰는 경우 약 80%가 이동한다. 고정 논리 샤드와 물리 위치 맵을 쓰면 새 서버 몫인 약 20%만 옮길 수 있는 가상 예다.](image/30_rebalancing_physical_and_logical_shards.png)

온라인 재배치의 한 예는 대상 데이터를 복사하고 이동 중의 변경을 따라잡은 뒤 라우팅을 전환한다. 이동 데이터를 검증하고, 전환 중 쓰기와 오류가 어떻게 처리되는지 시험한다. 샤드 맵만 갱신하면 데이터는 이전 위치에 남는다. [Microsoft · 샤딩 패턴](https://learn.microsoft.com/en-us/azure/architecture/patterns/sharding)

## 3. 저장량이 균등해도 가장 바쁜 샤드를 확인한다

순차 증가 키를 범위로 나누면 최근 샤드에 쓰기가 집중될 수 있고, 해시를 써도 인기 사용자 하나의 요청은 같은 샤드로 간다. 샤드별 데이터 크기, 쓰기율, CPU·I/O, 지연을 비교한다. 구현에서는 애플리케이션 코드, JDBC 계층, 프록시 또는 DB가 라우팅을 맡을 수 있으며, 샤드 간 트랜잭션과 재배치 지원을 해당 제품에서 확인한다. [Microsoft · 샤딩 패턴](https://learn.microsoft.com/en-us/azure/architecture/patterns/sharding)

## 4. 같은 부하와 다음 피크 모두에서 여유를 확인한다

가상 시험의 쓰기 2,400건/초에서 4샤드 평균은 600건/초이고, 가장 바쁜 샤드의 쓰기율은 평균보다 약 15% 높았다. 같은 부하의 주문 생성 p95는 350 ms에서 120 ms, 예상 피크 4,800건/초에서는 160 ms로 가정한다. 다음 피크의 샤드당 평균은 1,200건/초다. 평균 처리율만으로 결론을 내리지 않고 가장 바쁜 샤드의 여유, 분산 조회 비율과 판매자 화면 반영 지연도 함께 측정한다. [Microsoft · 샤딩 패턴](https://learn.microsoft.com/en-us/azure/architecture/patterns/sharding) · [Google Cloud · 부하 테스트](https://docs.cloud.google.com/load-balancing/docs/backend-service-load-testing#capacity-planning-versus-overload-testing) · [Google SRE · 지연 집계와 측정 범위](https://sre.google/sre-book/service-level-objectives/#aggregation)
