# 재시도 백오프와 DLQ 및 관리자 재처리

새 이벤트 형식을 이해하지 못하는 소비자가 같은 메시지를 반복해서 받았다. 프로그램을 고친 뒤 DLQ의 메시지를 다시 꺼낼 때도 기존 지급이 어디까지 진행됐는지 먼저 확인한다.

## 1. 일시 장애만 정해진 예산 안에서 재시도한다

예를 들어 DB 경합이나 일시적인 Queue 연결 오류는 최대 시도 횟수와 전체 기한 안에서 재시도한다. 재시도 번호를 0부터 세어 `min(60초, 1초 × 2^번호)`를 상한으로 두고, 0부터 상한 사이에서
지연을 뽑으면 같은 시각에 실패한 작업의 재시도를 분산할 수 있다. 숫자는 실습 값이다.

이벤트 형식 오류를 반복 수신하면 SQS의 `maxReceiveCount` 정책으로 DLQ에 격리할 수 있다. 외부 송금 응답을 잃은 건은 지급 상태에 미확인으로 남겨 대조한다. DLQ의 수신 횟수와 외부 지급
결과는 별도로 판정한다.

![재시도 예산을 소진한 메시지가 DLQ로 이동하고 운영자가 지급 상태를 대조해 재처리하는 흐름](image/12_dlq_replay.png)

첫 네 번의 대기 상한은 1초, 2초, 4초, 8초다. 무작위로 뽑은 예시 지연이 각각 0.4초, 1.5초, 3초, 6초라면 대기만 10.9초다. 전체 허용 시간이 10초라면 네 번째 대기를 예약하기 전에 호출 소요
시간까지 더해 예산 초과를 판단한다. 이벤트 해석 오류라면 같은 코드를 그대로 반복해도 해결되지 않는다.

> [!NOTE]
> **공식
문서** [AWS 지수 백오프와 지터](https://aws.amazon.com/blogs/architecture/exponential-backoff-and-jitter/) · [AWS 타임아웃과 재시도](https://aws.amazon.com/builders-library/timeouts-retries-and-backoff-with-jitter/) · [SQS DLQ 정책](https://docs.aws.amazon.com/AWSSimpleQueueService/latest/SQSDeveloperGuide/sqs-dead-letter-queues.html) · [PostgreSQL 18 트랜잭션 재시도](https://www.postgresql.org/docs/18/mvcc-serialization-failure-handling.html)

## 2. 운영자가 지급 상태를 확인한 뒤 재처리한다

지급 ID와 원래 `event_id`로 처리 이력과 `payout_attempt`를 조회한다. 이미 완료한 지급은 실행을 건너뛰고 `BROADCAST_UNKNOWN`은 같은 해시를 대조하는 작업으로 보낸다. 원인이
해소돼 재수신이 필요한 메시지는 같은 업무 `event_id`를 유지해 정상 소비자의 멱등 경로로 돌린다.

SQS의 DLQ 재전송은 새 큐 `messageID`와 `enqueueTime`을 부여하며 일괄 작업 중 메시지를 필터링하거나 수정할 수 없다. 건별 승인이 필요하면 운영 도구가 승인 대상 이벤트를 따로 선택하고
승인자·사유·대상·결과를 기록한다. 일괄 재전송은 낮은 속도부터 시작해 원본 Queue와 소비자 적체를 확인하면서 올린다.

예를 들어 DLQ에 500건이 있고 그중 10건만 검토가 끝났다면 일괄 재전송으로 이 10건만 골라낼 수 없다. 개별 승인 도구는 원본 업무 이벤트 E1과 승인 기록을 연결한다. 재처리 요청 번호를 새로 만들더라도
메시지 본문에 있던 E1을 바꾸지 않는다.

> [!NOTE]
> **공식
문서** [SQS DLQ 재전송](https://docs.aws.amazon.com/AWSSimpleQueueService/latest/SQSDeveloperGuide/sqs-configure-dead-letter-queue-redrive.html) · [AWS 멱등 재시도](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/) · [Ethereum RPC 트랜잭션 조회](https://ethereum.org/developers/docs/apis/json-rpc/#eth-gettransactionbyhash)

## 3. 기존 지급이 재실행되지 않는지 검증한다

오류 수정 뒤 완료 건, 미확인 건, 처음 실행 가능한 건을 각각 재처리한다. 완료 건의 신규 시도가 0건이고 미확인 건이 기존 해시를 사용하며, 처음 실행할 건만 새 시도를 준비하는지 확인한다.

| 재처리 전 기록                       | 허용할 작업                 | 새 실행 시도 수 |
|--------------------------------------|-----------------------------|-----------------|
| `po_123` 완료, H1 확정               | 처리 결과 반환              | 0               |
| `po_124` 제출 결과 미확인, H2 보유   | H2 대조 예약                | 0               |
| `po_125` 접수만 성공, 실행 기록 없음 | 처리 권한 확보 후 최초 준비 | 1               |

세 건을 한 번 더 재처리해도 마지막 행의 시도 수가 누적 1건으로 유지돼야 한다.

> [!NOTE]
> **공식
문서** [SQS DLQ 정책](https://docs.aws.amazon.com/AWSSimpleQueueService/latest/SQSDeveloperGuide/sqs-dead-letter-queues.html) · [SQS DLQ 재전송](https://docs.aws.amazon.com/AWSSimpleQueueService/latest/SQSDeveloperGuide/sqs-configure-dead-letter-queue-redrive.html) · [Ethereum eth_getTransactionReceipt](https://ethereum.org/developers/docs/apis/json-rpc/#eth-gettransactionreceipt)
