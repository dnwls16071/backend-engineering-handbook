# 요청이 폭주할 때 무엇을 먼저 처리해야 할까

과부하가 발생하면 어떤 요청을 받아들일지, 백그라운드 작업을 얼마나 빠르게 처리할지, 어느 작업에 자원을 먼저 배정할지 정한다. 세 전술은 중요한 작업의 대기를 줄이는 데 쓰이며, 거절률과 늦어진 작업까지 함께
측정해야 효과를 판단할 수
있다. [자원 수요 통제 전술](https://ptgmedia.pearsoncmg.com/images/9780138108021/samplepages/9780138108021_Sample.pdf#page=29)

## 1. 병목에 맞춰 통제 지점을 고른다

| 증상                                                    | 먼저 검토할 전술     | 조절하는 대상               |
|---------------------------------------------------------|----------------------|-----------------------------|
| 일부 클라이언트의 요청이 몰려 상품 조회가 느려진다.     | 작업 요청 관리       | 입구에서 수락하는 요청량    |
| 이미지 변환이 공유 CPU를 많이 써 업로드 API도 느려진다. | 이벤트 응답 제한     | 수락한 변환 이벤트의 처리율 |
| 마케팅 알림이 쌓여 인증번호 발송이 지연된다.            | 이벤트 우선순위 부여 | 공유 자원을 배정하는 순서   |

## 2. 작업 요청 관리로 입구에서 수락량을 조절한다

게이트웨이에서 클라이언트나 API 키 단위로 요청 한도를 둔다. 가상의 할인 행사에서 초당 4,000건이 유입되면 과도한 자동화 요청부터 제한해 초당 2,500건을 수락하는 상황을 시험할 수 있다. 모든 요청이
필수라면 대표 부하를 수용할 처리 용량과 요청당 처리 비용도 점검한다.

설정된 요청률을 초과한 클라이언트에는 429 Too Many Requests를 반환할 수 있다. 재시도까지 기다릴 시간을 전달하려면 Retry-After를 사용할 수 있다. 수락한 요청의 p95와 함께 전체 거절률,
정상 고객 거절률, 거절 응답 시간을 본다.

재시도가 한꺼번에 몰리면 부하가 다시 커질 수 있다. 재시도할 수 있는 요청에는 대기 간격을 점차 늘리고 무작위 편차를 더하며, 시도 횟수에 상한을
둔다.

| 구현 예                     | 요청 제한 동작                                                                                                                                                                                                                  |
|-----------------------------|---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| Amazon API Gateway REST API | 토큰 버킷의 요청률과 버스트를 설정한다. 제한은 목표값으로 적용되며, 초과 요청은 429를 받을 수 있다. [AWS 공식 문서](https://docs.aws.amazon.com/apigateway/latest/developerguide/api-gateway-request-throttling.html)           |
| NGINX                       | limit_req는 리키 버킷 방식으로 키별 요청 처리율을 제한한다. 거절 응답은 기본 503이며 limit_req_status로 429를 설정할 수 있다. [NGINX 공식 문서](https://nginx.org/en/docs/http/ngx_http_limit_req_module.html#limit_req_status) |

## 3. 요청 한도의 적용 범위와 장애 동작을 정한다

세 서버가 같은 1초 구간에서 각각 최대 100건을 허용하고 요청이 고르게 분산되면 전체에서 300건을 받아들일 수 있다. 전체를 초당 100건으로 제한하려면 전체 한도에 맞춰 서버별 할당량을 배분하거나 제한 상태를
공유한다. Envoy는 프로세스별 로컬 제한과 외부 서비스에 질의하는 전역 제한을 지원한다. 전역 제한 참조 구현은 Redis를
사용한다.

![한 1초 구간에 요청이 고르게 분산되는 가상 예시. 서버 3대가 각각 100건을 허용하면 전체 최대 300건을, 하나의 한도 100건을 공유하면 전체 최대 100건을 허용한다.](image/10_local_and_shared_rate_limits.png)

| 제한 서비스 장애 정책 | 요청에 미치는 영향                                                            |
|-----------------------|-------------------------------------------------------------------------------|
| Fail-open             | 요청을 계속 통과시킨다. 요청을 수락할 수 있지만 과부하 방어가 약해질 수 있다. |
| Fail-closed           | 요청을 거절해 뒤쪽 자원을 보호한다. 정상 요청도 거절될 수 있다.               |

제한 서비스 호출 실패와 한도 초과는 각각 집계한다. 호출에 실패했을 때의 허용·거절 동작도 부하 테스트에
포함한다.

## 4. 이벤트 응답 제한으로 워커의 처리율에 상한을 둔다

업로드 API가 원본을 저장하고 변환 이벤트를 큐에 넣으면, 변환 워커는 따로 정한 속도로 작업한다. 큐는 수락 시점과 처리 시점을 나누고, 워커의 처리 정책은 소비율을 제한한다. 실제 변환 처리율, 대기 건수와
시간, 공유 CPU 사용률을 업로드 API의 p95와 함께
본다.

빈 큐에 변환 이벤트가 5분간 초당 300건 들어오고 워커가 초당 150건을 처리하면, 유실과 거절이 없을 때 45,000건이 밀린다. 이후 유입이 초당 75건으로 줄고 처리율이 유지되면 초당 75건씩 적체가 줄어
약 10분에 해소된다.

나중에 처리해도 되는 작업은 대기시키고, 중복이거나 이미 가치가 없어진 작업은 폐기할 수 있다. 다시 처리해야 하는 작업의 발행이 거부되면 발행 측에 작업을 남기고 재시도 정책을 둔다. 평균 유입률이 지속해서
처리율을 넘으면 유입을 줄이거나 처리 용량을 늘리거나 폐기 정책을
적용한다.

워커 처리율 상한은 소비 쪽의 부하를 조절한다. 소비 측의 처리 여유에 맞춰 발행량까지 조절하려면 생산자에게 제어 신호를 돌려보내는 백프레셔가
필요하다.

## 5. 이벤트 우선순위로 긴급한 작업의 대기를 줄인다

인증번호·보안 경고·결제 실패는 긴급 알림으로, 마케팅·행사 안내는 지연을 허용할 수 있는 일반 알림으로 분류한다. 중요도와 마감 기준을 정해 긴급 알림에 자원을 먼저 배정하고, 전체 처리 용량은 별도로
확인한다.

긴급 큐와 일반 큐를 분리하면 발송 워커가 긴급 큐를 우선 소비하면서 일반 큐에도 최소 처리 몫을 줄 수 있다. 두 큐가 같은 발송 채널이나 워커를 공유하면 그 자원의 할당 정책도 함께 정한다. 우선순위별 p95와
대기 시간을 비교하고, 일반 큐의 처리율과 가장 오래 기다린 작업을 살펴 일반 작업이 계속 밀리는 기아 현상을
확인한다.

RabbitMQ에서 단일 우선순위 큐를 쓰면 브로커는 큐에 남아 있는 메시지의 전달 순서를 조절한다. 소비자가 낮은 순위의 메시지를 미리 받아 미확인 메시지 한도(prefetch)를 채운 경우, 뒤늦게 들어온 긴급
메시지도 자리가 빌 때까지 기다릴 수 있다. 우선순위와 기아 방지 동작은 큐 종류와 버전에 따라
확인한다.

## 6. 보호할 지표와 감수할 영향을 같은 부하에서 판정한다

수락 한도는 요청 유형별 처리 비용을 반영한 부하 테스트에서 잡는다. 워커 처리율은 보호할 API의 지연 목표와 피크 이후 적체 해소 시간을 함께 보고 정한다. 우선순위 배분은 긴급 작업의 목표를 유지하면서 일반
작업도 계속 전진하도록
조정한다.

| 가상 사례           | 보호할 목표                                     | 적용 전후 예시                          | 함께 확인할 영향                               |
|---------------------|-------------------------------------------------|-----------------------------------------|------------------------------------------------|
| 할인 행사 상품 조회 | 수락한 정상 고객 요청의 서버 측 p95 300 ms 이하 | 2.1초 → 290 ms                          | 전체 거절률 약 38%, 정상 고객 거절률 1% 미만   |
| 이미지 업로드       | 피크 중 업로드 API의 서버 측 p95 300 ms 이하    | 1.8초 → 240 ms                          | 변환 완료 지연, 유입 감소 후 적체 해소 약 10분 |
| 긴급 알림           | 발송 채널에 전달되기까지 p95 5초 이하           | 전달에 수 분 걸리던 상황 → 전달 p95 4초 | 캠페인 완료 지연, 일반 알림의 기아 여부        |

적용 전후의 요청 구성과 유입 조건을 맞춰 비교한다. 수락한 요청의 지연이 좋아져도 정상 고객이 거절되거나 일반 작업이 밀리면 해당 지표까지 포함해 목표를 다시
판정한다.

> **공식
> 문서** [Google SRE · 할당량과 과부하 대응](https://sre.google/sre-book/handling-overload/) · [RFC 6585 · 429 응답](https://www.rfc-editor.org/rfc/rfc6585.html#section-4) · [Google SRE · 재시도에 따른 과부하](https://sre.google/sre-book/addressing-cascading-failures/#retries) · [AWS 공식 문서](https://docs.aws.amazon.com/apigateway/latest/developerguide/api-gateway-request-throttling.html) · [NGINX 공식 문서](https://nginx.org/en/docs/http/ngx_http_limit_req_module.html#limit_req_status) · [Envoy · 로컬 제한](https://www.envoyproxy.io/docs/envoy/latest/configuration/http/http_filters/local_rate_limit_filter) · [Envoy · 전역 제한](https://www.envoyproxy.io/docs/envoy/latest/intro/arch_overview/other_features/global_rate_limiting) · [Envoy · 전역 제한 필터의 오류 처리](https://www.envoyproxy.io/docs/envoy/latest/configuration/http/http_filters/rate_limit_filter) · [Microsoft · 큐를 이용한 부하 평준화](https://learn.microsoft.com/en-us/azure/architecture/patterns/queue-based-load-leveling) · [Google SRE · 대기열 관리](https://sre.google/sre-book/addressing-cascading-failures/#queue-management) · [Reactive Streams · 백프레셔](https://www.reactive-streams.org/) · [Google SRE · 요청 중요도](https://sre.google/sre-book/handling-overload/#criticality) · [Microsoft · 우선순위 큐 패턴](https://learn.microsoft.com/en-us/azure/architecture/patterns/priority-queue) · [RabbitMQ · 우선순위와 prefetch](https://www.rabbitmq.com/docs/priority#how-priority-queues-work-with-consumers) · [Google Cloud · 부하 테스트와 용량 계획](https://docs.cloud.google.com/load-balancing/docs/backend-service-load-testing#capacity-planning-versus-overload-testing) · [Google SRE · 지연·트래픽·오류·포화](https://sre.google/sre-book/monitoring-distributed-systems/#the-four-golden-signals)
