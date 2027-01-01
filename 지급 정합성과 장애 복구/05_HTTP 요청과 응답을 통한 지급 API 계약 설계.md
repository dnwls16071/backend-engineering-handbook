# HTTP 요청과 응답을 통한 지급 API 계약 설계

가맹점 화면의 ‘지급 요청’ 버튼은 새 작업을 만들고 ‘진행 상황 확인’ 버튼은 기존 작업을 읽는다. 응답이 늦을 때 두 버튼이 모두 새 작업을 만들면 같은 대금을 두 번 보낼 위험이 있다.

## 1. 지급 접수와 지급 상태 조회를 나눈다

예시 `POST /payouts`는 수신자·자산·금액과 호출자 범위의 멱등 키를 받아 지급을 접수한다. `GET /payouts/{payout_id}`는 이미 접수된 요청의 현재 업무 상태를 조회한다. 상태
조회에서는 송금이 시작되지 않게 설계한다.

다음은 인증 정보와 본문 길이를 생략한 예시다. `T`와 `B`는 실습 설정에 등록한 토큰과 수신자 주소의 별칭이다. 금액은 소수점 아래 6자리인 토큰의 최소 단위를 십진 문자열로 보낸다.

```http
POST /payouts HTTP/1.1
Content-Type: application/json
Idempotency-Key: K1

{"chainId":31337,"asset":"T","recipient":"B","amount":"12345678"}
```

> [!NOTE]
> **공식
문서** [RFC 9110 POST](https://www.rfc-editor.org/rfc/rfc9110.html#section-9.3.3) · [RFC 9110 GET](https://www.rfc-editor.org/rfc/rfc9110.html#section-9.3.1) · [AWS 멱등 재시도](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/) · [ERC-20 표준](https://eips.ethereum.org/EIPS/eip-20)

## 2. 202에 접수된 요청 ID와 조회 경로를 담는다

HTTP `202 Accepted`는 처리를 받아들였고 아직 완료되지 않았음을 뜻한다. StablePay는 요청과 Outbox가 커밋된 뒤 `202`를 보내고 본문에 `payout_id`와 상태를,
`Location`에 조회 URI를 제공한다.

```http
HTTP/1.1 202 Accepted
Location: /payouts/po_123
Content-Type: application/json

{"payout_id":"po_123","status":"ACCEPTED"}
```

![HTTP 응답을 잃어도 서버에서 이미 수행한 쓰기가 남을 수 있는 호출 경계](image/03_http_timeout.png)

응답을 받은 가맹점은 지급 번호와 조회 경로를 보관한다. 2초 뒤 같은 주소에서 `{"payout_id":"po_123","status":"PROCESSING"}`을 읽었다면 처리 중이라고 표시한다. 조회 HTTP
상태가 `200`이어도 지급까지 끝난 것은 아니다. 화면에 ‘지급 완료’를 표시하는 조건은 본문의 `COMPLETED`다.

> [!NOTE]
> **공식
문서** [RFC 9110의 202](https://www.rfc-editor.org/rfc/rfc9110.html#section-15.3.3) · [Microsoft 비동기 요청-응답](https://learn.microsoft.com/en-us/azure/architecture/patterns/asynchronous-request-reply) · [AWS Transactional Outbox](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/transactional-outbox.html)

## 3. 응답을 받지 못한 고객의 다음 행동을 정한다

접수 커밋 직후 API 응답을 끊고 같은 호출자·멱등 키·요청 내용으로 다시 호출한다. 저장된 `payout_id`가 돌아오는지 확인한 뒤 조회 API로 현재 상태를 확인한다. 같은 키로 금액을 바꾼 호출은
StablePay에서 충돌로 처리한다.

| 두 번째 행동                  | 예상 결과                                                |
|-------------------------------|----------------------------------------------------------|
| K1, 같은 내용으로 접수 재시도 | 원래 `po_123`을 찾는다. 발행할 이벤트를 추가하지 않는다. |
| K1, 금액만 `12345679`로 변경  | `409`를 반환하고 원래 금액을 유지한다.                   |
| 기존 조회 주소를 세 번 호출   | 세 번 모두 같은 지급을 읽는다. 새 실행 시도는 0건이다.   |

> [!NOTE]
> **공식
문서** [AWS 멱등 재시도](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/) · [RFC 9110의 멱등 메서드](https://www.rfc-editor.org/rfc/rfc9110.html#section-9.2.2) · [HTTP 409 Conflict](https://www.rfc-editor.org/rfc/rfc9110.html#name-409-conflict)
