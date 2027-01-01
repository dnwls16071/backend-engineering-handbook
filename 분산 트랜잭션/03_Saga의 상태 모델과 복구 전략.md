# Saga의 상태 모델과 복구 전략

주문 O17에 `PENDING`만 표시되어 있다. 담당자는 재고 차감을 아직 시도하지 않았는지, 포인트 차감 결과를 기다리는지 알 수 없다. 상태를 더 많이 만든다고 해결되지는 않는다. 사용자에게 약속한 결과와
워커가 다음에 실행할 작업을 따로 기록해 보자.

## 1. 주문 상태와 실행 단계를 나눈다

이 예제는 상품 S7 한 개와 고객 포인트 1,000점을 차감한 뒤 주문을 확정한다. 주문 상태는 사용자가 볼 업무 결과를 나타내고, 내부 단계는 어떤 증거가 더 필요한지 나타낸다.

| 현재 상태      | 내부 단계        | 확인한 사실                   | 다음 상태와 실행할 작업        |
|----------------|------------------|-------------------------------|--------------------------------|
| `PENDING`      | 재고 결과 대기   | 재고 부족으로 거절, 차감 없음 | `CANCELED`, 종료               |
| `PENDING`      | 재고 결과 대기   | 한 개 차감 성공               | `PENDING`, 포인트 차감 요청    |
| `PENDING`      | 포인트 결과 대기 | 응답 유실                     | `PENDING`, 같은 키로 결과 확인 |
| `PENDING`      | 포인트 결과 대기 | 1,000점 차감 성공             | `CONFIRMED`, 주문 확정         |
| `PENDING`      | 포인트 결과 대기 | 잔액 부족으로 거절            | `COMPENSATING`, 재고 복원 요청 |
| `COMPENSATING` | 재고 복원 대기   | 복원 커밋 확인                | `CANCELED`, 종료               |

사례에서 포인트 성공 뒤 주문 확정은 일시 장애만 발생할 수 있는 단계로 한정했다. 추가 심사에서 영구 거절될 수 있다면 표에 포인트 반환 단계도 필요하다. `CANCELED`를 기록하기 전에 복원할 항목이 모두
처리됐는지 확인한다.

> [!NOTE]
>
**근거** [AWS · Saga 오케스트레이션](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/saga-orchestration.html) · [Microsoft · Saga의 구성](https://learn.microsoft.com/en-us/azure/architecture/patterns/saga) · [Microsoft · 보상 트랜잭션](https://learn.microsoft.com/en-us/azure/architecture/patterns/compensating-transaction)

## 2. 재시작할 때 읽는 세 가지 식별자

예를 들어 운영 화면에 다음 진행 기록이 남아 있다. 주문당 실행은 하나로 가정한다.

| 식별자        | 예시        | 이 값으로 찾을 수 있는 것               |
|---------------|-------------|-----------------------------------------|
| `sagaId`      | `O17`       | 재고·포인트·보상까지 이어지는 전체 실행 |
| `operationId` | `O17:stock` | 재고를 한 번 줄인 업무 기록             |
| `eventId`     | `E2`        | 차감 성공을 알린 특정 이벤트            |

복원 요청을 새로 만들 때는 `O17:restore`이라는 별도 작업 키를 발급하고 복원 대상에 `O17:stock`을 적는다. 차감 키 자체를 복원 키로 재사용하면 참가자가 이미 처리한 차감과 새 복원을 구별할 수
없다. 반면 복원 요청의 응답이 유실됐을 때는 처음 사용한 복원 키를 유지한다.

재고 서비스가 같은 E2를 두 번 발행하면 소비자는 처리 이력으로 중복을 확인한다. 서로 다른 이벤트 ID가 같은 차감을 가리킬 수도 있으므로 포인트 서비스는 주문별 차감 키도 확인한다. 이 예제는 한 주문에 포인트
사용이 한 건뿐이다. 분할 결제를 지원하면 결제 회차를 구별하는 식별자가 필요하다.

> [!NOTE]
>
**근거** [AWS · 멱등 키와 처리 결과](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/) · [AWS · 트랜잭셔널 아웃박스](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/transactional-outbox.html)

## 3. 되돌릴 수 있는 마지막 지점은 어디인가

**피벗**은 실패했을 때 복구 방향을 바꾸는 업무상의 경계다. 앞의 주문에 배송 절차를 붙인 별도 예를 보자. 택배사에 상품을 인계하기 전에는 출고를 철회할 수 있지만, 인계가 끝난 뒤에는 창고가 상품을 즉시 다시
팔 수 없다고 가정한다.

![배송 인계 전에 주문을 취소하면 완료한 변경의 보상을 수행한다. 배송 인계를 피벗으로 정한 예에서 인계 후 후속 작업은 결과가 명확해질 때까지 재시도하거나 별도 조정 절차로 넘긴다.](image/03_saga_pivot_and_recovery.png)

인계 요청을 보낸 뒤 연결이 끊기면 아직 피벗을 통과했는지 모른다. 창고가 출고를 취소하고 재고를 올리는 동안 택배사가 이미 상품을 실었을 수 있다. 먼저 인계 번호로 택배사 결과를 대조한다.

- 인계가 최종 거절됐고 상품이 창고에 남아 있다면 취소 정책에 따라 출고를 철회할 수 있다.
- 인계가 완료됐다면 배송 추적 등록처럼 남은 작업을 같은 키로 재개한다. 고객이 철회를 원하면 별도 반품 절차로 처리한다.
- 택배사 조회도 불가능하면 상품을 판매 가능 수량에 넣지 않는다. 마지막 확인 시각과 운송장 번호를 남기고 담당자가 인계 여부를 확인한다.

앞의 표에서 주문 확정은 해당 Saga의 끝이다. 배송까지 다루는 예에서는 별도 배송 흐름에 인계 피벗을 둔다. 서로 다른 업무의 종료 상태를 한 필드에 섞지 않는다.

> [!NOTE]
>
**근거** [Microsoft · 피벗과 재시도](https://learn.microsoft.com/en-us/azure/architecture/patterns/saga) · [Microsoft · 보상 트랜잭션](https://learn.microsoft.com/en-us/azure/architecture/patterns/compensating-transaction)

## 4. 늦은 응답으로 끝난 주문이 다시 열리지 않게 한다

워커 A가 포인트 결과를 확인하는 동안 워커 B가 먼저 거절을 확인해 O17을 버전 7에서 8로 바꾸고 재고 복원 작업을 저장했다. A가 뒤늦게 버전 7을 기준으로 다음 작업을 등록하면 같은 복원 작업이 두 개 생길
수 있다.

예제의 저장 조건은 ‘버전 7이며 포인트 결과 대기 중’이다. 이 조건을 만족한 변경과 다음 작업 등록을 한 번에 커밋한다. A의 조건이 맞지 않으면 최신 행을 읽는다. 같은 거절이면 추가 작업이 없고, 같은 차감에
성공과 거절이 함께 보이면 자동 전이를 멈추고 참가자 원장과 대조한다.

복원 완료 뒤 같은 거절을 다시 전달해 보자. 주문이 `CANCELED`를 유지하고 복원 내역도 한 건이어야 한다. 상태만 그대로이고 재고가 한 번 더 늘었다면 참가자의 중복 처리 검사가 빠진 것이다.

> [!NOTE]
>
**근거** [Microsoft · 서비스 간 격리와 동시 변경](https://learn.microsoft.com/en-us/azure/architecture/patterns/saga) · [AWS · Saga 오케스트레이션](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/saga-orchestration.html) · [AWS · 멱등 키와 처리 결과](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/)
