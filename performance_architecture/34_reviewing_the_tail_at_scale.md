# The Tail at Scale 논문 리뷰 — 분산 조회의 꼬리 지연을 어떻게 줄일까

Jeffrey Dean과 Luiz André Barroso는 2013년 논문에서 여러 서버를 호출하는 서비스의 꼬리 지연을 분석했다. 공유 자원 경합, 백그라운드 작업, 큐 대기 등으로 개별 서버가 가끔 느려질 때 그 영향이 사용자 요청 전체에서 얼마나 커지는지 보여 주고, 복제본과 부하 분산을 활용해 완화하는 방법을 제시한다. [Google Research · The Tail at Scale](https://research.google/pubs/the-tail-at-scale/) · [논문 · 지연 편차의 원인](https://www.barroso.org/publications/TheTailAtScale.pdf#page=1)

## 1. 팬아웃이 커지면 가장 늦은 응답이 자주 발목을 잡는다

모든 하위 응답이 필요하고 각 하위 요청이 1% 확률로 기준 시간을 독립적으로 초과한다고 가정하면, 100개 중 하나 이상이 늦을 확률은 1 − 0.99¹⁰⁰ ≈ 63.4%다. 논문의 서비스 측정에서도 임의의 리프 하나가 끝나는 p99는 10ms였고, 모든 리프가 끝나는 p99는 140ms였다. 하위 호출과 상위 요청의 백분위를 함께 보는 이유다. [논문 · Figure 2와 Table 1](https://www.barroso.org/publications/TheTailAtScale.pdf#page=4)

## 2. Hedged request와 tied request는 취소 시점이 다르다

Hedged request는 먼저 한 복제본에 요청하고, 일정 시간이 지나도 응답이 없으면 다른 복제본에 같은 요청을 보낸다. 먼저 유효한 응답을 받으면 나머지를 취소한다. 논문은 같은 유형의 요청 지연 p95를 기준으로 기다리면 추가 요청을 약 5%로 제한할 수 있다고 설명한다. Tied request는 복제본의 대기 요청들을 연결해 한쪽이 실행을 시작할 때 다른 쪽 큐의 요청을 취소하게 한다. 후자는 두 서버가 취소를 주고받을 수 있어야 하며, 취소가 도착하기 전에 양쪽이 시작할 수 있다. [논문 · 요청 내 단기 완화 기법](https://www.barroso.org/publications/TheTailAtScale.pdf#page=4)

![Hedged request에서는 예비 요청의 응답이 먼저 온 뒤 클라이언트가 남은 요청을 취소한다. Tied request에서는 먼저 실행을 시작한 복제본이 상대 큐에 취소를 보내고 읽은 결과를 반환한다.](image/34_hedged_and_tied_request_sequences.png)

## 3. 실험은 지연 개선과 추가 작업을 함께 보여 준다

Bigtable에 분산된 키 1,000개를 서버 100대에서 읽는 실험에서, 10ms 뒤 헤지를 보내면 전체 조회 p99.9가 1,800ms에서 74ms로 줄었고 요청 수는 2% 늘었다. 이와 별도의 디스크 읽기 실험에서는 1ms 뒤 tied request를 보내자 p99.9가 정렬 작업이 없는 클러스터에서 98ms에서 61ms로, 동시 정렬 중에는 159ms에서 108ms로 줄었다. 두 조건에서 추가 디스크 사용률은 1% 미만이었다. [논문 · 10ms 헤지 실험](https://www.barroso.org/publications/TheTailAtScale.pdf#page=4) · [논문 · Table 2](https://www.barroso.org/publications/TheTailAtScale.pdf#page=5)

## 4. 요청을 보내는 방식과 허용할 결과 품질을 함께 정한다

느린 요청이 특정 데이터에 몰리면 작은 파티션 단위로 재배치하거나 핫 파티션의 복제본을 늘리는 방법을 제안한다. 일부 리프가 빠져도 허용되는 검색은 충분한 응답이 모였을 때 결과를 반환할 수 있다. 이때 일부 리프를 기다리지 않는 비용은 결과 품질로 드러나므로 지연과 함께 측정한다. [논문 · 파티션과 선택적 복제](https://www.barroso.org/publications/TheTailAtScale.pdf#page=5) · [논문 · 선택적 복제와 부분 응답](https://www.barroso.org/publications/TheTailAtScale.pdf#page=6)

## 5. 리뷰 · 복제본이 같은 병목을 공유하면 효과가 줄 수 있다

실험 수치는 논문이 다룬 읽기 작업과 당시 클러스터의 결과다. 같은 병목을 공유하는 복제본에 요청을 복제하면 먼저 끝날 기회가 줄고 작업만 늘 수 있다. 적용한다면 읽기부터 검증하고, 지연 백분위와 함께 헤지 비율, 실제로 취소된 작업, 백엔드 자원과 과부하 시 Goodput을 본다. 상태 변경 요청에 같은 기법을 적용하려면 중복 실행의 결과도 다뤄야 한다. [논문 · 추가 부하와 취소 조건](https://www.barroso.org/publications/TheTailAtScale.pdf#page=4) · [논문 · 상태 변경 작업의 범위](https://www.barroso.org/publications/TheTailAtScale.pdf#page=7)
