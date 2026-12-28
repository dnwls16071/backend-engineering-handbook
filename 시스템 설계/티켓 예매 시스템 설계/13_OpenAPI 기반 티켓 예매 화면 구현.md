# OpenAPI 기반 티켓 예매 화면 구현

민지가 A01의 선점 버튼을 누른 뒤 앱을 새로 고쳤다. 서버는 이미 H1을 만들었지만 화면에는 응답이 남지 않았다. 반대로 결제 버튼을 누른 직후에는 `202` 응답을 받았지만 아직 주문이 없다. 이 두 상황에서
같은 ‘다시 시도’ 버튼을 보여 주면 사용자가 무엇을 재시도하는지 혼란스럽다.

![OpenAPI 계약에서 TypeScript 타입과 HTTP 호출 코드를 생성한다. 예매 화면은 서버 응답에 따라 대기, 선점, 결제 처리, 확정 순으로 상태를 표시한다. 기한 만료나 409 응답에서는 최신 상태를 조회한다.](image/13_openapi_client_and_booking_ui_states.png)

## 1. 각 화면에서 서버 상태를 따라간다

OpenAPI 3.1.1에 선점, 결제 접수, 결과 조회의 응답을 각각 정의하고 TypeScript Fetch 클라이언트를 생성한다. 예를 들어 선점 성공에는 `holdId`와 `expiresAt`이 필요하고, 결제
접수에는 `paymentId`가 필요하다. 화면은 어떤 요청에 대한 응답인지 확인한 뒤 다음 상태로 넘어간다.

| 화면         | 서버가 확인한 값                       | 표시와 다음 동작                                        |
|--------------|----------------------------------------|---------------------------------------------------------|
| 대기 중      | Q1, `WAITING`, 앞에 12명               | 대기 인원을 표시한다. 안내된 간격으로 Q1을 조회한다.    |
| 입장 허용    | `ADMITTED`, 유효한 입장권              | 배치도를 읽고 선택한 좌석으로 선점을 요청한다.          |
| 선점 완료    | `201`, H1, 만료 20:05:00               | 좌석과 남은 시간을 표시하고 결제 버튼을 활성화한다.     |
| 결제 처리 중 | `202`, P1                              | 버튼을 잠그고 P1을 조회한다.                            |
| 예매 확정    | P1의 상태가 `CONFIRMED`이고 O1이 있다. | 폴링을 중지하고 O1을 표시한다.                          |
| 늦은 승인    | P1의 상태가 `REFUND_PENDING`이다.      | 환불 진행 안내를 표시한다. 입장용 티켓은 만들지 않는다. |

### 서버 응답에 없는 값을 화면에서 만들어 내지 않는다

발급 시각이 20:00:00이고 만료 시각이 20:05:00일 때 20:04:50에 새로 고침했다면 남은 시간은 약 10초다. 화면을 다시 열었다고 5분을 새로 시작하지 않는다. 기기 시각이 틀릴 수 있으므로 남은
시간은 안내용으로 쓰고 기한 도달 시 서버 결과를 다시 확인한다.

> [!NOTE]
> **공식
문서** [OpenAPI 3.1.1](https://spec.openapis.org/oas/v3.1.1.html) · [OpenAPI Generator · TypeScript Fetch](https://openapi-generator.tech/docs/generators/typescript-fetch/) · [RFC 9110 · 202 Accepted](https://www.rfc-editor.org/rfc/rfc9110.html#section-15.3.3)

## 2. 재시도와 에러를 상태별로 처리한다

| 관측한 상황                  | 유지할 정보             | 이어서 수행할 작업                                                     |
|------------------------------|-------------------------|------------------------------------------------------------------------|
| 선점 응답 유실               | K1과 원래 회차·좌석     | K1로 같은 요청을 다시 보내 H1을 복구한다.                              |
| `409 SEAT_UNAVAILABLE`       | 공연 회차               | 배치도를 다시 읽고 다른 좌석을 고를 수 있게 한다.                      |
| `409 IDEMPOTENCY_KEY_REUSED` | 원래 입력과 변경한 입력 | 자동 재전송을 멈춘다. 새 좌석 선택이 확인되면 새 키를 쓴다.            |
| `409 HOLD_EXPIRED`           | 만료된 H1               | 기존 결제 버튼을 닫고 새 선점 흐름으로 안내한다.                       |
| 결제 접수 응답 유실          | H1과 결제 요청 키 K2    | 같은 요청으로 P1을 찾는다. P1이 있으면 이후에는 결과만 조회한다.       |
| `429` 또는 `503`             | 마지막으로 확인한 상태  | 재시도 안내와 대기 시간을 표시한다. `Retry-After`가 제공되면 반영한다. |

결제 접수 후 화면의 선점 타이머가 0이 되더라도 P1의 승인 여부는 아직 알 수 없다. P1 조회를 계속하고 장시간 응답이 없으면 ‘결제 내역에서 다시 확인’ 경로를 제공한다. 새 결제 키를 발급해 자동으로 다시
결제하지 않는다.

> [!NOTE]
> **공식
문서** [AWS · Making Retries Safe](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/) · [RFC 9457 · Problem Details](https://www.rfc-editor.org/rfc/rfc9457.html) · [RFC 6585 · 429](https://www.rfc-editor.org/rfc/rfc6585.html) · [RFC 9110 · HTTP Semantics](https://www.rfc-editor.org/rfc/rfc9110.html)

## 3. 화면에서도 경합을 재현한다

### 탭 두 개로 늦은 응답을 재현한다

1. 각각 다른 계정으로 로그인한 브라우저 두 개를 준비한다. E1의 A01이 비어 있는 배치도를 두 화면에 띄운다.
2. 민지가 H1을 얻고 준호가 `409`를 받게 한다. 준호 화면이 A01 선택을 해제하는지 확인한다.
3. 민지가 P1을 접수한 뒤 승인 통지를 지연시킨다. 기한이 지나면 준호가 새 키로 H2를 얻는다.
4. P1 승인을 전달한다. 민지에게는 환불 진행 상태가 보이고 준호의 H2와 결제 버튼은 유지돼야 한다.
5. 준호가 P2를 확정한다. 두 화면을 새로 고친 뒤 준호에게만 O2가 보이는지 확인한다.

같은 사용자로 두 탭을 열었을 때는 늦은 조회 응답도 시험한다. 먼저 보낸 `PROCESSING` 응답을 지연시키고 다음 조회의 `CONFIRMED`를 먼저 표시한다. 뒤늦은 응답이 도착해도 완료 화면이 다시 로딩
상태로 바뀌지 않게 현재 결제 ID와 요청 순서를 검사한다.

계약 변경 후에는 생성 코드를 다시 만들고 실제 응답 예시로 화면 테스트를 실행한다. 예를 들어 `CONFIRMED`에서 `orderId`가 누락된 응답을 주입했을 때 빈 영수증을 만들지 않고 결과 재확인으로
연결되는지 확인한다.

> [!NOTE]
> **공식
문서** [OpenAPI 3.1.1](https://spec.openapis.org/oas/v3.1.1.html) · [OpenAPI Generator · TypeScript Fetch](https://openapi-generator.tech/docs/generators/typescript-fetch/) · [PostgreSQL 18 · Row-Level Locks](https://www.postgresql.org/docs/18/explicit-locking.html) · [AWS · Making Retries Safe](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/)

## 4. 로컬 실습 결과

### 측정값을 해석하는 방법

아래 혼합 부하, 동일 좌석 경합, k3d 자동 확장 시험은 서로 다른 질문을 검증한다. 같은 p95라는 이유로 세 수치를 한 표에서 순위로 비교하면 안 된다.

| 질문                                    | 볼 기록                           | 해석                                                                                         |
|-----------------------------------------|-----------------------------------|----------------------------------------------------------------------------------------------|
| 세 대로 늘리면 응답이 빨라졌는가?       | 300 RPS에서 2.09 ms와 2.55 ms     | 이 실행에서는 세 대가 0.46 ms 더 걸렸다. 설정별 한 번의 결과로 차이의 원인을 확정할 수 없다. |
| A01에 500건이 몰리면 중복 선점되는가?   | 선점 1건과 충돌 499건             | 선점 경합 결과다. 결제 후 주문 수는 별도의 48건 시험에서 확인했다.                           |
| 1,800 RPS의 요청을 빠짐없이 시작했는가? | 준비된 Pod 1개에서 6개, 누락 75회 | 자동 확장 동작은 관측됐지만 무누락 목표는 달성하지 못했다.                                   |

### 측정 조건

Apple Silicon 장비 한 대의 Docker Desktop에서 측정했다. 부하 발생기인 k6는 같은 호스트의 별도 컨테이너에서 CPU 2개와 메모리 1 GiB로 실행했다.

혼합 부하는 동일한 Nginx 경로에서 좌석 조회 90%, 선점 10%로 구성했다. Redis 캐시·대기열과 Kafka를 끄고 설정별 1회씩 측정했다. 300 RPS는 20초, 900 RPS는 15초 동안 실행했고,
900 RPS 결과에는 이미 선점된 좌석에 대한 정상 충돌이 포함된다.

#### 운영 환경과 차이가 나는 이유

- **공유 자원과 네트워크 경로.** k6, Nginx, Spring Boot, PostgreSQL은 Docker Desktop의 같은 가상 머신에 할당된 CPU와 메모리를 나눠 썼다. 부하 발생기와 서버가 동시에
  바쁘면 자원 경합이 지연에 영향을 줄 수 있다. 이번 혼합 시험은 Docker 내부의 Nginx로 직접 요청했다. 운영에서 외부 로드 밸런서나 노드 간 통신을 거치면 사용자 왕복 시간도 달라질 수 있다.
- **기능 구성과 시험 시간.** 혼합 부하의 p95는 캐시·대기열·Kafka를 끈 상태에서 좌석 조회와 선점의 HTTP 응답을 대상으로 한다. 운영에서 캐시 적중률은 DB 조회량을 바꾸고, 사용자 체감 시간에는
  입장 대기가 더해질 수 있다. 알림은 예매 확정 뒤 별도 경로에서 처리한다. 15~20초씩 한 번씩 실행한 이 값은 해당 로컬 설정을 비교하는 데 사용한다.

### 혼합 부하와 동일 좌석 경합

| 목표 RPS | Spring Boot | 실측 RPS |     p95 |     p99 | 5xx / 전송 누락 |
|---------:|------------:|---------:|--------:|--------:|----------------:|
|      300 |         1대 |   299.99 | 2.09 ms | 3.12 ms |           0 / 0 |
|      300 |         3대 |   300.00 | 2.55 ms | 3.47 ms |           0 / 0 |
|      900 |         1대 |   899.96 | 1.20 ms | 1.90 ms |           0 / 0 |
|      900 |         3대 |   899.84 | 1.48 ms | 2.20 ms |           0 / 0 |

동일 좌석에 동시 요청 500건을 보냈을 때 선점 성공 1건, 정상 충돌 499건, 5xx와 전송 누락 각각 0건을 기록했다. p95는 1.48초였다.

측정한 두 목표 RPS에서 Spring Boot 세 대 구성의 p95가 한 대 구성보다 높았다. 300 RPS에서는 좌석 충돌이 없었고, 900 RPS에서는 구성별로 578건과 577건이 발생했다. 두 부하의 전체
p95에는 이 응답 구성 차이도 반영될 수 있다.

### Kubernetes 자동 확장

별도의 로컬 k3d 읽기 전용 시험에서 준비된 Pod가 1개에서 6개까지 늘었다. 목표 1,800 RPS에서 실측 1,798.72 RPS, p95 2.76 ms, 5xx 0건을 기록했다. k6의 가상 사용자 250개
한도에서 75회 반복을 시작하지 못해 무누락 기준은 실패했다.

### 브라우저·정합성·장애 검증

- Chrome에서 좌석 48개를 불러오고 Redis 대기열 입장, 좌석 선점, 모의 결제 확정까지 검증했다.
- 입장권 없는 선점을 거절했다. 동시 요청 48건에서 주문 한 건만 확정됐고, 동일 멱등 키 재전송과 선점 만료 후 늦은 결제 승인에 대한 모의 환불도 확인했다.
- Kafka가 중단된 동안에도 주문을 확정하고 Outbox 이벤트를 저장했다. Kafka 재시작과 이벤트 재전송 후에도 DB 알림 기록은 한 건이었다.
- 한도를 낮춘 별도 Nginx에서 초과 선점 요청에 429가 반환되고 좌석 조회는 200을 반환했다. Redis 중단 시에도 PostgreSQL에서 좌석 48개를 조회했고, 입장권이 필요한 선점은 503으로
  차단됐다. 캐시 미스 동시 요청은 DB 조회 4건, DB 진입 전 거절 6건이었다.

### 측정 로그 발췌

```text
Host: Apple Silicon, Docker Desktop with 12 CPUs and about 7.65 GiB
k6: grafana/k6:1.8.1, container limited to 2 CPUs and 1 GiB, same Docker host
Mixed workload: Nginx at http://nginx:8080 with rate limits, PostgreSQL, seat GET 90%, hold POST 10%, Redis cache/admission and Kafka disabled, one run for each configuration, 900 RPS included conflicts against held seats
Mixed: replicas=1, target=300 RPS for 20s, actual=299.99 RPS, p95=2.09 ms, p99=3.12 ms, HTTP 5xx=0, dropped=0, seat conflicts=0
Mixed: replicas=3, target=300 RPS for 20s, actual=300.00 RPS, p95=2.55 ms, p99=3.47 ms, HTTP 5xx=0, dropped=0, seat conflicts=0
Mixed: replicas=1, target=900 RPS for 15s, actual=899.96 RPS, p95=1.20 ms, p99=1.90 ms, HTTP 5xx=0, dropped=0, seat conflicts=578
Mixed: replicas=3, target=900 RPS for 15s, actual=899.84 RPS, p95=1.48 ms, p99=2.20 ms, HTTP 5xx=0, dropped=0, seat conflicts=577
Same-seat contention: requests=500, created=1, seat conflicts=499, p95=1482.49 ms, HTTP 5xx=0, dropped=0
HPA read-only: target=1800 RPS for 65s, actual=1798.72 RPS, p95=2.76 ms, HTTP 5xx=0, VUs=250, dropped=75
Failed threshold: dropped_iterations count==0
HPA ready pods: 1 at 16:28:57 KST → 4 at 16:29:33 KST → 6 at 16:29:48 KST
PASS Chrome live flow: 48 seats, Redis admission, hold, confirmed simulated payment, OpenAPI 3.1.1, seat A01
PASS hold without admission is rejected
PASS 48 competing requests: one hold, one confirmed order, 47 conflicts
PASS exact replay returns the same hold and changed input conflicts
PASS late approval refunded; new hold confirms the only sale
PASS purchase committed while Kafka was down; event persisted in outbox
PASS broker restart drained the outbox and created one notification
PASS duplicate delivery did not create a second notification
Nginx reduced-limit test: POST [403, 403, 429], GET 200
Redis offline: seats=48, hold HTTP 503, DB reads=4, rejected before DB=6
```

> [!NOTE]
> **공식
문서** [Docker Desktop 리소스](https://docs.docker.com/desktop/settings-and-maintenance/settings/#vm-resources) · [Grafana k6 하드웨어 고려 사항](https://grafana.com/docs/k6/latest/testing-guides/running-large-tests/#hardware-considerations) · [Grafana k6 · HTTP Metrics](https://grafana.com/docs/k6/latest/using-k6/metrics/reference/#http-specific-built-in-metrics) · [Grafana k6 · Dropped Iterations](https://grafana.com/docs/k6/latest/using-k6/scenarios/concepts/dropped-iterations/) · [AWS · Transactional Outbox](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/transactional-outbox.html)
