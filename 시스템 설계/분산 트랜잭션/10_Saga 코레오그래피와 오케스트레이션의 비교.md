# Saga 코레오그래피와 오케스트레이션의 비교

주문 O17에서 S7 한 개를 차감했지만 고객 잔액이 600점이라 1,000점을 사용할 수 없다. 어느 설계든 재고를 돌려줘야 한다. 두 방식의 차이는 **포인트 거절을 본 뒤 누가 복원을 결정하고, 진행이 멈췄을
때 어디서 그 결정을 찾을 수 있는가**에 있다.

## 1. 같은 거래를 두 가지로 표현한다

### 코레오그래피로 처리한 경우

주문 서비스가 접수 사실을 발행한다. 재고 서비스는 이를 받아 S7을 5개에서 4개로 줄이고 `StockDeducted`를 발행한다. 포인트 서비스는 재고 차감 후 사용을 시도해 `PointsRejected`를
남긴다. 재고 서비스가 이 사건을 구독해 한 개를 복원하고 `StockRestored`를 발행한다. 주문 서비스는 복원 결과를 받아 취소를 끝낸다.

이 경로에서 포인트 서비스는 ‘포인트가 부족했다’는 사실을 알린다. 어떤 재고를 얼마나 복원할지는 재고 서비스가 가진 원본 차감 기록으로 판단한다. 같은 거절 사실을 고객 지원 서비스도 구독해 문의 대응 내역에
표시할 수 있다.

### 오케스트레이션으로 처리한 경우

주문 조정자가 재고 차감을 지시한다. 차감에 성공하면 포인트 사용을 지시하고, 거절을 확인하면 `O17:stock`을 대상으로 복원 명령을 저장한다. 조정자는 복원이 끝날 때까지 `COMPENSATING`을
유지한다. 재고 서비스는 원본 차감과 연결된 복원이 한 번만 적용되도록 처리하고 결과를 돌려준다.

이때 명령을 메시지로 전달해도 다음 단계를 선택하는 주체는 주문 조정자다. 비동기로 통신한다는 단서만으로 두 방식을 구별하기 어렵다. 실제로 설계를 검토할 때는 거절에 대응하는 분기 조건이 어느 서비스에 들어 있는지
찾는다.

> [!NOTE]
>
**근거** [AWS · Saga 코레오그래피](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/saga-choreography.html) · [AWS · Saga 오케스트레이션](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/saga-orchestration.html) · [Microsoft · 보상 트랜잭션](https://learn.microsoft.com/en-us/azure/architecture/patterns/compensating-transaction)

## 2. 재고가 4개인 채로 10분이 지났다

다른 주문이 없다고 하자. 포인트 부족은 확인됐는데 S7이 아직 4개다. 재고 서비스의 복원 이력이 없으면 복원 작업이 어디까지 갔는지 다음 순서로 확인한다.

| 조사 질문                           | 코레오그래피                                                                   | 오케스트레이션                                                             |
|-------------------------------------|--------------------------------------------------------------------------------|----------------------------------------------------------------------------|
| 누가 복원할 사유를 남겼나?          | 포인트 서비스의 거절 기록과 발행할 이벤트를 찾는다.                            | 조정자가 거절을 받았는지 진행 행을 읽는다.                                 |
| 복원 요청이 재고 서비스에 도착했나? | 거절 이벤트 발행과 재고 구독자의 처리 이력을 대조한다.                         | 복원 명령 발송 기록과 재고의 작업 키를 대조한다.                           |
| 어느 경로를 재개할까?               | 발행이 멈췄으면 기존 거절 이벤트를, 소비가 멈췄으면 해당 소비 작업을 재개한다. | 거절 미확인이면 포인트 결과를, 명령 대기 중이면 기존 복원 명령을 확인한다. |
| 재고가 이미 5개로 돌아왔다면?       | 복원 완료 이벤트와 주문 서비스의 소비를 확인한다.                              | 기존 복원 키로 결과를 조회하고 조정 상태를 갱신한다.                       |

두 경우 모두 현재 수량은 조사할 이유를 알려 주는 신호다. 다른 주문이 섞이면 재고가 4개여도 O17은 이미 복원됐을 수 있다. 운영자가 복원을 재개할 때는 원본 차감에 연결된 거래 이력부터 확인한다.

> [!NOTE]
>
**근거** [AWS · Saga 코레오그래피](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/saga-choreography.html) · [AWS · Saga 오케스트레이션](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/saga-orchestration.html) · [AWS · 트랜잭셔널 아웃박스](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/transactional-outbox.html) · [AWS · 멱등 키와 처리 결과](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/)

## 3. 기획 변경에 따라 어느 쪽의 비용이 커지는가

구매 내역 검색, 알림, 분석이 모두 확정된 주문을 필요로 한다면 주문 확정 사실을 구독하게 할 수 있다. 새 분석 시스템이 일시 중단돼도 주문 확정 경로는 그대로다. 다만 이벤트에 들어가는 필드나 의미를 바꿀 때는
각 소비자가 이전 버전을 어떻게 처리할지 확인해야 한다.

반면 고액 주문에만 추가 심사를 도입하고, 재고와 심사 중 어느 하나라도 실패하면 남은 작업을 확인한 뒤 보상해야 한다고 하자. 조정자가 각 결과를 모으면 어느 조합에서 출고를 허용할지 한곳에서 검토할 수 있다. 그
대가로 조정자의 실행 기록을 보존하고, 정책 변경 전에 시작한 주문에 어떤 규칙을 적용할지도 정해야 한다.

### 두 방식을 함께 쓸 때의 경계

이 예에서는 조정자가 주문 확정과 취소를 결정하고 알림·검색은 종료 사실만 구독한다. 주문 서비스는 확정 상태와 확정 이벤트 발행 기록을 한 번에 커밋한다. 알림 서비스의 재시도는 알림에만 영향을 준다.

기존 코레오그래피를 전환하는 동안 재고 서비스가 거절 이벤트와 조정자의 복원 명령을 모두 받는 상황을 시험한다. 처리 경로별로 키를 따로 만들면 한 개를 두 번 돌려줄 수 있다. 주문마다 어떤 경로가 보상을 결정할지
고정하고, 참가자도 원본 차감 한 건에 대한 복원이 이미 있는지 확인한다. 전환 전에 접수한 주문과 전환 후 접수한 주문을 각각 실패시켜 두 경로를 검증한다.

> [!NOTE]
>
**근거** [AWS · Saga 코레오그래피](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/saga-choreography.html) · [AWS · Saga 오케스트레이션](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/saga-orchestration.html) · [AWS · 트랜잭셔널 아웃박스](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/transactional-outbox.html) · [AWS · 멱등 키와 처리 결과](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/)
