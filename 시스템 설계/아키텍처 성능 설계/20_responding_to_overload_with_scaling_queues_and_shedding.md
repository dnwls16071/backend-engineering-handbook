# 과부하가 오면 늘릴까, 기다릴까, 거절할까

과부하 대응은 처리 용량을 확보하고, 지연을 허용한 작업을 대기시키고, 감당하기 어려운 요청을 빠르게 거절하는 방식으로 나눠 볼 수 있다. 먼저 어느 자원이 포화됐는지와 요청별 대기 허용 시간을 확인한다. 캐시나
연산 개선으로 원본에 도달하는 부하와 요청당 비용을 줄이는 방법도 함께 쓸 수
있다. [Microsoft · 수평 확장 설계](https://learn.microsoft.com/en-us/azure/architecture/guide/design-principles/scale-out) · [Microsoft · 큐 기반 부하 평준화](https://learn.microsoft.com/en-us/azure/architecture/patterns/queue-based-load-leveling) · [Google SRE · 연쇄 장애와 과부하 시험](https://sre.google/sre-book/addressing-cascading-failures/)

## 1. 부하가 늘어나는 시간과 대기 허용 범위로 전략을 고른다

| 전략                | 먼저 검토할 상황                                    | 적용 조건과 비용                                                                                                                                                                                                                                                                                                                                               |
|---------------------|-----------------------------------------------------|----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| 확장                | 지속적으로 처리 용량이 부족하다.                    | 실제 병목이 된 자원을 늘리고 하위 서비스에 여유가 있는지 확인한다. 새 인스턴스가 준비되는 동안에는 기존 용량으로 버텨야 한다. [Microsoft · 수평 확장 설계](https://learn.microsoft.com/en-us/azure/architecture/guide/design-principles/scale-out) · [Microsoft · 자동 확장](https://learn.microsoft.com/en-us/azure/architecture/best-practices/auto-scaling) |
| 큐 기반 부하 평준화 | 유입이 잠깐 급증하고 일을 늦춰도 된다.              | 처리율을 제한하고 큐 상한과 완료 시간 목표를 정한다. 유입이 처리율을 계속 넘으면 적체가 쌓인다. [Microsoft · 큐 기반 부하 평준화](https://learn.microsoft.com/en-us/azure/architecture/patterns/queue-based-load-leveling)                                                                                                                                     |
| 부하 차단           | 더 받으면 수락한 요청까지 제때 완료하기 어려워진다. | 먼저 거절할 요청을 정하고 수락한 요청의 지연과 전체 거절률을 함께 관측한다. [Amazon Builders’ Library · 부하 차단과 Goodput](https://aws.amazon.com/builders-library/using-load-shedding-to-avoid-overload/)                                                                                                                                                   |

## 2. 증설이 효과를 내는 조건을 확인한다

수직 확장은 기존 서버의 CPU·메모리 같은 자원을 늘리고, 수평 확장은 같은 역할을 하는 인스턴스에 요청을 분산한다. 앱 서버를 추가해도 공유 DB가 포화 상태라면 전체 처리량은 비례해 늘지 않는다. 자동 확장은
감지부터 인스턴스 준비·등록까지 걸리는 시간을 재고, 그동안 들어오는 요청을 어떻게 처리할지
정한다. [Microsoft · 수평 확장 설계](https://learn.microsoft.com/en-us/azure/architecture/guide/design-principles/scale-out) · [Microsoft · 공유 자원 경합](https://learn.microsoft.com/en-us/azure/architecture/guide/design-principles/minimize-coordination) · [Microsoft · 자동 확장](https://learn.microsoft.com/en-us/azure/architecture/best-practices/auto-scaling)

## 3. 작업을 대기시키는 지점과 거절 순서를 정한다

영상 업로드에서는 원본과 작업 접수를 마친 뒤 먼저 응답하고, 인코딩은 큐에서 감당할 속도로 처리할 수 있다. 예매에서는 입장 전 사용자 대기열에서 일정 인원씩 서비스로 들여보낼 수 있다. 앞의 경우는 작업의 완료가
늦어지고, 뒤의 경우는 사용자가 기능에 접근하기 전
대기한다. [Microsoft · 큐 기반 부하 평준화](https://learn.microsoft.com/en-us/azure/architecture/patterns/queue-based-load-leveling) · [AWS · 가상 사용자 대기열 사례](https://aws.amazon.com/blogs/compute/introducing-aws-virtual-waiting-room/)

중요도는 응답 시간 요구와 따로 정한다. Google의 사례에서는 CRITICAL_PLUS, CRITICAL, SHEDDABLE_PLUS, SHEDDABLE 순으로 보호 수준을 낮춘다. 검색어 자동완성처럼 응답이
빨라야 해도 과부하 때 잠시 생략 가능한 요청이
있다. [Google SRE · 과부하와 요청 중요도](https://sre.google/sre-book/handling-overload/) · [Amazon Builders’ Library · 부하 차단과 Goodput](https://aws.amazon.com/builders-library/using-load-shedding-to-avoid-overload/)

## 4. 요청 경로에 세 전략을 함께 적용한다

앞단에서 감당하기 어려운 초과 요청을 빠르게 거절하고, 수락한 요청은 여러 API 인스턴스에 분산할 수 있다. 지연이 허용되는 일은 작업 큐에 등록하고, 워커는 DB나 저장소가 감당할 수 있는 처리율로 소비한다.
부하 시험에서는 피크 지연, 거절률, 큐의 최대 대기 시간을 각각
확인한다. [Microsoft · 수평 확장 설계](https://learn.microsoft.com/en-us/azure/architecture/guide/design-principles/scale-out) · [Microsoft · 큐 기반 부하 평준화](https://learn.microsoft.com/en-us/azure/architecture/patterns/queue-based-load-leveling) · [Amazon Builders’ Library · 부하 차단과 Goodput](https://aws.amazon.com/builders-library/using-load-shedding-to-avoid-overload/)

![과부하 대응을 조합한 예. 수락 제어가 초과 요청을 거절하며, 수락한 요청을 여러 API 인스턴스에 분산한다. 즉시 처리할 요청은 동기 경로로, 지연이 허용되는 작업은 큐와 처리율을 제한한 워커 경로로 보낸다.](image/20_overload_controls_on_the_request_path.png)
