# Saga 코레오그래피의 성공과 실패 흐름

재고 부족으로 주문이 거절됐을 때와 포인트 부족으로 주문이 거절됐을 때 고객이 보는 최종 결과는 같다. 그러나 두 번째 경우에는 재고를 돌려주는 과정이 하나 더 필요하다. 주문 서비스가 어떤 사건을 받아야 취소
완료를 알릴 수 있는지 따라가 보자.

## 1. 어느 사건을 듣고 일을 시작하는가

코레오그래피에서는 각 서비스가 자신이 구독한 이벤트를 보고 다음 행동을 결정한다. 이벤트는 발행 서비스에서 이미 확인한 사실을 표현한다. `OrderRequested`는 주문을 접수했다는 뜻이다. 재고가 충분하다거나
포인트를 차감했다는 뜻까지 포함하지 않는다.

상품 S7의 가용 수량이 5개이고 고객 잔액이 3,000점이라고 하자. 주문 O17은 한 개를 1,000점에 구매한다. 재고 확인 전에 고객 포인트부터 사용하지 않도록 포인트 서비스는 재고 차감 성공을 구독한다.

| 순서 | 받은 사실        | 처리 주체와 로컬 변경                    | 발행할 사실                  |
|------|------------------|------------------------------------------|------------------------------|
| 1    | 구매 요청        | 주문 서비스가 O17을 `PENDING`으로 저장   | `OrderRequested`             |
| 2    | `OrderRequested` | 재고 서비스가 S7을 5개에서 4개로 변경    | `StockDeducted`              |
| 3    | `StockDeducted`  | 포인트 서비스가 3,000점에서 1,000점 차감 | `PointsDeducted`             |
| 4    | `PointsDeducted` | 주문 서비스가 O17을 `CONFIRMED`로 전환   | 필요하면 주문 확정 사실 발행 |

포인트 서비스는 누구의 포인트를 얼마나 쓸지도 알아야 한다. 이 예제에서는 주문 시 고정한 고객 식별자와 사용량을 재고 성공 이벤트에도 전달한다. 포인트 서비스가 나중에 다시 가격을 계산하면 그 사이에 바뀐 가격으로
결제할 수 있다. 실제 잔액과 중복 사용 여부는 포인트 서비스가 판단한다.

> [!NOTE]
>
**근거** [AWS · Saga 코레오그래피](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/saga-choreography.html) · [Microsoft · Saga의 구성](https://learn.microsoft.com/en-us/azure/architecture/patterns/saga)

## 2. 거절한 서비스에 따라 보상 범위가 달라진다

### 재고가 처음부터 0개였다면

재고 서비스는 O17에 대해 차감 없이 `StockRejected`를 기록한다. 주문 서비스는 이 결과를 받아 취소할 수 있다. `StockDeducted`가 발생하지 않았으므로 포인트 서비스는 사용을 시작하지
않는다. 재고를 복원하면 오히려 존재하지 않던 한 개가 생긴다.

### 재고는 있었고 고객 잔액이 600점이었다면

재고 서비스가 한 개를 차감한 뒤 포인트 서비스가 1,000점 사용을 거절한다. 이 예에서는 `PointsRejected`를 주문과 재고 서비스가 각각 구독한다.

1. 주문 서비스는 포인트 거절을 관찰하면 아직 취소가 끝나지 않은 주문을 `COMPENSATING`으로 표시한다.
2. 재고 서비스는 거절 이벤트에서 원래 차감 번호를 찾아 O17이 사용한 한 개를 복원한다. 복원 내역과 `StockRestored` 발행 기록을 함께 저장한다.
3. 주문 서비스가 복원 완료를 확인하면 `CANCELED`로 전환한다. 다른 주문이 없다면 재고는 5개, 포인트 잔액은 600점이다.

두 구독자가 거절 이벤트를 읽는 시각은 다를 수 있다. 주문 서비스가 유효한 `StockRestored`를 먼저 받는 경우에는 원래 주문·차감과 거절의 연결을 검증한다. 근거가 충분하면 취소를 완료하고, 부족하면
이벤트를 보류해 누락된 기록과 대조한다. 뒤늦게 거절을 읽더라도 취소가 끝난 주문을 보상 중으로 되돌리지 않는다.

![포인트 거절을 주문과 재고가 각각 받는다. 주문은 보상 중으로 바뀌고 재고는 한 개를 복원한다. 복원 완료를 주문에 반영하면 취소가 끝난다.](image/06_independent_rejection_handlers.png)

> [!NOTE]
>
**근거** [AWS · Saga 코레오그래피](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/saga-choreography.html) · [Microsoft · 보상 트랜잭션](https://learn.microsoft.com/en-us/azure/architecture/patterns/compensating-transaction) · [AWS · 트랜잭셔널 아웃박스](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/transactional-outbox.html)

## 3. 재고는 돌아왔는데 주문이 보상 중이라면

재고 서비스가 한 개를 돌려준 직후 프로세스가 멈췄다. 주문 화면은 여전히 보상 중이다. 이때 복원을 다시 지시하기 전에 마지막으로 진행된 위치를 확인한다.

| 관찰한 기록                                     | 해석                                   | 다음 조치                                              |
|-------------------------------------------------|----------------------------------------|--------------------------------------------------------|
| 거절 이벤트만 있고 복원 이력이 없다.            | 재고 소비가 아직 성공하지 않았다.      | 거절 이벤트 처리 실패 여부와 원본 차감을 대조한다.     |
| 복원 이력과 발행 대기 행이 있다.                | 재고 변경은 끝났다.                    | 릴레이의 전송 여부를 확인하고 기존 발행 건을 재개한다. |
| 복원 이벤트가 전달됐으나 주문 반영 기록이 없다. | 주문 쪽 처리 지연 또는 실패일 수 있다. | 주문 소비자의 처리 기록과 오류를 확인한다.             |

이 복구가 가능하도록 각 서비스는 업무 변경과 발행할 이벤트를 같은 로컬 트랜잭션에 저장한다. 발행 후 완료 표시 전에 중단되면 이벤트가 재전달될 수 있으므로 소비자는 처리한 이벤트 ID와 업무 변경도 함께
기록한다.

거절 이벤트를 두 번 전달하고 복원 직후 재고 서비스를 다시 시작해 보자. 원래 차감 한 건에 연결된 복원은 한 건이어야 한다. 주문이 끝내 취소되지 않으면 발행 기록부터 확인하고, 재고가 6개가 됐다면 복원 중복
처리부터 점검한다.

> [!NOTE]
>
**근거** [AWS · 트랜잭셔널 아웃박스](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/transactional-outbox.html) · [AWS · Saga 코레오그래피](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/saga-choreography.html) · [AWS · 멱등 키와 처리 결과](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/)
