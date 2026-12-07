# 성능 최적화는 어디부터 시작할까

상품 상세 API의 서버 측 p95가 50ms여도 화면에서 주요 콘텐츠가 나타나기까지 오래 걸릴 수 있다. 먼저 사용자가 기다리는 구간을 재고, 브라우저·네트워크·서버·DB·외부 의존성을 따라 병목을 좁힌다. 개선 후보는 전체 경로에서 줄일 수 있는 시간, 구현과 운영 비용, 새로 생길 위험으로 비교한다. [web.dev · LCP](https://web.dev/articles/lcp) · [AWS · 성능에 중요한 경로 찾기](https://docs.aws.amazon.com/wellarchitected/latest/framework/perf05-bp01.html)

## 1. 사용자 증상과 측정 범위를 먼저 정한다

화면이 느리면 실사용자 브라우저의 LCP와 요청 워터폴을 보고, API가 느리면 서버 트레이스와 의존 호출별 시간을 본다. 원문 예시에서 상품 상세 LCP는 실사용자 p75 3.2초이고 목표는 2.5초 이하다. 서버 p95 50ms와 브라우저 p75 3.2초는 측정 지점과 대상이 달라 하나에서 다른 하나를 빼서 해석할 수 없다. [web.dev · LCP](https://web.dev/articles/lcp) · [OpenTelemetry · Traces](https://opentelemetry.io/docs/concepts/signals/traces/)

## 2. 대표 이미지를 늦게 발견하는지 확인한다

느린 방문 한 건에서 LCP 3,200ms를 첫 바이트 대기 250ms, 이미지 요청 시작 전 1,700ms, 다운로드 750ms, 다운로드 후 화면에 그리기까지 500ms로 나눴다. 이 방문은 이미지 요청 전에 JavaScript 실행과 상품 API 응답을 기다렸다. 주소를 초기 HTML에서 알 수 있다면 대표 이미지 태그를 먼저 제공해 브라우저가 다른 작업과 겹쳐 다운로드를 시작하게 한다. 우선순위 조정 후에는 렌더 지연과 다른 리소스의 로딩도 다시 확인한다. [web.dev · LCP의 네 구간](https://web.dev/articles/optimize-lcp) · [web.dev · 이미지 발견 시점과 우선순위](https://web.dev/articles/optimize-lcp)

![가상 방문의 LCP 3.2초 중 이미지 요청 전 지연이 1.7초다. 초기 HTML에 이미지 주소를 넣으면 브라우저가 JavaScript와 API의 완료를 기다리기 전에 이미지를 요청할 수 있다.](image/37_lcp_image_discovery_and_timing.png)

## 3. DB 호출에 걸린 시간은 실행과 대기로 나눠 본다

주문 내역의 느린 요청 한 건에서 약 1초 중 800ms가 DB 호출 구간에 있었다. 계측 범위에 따라 커넥션 획득 대기나 네트워크 왕복이 섞일 수 있으므로 DB 실행 시간과 대기를 따로 확인한다. 많은 행을 스캔하면 실행 계획과 인덱스를 보고, 응답에 쓰지 않는 데이터가 많으면 필요한 열만 조회하고 페이지를 나눈다. 락이나 풀 대기가 길다면 오래 점유하는 작업과 동시 요청을 먼저 확인한다. 반복 읽기가 드문 사용자별 내역은 캐시 적중률을 확인한 뒤 캐시를 검토한다. [OpenTelemetry · Traces](https://opentelemetry.io/docs/concepts/signals/traces/) · [OpenTelemetry · DB 클라이언트 지표](https://opentelemetry.io/docs/specs/semconv/db/database-metrics/) · [AWS · 쿼리 성능 개선](https://docs.aws.amazon.com/wellarchitected/latest/framework/perf03-bp04.html) · [Microsoft · 캐시 적용 조건](https://learn.microsoft.com/en-us/azure/architecture/patterns/cache-aside)

## 4. CPU에 여유가 있어도 외부 호출이 스레드를 점유할 수 있다

추천 서비스를 동기로 기다리는 요청이 스레드 하나를 평균 2초 점유하고 처리 스레드가 200개라면, 스레드 기준 처리 상한은 약 100건/초다. 600건/초가 들어오는 행사에서는 대기와 시간 초과를 확인한다. 추천 서비스가 포화라면 먼저 추천 호출에 시간과 동시 요청 수의 상한을 두거나, 상품 정보가 먼저 표시되도록 추천을 별도 경로로 옮긴다. 추천 실패를 허용할 수 있다면 기본 추천으로 대체할 수 있다. [Google SRE · 연쇄 장애 대응](https://sre.google/sre-book/addressing-cascading-failures/) · [Google SRE · 운영 모니터링](https://sre.google/sre-book/monitoring-distributed-systems/)

## 5. 개선 효과를 사용자 지표에서 다시 확인한다

상품 API의 50ms를 25ms로 줄여도 해당 처리 시간이 모두 순차 경로에 있을 때 줄일 수 있는 시간은 최대 25ms다. 같은 예에서 이미지 요청 전 지연을 1,700ms에서 300ms로 줄이는 안의 구간 단축량은 1,400ms다. 작업이 겹치거나 렌더 지연이 늘면 화면의 개선 폭은 달라진다. 초기 HTML에 이미지를 넣는 변경을 먼저 검증하고 비슷한 조건에서 실사용자 LCP와 워터폴을 다시 비교한다. [web.dev · LCP의 네 구간](https://web.dev/articles/optimize-lcp) · [AWS · 성능에 중요한 경로 찾기](https://docs.aws.amazon.com/wellarchitected/latest/framework/perf05-bp01.html)
