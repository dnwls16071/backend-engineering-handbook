# 서버를 늘렸는데 처리량은 왜 비례해서 늘지 않을까

수평 확장은 같은 역할의 인스턴스에 요청을 나눠 처리 용량을 키운다. 확장 효과는 요청이 얼마나 고르게 분산되는지, 공유 DB나 외부 서비스가 늘어난 부하를 감당하는지에 따라
달라진다. [Microsoft · 수평 확장 설계](https://learn.microsoft.com/en-us/azure/architecture/guide/design-principles/scale-out) · [Microsoft · 공유 자원 경합](https://learn.microsoft.com/en-us/azure/architecture/guide/design-principles/minimize-coordination)

## 1. 목표를 만족하는 최대 요청률로 비교한다

가상의 쇼핑몰은 회원별 가격·쿠폰·추천을 포함한 상품 상세 API에 피크 초당 800건, 로드 밸런서에서 잰 서버 측 p95 300 ms 이하, 오류율 1% 미만을 목표로 둔다. 앱 서버 한 대는 초당 약
300건에서 CPU가 포화되며, 더 부하를 주면 지연 목표를 넘긴다고
가정한다. [Google Cloud · 부하 테스트](https://docs.cloud.google.com/load-balancing/docs/backend-service-load-testing#capacity-planning-versus-overload-testing) · [Google SRE · 지연 집계와 측정 범위](https://sre.google/sre-book/service-level-objectives/#aggregation)

| 앱 서버 수 | 목표 지연·오류율을 만족한 처리량 | 서버 1대 대비 | 확장 효율                                                                                                                                                                                                                                                                            |
|------------|----------------------------------|---------------|--------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| 1대        | 300건/초                         | 1배           | 100% [Microsoft · 수평 확장 설계](https://learn.microsoft.com/en-us/azure/architecture/guide/design-principles/scale-out) · [Google Cloud · 부하 테스트](https://docs.cloud.google.com/load-balancing/docs/backend-service-load-testing#capacity-planning-versus-overload-testing)   |
| 2대        | 480건/초                         | 1.6배         | 80% [Microsoft · 수평 확장 설계](https://learn.microsoft.com/en-us/azure/architecture/guide/design-principles/scale-out) · [Google Cloud · 부하 테스트](https://docs.cloud.google.com/load-balancing/docs/backend-service-load-testing#capacity-planning-versus-overload-testing)    |
| 4대        | 490건/초                         | 약 1.63배     | 약 41% [Microsoft · 수평 확장 설계](https://learn.microsoft.com/en-us/azure/architecture/guide/design-principles/scale-out) · [Google Cloud · 부하 테스트](https://docs.cloud.google.com/load-balancing/docs/backend-service-load-testing#capacity-planning-versus-overload-testing) |

확장 효율은 서버 n대에서 얻은 처리량을 1대 처리량에 n을 곱한 값으로 나눠 계산한다. 같은 서버 사양과 요청 구성에서 4대의 가상 결과는 490 ÷ 1,200 ≈ 41%로, 목표인 800건/초에 닿지
않는다. [Microsoft · 수평 확장 설계](https://learn.microsoft.com/en-us/azure/architecture/guide/design-principles/scale-out) · [Google Cloud · 부하 테스트](https://docs.cloud.google.com/load-balancing/docs/backend-service-load-testing#capacity-planning-versus-overload-testing)

![가상 부하 시험에서 같은 지연·오류율 기준을 만족하는 처리량은 앱 서버 1대 300건/초, 2대 480건/초, 4대 490건/초다. 공유 DB가 병목이 된 4대 구성은 목표 800건/초와 단순 선형 증가 가정인 1,200건/초에 못 미친다.](image/21_scaling_throughput_and_shared_database_limit.png)

## 2. 앱 서버에서 공유 DB로 옮겨 간 병목을 확인한다

증설 뒤 앱 서버 CPU가 낮아지는데 DB 쿼리 시간과 연결 획득 대기가 함께 늘면 어느 자원이 먼저 포화되는지 추가로 확인한다. 이 사례에서는 DB 처리가 주된 병목이었다고 가정한다. 로드 밸런서의 처리 한도와
요청 분산 편차, 공유 락 경합도 처리량이 꺾일 수 있는
지점이다. [Microsoft · 수평 확장 설계](https://learn.microsoft.com/en-us/azure/architecture/guide/design-principles/scale-out) · [Microsoft · 공유 자원 경합](https://learn.microsoft.com/en-us/azure/architecture/guide/design-principles/minimize-coordination)

인스턴스별 DB 커넥션 풀의 최대 크기가 20이라면 앱 서버 1대는 최대 20개, 4대는 최대 80개 연결을 열 수 있다. 연결 상한이 증가한 만큼 DB 처리 능력도 늘어난다고 가정하면 안 된다. 실제 동시 연결과
연결 획득 대기, DB 쿼리 지연을 함께
측정한다. [Microsoft · 공유 자원 경합](https://learn.microsoft.com/en-us/azure/architecture/guide/design-principles/minimize-coordination) · [Microsoft · 수평 확장 설계](https://learn.microsoft.com/en-us/azure/architecture/guide/design-principles/scale-out)

## 3. 요청이 특정 서버에 묶이는 이유를 제거한다

로그인 세션을 프로세스 메모리에만 저장하면 요청을 다른 서버로 보냈을 때 기존 세션을 읽을 수 없다. 세션 고정은 같은 서버로 보내는 방식이며, 요청 쏠림이나 서버 장애 때 세션 손실을 감수한다. 공용 저장소로
세션을 옮기면 여러 앱 서버가 요청을 받을 수 있고, 그 저장소도 별도의 공유 병목과 장애 지점이 될 수
있다. [Microsoft · 수평 확장 설계](https://learn.microsoft.com/en-us/azure/architecture/guide/design-principles/scale-out) · [Microsoft · 공유 자원 경합](https://learn.microsoft.com/en-us/azure/architecture/guide/design-principles/minimize-coordination)

## 4. 병목에 맞는 대안을 같은 부하에서 시험한다

앱 CPU가 병목이고 하위 자원에 여유가 있으면 앱 서버 증설을 검토한다. DB가 병목이면 쿼리·인덱스로 요청당 DB 작업을 줄이거나 공통 데이터 캐시, DB 증설, 읽기 분산 또는 데이터 분할을 부하 특성에 맞춰
검토한다. 같은 유입량에서는 앱 대기가 줄어 p95가 개선될 수 있고, 더 큰 부하로 DB를 포화시키면 새 대기가 생길 수
있다. [Microsoft · 수평 확장 설계](https://learn.microsoft.com/en-us/azure/architecture/guide/design-principles/scale-out) · [Microsoft · 공유 자원 경합](https://learn.microsoft.com/en-us/azure/architecture/guide/design-principles/minimize-coordination) · [Google Cloud · 부하 테스트](https://docs.cloud.google.com/load-balancing/docs/backend-service-load-testing#capacity-planning-versus-overload-testing)

서버 수별로 요청 구성과 측정 구간을 맞추고, 처리량과 p95·오류율에 더해 앱 CPU, DB 쿼리 시간, 연결 획득 대기를 비교한다. 인스턴스 장애를 감지해 요청을 재분배하는 경우에는 한 대를 제외한 상태에서도
같은 목표를 만족하는지
확인한다. [Google Cloud · 부하 테스트](https://docs.cloud.google.com/load-balancing/docs/backend-service-load-testing#capacity-planning-versus-overload-testing) · [Google SRE · 지연 집계와 측정 범위](https://sre.google/sre-book/service-level-objectives/#aggregation)
