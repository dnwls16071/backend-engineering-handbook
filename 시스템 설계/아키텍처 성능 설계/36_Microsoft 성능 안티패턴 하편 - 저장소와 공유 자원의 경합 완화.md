# Microsoft 성능 안티패턴 하편 — 저장소와 공유 자원의 경합을 어떻게 줄일까

하편은 서로 다른 저장 작업의 경합, 반복 조회, 테넌트 간 간섭, 재시도 폭주, 동기 I/O 대기 다섯 가지를 다룬다. 저장소와 호출 지표를 같은 시간대에 비교해 어디에 부하가 몰리는지 확인하고, 변경 후에는 새로
생긴 큐 대기나 의존성 비용도 측정한다.

## 1. Monolithic Persistence · 서로 다른 저장 부하의 경합을 분리한다

주문 트랜잭션과 대량 진단 로그가 한 DB의 I/O를 공유하면 로그 피크가 주문 성능에 영향을 줄 수 있다. 작업 종류별 I/O, 지연, 저장량을 비교해 경합을 먼저 확인한다. 별도 저장소가 필요하다면 트랜잭션
경계와 운영 비용도 검토한다. Microsoft의 예제에서는 로그 분리 뒤 처리량 정점이 초당 약 500건
높아졌다.

## 2. No Caching · 반복 조회가 원본을 얼마나 쓰는지 확인한다

쿼리별 호출 횟수와 반환 데이터의 재사용 빈도를 보면 캐시 후보를 찾을 수 있다. 캐시 어사이드는 캐시 미스에서 원본을 읽고 결과를 채운다. 적용 후에는 적중률과 원본 QPS에 더해 갱신 뒤 오래된 값을 보는 시간,
동시 만료 때의 원본 부하를
확인한다.

## 3. Noisy Neighbor · 공유 자원 부하를 테넌트별로 본다

특정 테넌트의 피크와 다른 테넌트의 지연이 겹치면 CPU·I/O·처리량을 테넌트별로 나눠 본다. 공유를 유지하는 환경에서는 테넌트별 할당량이나 요청 제한으로 다른 고객의 몫을 보호할 수 있다. 간섭이 특히 민감한
워크로드는 격리된 자원 비용과 필요한 성능 보장을
비교한다.

## 4. Retry Storm · 실패 상태에서 재시도가 만드는 유입을 줄인다

서버가 포화된 동안 다수의 클라이언트가 즉시 재시도하면 장애가 길어질 수 있다. 트레이스와 접근 로그에서 원 요청과 재시도 시도 수를 구분한다. 일시적 오류에만 재시도를 허용하고 횟수와 간격을 제한한다. 지수
백오프에 지터를 더하고, 서버가 알려 준 대기 시간이 있으면 따르며, 필요하면 회로 차단과 게이트웨이 제한을 함께
쓴다.

## 5. Synchronous I/O · 대기 중인 스레드 때문에 처리량이 막히는지 본다

DB나 파일 응답을 기다리는 요청이 스레드를 점유하면 CPU에 여유가 있어도 요청 큐는 길어질 수 있다. 큐 길이와 스레드 상태를 확인하고, I/O 경로가 실제 비동기 API를 쓰도록 바꿔 대기 중에 스레드를
돌려준다. 변경 후에는 요청 큐와 처리량에 더해 하위 자원의 동시 요청 수도
확인한다.

![워커가 하나인 예에서 동기 I/O는 요청 A가 스레드를 점유해 요청 B가 큐에서 기다린다. 비동기 I/O는 A가 I/O를 기다리는 동안 스레드를 반환하므로 B를 처리할 수 있다.](image/36_synchronous_and_asynchronous_io_threads.png)

> **공식
>
> 문서** [Microsoft · 성능 테스트와 안티패턴](https://learn.microsoft.com/en-us/azure/architecture/antipatterns/) · [Microsoft · Monolithic Persistence](https://learn.microsoft.com/en-us/azure/architecture/antipatterns/monolithic-persistence/) · [Microsoft · No Caching](https://learn.microsoft.com/en-us/azure/architecture/antipatterns/no-caching/) · [Microsoft · Cache-Aside](https://learn.microsoft.com/en-us/azure/architecture/patterns/cache-aside) · [Microsoft · Noisy Neighbor](https://learn.microsoft.com/en-us/azure/architecture/antipatterns/noisy-neighbor/noisy-neighbor) · [Microsoft · Retry Storm](https://learn.microsoft.com/en-us/azure/architecture/antipatterns/retry-storm/) · [Google SRE · 재시도 증폭 방어](https://sre.google/sre-book/addressing-cascading-failures/) · [Microsoft · Synchronous I/O](https://learn.microsoft.com/en-us/azure/architecture/antipatterns/synchronous-io/)
