# 재고 서비스의 과부하에서 어떤 요청을 먼저 거절할까

부하 차단(Load Shedding)은 과부하에 가까워질 때 새 요청 일부를 빠르게 거절해 수락한 요청이 기한 안에 끝날 가능성을 높이는 수락 제어다. 보호할 요청의 Goodput, 즉 정해진 시간 안에 오류 없이 완료된 처리량을 기준으로 효과를 판단한다. [Amazon Builders’ Library · 부하 차단과 Goodput](https://aws.amazon.com/builders-library/using-load-shedding-to-avoid-overload/) · [Google SRE · 과부하와 요청 중요도](https://sre.google/sre-book/handling-overload/)

## 1. 공유 자원에서 과부하가 번지는 경로를 찾는다

가상 쇼핑몰의 상품 서비스와 주문 서비스는 같은 재고 서비스를 호출한다. 행사 때 상품 화면의 재고 조회가 처리 스레드와 DB 연결을 점유하면 주문의 재고 확보도 기다린다. 대기가 길어져 클라이언트가 타임아웃하고 재시도하면 유입이 다시 늘 수 있다. 취소가 서버까지 전해지지 않으면 이미 포기한 요청에도 자원을 쓸 수 있다. [Google SRE · 연쇄 장애와 과부하 시험](https://sre.google/sre-book/addressing-cascading-failures/) · [Amazon Builders’ Library · 부하 차단과 Goodput](https://aws.amazon.com/builders-library/using-load-shedding-to-avoid-overload/)

## 2. 지킬 자원과 거절할 순서를 함께 정한다

동시 처리 수, 큐 대기 시간, 응답 지연과 CPU·메모리·DB 연결 사용률을 확인한다. 가벼운 조회와 무거운 작업이 섞이면 같은 초당 요청 수에서도 필요한 자원이 다르다. 가장 먼저 포화되는 자원에 맞춰 부하 시험으로 차단 시작 기준을 정하고, 해제 기준을 따로 두어 잦은 전환을 줄인다. [Google SRE · 과부하와 요청 중요도](https://sre.google/sre-book/handling-overload/) · [Microsoft · 부하 제한](https://learn.microsoft.com/en-us/azure/architecture/patterns/throttling) · [Amazon Builders’ Library · 부하 차단과 Goodput](https://aws.amazon.com/builders-library/using-load-shedding-to-avoid-overload/)

예시에서는 주문 재고 확보에 처리 슬롯을 남기고, 장바구니·주문서의 조회는 남는 용량에서 처리한다. 상품 화면의 수량 표시부터 거절하고, 재고 통계 같은 배치는 늦춘다. 주문 보호에 필요한 자원이 DB 연결이나 스레드라면 그 자원도 실제로 배정해야 한다. [Google SRE · 과부하와 요청 중요도](https://sre.google/sre-book/handling-overload/) · [Microsoft · 자원 격리](https://learn.microsoft.com/en-us/azure/architecture/patterns/bulkhead)

![가상 재고 서비스의 입구에서 주문의 재고 확보는 별도 슬롯으로 보낸다. 상품 화면의 수량 조회는 여유가 있으면 일반 슬롯에 수락하고, 과부하 때는 새 수량 표시 요청부터 503으로 거절한다.](image/24_inventory_admission_and_reserved_capacity.png)

헬스 체크는 일반 요청의 차단 정책과 구분해 관리한다. 차단이 필요한 서버는 처리 가능 여부를 정확히 알려야 하며, 일시적 거절만으로 정상 서버가 연쇄 퇴출되지 않는지 확인한다. 이미 처리 중인 재고 확보는 완료하도록 두고, 결과를 받지 못해 재시도해도 같은 주문의 재고가 두 번 차감되지 않도록 한다. [Amazon Builders’ Library · 헬스 체크와 안전한 제외](https://aws.amazon.com/builders-library/implementing-health-checks/) · [Google SRE · 연쇄 장애와 과부하 시험](https://sre.google/sre-book/addressing-cascading-failures/) · [RFC 9110 · 멱등성과 재시도](https://www.rfc-editor.org/rfc/rfc9110.html#section-9.2.2)

## 3. 거절 지점과 복구 계약을 정한다

클라이언트는 관측한 오류를 바탕으로 호출을 줄일 수 있다. 게이트웨이는 호출자·경로별 요청량을 일찍 제한하고, 재고 서비스 입구는 자체 대기열과 동시 처리 수를 보고 요청의 중요도에 따라 판단한다. 수량 표시를 받지 못한 상품 화면은 수량을 생략하는 축소 응답을 낼 수 있다. [Google SRE · 과부하와 요청 중요도](https://sre.google/sre-book/handling-overload/) · [Amazon Builders’ Library · 부하 차단과 Goodput](https://aws.amazon.com/builders-library/using-load-shedding-to-avoid-overload/)

호출자에게 적용한 요청량 한도를 넘으면 429, 서비스가 일시적 과부하로 처리할 수 없으면 503을 쓸 수 있다. 필요하면 Retry-After로 다시 보낼 시점을 안내한다. 재시도가 안전한 요청에만 지수 백오프와 지터, 횟수와 전체 재시도 예산을 적용한다. [RFC 6585 · 429 Too Many Requests](https://www.rfc-editor.org/rfc/rfc6585.html#section-4) · [RFC 9110 · 503과 Retry-After](https://www.rfc-editor.org/rfc/rfc9110.html#section-15.6.4) · [Google SRE · 연쇄 장애와 과부하 시험](https://sre.google/sre-book/addressing-cascading-failures/) · [RFC 9110 · 멱등성과 재시도](https://www.rfc-editor.org/rfc/rfc9110.html#section-9.2.2)

API Gateway의 HTTP API 요청률·버스트 한도는 앞단의 제한 예다. Envoy Adaptive Concurrency는 응답 지연 표본으로 클러스터에 보내는 동시 요청 수를 조정한다. Envoy Overload Manager는 프록시 자체의 메모리 등 자원 압박을 기준으로 보호 동작을 실행한다. [AWS · API Gateway HTTP API 제한](https://docs.aws.amazon.com/apigateway/latest/developerguide/http-api-throttling.html) · [Envoy · Adaptive Concurrency](https://www.envoyproxy.io/docs/envoy/latest/configuration/http/http_filters/adaptive_concurrency_filter) · [Envoy · Overload Manager](https://www.envoyproxy.io/docs/envoy/latest/intro/arch_overview/operations/overload_manager)

## 4. 이웃 제어 방식과 함께 사용한다

정해 둔 요청률을 제한하는 Rate Limiting, 생산자에게 전송을 줄이라고 알리는 백프레셔, 소비 속도를 조절하는 대기열은 부하 차단과 함께 적용할 수 있다. 서킷 브레이커는 호출하는 쪽에서 실패가 계속되는 의존 서비스 호출을 잠시 끊는다. 기능 축소는 수락한 요청에서 일부 작업을 줄이는 방식이며, 넓은 의미의 Throttling은 여러 제한 방식을 포함한다. [Microsoft · 큐 기반 부하 평준화](https://learn.microsoft.com/en-us/azure/architecture/patterns/queue-based-load-leveling) · [Amazon Builders’ Library · 큐 적체와 복구](https://aws.amazon.com/builders-library/avoiding-insurmountable-queue-backlogs/) · [Microsoft · 부하 제한](https://learn.microsoft.com/en-us/azure/architecture/patterns/throttling) · [Microsoft · 서킷 브레이커](https://learn.microsoft.com/en-us/azure/architecture/patterns/circuit-breaker) · [Google SRE · 연쇄 장애와 과부하 시험](https://sre.google/sre-book/addressing-cascading-failures/)

## 5. 처리 한계를 넘겨 Goodput과 불필요한 거절을 본다

목표 Goodput은 수락한 요청의 p95·p99, 수락 후 시간 초과, 거절률과 함께 본다. 클라이언트 관점의 성공률은 거절도 실패로 포함한다. 거절 응답은 빠를 수 있으므로 수락한 요청의 지연 분포는 따로 본다. 그래프가 보여 주는 것은 한계 부근에서 Goodput을 유지하려는 목표 형태다. [Amazon Builders’ Library · 부하 차단과 Goodput](https://aws.amazon.com/builders-library/using-load-shedding-to-avoid-overload/) · [Google SRE · 연쇄 장애와 과부하 시험](https://sre.google/sre-book/addressing-cascading-failures/) · [Google SRE · 지연 집계와 측정 범위](https://sre.google/sre-book/service-level-objectives/#aggregation)

![개념 그래프에서 제공 부하가 처리 한계를 넘으면 차단 없이 적체와 시간 초과가 늘어 Goodput이 떨어진다. 일부를 빠르게 거절하는 예에서는 제때 성공한 처리량이 한계 부근에서 유지된다. 실제 성능은 부하 시험으로 확인한다.](image/24_goodput_with_and_without_load_shedding.png)

부하를 서서히 올리는 시험과 갑작스러운 피크를 모두 실행해 핵심 요청의 목표와 과도한 거절 여부를 확인한다. 차단과 자동 확장이 같은 CPU 신호만 보면 차단 때문에 CPU가 낮아져 확장이 지연될 수 있다. 거절 건수와 당시 자원 상태를 함께 기록하고, 평소 드문 거절 경로도 시험한다. [Amazon Builders’ Library · 부하 차단과 Goodput](https://aws.amazon.com/builders-library/using-load-shedding-to-avoid-overload/) · [Google SRE · 연쇄 장애와 과부하 시험](https://sre.google/sre-book/addressing-cascading-failures/) · [Microsoft · 자동 확장](https://learn.microsoft.com/en-us/azure/architecture/best-practices/auto-scaling)
