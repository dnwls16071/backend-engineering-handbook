# DB 커넥션 풀은 어느 정도로 잡을까

커넥션 풀은 DB 연결을 재사용하고, 여러 요청이 DB에 진입하는 동시성을 제한한다. 풀에서 연결을 못 얻는 대기와 연결을 얻은 뒤 DB 작업을 하는 시간을 구분하면 증설이 필요한 지점을 찾기 쉽다. [HikariCP · 연결 풀 설정](https://github.com/brettwooldridge/HikariCP#frequently-used) · [HikariCP · 풀 크기 경험칙](https://github.com/brettwooldridge/HikariCP/wiki/About-Pool-Sizing)

## 1. 연결 획득 대기와 연결 점유를 나눠 본다

HikariCP에서 최대 풀 크기에 도달하고 유휴 연결이 없으면 connectionTimeout까지 기다린다. 빌린 연결은 쿼리·락 대기·트랜잭션 안의 작업을 마치고 반환할 때까지 점유한다. 풀 대기·점유 시간과 DB CPU·I/O·락 대기를 같은 시간대에 본다. DB에 여유가 있는데 풀 대기만 길다면 풀 확장을 시험할 여지가 있고, DB가 포화돼 점유 시간이 길다면 쿼리나 트랜잭션을 먼저 줄인다. [HikariCP · 연결 풀 설정](https://github.com/brettwooldridge/HikariCP#frequently-used) · [PostgreSQL 18 · 연결·대기 통계](https://www.postgresql.org/docs/18/monitoring-stats.html)

![연결 획득 요청부터 획득까지 풀을 기다리고, 획득부터 반환까지 연결을 점유한다. 앱 4대에 풀 16개씩이면 최대 64개이고, DB 예산을 16개로 가정해 균등 배분하면 최대 4개씩이다.](image/26_pool_wait_hold_and_database_budget.png)

## 2. 경험칙으로 시작하고 실제 평균 점유 시간으로 검산한다

DB 물리 코어 수 × 2 + 유효 스핀들 수는 시험을 시작하는 경험칙이다. 8코어에 작업 데이터가 메모리에 충분히 올라 유효 스핀들을 0에 가깝게 볼 수 있는 가상 조건이면 16개 근처에서 시작한다. SSD라는 이유만으로 I/O 대기나 적정 동시성이 정해지지는 않는다. 동시 작업이 과하면 CPU 스케줄링, 락 경합과 I/O 대기로 처리량이 줄 수 있다. [HikariCP · 풀 크기 경험칙](https://github.com/brettwooldridge/HikariCP/wiki/About-Pool-Sizing)

요청마다 연결을 한 번 빌리는 안정된 구간에서 평균 활성 연결 수 = 초당 연결 반환 건수 × 평균 점유 시간이다. 평균 14개를 50 ms씩 점유하면 약 280건/초이고, 같은 14개가 평균 25 ms를 점유한다면 약 560건/초에 해당한다. 두 번째 값은 같은 연결 수를 유지한다는 가정의 계산이다. p95 쿼리 시간 대신 같은 범위에서 잰 평균 연결 점유 시간을 사용한다. [John D. C. Little · L = λW](https://pubsonline.informs.org/doi/10.1287/opre.9.3.383) · [HikariCP · 연결 풀 설정](https://github.com/brettwooldridge/HikariCP#frequently-used)

## 3. 서버가 늘어날 때는 DB 전체 연결 예산을 계산한다

DB의 연결 한도에서는 관리자 예약 슬롯과 모니터링·배치·다른 앱의 사용분을 뺀다. 앱의 피크 인스턴스 수에 각 최대 풀 크기를 곱한 값과 롤링 배포로 세대가 겹칠 때의 합계를 함께 본다. 접속 한도 안에서도 처리율은 포화될 수 있으므로 적정 동시성은 따로 부하 시험으로 정한다. [PostgreSQL 18 · 연결 한도](https://www.postgresql.org/docs/18/runtime-config-connection.html) · [HikariCP · 풀 크기 경험칙](https://github.com/brettwooldridge/HikariCP/wiki/About-Pool-Sizing)

한 요청이 연결을 잡은 채 다른 연결을 기다리는 경로는 풀 교착이나 장시간 대기를 만들 수 있다. 한 번에 잡는 연결 수와 트랜잭션 안의 외부 호출을 줄인다. maxLifetime은 DB나 네트워크가 연결에 적용하는 수명과 맞추고, leakDetectionThreshold는 오래 반환되지 않은 연결을 조사하는 신호로 쓴다. [HikariCP · 풀 크기 경험칙](https://github.com/brettwooldridge/HikariCP/wiki/About-Pool-Sizing) · [HikariCP · 연결 풀 설정](https://github.com/brettwooldridge/HikariCP#frequently-used)

## 4. 풀 크기는 같은 부하에서 한 단계씩 바꾼다

같은 요청 구성으로 풀 크기를 단계적으로 바꾸고 처리량, 응답 p95와 오류율, 풀 획득 타임아웃, DB 대기를 비교한다. 평균뿐 아니라 피크의 동시 점유와 인스턴스별 편차를 본다. 일부 앱에 먼저 적용하고, 한 대를 제외하거나 연결 수가 일시적으로 늘어나는 배포 상황에서도 목표를 만족하는지 확인한다. [HikariCP · 풀 크기 경험칙](https://github.com/brettwooldridge/HikariCP/wiki/About-Pool-Sizing) · [Google Cloud · 부하 테스트](https://docs.cloud.google.com/load-balancing/docs/backend-service-load-testing#capacity-planning-versus-overload-testing) · [PostgreSQL 18 · 연결·대기 통계](https://www.postgresql.org/docs/18/monitoring-stats.html)
