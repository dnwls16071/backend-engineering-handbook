# 장애에 대응하는 Saga API 클라이언트 구현

조정자가 포인트 서비스에 `O17:points`를 보냈다. 200ms가 지나도록 답을 받지 못했다. 참가자가 처리하지 않았을 수도 있고, 이미 1,000점을 차감한 뒤 응답만 늦어졌을 수도 있다. 호출자가 기다리기를
끝낸 시각과 참가자의 커밋 시각은 다르다.

## 1. 호출 결과와 업무 결과를 나눠 해석한다

이 예제의 포인트 서비스는 작업 키, 계정과 금액을 저장하고 마지막 업무 결과를 조회할 수 있다. 클라이언트는 응답이 해당 요청에 대한 것인지 확인한 뒤 성공과 거절을 판정한다. 통신 문제로 판정할 수 없으면 그
사실을 조정자에게 넘긴다.

| 관찰                                          | 조정자에 넘길 결과 | 후속 처리                            |
|-----------------------------------------------|--------------------|--------------------------------------|
| 같은 키와 입력으로 차감 커밋 확인             | `APPLIED`          | 주문 생성                            |
| `INSUFFICIENT_POINTS` 거절 기록 확인          | `REJECTED`         | 이미 차감한 재고 복원                |
| 응답 유실, 타임아웃, 처리 여부가 불명확한 5xx | `UNKNOWN`          | 같은 작업을 조회하고 필요하면 재전송 |
| 같은 키인데 계정이나 금액이 다름              | 계약 충돌          | 자동 시도 중단 후 원본 대조          |

‘결과를 모른다’와 ‘당장 다시 시도해도 된다’는 별개다. 인증 설정 오류나 잘못된 응답 형식으로 결과를 확인하지 못한 경우, 같은 요청을 빠르게 반복해도 해결되지 않는다. 반대로 이전 요청이 커밋됐을 가능성이
있어도 참가자가 같은 키에 같은 결과를 보장한다면 그 키로 다시 확인할 수 있다.

![시간 초과 후 결과 미상을 유지하며 같은 작업 키로 조회한다. 성공과 업무 거절이 확인되면 각각 확정과 보상으로 진행한다.](image/34_unknown_result.png)

> [!NOTE]
> **공식
문서** [AWS · 요청 키와 멱등성](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/) · [AWS · 타임아웃과 재시도](https://aws.amazon.com/builders-library/timeouts-retries-and-backoff-with-jitter/)

## 2. 한 번의 워커 실행에 쓸 시간을 계산한다

예시로 워커 실행 한 번에 800ms, 원격 호출 한 번에 최대 200ms, 조회를 포함해 총 세 번까지만 시도한다. 두 번의 대기는 각각 0~50ms와 0~100ms에서 무작위로 고른다. 세 호출이 모두 한도를
채우면 600ms, 최대 대기까지 합치면 750ms다. 남은 50ms는 결과 저장 여유로 둔다. 이 값은 계산 연습을 위한 가정이다. 실제 한도는 호출 경로와 하위 서비스의 지연 분포로 정한다.

다음 의사코드는 이미 조정자 DB에 저장된 명령을 읽어 실행한다. `deadline`은 워커가 한 번 실행될 때의 전체 마감이다. 하위 클라이언트가 내부에서 별도로 재시도하지 않으며, 호출 한도에는 연결과 응답
수신을 포함한다고 가정한다.

```text
action = LOOKUP if previousOutcome == UNKNOWN else SEND
for attempt in [1, 2, 3]:
    remaining = deadline - now() - 50ms
    if remaining <= 0: break
    reply = call(action, originalCommand, timeout=min(200ms, remaining))
    if reply.matchesAndIsFinal(): return reply.result
    if reply.needsInvestigation(): return pauseWithEvidence(reply)
    if attempt == 3: break
    action = SEND if reply.isAbsent() and participantIsIdempotent else LOOKUP
    sleepAtMost(random(0, 50ms * 2^(attempt - 1)), deadline - 50ms)
return defer(originalCommand, UNKNOWN)
```

### 시간을 기록하면 마지막 행동이 달라진다

0ms에 전송을 시작해 200ms에 타임아웃이 났다고 하자. 무작위 대기가 30ms였다면 230ms부터 조회한다. 290ms에 `APPLIED`를 받으면 90ms 뒤의 재시도를 예약할 이유가 없다. 반대로 같은
시점에 빈 결과를 받고 다음 대기가 90ms로 뽑히면 380ms에 원래 명령을 다시 보내고 늦어도 580ms까지 기다린다. 실행이 다른 작업에 밀려 760ms에야 깨어나면 50ms를 남길 수 없으므로 전송하지 않고
다음 실행으로 넘긴다.

첫 요청에서 타임아웃이 나면 두 번째는 조회다. 조회에서 결과가 아직 보이지 않을 때만 이 예의 세 번째 시도가 재전송이 될 수 있다. 이때도 재전송이 안전한 근거는 참가자의 작업 키 처리 계약이다. 빈 조회 직후
원래 요청이 완료될 수 있으므로 빈 응답을 미차감의 증거로 쓰지 않는다.

> [!NOTE]
> **공식
문서** [AWS · 타임아웃과 재시도](https://aws.amazon.com/builders-library/timeouts-retries-and-backoff-with-jitter/) · [AWS · 요청 키와 멱등성](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/)

## 3. 재시도를 끝낸 다음 주문은 어디에 남는가

워커가 세 번 시도하고 HTTP 라이브러리가 각 호출마다 세 번씩 시도한다면 하위 서비스에는 최대 아홉 번 도달한다. 하나의 계층에서 시도 횟수와 시간 예산을 관리하고, 다음 워커가 다시 실행될 때도 저장된 누적
횟수와 최초 시각을 읽는다. 개별 실행의 한도만 두면 워커 재시작 때마다 무한히 새 예산을 얻는다.

조정자에 주문 ID, 단계, 작업 ID, 시도별 동작과 소요 시간, 마지막 관찰, 다음 조회 시각을 남긴다. 계정 원문이나 인증 정보는 로그에 복사하지 않는다. 누적 한도까지 소진하면 자동 호출을 멈추고 조사
대상으로 표시한다. 주문은 계속 `PENDING`이다.

검증할 때는 테스트 참가자가 첫 호출을 커밋하고 응답만 버리게 한다. 다음 조회가 성공하면 전송 1회, 조회 1회, 원장 차감 1건이 기대값이다. 반대로 세 번 모두 결과를 모르면 포인트 단계의 `UNKNOWN`만
기록되고 재고 복원 호출과 주문 생성 호출은 모두 0회여야 한다.

> [!NOTE]
> **공식
문서** [AWS · 타임아웃과 재시도](https://aws.amazon.com/builders-library/timeouts-retries-and-backoff-with-jitter/) · [AWS · Saga 조정자의 책임](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/saga-orchestration.html) · [AWS · 요청 키와 멱등성](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/)
