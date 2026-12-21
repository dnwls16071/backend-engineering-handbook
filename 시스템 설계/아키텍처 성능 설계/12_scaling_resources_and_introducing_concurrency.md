# 서버를 키울까, 동시에 처리할까

요청량과 건당 처리 비용을 조절한 뒤에도 성능 목표에 미달하면 자원이 어디에서 부족한지, 독립적인 작업이 어디에서 차례로 대기하는지 확인한다. 자원 증설은 병목 자원의 처리 여유를 늘리고, 동시성 도입은 독립적인
작업의 실행과 대기를
겹친다. [자원 관리 전술](https://ptgmedia.pearsoncmg.com/images/9780138108021/samplepages/9780138108021_Sample.pdf#page=29)

## 1. 자원 지표와 트레이스로 전술을 고른다

| 관측한 증상                                     | 먼저 확인할 것                                          | 검토할 전술                  |
|-------------------------------------------------|---------------------------------------------------------|------------------------------|
| CPU가 포화되고 실행할 작업이 밀린다.            | 코어별 사용률과 실행 대기, 워커의 동시 실행 한도        | 처리기 사양이나 코어 수 증설 |
| 메모리가 부족해 스왑에서 읽고 쓰는 작업이 잦다. | 메모리 압박과 스왑 입출력                               | 메모리 증설                  |
| 저장소나 네트워크가 처리량 한도에 닿는다.       | 스토리지 I/O 대기와 IOPS, 네트워크 사용량과 대역폭      | 병목 장치의 I/O 용량 확충    |
| 독립적인 작업이나 외부 응답을 차례로 기다린다.  | 선행 결과가 필요한지와 외부 호출이 지연에 차지하는 비중 | 동시성 도입                  |
| 앱 CPU는 여유롭고 DB 호출이 오래 걸린다.        | DB 자원과 질의 실행, I/O 및 연결 획득 대기              | DB 쪽 병목부터 진단          |

사용률과 대기 지표를 같은 구간에서 비교하고, 트레이스로 지연이 늘어난 구간을 좁힌 뒤 변경 대상을
고른다. [Brendan Gregg · USE Method](https://www.brendangregg.com/usemethod.html)

## 2. 인코딩 워커의 CPU와 동시 실행 수를 늘린다

가상의 동영상 서비스는 업로드 API가 접수 응답을 보내고, 워커가 큐의 인코딩 작업을 끝낸다. 성능 목표는 피크 부하 시험에서 작업의 접수부터 인코딩 완료까지 p95 3분 이하다. 업로드의 HTTP 응답 시간은
접수 응답까지 별도로
잰다.

CPU 포화가 적체의 원인으로 확인되어 워커의 사양을 2 vCPU에서 4 vCPU로 수직 증설하고, 추가 코어를 활용하도록 동시 실행 수를 2개에서 4개로 조정한다. 같은 기능의 워커를 여러 인스턴스에 두고 작업을
나누는 방식은 연산 사본 유지 전술에
해당한다. [자원 증설과 연산 사본 유지](https://ptgmedia.pearsoncmg.com/images/9780138108021/samplepages/9780138108021_Sample.pdf#page=29)

| 시간당 80건을 넣은 가상 시험 | 적용 전   | 적용 후  |
|------------------------------|-----------|----------|
| 피크 CPU 사용률              | 92%       | 65%      |
| 인코딩 대기열                | 계속 증가 | 안정     |
| 접수부터 완료까지 p95        | 9분       | 2분 40초 |
| 월 비용 추정                 | 기준      | 약 1.8배 |

별도 용량 시험에서 충분한 작업을 공급했을 때 최대 처리량이 시간당 60건에서 120건으로 늘었다고 가정한다. 적용 전에는 시간당 80건의 유입이 최대 처리량을 넘었고, 유실이나 거절이 없는 동안 대기열이 쌓였다.
이 사례는 CPU와 실행 슬롯을 함께 늘린 결과다. 코어를 활용할 수 있는 작업 수와 DB·디스크 같은 다음 병목에 따라 실제 증설 효과는
달라진다.

대표 작업에서는 대기가 약 7분에서 40초로 줄고 인코딩 자체는 약 2분이라고 가정한다. 이 분해는 단일 작업의 예시다. 목표에 사용하는 p95는 각 작업의 접수부터 완료까지의 시간을 직접
집계한다.

## 3. 독립적인 가격 조회의 대기를 겹친다

가상의 여행 가격 비교 API는 서로 독립적인 A·B·C사에 가격을 요청한다. 한 요청의 외부 응답 시간이 각각 0.4초, 0.6초, 0.5초이고 결과 취합이 0.1초라고 가정한다.

| 호출 방식 | 외부 조회 구간                                                 | 취합을 포함한 단일 요청 |
|-----------|----------------------------------------------------------------|-------------------------|
| 순차 호출 | 0.4 + 0.6 + 0.5 = 1.5초                                        | 약 1.6초                |
| 동시 호출 | 세 조회를 함께 시작하고 가장 늦은 B사의 응답까지 약 0.6초 대기 | 약 0.7초                |

이 계산은 동시에 시작할 수 있고 세 응답을 모두 기다리며 추가 오버헤드가 작다는 가정에 따른다. 실제 시험에서는 서버 측 p95와 p99를 집계하고, 각 외부 서비스의 꼬리 지연이 전체 응답에 미치는 영향을
확인한다. [Dean·Barroso · The Tail at Scale 원문](https://barroso.org/publications/TheTailAtScale.pdf)

![가상 가격 비교 요청에서 0.4초, 0.6초, 0.5초 조회를 순차 실행하면 결과 합치기까지 1.6초다. 세 조회를 동시에 시작하면 가장 늦은 0.6초 응답 뒤 결과를 합쳐 0.7초에 끝난다.](image/12_sequential_and_concurrent_price_lookups.png)

동시성은 여러 작업의 진행이 시간상 겹치도록 구성하는 방식이다. 한 코어에서도 외부 I/O를 기다리는 사이 다른 호출을 시작할 수 있다. 병렬성은 여러 실행 자원에서 작업이 같은 시각에 실제로 실행되는 특성이다.
CPU 중심 작업을 병렬화해 경과 시간을 줄이려면 코어 여유와 작업을 병렬로 실행할 수 있는 구조가 함께
필요하다.

## 4. 부분 실패에 대한 응답과 동시 호출 상한을 정한다

세 곳 중 하나가 타임아웃되면 성공한 가격만 보여 줄지, 기존 가격으로 대체할지, 오류로 처리할지 정한다. 이 예시는 성공한 곳의 가격만 반환한다. 전체 요청의 시간 예산에 맞춰 외부 호출별 타임아웃과 결과 취합에
쓸 시간을
정한다.

Java 21에서는 HttpClient.sendAsync로 각 호출을 시작하고 CompletableFuture.allOf로 완료 시점을 모을 수 있다. allOf는 모든 입력이 끝났을 때 완료하며, 입력 중 하나라도
예외로 끝나면 반환된 Future도 예외로 완료한다. 부분 응답을 쓰려면 각 호출의 예외·타임아웃과 HTTP 상태를 개별적으로 판단한 뒤 성공 결과를
모은다.

재시도가 없으면 검색 한 건당 외부 호출은 두 방식 모두 3건이다. 이 사례에서 한 검색이 동시에 진행하는 외부 호출은 최대 1건에서 3건으로 늘어난다. 피크 구간에 외부 서비스로 호출이 몰릴 수 있으므로 서비스별로
진행 중인 호출 수에 상한을 두고, 연결 사용량과 외부 오류·타임아웃을
관측한다.

## 5. 같은 부하에서 지연 목표와 추가 비용을 판정한다

| 가상 사례        | 목표와 결과                                        | 함께 볼 항목                                                       |
|------------------|----------------------------------------------------|--------------------------------------------------------------------|
| 인코딩 워커 증설 | 접수부터 완료까지 p95 3분 이하. 적용 후 2분 40초   | 대기열과 병목 자원 사용률, 월 비용, 별도 시험에서의 최대 처리량    |
| 가격 조회 동시화 | 서버 측 p95 1초 이하. 적용 전 1.8초, 적용 후 0.8초 | 서버 측 p99, 서비스별 동시 호출 수, 오류·타임아웃과 부분 응답 비율 |

입력량과 데이터 조건, 측정 시작점과 끝점을 맞춰 전후를 비교한다. 자원 증설은 추가 용량과 비용을, 동시성 도입은 줄어든 대기와 하위 서비스 부하를 함께
확인한다.

> **공식
> 문서** [OpenTelemetry · 트레이스](https://opentelemetry.io/docs/concepts/signals/traces/) · [Microsoft · 비동기 요청과 응답](https://learn.microsoft.com/en-us/azure/architecture/patterns/asynchronous-request-reply) · [Microsoft · 큐를 이용한 부하 평준화](https://learn.microsoft.com/en-us/azure/architecture/patterns/queue-based-load-leveling) · [Google Cloud · 부하 테스트와 용량 계획](https://docs.cloud.google.com/load-balancing/docs/backend-service-load-testing#capacity-planning-versus-overload-testing) · [Google SRE · 지연 분포 집계](https://sre.google/sre-book/service-level-objectives/#aggregation) · [Rob Pike · 동시성과 병렬성](https://go.dev/talks/2012/waza.slide) · [Google SRE · 과부하 시 응답 품질 조정](https://sre.google/sre-book/addressing-cascading-failures/#load-shedding-and-graceful-degradation) · [Google SRE · 마감 시각](https://sre.google/sre-book/addressing-cascading-failures/#latency-and-deadlines) · [Java 21 · HttpClient](https://docs.oracle.com/en/java/javase/21/docs/api/java.net.http/java/net/http/HttpClient.html) · [Java 21 · CompletableFuture](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/CompletableFuture.html) · [Google SRE · 포화와 과부하 대응](https://sre.google/sre-book/addressing-cascading-failures/#load-shedding-and-graceful-degradation) · [Google Cloud · 백엔드 부하 테스트](https://docs.cloud.google.com/load-balancing/docs/backend-service-load-testing#capacity-planning-versus-overload-testing)
