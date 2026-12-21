# 요청 한 건이 무거울 때 무엇을 덜어내야 할까

요청량이 비슷한데 응답이 느려졌다면 요청 한 건이 쓰는 시간과 자원을 살핀다. 호출 경로의 부수 비용을 줄이고, 오래 걸리는 작업에는 실행 예산을 두며, 같은 결과를 만드는 데 필요한 연산과 데이터 접근을 줄일 수
있다. [자원 수요 통제 전술](https://ptgmedia.pearsoncmg.com/images/9780138108021/samplepages/9780138108021_Sample.pdf#page=29)

## 1. 응답 시간에서 비중이 큰 구간을 찾는다

| 관측한 증상                                                            | 먼저 검토할 전술    | 바꾸는 대상                              |
|------------------------------------------------------------------------|---------------------|------------------------------------------|
| 배송 조회가 중계 서비스를 거치며 왕복이 늘어난다.                      | 연산 오버헤드 감소  | 호출 경로와 배치                         |
| 동영상 추천의 일부 요청에서 후보 탐색이 오래 걸린다.                   | 실행 시간 제한      | 한 건의 시간과 작업량, 예산 소진 시 응답 |
| 최신 주문 20건을 보여 주기 위해 해당 회원의 주문을 모두 읽고 정렬한다. | 자원 사용 효율 향상 | 질의의 접근 경로와 자료구조              |

트레이스로 중계·통신·DB 접근에 걸린 시간을 구분하고, 프로파일링과 실행 계획으로 연산이나 질의의 비용을 좁힌다. 순차 경로에서 전체 시간의 10%를 차지하는 구간을 두 배 빠르게 하면, 나머지 시간이 같을 때
전체 시간은 5% 줄어든다. 응답 시간에 크게 기여하는 구간부터
개선한다. [암달의 법칙 원문](https://www.cs.cmu.edu/~18742/papers/Amdahl1967.pdf)

## 2. 연산 오버헤드 감소로 중계 비용을 줄인다

배송 상태 조회에서 공통 중계가 요청과 응답을 주로 전달한다면, 해당 경로에서 주문 API가 배송 API를 직접 호출하는 방안을 검토한다. 중계 호출과 추가 네트워크 왕복을 줄일 수 있고, 통신이 잦은 구성 요소를
가까이 배치하는 방법도
있다. [연산 오버헤드 감소 전술](https://ptgmedia.pearsoncmg.com/images/9780138108021/samplepages/9780138108021_Sample.pdf#page=29)

중계가 맡던 인증·로깅·응답 형식 변환의 담당과 동작을 확인하고, 직접 호출이 서비스 간 의존성에 주는 영향을 검토한다. 응답 계약과 공통 정책의 유지 여부는 호출 수, 구간별 시간, API 지연과 함께
확인한다. [중계와 결합도](https://ptgmedia.pearsoncmg.com/images/9780138108021/samplepages/9780138108021_Sample.pdf#page=36)

가상 사례의 단일 트레이스는 320 ms였고, 중계를 경유하며 든 시간은 약 180 ms였다고 가정한다. 직접 호출 경로의 예시 트레이스는 약 160 ms다. 트레이스는 지연이 발생한 구간을 찾는 데 쓰고, 서버 측
p95는 같은 조건의 여러 요청을 모아 따로
비교한다.

## 3. 실행 시간 제한으로 오래 걸리는 작업을 끝낸다

개인화 추천에서 후보 모두를 평가하는 비용이 입력에 따라 커지면, 탐색에 150 ms의 시간 예산과 후보 수 상한을 둘 수 있다. 작업 코드는 후보를 일정 단위로 처리하며 한도를 확인하고, 먼저 도달한 한도에서
탐색을 멈춘다. 응답 조립에 쓸 시간도 남겨
둔다. [실행 시간 제한 전술](https://ptgmedia.pearsoncmg.com/images/9780138108021/samplepages/9780138108021_Sample.pdf#page=29)

예산 안에 충분한 후보를 모으면 탐색 결과로 응답한다. 후보가 부족할 때는 부분 결과, 사전 계산한 대체 추천, 기본값, 오류 중 서비스가 허용할 응답을 정한다. p95·p99와 함께 예산 내 완료율, 대체 응답
비율, 클릭률 같은 품질 지표를
확인한다.

## 4. 호출 대기와 서버 작업에 각각 시간 기준을 둔다

호출 측 타임아웃은 응답을 기다리는 시간을 제한한다. 예를 들어 호출자가 3초에 대기를 끝낸 뒤에도 서버 계산이 계속 자원을 쓸 수 있다. 서버 작업까지 끝내려면 작업 코드가 마감 시각이나 취소 신호를 확인해
협력적으로 중단하고, 필요하면 하위 호출에도 남은 시간과 취소를 전달한다. 취소 요청 뒤 실제로 작업이 끝나고 자원이 반환되기까지의 시간도
확인한다.

![호출자가 3초에 응답 대기를 끝내도 서버 작업은 이어질 수 있다. 두 번째 타임라인에서는 서버가 취소를 확인한 뒤 작업을 끝낸다.](image/11_timeout_and_server_cancellation.png)

Elasticsearch 검색의 timeout은 각 샤드의 쿼리 단계에 적용된다. 부분 결과를 허용하는 설정에서는 시간 초과 시 그때까지 수집한 결과가 반환될 수 있으며, 응답의 timed_out으로 확인할 수
있다. 호출 측에서는 전송과 후속 처리까지 포함한 응답 시간을 별도로
관리한다.

## 5. 자원 사용 효율을 높여 읽고 정렬할 행을 줄인다

MySQL 8.4에서 회원 ID가 같은 주문 중 주문일 내림차순으로 최신 20건을 조회한다고 가정한다. 회원 ID 단일 인덱스를 사용하는 계획은 후보를 읽어 별도로 정렬할 수 있다. 회원 ID를 앞에 둔 (회원
ID, 주문일) 복합 인덱스가 정렬 순서를 제공하고 옵티마이저가 그 경로를 선택하면, 별도 정렬을 생략하고 20건을 찾은 시점에 읽기를 끝낼 수 있다. 주문일이 같은 행의 순서까지 정해야 한다면 주문 ID를 마지막
정렬 키로 명시하고 그에 맞는 인덱스를
검토한다.

![회원의 최신 주문 20건을 찾는 두 실행 계획. 단일 인덱스 경로는 주문 후보를 읽어 별도로 정렬할 수 있다. 복합 인덱스가 정렬 순서를 제공하는 경로가 선택되면 최신순으로 읽다가 20건에서 멈출 수 있다.](image/11_composite_index_latest_orders.png)

EXPLAIN에서 선택된 인덱스와 별도 정렬을 뜻하는 Using filesort 표시를 확인한다. EXPLAIN ANALYZE에서 실제 실행 단계별 행 수와 시간을 보고, 슬로우 쿼리 로그의
Rows_examined로 서버 계층이 검사한 행 수도 비교할 수 있다. 인덱스를 추가하면 저장 공간과 쓰기 시 갱신 비용이 늘 수 있으므로 주문 저장 지연도
측정한다.

메모리에서 같은 목록을 반복해서 훑는 작업도 해시맵을 한 번 만들어 키로 조회하도록 바꿀 수 있다. 키가 얼마나 고르게 분산되는지와 해시맵을 구성하고 유지하는 비용을 함께
확인한다. [MIT · 해시 테이블](https://ocw.mit.edu/courses/6-006-introduction-to-algorithms-spring-2020/ce9e94705b914598ce78a00a70a1f734_MIT6_006S20_lec4.pdf)

## 6. 같은 부하에서 지연 목표와 변경 비용을 검증한다

세 가상 사례는 서버 측 p95 300 ms 이하를 공통 목표로 둔다. 아래 값은 같은 요청 유형과 데이터 규모, 부하 조건에서 전후를 비교하는
예시다.

| 사례           | 서버 측 p95 예시 | 함께 확인할 항목                                                       |
|----------------|------------------|------------------------------------------------------------------------|
| 배송 상태 조회 | 480 ms → 250 ms  | 호출 수와 중계 구간 감소, 로깅·응답 형식 이관                          |
| 개인화 추천    | 900 ms → 280 ms  | 탐색 예산 내 완료율 96%, 대체 추천 비율 약 4%, 클릭률 변화             |
| 주문 내역 조회 | 1.1초 → 45 ms    | 조회가 검사한 행 수 수만 건 → 20건, 주문 저장 p95와 인덱스 공간의 변화 |

> **공식
> 문서** [OpenTelemetry · 트레이스와 스팬](https://opentelemetry.io/docs/concepts/signals/traces/#spans) · [Google SRE · 지연 분포 집계](https://sre.google/sre-book/service-level-objectives/#aggregation) · [Google SRE · 과부하 시 응답 품질 조정](https://sre.google/sre-book/addressing-cascading-failures/#load-shedding-and-graceful-degradation) · [gRPC · 마감 시각](https://grpc.io/docs/guides/deadlines/) · [gRPC · 취소 전파](https://grpc.io/docs/guides/cancellation/) · [Elastic · 검색 타임아웃](https://www.elastic.co/docs/solutions/search/the-search-api#search-timeout) · [Elastic · 부분 결과 설정](https://www.elastic.co/docs/api/doc/elasticsearch/operation/operation-search) · [MySQL 8.4 · ORDER BY 최적화](https://dev.mysql.com/doc/refman/8.4/en/order-by-optimization.html) · [MySQL 8.4 · LIMIT 최적화](https://dev.mysql.com/doc/refman/8.4/en/limit-optimization.html) · [MySQL 8.4 · EXPLAIN](https://dev.mysql.com/doc/refman/8.4/en/explain.html) · [MySQL 8.4 · 슬로우 쿼리 로그](https://dev.mysql.com/doc/refman/8.4/en/slow-query-log.html) · [MySQL 8.4 · 인덱스 비용](https://dev.mysql.com/doc/refman/8.4/en/optimization-indexes.html) · [Google Cloud · 부하 테스트와 용량 계획](https://docs.cloud.google.com/load-balancing/docs/backend-service-load-testing#capacity-planning-versus-overload-testing)
