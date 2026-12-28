# 오케스트레이션 기반 주문 API 구현

주문 버튼을 누른 고객이 가장 먼저 확인할 것은 접수 사실이다. 포인트 처리가 지연돼도 먼저 받은 주문 번호로 진행 상황을 확인할 수 있어야 한다. HTTP `202 Accepted`는 처리 요청을 받아들였다는
의미이며, 나중에 성공한다는 보장은 없다. 이 실습은 응답 본문에 상태 조회 주소를 포함한다.

## 1. 고객 재시도와 워커 재시도를 분리한다

고객 M9가 S7 한 개를 1,000점에 구매한다. 인증된 M9의 범위에서 접수 키 `req-17`을 사용한다. 아래는 이 API가 정한 예시 계약이다. 포인트 사용량과 판매 조건은 서버에서 검증한다고 가정한다.

```http
POST /orders HTTP/1.1
Host: shop.example
Idempotency-Key: req-17
Content-Type: application/json

{"productId":"S7","quantity":1,"points":1000}
```

조정자는 접수 행, 진행표, 첫 재고 명령을 같은 트랜잭션에 저장한다. 접수만 커밋하고 워커의 메모리 큐에 넣기 전에 중단되면 고객은 조회할 수 있지만 아무 일도 진행되지 않는다. 반대로 접수 커밋 전에 요청을
보내면 고객이 찾을 수 없는 주문에서 재고만 줄어들 수 있다.

```text
transaction:
    request = claimOrLoad(member="M9", key="req-17")
    if request.exists:
        if request.input != validatedInput: return conflict()
        return existingReceipt(request.orderId)
    saveReceipt("M9", "req-17", validatedInput, "O17")
    saveWorkflow("O17", status=PENDING, step=STOCK)
    enqueue("O17:stock", product="S7", quantity=1)
```

`claimOrLoad`는 고객과 키 조합을 유일하게 관리하고 동시 요청이 오면 먼저 커밋된 입력을 대조한다. `O17`은 최초 접수에서 배정한 번호다. 응답 직전 연결이 끊겨도 고객은 같은 키로 다시 요청해
O17을 찾는다. 같은 키에 수량만 2로 바꾸면 이 계약에서는 충돌을 반환한다. 재고 워커가 재시도할 때는 최초에 기록한 `O17:stock`을 쓴다.

```http
HTTP/1.1 202 Accepted
Content-Type: application/json

{"orderId":"O17","status":"PENDING","statusUrl":"/orders/O17"}
```

> [!NOTE]
> **공식
문서** [RFC 9110 · 202 Accepted](https://www.rfc-editor.org/rfc/rfc9110.html#name-202-accepted) · [AWS · 요청 키와 멱등성](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/) · [AWS · 트랜잭셔널 아웃박스](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/transactional-outbox.html)

## 2. 한 주문 번호로 서로 다른 진행 경로를 읽는다

`GET /orders/O17`은 고객의 주문 소유권을 확인한 뒤 조정자의 진행표를 읽는다. 생성 마지막 단계까지 `orders` 행이 없으므로 확정 주문만 검색하면 접수 직후의 주문이 사라져 보인다. 조회는 각
참가자에게 새 명령을 보낼 필요가 없다.

| 시점               | 포인트 커밋 후 응답 유실            | 600점만 있어 거절           |
|--------------------|-------------------------------------|-----------------------------|
| 재고 1개 차감 확인 | `PENDING`                           | `PENDING`                   |
| 포인트 호출 직후   | `PENDING`, 사용 결과 확인 중        | 거절 확인 후 `COMPENSATING` |
| 다음 워커 실행     | 1,000점 차감 확인 후 주문 생성 요청 | 재고 복원 요청              |
| 최종 증거 확인     | `CONFIRMED`, 재고 4개, 2,000점      | `CANCELED`, 재고 5개, 600점 |

```json
{"orderId":"O17","status":"COMPENSATING","reason":"INSUFFICIENT_POINTS","version":8}
```

이 응답은 취소를 위해 남은 작업이 있다는 뜻이다. 재고 서비스가 이미 복원했어도 조정자가 확인하기 전까지는 보상 중으로 보인다. 고객 화면에서는 ‘재고 복원 중’으로 안내하고 새 주문을 자동 발행하지 않는다. 복원
완료를 알리는 더 높은 버전의 응답을 본 화면은 늦게 도착한 버전 8로 돌아가지 않도록 한다.

> [!NOTE]
> **공식
문서** [AWS · Saga 조정자의 책임](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/saga-orchestration.html) · [Microsoft · 보상 트랜잭션](https://learn.microsoft.com/en-us/azure/architecture/patterns/compensating-transaction)

## 3. 요청 순서를 뒤집어 접수 계약을 검증한다

1. 같은 고객, 같은 키와 본문으로 두 요청을 겹친다. 첫 접수의 커밋이 끝나기 전에는 어느 쪽도 접수 성공으로 답하지 않는다. 커밋 뒤에는 두 응답이 같은 주문을 가리키고 최초 재고 명령은 한 건이어야 한다.
2. 첫 응답을 버리고 워커가 확정까지 끝낸 다음 재접수한다. 기존 주문 번호와 확정 상태를 돌려주고 진행표를 다시 초기화하지 않는다.
3. 포인트 차감 결과 조회를 지연시킨 채 고객이 상태를 여러 번 읽는다. 조회 횟수가 늘어도 포인트 차감 명령 수가 늘지 않는지 확인한다.
4. 같은 계정과 키를 유지한 채 수량만 바꾼다. 응답은 충돌이어야 하고, 같은 키로 원래 수량을 조회하면 여전히 1개여야 한다. 조정자의 입력만 바뀌고 이미 출발한 재고 명령은 그대로인 상태가 생기지 않게 한다.

접수 키를 조기에 지우면 오래된 고객 요청을 새 주문으로 해석할 수 있다. 예상 재전송 기간과 장기 미결 주문을 고려해 보존 기간을 정하고, 보존을 끝낸 키를 다시 받았을 때의 처리 범위를 고객과 합의한다.

> [!NOTE]
> **공식 문서** [AWS · 요청 키와 멱등성](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/)
