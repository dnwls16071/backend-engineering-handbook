# 오케스트레이터를 활용한 Saga 실행 조정

주문 서비스가 재고를 차감한 뒤 포인트 서비스에 요청을 보냈다. 그 직후 주문 프로세스가 종료되면 새 프로세스는 어디서부터 이어 가야 할까? 호출 순서를 코드에만 적어 놓으면 재시작할 때 어떤 호출까지 끝났는지 알
수 없다.

## 1. 조정자가 소유하는 결정과 참가자가 소유하는 결과

오케스트레이터는 주문의 현재 단계와 참가자의 응답을 바탕으로 다음 명령을 결정한다. 이 예제에서는 주문 서비스 안에 조정자를 둔다. 재고 수량과 포인트 잔액은 각각의 참가자가 소유한다. 조정자가 저장한 ‘차감 요청
전송’과 참가자가 저장한 ‘차감 성공’은 서로 다른 증거다.

주문 O17에서 상품 S7 한 개, 포인트 1,000점을 사용한다. 재고 차감은 이미 성공했다. 포인트 요청 직전에 조정자가 저장할 정보는 다음과 같다.

| 항목        | 예시 값                         | 재시작 때의 용도                    |
|-------------|---------------------------------|-------------------------------------|
| 주문과 상태 | `O17`, `PENDING`, 버전 7        | 동일한 실행을 찾아 과거 응답과 구별 |
| 완료 단계   | 재고 `O17:stock` 성공, S7 한 개 | 포인트 거절 시 복원할 원본 지정     |
| 현재 단계   | 포인트 결과 대기                | 재고 차감을 처음부터 다시 하지 않음 |
| 보낼 명령   | `O17:points`, 고객 M9, 1,000점  | 요청을 잃었을 때 같은 내용으로 재개 |

‘포인트 결과 대기’에는 명령이 아직 발송되지 않은 경우도 포함한다. 재고 성공과 다음 명령을 같은 트랜잭션으로 저장하면 전송 직전에 종료되어도 무엇을 보낼지 남는다. 별도 워커가 커밋된 명령을 읽어 포인트 서비스에
전달한다.

> [!NOTE]
>
**근거** [AWS · Saga 오케스트레이션](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/saga-orchestration.html) · [AWS · 트랜잭셔널 아웃박스](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/transactional-outbox.html)

## 2. 포인트 결과를 받아 다음 명령을 결정한다

아래는 결과 확인을 담당하는 워커의 의사 코드다. 포인트가 성공하면 주문 확정에 추가적인 업무 심사가 없다고 가정한다. 진행 행의 갱신과 새 명령 등록은 한 로컬 트랜잭션으로 묶는다. 실제 원격 호출은 이 트랜잭션
밖에서 수행한다.

```text
결과를 반영한다(주문, 시도한 명령, 관찰 결과):
    시도한 작업 키와 요청 내용이 현재 단계와 맞는지 확인한다
    일치하지 않으면 이전 처리 이력과 대조하고 전이를 보류한 뒤 종료한다

    주문 DB 트랜잭션 시작
        읽었던 버전이고 포인트 대기 단계일 때만 버전을 1 올린다
        갱신된 행이 없으면 롤백하고 최신 진행 기록을 읽는다. 여기서 종료한다

        성공이면 주문을 CONFIRMED로 기록한다
        거절이면 주문을 COMPENSATING으로 기록하고
            원본 O17:stock에 대한 O17:restore 명령을 저장한다
        결과 미상이면 PENDING을 유지하고
            O17:points의 다음 확인 시각을 저장한다
    커밋
```

조정자는 재고를 직접 한 개 늘리지 않는다. 재고 서비스가 원본 차감에 연결된 복원을 커밋하고 그 결과를 알려줘야 `CANCELED`로 전환한다. 포인트 연락이 늦어지는 동안 재고가 묶이는 비용이 있지만 성공한
결제를 거절로 오인하지 않게 된다.

![같은 버전 7을 읽어도 먼저 갱신한 워커만 보상 중 상태와 복원 명령을 저장한다. 다른 워커는 변경 행이 없으면 최신 상태를 다시 읽는다.](image/08_concurrent_decision.png)

> [!NOTE]
>
**근거** [AWS · Saga 오케스트레이션](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/saga-orchestration.html) · [Microsoft · 보상 트랜잭션](https://learn.microsoft.com/en-us/azure/architecture/patterns/compensating-transaction) · [AWS · 멱등 키와 처리 결과](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/)

## 3. 포인트 서비스와 주문 서비스 사이에서 중단된다면

### 요청하기 전에 멈췄다

포인트 원장에 처리 기록이 없고 주문 DB에는 실행할 명령이 남아 있다. 워커는 `O17:points`를 전송한다. 이때 조회 결과가 비어 있다는 사실만으로 기존 요청이 절대 도착하지 않을 것이라고 단정하지 않는다.

### 차감은 끝났지만 주문에 성공이 기록되지 않았다

포인트 서비스는 M9의 잔액 3,000점을 2,000점으로 바꾸고 `O17:points`의 성공을 같이 저장했다. 재시작한 워커가 같은 키로 요청하면 참가자는 저장한 입력과 대조해 기존 성공을 반환한다. 주문
서비스는 결과를 반영하고 끝낸다. 1,000점이 한 번 더 빠지지 않아야 한다.

### 거절 기록 뒤 복원 응답이 끊겼다

처음부터 잔액이 600점이었다고 가정한다. 거절을 확인한 조정자는 재고 복원 명령을 남겼다. 재고 서비스가 복원을 커밋한 직후 응답이 유실되면 워커가 확인할 키는 `O17:restore`이다. 처음 단계인
`O17:stock`의 성공을 다시 읽어서는 복원이 끝났는지 알 수 없다.

세 경우 모두 새 프로세스는 **마지막에 저장한 명령의 결과**부터 확인한다. 참가자가 작업 키를 보관하는 기간보다 복구가 늦어졌다면 단순 재호출에 의존할 수 없다. 주문 번호와 원본 거래 이력을 대조할 수 있는
절차가 필요하다.

> [!NOTE]
>
**근거** [AWS · 멱등 키와 처리 결과](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/) · [AWS · 타임아웃과 재시도](https://aws.amazon.com/builders-library/timeouts-retries-and-backoff-with-jitter/) · [AWS · Saga 오케스트레이션](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/saga-orchestration.html) · [Microsoft · 보상 트랜잭션](https://learn.microsoft.com/en-us/azure/architecture/patterns/compensating-transaction)
