# 최적화한 성능을 운영에서 어떻게 유지할까

코드와 쿼리가 바뀌거나 데이터가 쌓이고 요청 분포가 변하면 같은 서비스도 다른 비용으로 동작한다. 인프라 설정이나 외부 서비스 지연도 병목을 옮길 수 있다. 성능 목표와 비교 기준선을 따로 두고 배포 검증과 운영 관측을 이어 간다. [Microsoft · 성능 테스트](https://learn.microsoft.com/en-us/azure/well-architected/performance-efficiency/performance-test) · [Microsoft · 운영 성능 데이터 수집](https://learn.microsoft.com/en-us/azure/well-architected/performance-efficiency/collect-performance-data)

## 1. 성능 목표와 비교 기준선을 따로 기록한다

성능 목표는 충족해야 할 수준이고 기준선은 정해 둔 조건에서 실제로 측정한 참조값이다. 부하 테스트에서 p95 목표가 300ms라면, 같은 조건에서 기준선 122ms가 180ms로 오른 결과는 목표를 충족해도 회귀 후보로 조사할 수 있다. 기준선과 함께 버전, 서버 구성, 데이터 규모·분포, 유입량·요청 구성, 워밍업, 측정 시간과 지점을 남긴다. 운영 SLO에는 관측 지점과 집계 기간을 따로 정의한다. [Google SRE · SLO와 SLI](https://sre.google/sre-book/service-level-objectives/) · [Microsoft · 성능 테스트](https://learn.microsoft.com/en-us/azure/well-architected/performance-efficiency/performance-test)

## 2. 측정 편차와 성능 회귀를 구분한다

기존·신규 버전을 같은 데이터와 부하에서 충분히 워밍업한 뒤 반복 측정한다. 강의 예시에서 5회 p95 측정값의 중앙값은 122ms와 124ms로 약 1.6% 차이다. 단일 실행에서 10%를 넘더라도 전체 반복의 편차와 미리 합의한 판정 기준으로 확인한다. 합격 기준에는 절대 지연 목표, 기준선 대비 허용 변화, 오류율과 실제 부하를 함께 둔다. [Microsoft · 성능 테스트](https://learn.microsoft.com/en-us/azure/well-architected/performance-efficiency/performance-test) · [Grafana k6 · Thresholds](https://grafana.com/docs/k6/latest/using-k6/thresholds/)

## 3. 배포 단계마다 필요한 성능 검증을 배치한다

코드 변경 시 핵심 API를 짧게 확인하고, 주기 실행에서 같은 조건의 회귀 테스트를 반복한다. 주요 배포 전에는 운영을 닮은 부하를 검증한다. k6의 임계값 실패는 비정상 종료 코드로 배포 단계에 전달할 수 있으며, 이전 기준선과의 상대 비교는 저장한 결과를 별도로 대조한다. 카나리는 같은 시간대의 신·구 버전을 지연과 오류율로 비교해 이상이 있으면 배포 확대를 멈춘다. [Grafana k6 · Thresholds](https://grafana.com/docs/k6/latest/using-k6/thresholds/) · [Google SRE Workbook · 카나리 배포](https://sre.google/workbook/canarying-releases/) · [Microsoft · 성능 테스트](https://learn.microsoft.com/en-us/azure/well-architected/performance-efficiency/performance-test)

## 4. 사용자가 거치는 전체 경로를 관찰한다

가상 상품 화면이 상품·리뷰·추천 API를 동시에 호출하면 세 호출이 모두 끝날 때까지 약 150ms가 걸린다. 같은 세 호출을 순차로 바꾸면 개별 지연이 120ms, 100ms, 150ms로 유지돼도 화면 데이터 준비에는 약 370ms가 걸린다. 실제 사용자 환경에서는 화면이 준비될 때까지의 시간을 재고, 서비스별 요청량·오류율·지연과 풀 대기·캐시 적중률·큐 적체를 따라 원인을 좁힌다. [W3C · Resource Timing](https://www.w3.org/TR/resource-timing/) · [Google SRE · 운영 모니터링](https://sre.google/sre-book/monitoring-distributed-systems/) · [Microsoft · 운영 성능 데이터 수집](https://learn.microsoft.com/en-us/azure/well-architected/performance-efficiency/collect-performance-data)

![상품 120ms, 리뷰 100ms, 추천 150ms가 동시에 실행되면 데이터 준비는 150ms다. 순차 호출에서는 개별 지연이 같아도 데이터 준비가 370ms로 늘어난다.](image/39_parallel_and_sequential_journey_latency.png)

## 5. 추세와 현재 조건의 여유 용량으로 다음 개선을 정한다

운영 목표를 넘기기 전에도 비슷한 유입량에서 지연이 계속 오르거나 캐시 적중률이 떨어지면 조사한다. 예전에 목표를 만족한 1,500건/초와 현재 피크 1,200건/초를 비교한 20% 여유는 과거 검증 조건 기준이다. 데이터가 늘고 캐시 상태가 달라졌다면 현재 조건에서 다시 시험한다. 검증된 개선이나 합의한 조건 변경 후 기준선을 갱신할 때 이전 수치와 사유를 남기고 성능 목표는 별도로 검토한다. [Google SRE · 용량 계획](https://sre.google/sre-book/service-best-practices/) · [Google SRE · 운영 모니터링](https://sre.google/sre-book/monitoring-distributed-systems/) · [Microsoft · 성능 테스트](https://learn.microsoft.com/en-us/azure/well-architected/performance-efficiency/performance-test)
