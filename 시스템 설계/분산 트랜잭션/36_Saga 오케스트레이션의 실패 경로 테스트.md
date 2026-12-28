# Saga 오케스트레이션의 실패 경로 테스트

‘포인트 호출 실패’라는 테스트 이름으로는 무엇이 잘못됐을 때 실패해야 하는지 알 수 없다. 요청이 도착하지 않은 경우와 포인트 원장에 반영한 직후 응답이 끊긴 경우는 조정자에서 같은 타임아웃으로 보인다. 장애를
커밋 앞뒤에 각각 넣고, 복구 워커를 다시 실행했을 때 남는 기록을 비교한다.

## 1. 장애를 넣는 위치와 종료 조건을 짝짓는다

주문 O17은 S7 한 개를 1,000점에 구매한다. 시나리오마다 독립적인 초기 데이터를 쓴다. 기본값은 재고 5개와 잔액 3,000점이다. 표의 재고와 잔액은 복구가 끝난 뒤의 기대값이다.

| 장애 또는 거절 조건                          | 중간에 확인할 사실                   | 종료 상태                  | 재고 / 잔액 |
|----------------------------------------------|--------------------------------------|----------------------------|-------------|
| 재고 0개에서 시작                            | 포인트와 주문 생성 호출 모두 없음    | `CANCELED`                 | 0 / 3,000   |
| 잔액 600점에서 시작                          | 재고 복원 전 `COMPENSATING`          | `CANCELED`                 | 5 / 600     |
| 포인트 커밋 전 롤백 후 통신 단절             | 최초 차감 원장 없음                  | 재시도 성공 후 `CONFIRMED` | 4 / 2,000   |
| 포인트 커밋 후 응답만 유실                   | 이미 차감 한 건, 재고 복원 없음      | `CONFIRMED`                | 4 / 2,000   |
| 주문 생성 최종 거절 후 포인트 반환 응답 유실 | 차감과 반환 각 한 건, 재고 복원 대기 | `CANCELED`                 | 5 / 3,000   |

주문 상태만 확인하면 재고 복원을 두 번 해서 수량이 6개가 된 경우를 놓친다. 잔액만 확인하면 원장에서 차감과 반환을 두 번씩 실행한 문제를 놓친다. 참가자별 원본 키로 이력 수와 금액을 확인하고, 종료된 주문에
실행할 명령이 남아 있지 않은지도 검사한다.

> [!NOTE]
> **공식
문서** [Microsoft · 보상 트랜잭션](https://learn.microsoft.com/en-us/azure/architecture/patterns/compensating-transaction) · [AWS · 요청 키와 멱등성](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/)

## 2. 포인트 커밋 직전과 직후를 재현한다

다음 Python 3 예제는 참가자가 영속적으로 저장한 효과를 사전으로 표현한다. 첫 호출에서는 오류를 내고, 복구 단계에서는 같은 키로 두 번 더 호출한다. 테스트가 확인할 것은 호출 횟수와 실제로 잔액을 바꾼
횟수의 차이다. 이 모델의 한 번의 대입이 실제 시스템에서는 참가자 로컬 트랜잭션에 해당한다.

```python
def exercise(cut):
    ledger = {}
    calls = []

    def debit(key, amount, fault=None):
        calls.append(key)
        if key in ledger:
            if ledger[key] != -amount:
                raise ValueError("different request")
            return "APPLIED"
        if fault == "before":
            raise TimeoutError()
        ledger[key] = -amount
        if fault == "after":
            raise TimeoutError()
        return "APPLIED"

    key = "O17:points"
    try:
        debit(key, 1000, cut)
    except TimeoutError:
        observed = "UNKNOWN"
    else:
        raise AssertionError("fault was not injected")

    assert observed == "UNKNOWN"
    assert len(ledger) == (1 if cut == "after" else 0)
    for _ in range(2):
        result = debit(key, 1000)
        assert result == "APPLIED"

    assert calls == [key, key, key]
    assert ledger == {key: -1000}
    assert 3000 + sum(ledger.values()) == 2000
    return cut, len(calls), len(ledger)

for cut in ("before", "after"):
    print(exercise(cut))
```

각 실행에서 호출 수는 3, 차감 건수는 1이다. 두 번째 호출의 키만 `O17:points:retry`로 바꿔 보면 커밋 뒤 응답 유실 경로에서 차감이 두 건으로 늘어난다. 테스트가 잘못된 구현을 잡는지도 확인할
수 있다. 이 예제는 중복 판정을 독립적으로 시험하며 DB의 동시성이나 실제 프로세스 재시작까지 재현하지는 않는다.

> [!NOTE]
> **공식 문서** [AWS · 요청 키와 멱등성](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/)

## 3. 실제 서비스 경계에서 복구를 시험한다

독립된 통합 테스트 환경에서는 최초 실행 시 복구 워커를 멈춰 중간 상태를 먼저 확인한다. 임의의 시간만큼 기다리면 테스트가 워커보다 빨랐는지 느렸는지에 따라 결과가 달라지므로 커밋과 응답 전송 사이에 테스트용
중단점을 둔다.

1. 포인트 참가자가 커밋을 끝낸 뒤 응답을 보내기 전에 테스트에 신호를 보낸다. 별도 연결에서 `O17:points`의 차감 행을 확인한 다음 응답을 차단한다.
2. 조정자의 메모리 상태를 버리고 새 워커를 시작한다. DB에서 같은 작업 ID를 읽어 조회하거나 재전송하는지 추적한다. 이때 `O17:restore`가 발행되면 실패다.
3. 예시로 10초 안에 주문 확정, 재고 4개, 포인트 차감 한 건, 확정 주문 한 건이 함께 관측되는지 반복 조회한다. 기한을 넘기면 마지막 진행표 버전, 명령 키, 참가자 결과를 남겨 어느 단계가 멈췄는지
   찾는다.

같은 실험을 포인트 반환 직후로 옮긴다. 반환에 성공한 뒤 재고 복원 앞에서 워커가 중단됐다면 새 워커는 기존 반환 결과를 확인하고 남은 복원으로 진행해야 한다. 복원이 끝난 뒤 예전 포인트 성공 응답을 다시
전달해도 종료한 주문이 확정으로 바뀌지 않는지 확인한다.

> [!NOTE]
> **공식
문서** [AWS · Saga 조정자의 책임](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/saga-orchestration.html) · [Microsoft · 보상 트랜잭션](https://learn.microsoft.com/en-us/azure/architecture/patterns/compensating-transaction)
