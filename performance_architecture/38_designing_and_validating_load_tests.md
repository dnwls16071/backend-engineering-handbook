# 부하 테스트는 어떻게 설계하고 결과를 판정할까

부하 테스트의 합격은 응답 시간이 빠르다는 사실과 시험 조건이 목표를 재현했다는 사실을 함께 요구한다. 쇼핑몰 행사 예시는 2,000건/초를 10분 유지할 때 부하 생성기에서 측정한 정상 응답 p99 1초 이하와 오류율 1% 이하를 요구한다. [Microsoft · 성능 테스트](https://learn.microsoft.com/en-us/azure/well-architected/performance-efficiency/performance-test) · [Grafana k6 · Thresholds](https://grafana.com/docs/k6/latest/using-k6/thresholds/)

## 1. 시험 목적과 합격 기준을 실행 전에 정한다

예상 부하를 처리할 수 있는지 보려면 부하 테스트, 예상치를 초과할 때 병목과 한계를 찾으려면 스트레스 테스트를 한다. 내구성 테스트는 장시간 유지 시 누적 문제를 보고, 스파이크 테스트는 급증 직후의 반응과 회복을 본다. 행사 예시에서는 먼저 2,000건/초에서의 응답 시간과 오류율을 판정하고, 급증과 장시간 사용은 별도 시나리오로 검증한다. [Grafana k6 · 테스트 유형](https://grafana.com/docs/k6/latest/testing-guides/test-types/) · [Microsoft · 성능 테스트](https://learn.microsoft.com/en-us/azure/well-architected/performance-efficiency/performance-test)

## 2. 요청 구성과 데이터가 운영을 대표하게 만든다

행사 예시에서는 상품 1,000만 건과 할인 상품에 집중되는 조회를 재현한다. 서버 사양·대수와 네트워크, 캐시가 비어 있는지 충분히 채워졌는지, 재고·가격 의존 서비스를 실제로 부르는지 기록한다. 축소 환경이나 대체 서비스를 쓰면 운영과의 차이를 보고서에 남기고 그 범위에서 결과를 해석한다. [Microsoft · 성능 테스트](https://learn.microsoft.com/en-us/azure/well-architected/performance-efficiency/performance-test) · [Google Cloud · 백엔드 부하 테스트](https://docs.cloud.google.com/load-balancing/docs/backend-service-load-testing)

## 3. 사용자 수와 도착률 중 목표에 맞는 모델을 고른다

폐쇄형 모델은 각 가상 사용자가 이전 반복을 마친 뒤 다음 반복을 시작한다. 서비스가 느려지면 실제 시작률도 떨어질 수 있다. 개방형 모델은 이전 응답과 독립적으로 반복을 시작하도록 스케줄링한다. 예시처럼 반복마다 HTTP 요청이 한 건이라면 목표 도착률로 반복률을 설정할 수 있다. 한 반복에서 여러 요청을 보내는 시나리오라면 실제 HTTP 요청률을 따로 확인한다. [Grafana k6 · Open and closed models](https://grafana.com/docs/k6/latest/using-k6/scenarios/concepts/open-vs-closed/) · [Google Cloud · 백엔드 부하 테스트](https://docs.cloud.google.com/load-balancing/docs/backend-service-load-testing)

![응답 시간이 늘면 폐쇄형 모델에서 같은 관찰 시간 동안 시작한 요청이 줄어든다. 개방형은 생성기에 여유가 있다는 가정 아래 예정된 시간에 요청을 시작한다.](image/38_open_and_closed_load_models.png)

## 4. 실제 유입과 누락된 작업을 지연·오류와 함께 측정한다

10분 전체의 평균 요청률에 더해 시간대별 실제 시작률을 본다. 생성기의 CPU·메모리·네트워크, 예정됐지만 시작하지 못한 반복, 종료 시 미완료나 시간 초과도 확인한다. 서버가 거절한 요청은 전송된 요청의 실패로 집계한다. 시작하지 못한 반복은 서버 오류율의 분자에 넣지 않고 목표 부하를 만들었는지 검증하는 지표로 남긴다. [Grafana k6 · Dropped iterations](https://grafana.com/docs/k6/latest/using-k6/scenarios/concepts/dropped-iterations/) · [Grafana k6 · 대규모 테스트](https://grafana.com/docs/k6/latest/testing-guides/running-large-tests/) · [Microsoft · 성능 테스트](https://learn.microsoft.com/en-us/azure/well-architected/performance-efficiency/performance-test)

## 5. 조건을 충족하지 못한 시험은 부족한 근거를 남긴다

가상 사용자 200명으로 실제 평균 1,400건/초만 생성했다면 p99 800ms, 오류율 0.2%여도 2,000건/초의 결과로 판정할 수 없다. 2,000건/초를 보냈더라도 운영 1,000만 건 대신 10만 건과 예열된 캐시만 썼다면 환경 대표성을 확인한다. 오류 집계 없이 정상 응답 p99만 제시한 보고서는 오류율 기준을 판정할 수 없다. 보고서에는 부하 모델, 환경, 실제 유입, 누락·실패, 합격 기준별 판정을 함께 남긴다. [Microsoft · 성능 테스트](https://learn.microsoft.com/en-us/azure/well-architected/performance-efficiency/performance-test) · [Grafana k6 · Open and closed models](https://grafana.com/docs/k6/latest/using-k6/scenarios/concepts/open-vs-closed/) · [Grafana k6 · Thresholds](https://grafana.com/docs/k6/latest/using-k6/thresholds/)
