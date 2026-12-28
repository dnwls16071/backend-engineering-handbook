# Google SRE의 과부하 제어와 요청 우선순위

Google SRE는 전체 트래픽을 고르게 배치하면서 각 서버 태스크에도 과부하 방어를 둔다. 고객별 한도로 자원 사용을 나누고, 중요도가 낮은 요청부터 줄이며, 클라이언트에서 유입과 재시도를
조절한다.

## 1. QPS와 함께 요청이 쓰는 자원을 잰다

같은 QPS라도 요청 종류와 데이터에 따라 CPU·메모리 비용이 달라진다. Google 사례는 고객별 제한을 CPU 사용량처럼 부하와 연결되는 단위로 합의하고, 전체 사용량을 집계해 각 태스크의 한도에 반영한다.
한도 합계를 보유 용량보다 크게 두는 방식은 여러 고객이 동시에 최대치를 쓰지 않는다는 가정이
필요하다.

## 2. 클라이언트에서 수락률에 맞춰 유입을 줄인다

Google의 적응형 스로틀링은 최근 2분간 애플리케이션이 시도한 요청과 백엔드가 수락한 요청을 센다. 다음 요청을 로컬에서 거절할 확률은 max(0, (시도 − K × 수락) ÷ (시도 + 1))이다. K가 작으면
거절 처리 비용을 줄이는 대신 백엔드 회복을 늦게 알아차릴 수 있다. 당시 사례에서는 K = 2를 선호했고, 요청이 드문 클라이언트는 관측 표본이 부족할 수 있다고
설명한다.

## 3. 중요도를 호출 체인에 전파하고 태스크별로 판단한다

요청은 CRITICAL_PLUS, CRITICAL, SHEDDABLE_PLUS, SHEDDABLE 네 등급으로 나뉜다. 하위 RPC가 기본적으로 상위 요청의 등급을 물려받으므로 어느 계층에서 포화돼도 같은 기준을
적용할 수 있다. 태스크는 CPU와 필요시 메모리, 실행 중이거나 실행 대기 중인 스레드 수를 평활화한 executor load average를 활용해 낮은 중요도부터
거절한다.

![RPC 클라이언트는 등급별 시도와 수락을 집계하고 일부 요청을 전송 전에 거절한다. 백엔드는 로컬 포화와 요청 등급을 확인하며, 하위 호출에는 같은 등급을 기본으로 전달한다.](image/33_adaptive_throttling_and_criticality.png)

## 4. 재시도는 여유가 있을 때 한 계층에서만 한다

소수 태스크만 과부하라면 여유 있는 다른 태스크에서 재시도할 수 있다. 과부하가 넓게 퍼졌다면 재시도 금지 오류를 상위로 전파한다. 당시 사례는 원 시도를 포함해 요청당 최대 3회, 클라이언트 전체의 재시도 비율은
10% 미만을 적용했다. 깊은 호출 체인에서는 거절한 계층 바로 위에서만
재시도한다.

## 5. 연결 자체가 만드는 부하를 분리한다

대규모 배치가 동시에 시작되면 연결 유지와 헬스 체크만으로도 백엔드 자원을 쓸 수 있다. 사례에서는 배치 클라이언트가 별도 프록시를 경유하도록 해 백엔드 연결 수와 배치의 순간 부하를 줄인다. 요청 건수에 더해 연결
수와 연결 관리 비용을 관측해야 이 병목이 보인다.

> [!NOTE]
> **공식 문서** [Google SRE · Handling Overload](https://sre.google/sre-book/handling-overload/) · [Google SRE · 용량과 고객별 한도](https://sre.google/sre-book/handling-overload/) · [Google SRE · Client-Side Throttling](https://sre.google/sre-book/handling-overload/) · [Google SRE · 중요도와 포화 신호](https://sre.google/sre-book/handling-overload/) · [Google SRE · 오류와 재시도 예산](https://sre.google/sre-book/handling-overload/) · [Google SRE · Load from Connections](https://sre.google/sre-book/handling-overload/)
