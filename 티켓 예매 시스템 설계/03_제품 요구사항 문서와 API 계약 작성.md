# 제품 요구사항 문서와 API 계약 작성

첫 출시에서는 로그인한 구매자가 좌석 한 개를 5분간 선점하고 모의 결제를 요청한다. 결제 접수로 선점 시간이 늘어나지 않는다. 대기실 도입 후에는 새 선점에만 입장권이 필요하고 이미 접수한 결제의 결과는 계속
조회할 수 있다.

![구매자 화면이 좌석을 조회하고 선점을 요청한 뒤 결제 접수와 결과 조회를 진행한다. 선점 성공은 201, 좌석 충돌은 409, 결제 접수는 202에 해당한다.](image/03_booking_api_contract_sequence.png)

## 1. 조회와 선점의 계약을 정한다

### 민지가 A01을 선택한 뒤 통신이 끊기는 경우

`GET /events/E1/seats`에서 `{"seatId":"A01","state":"AVAILABLE"}`을 본 민지가 선점 버튼을 누른다. 좌석 ID는 요청 본문에서 받고 구매자 ID는 인증 정보에서
찾는다. 다음은 인증 헤더와 본문 길이를 생략한 요청 예시다.

```http
POST /events/E1/holds HTTP/1.1
Content-Type: application/json
Idempotency-Key: K1

{"seatId":"A01"}
```

서버가 선점과 응답 정보를 함께 저장하고 다음 결과를 반환한다. 예시에서는 모든 요청의 인증에 성공했고 아직 대기실은 켜지 않았다.

```http
HTTP/1.1 201 Created
Content-Type: application/json

{"holdId":"H1","seatId":"A01","expiresAt":"2026-12-22T20:05:00+09:00"}
```

응답을 읽기 전에 연결이 끊기면 클라이언트는 K1과 같은 요청 본문을 다시 보낸다. 이 예제는 사용자·작업 종류·키를 묶어 기록하고, 경로의 회차와 본문의 좌석을 원래 입력과 비교한다.

| 후속 요청         | 서버의 응답                                                     |
|-------------------|-----------------------------------------------------------------|
| 민지, K1, E1, A01 | 최초 H1과 같은 만료 시각을 반환한다.                            |
| 민지, K1, E1, A02 | `409 IDEMPOTENCY_KEY_REUSED`로 거절한다.                        |
| 준호, K1, E1, A01 | 다른 사용자의 K1이다. H1이 유효하면 `409 SEAT_UNAVAILABLE`이다. |

기존 응답을 다시 얻어도 그 시점까지 선점이 유효하다는 보장은 없다. 반환된 만료 시각이 이미 지났다면 새 좌석 상태를 조회하고, 새 선점 의도에는 새 키를 사용한다.

> [!NOTE]
> **공식
문서** [OpenAPI 3.1.1](https://spec.openapis.org/oas/v3.1.1.html) · [RFC 9110 · HTTP Semantics](https://www.rfc-editor.org/rfc/rfc9110.html) · [AWS · Making Retries Safe](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/)

## 2. 결제는 별도 상태로 조회한다

선점 키 K1과 결제 요청 키 K2는 수명이 다르다. 민지가 `POST /holds/H1/payments`에 K2를 보내면 서버는 H1의 소유권과 기한을 확인하고 결제 P1을 저장한다. 저장 후
`202 Accepted`와 `{"paymentId":"P1","status":"PROCESSING"}`을 반환한다.

| `GET /payments/P1`의 결과 예시          | 화면에서 할 일                                               |
|-----------------------------------------|--------------------------------------------------------------|
| `{"status":"PROCESSING"}`               | 새 결제를 만들지 않고 P1을 다시 조회한다.                    |
| `{"status":"CONFIRMED","orderId":"O1"}` | O1 영수증을 보여 주고 조회를 끝낸다.                         |
| `{"status":"DECLINED"}`                 | 거절 사유를 표시하고 자동 재시도를 멈춘다.                   |
| `{"status":"REFUND_PENDING"}`           | 늦은 승인으로 환불 중임을 표시한다. 티켓을 보여 주지 않는다. |
| `{"status":"REFUNDED"}`                 | 환불 완료를 표시한다.                                        |

`CONFIRMED`와 `REFUND_PENDING`은 서로 다른 결말이다. 조회 자체가 성공했다는 `200`만으로 예매 성공을 표시할 수 없다. 본인의 결제만 조회할 수 있게 하고, OpenAPI 3.1.1에는
확정 응답에서만 `orderId`가 필수인 조건을 기록한다.

> [!NOTE]
> **공식
문서** [RFC 9110 · 202 Accepted](https://www.rfc-editor.org/rfc/rfc9110.html#section-15.3.3) · [OpenAPI 3.1.1](https://spec.openapis.org/oas/v3.1.1.html) · [AWS · Making Retries Safe](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/)

## 3. 오류 응답과 인수 조건을 명시한다

Spring MVC의 `ProblemDetail`에 `code`를 추가하면 같은 `409`에서도 화면이 다음 동작을 결정할 수 있다. 다음은 이미 만료된 H1으로 처음 결제를 요청한 경우다.

```json
{
  "type": "/problems/hold-expired",
  "title": "선점 시간이 지났습니다.",
  "status": 409,
  "code": "HOLD_EXPIRED",
  "detail": "좌석 목록에서 다시 선택해 주세요."
}
```

`SEAT_UNAVAILABLE`이면 배치도를 새로 읽고, `HOLD_EXPIRED`이면 결제 버튼을 비활성화한다. `IDEMPOTENCY_KEY_REUSED`이면 이전 요청 내용을 먼저 확인한다. 오류 메시지의
문구가 바뀌어도 화면 분기는 유지돼야 한다.

### 출시 조건을 시험할 수 있는 문장으로 쓴다

- 정상 경로에서는 `201 → 202 → 200 CONFIRMED`를 확인하고 응답의 주문 ID와 DB 주문을 대조한다.
- 혼잡 경로에서는 서로 다른 사용자 48명이 A01을 요청하면 47명은 좌석 충돌을 받는다. 승자의 결제까지 성공시킨 후에 주문이 한 건인지 확인한다.
- 예시 성능 목표를 ‘접수 p95 200 ms 이하’로 정했다면 성공한 `202`의 지연과 전체 요청 중 접수 비율을 함께 기록한다. 100건 중 99건을 거절하고 한 건만 빠르게 접수한 결과를 정상으로 판정하지
  않는다.

> [!NOTE]
> **공식
문서** [RFC 9457 · Problem Details](https://www.rfc-editor.org/rfc/rfc9457.html) · [Spring Framework 6.2 · ProblemDetail](https://docs.spring.io/spring-framework/docs/6.2.x/javadoc-api/org/springframework/http/ProblemDetail.html) · [OpenAPI 3.1.1](https://spec.openapis.org/oas/v3.1.1.html) · [Google SRE · Implementing SLOs](https://sre.google/workbook/implementing-slos/)
