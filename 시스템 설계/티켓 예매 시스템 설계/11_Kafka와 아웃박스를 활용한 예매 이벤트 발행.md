# Kafka와 아웃박스를 활용한 예매 이벤트 발행

준호의 결제 P2가 승인됐다. 주문 O2를 저장한 뒤 알림을 보내기 직전에 예매 서버가 종료되면, 준호에게 티켓은 있지만 알림은 오지 않는다. 이때 결제를 다시 실행하지 않고 알림만 복구하려면 어떤 기록이 필요할까?

![PostgreSQL에서 확정 주문과 Outbox를 함께 커밋한다. Kafka 알림 소비자는 실패를 분류해 DLT에 격리하고, 원인을 수정한 건만 같은 eventId로 재처리한다. 대사 작업은 확정 주문, Outbox, 알림 작업을 대조해 누락을 확인한다.](image/11_transactional_outbox_and_kafka_notification.png)

## 1. 릴레이는 미발행 이벤트를 재시도한다

### 주문 O2에서 시작해 발행할 이벤트를 찾는다

주문 확정 트랜잭션에서 세 가지 변경을 커밋한다. E1의 A01을 `SOLD`로 바꾸고 주문 O2를 저장한 다음, 아직 발행하지 않은 `TicketConfirmed` 이벤트를 아웃박스에 추가한다. 셋 중 하나가
실패하면 모두 롤백한다.

| 필드          | 예시                | 용도                                        |
|---------------|---------------------|---------------------------------------------|
| `eventId`     | M17                 | 같은 메시지의 재전송을 식별한다.            |
| `orderId`     | O2                  | 주문과 연결하고 Kafka 메시지 키로 사용한다. |
| `eventType`   | TicketConfirmed     | 알림을 등록할 사건의 종류를 구분한다.       |
| `createdAt`   | 20:05:10            | 발행 대기 시간을 계산한다.                  |
| `publishedAt` | 처음에는 비어 있다. | 브로커의 발행 성공 응답을 확인한 뒤 채운다. |

여기서 메시지의 `eventId`인 M17과 공연 회차 경로의 `eventId`인 E1은 서로 다른 값이다. 메시지 본문에 회차까지 필요하면 `performanceId` 같은 별도 필드로 전달한다.

릴레이는 미발행 M17을 읽어 Kafka로 보낸다. 브로커가 저장한 직후 릴레이가 종료되면 DB에는 여전히 미발행 상태로 남는다. 재시작한 릴레이는 **같은 M17**을 다시 보낸다. 한 주문에서 여러 종류의 사건이
발생한다면 같은 주문을 같은 파티션으로 보내고 릴레이에서도 앞선 사건을 먼저 발행한다.

> [!NOTE]
> **공식
문서** [AWS · Transactional Outbox](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/transactional-outbox.html) · [PostgreSQL 18 · Transactions](https://www.postgresql.org/docs/18/tutorial-transactions.html) · [Kafka 4.3 · Design](https://kafka.apache.org/43/design/design/)

## 2. 소비자는 재전달과 외부 전송 결과를 관리한다

알림 소비자는 수신한 이벤트 ID로 알림 작업을 등록한다. 이 예제는 확정 이벤트당 알림 채널 하나만 사용하므로 `notification_job.event_id`에 유일 제약을 둔다.

```sql
INSERT INTO notification_job (event_id, order_id, status)
VALUES ('M17', 'O2', 'PENDING')
ON CONFLICT (event_id) DO NOTHING
RETURNING event_id;
```

처음에는 M17이 반환된다. 커밋 직후 소비자가 종료돼 같은 레코드를 다시 읽으면 반환 행은 없다. 기존 작업이 같은 O2에 해당하는지 확인하고, 작업이 DB에 남았다는 사실을 확인한 뒤 원본 오프셋을 진행한다.

### 작업 한 건이 전송 한 번을 보장하지는 않는다

전송 워커가 알림 제공자로부터 응답을 받기 전에 연결이 끊겼다. DB의 작업은 한 건이지만 제공자는 이미 알림을 보냈을 수 있다. 제공자가 멱등 키를 지원하면 M17을 유지하고, 조회가 가능하면 발송 내역부터
확인한다. 둘 다 지원하지 않으면 결과 미확인으로 표시해 중복 발송 가능성을 검토한다.

> [!NOTE]
> **공식
문서** [Kafka 4.3 · Design](https://kafka.apache.org/43/design/design/) · [PostgreSQL 18 · INSERT](https://www.postgresql.org/docs/18/sql-insert.html) · [AWS · Making Retries Safe](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/)

## 3. 브로커가 멈춰도 예매 상태를 확인한다

| 장애 실험의 시점                | 주문         | 아웃박스                | 알림 작업  |
|---------------------------------|--------------|-------------------------|------------|
| Kafka를 중단하고 P2를 확정한다. | O2 조회 가능 | M17 미발행              | 0건        |
| 30초 동안 브로커를 중단한다.    | O2 유지      | M17의 대기 시간 약 30초 | 0건        |
| Kafka를 복구하고 소비를 마친다. | O2 유지      | 발행 시각 기록          | 1건        |
| 같은 M17을 다시 전달한다.       | O2 유지      | 원래 이벤트 유지        | 여전히 1건 |

멈춘 30초 동안 초당 80건이 확정되면 미발행 이벤트는 2,400건 늘어난다. 복구 뒤 릴레이가 초당 200건을 보내고 신규 확정이 초당 80건이라면 초당 120건씩 줄어든다. 이론상 20초가 지나야 적체가
사라진다. 알림 소비 속도가 더 느리면 발행 적체가 사라진 뒤에도 알림은 계속 늦을 수 있다.

> [!NOTE]
> **공식
문서** [AWS · Transactional Outbox](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/transactional-outbox.html) · [Google SRE · Monitoring Distributed Systems](https://sre.google/sre-book/monitoring-distributed-systems/) · [Kafka 4.3 · Design](https://kafka.apache.org/43/design/design/)

## 4. 소비 실패를 DLT에 격리하고 필요한 건만 재처리한다

### 실패한 위치에 따라 복구 경로를 고른다

| 증상                                | 첫 조치                                      | 재처리 기준                                |
|-------------------------------------|----------------------------------------------|--------------------------------------------|
| 릴레이가 브로커에 연결하지 못했다.  | 아웃박스를 미발행으로 유지한다.              | 브로커 복구 후 M17을 다시 보낸다.          |
| 소비자가 알림 DB에 연결하지 못했다. | 예를 들어 1초, 2초, 4초 뒤 세 번 재시도한다. | 한도를 소진하면 격리한다.                  |
| 레코드를 역직렬화할 수 없다.        | 원본 바이트와 위치를 보존해 DLT로 보낸다.    | 변환기를 고치고 원본 이벤트 ID를 확인한다. |
| DLT 자체에 발행하지 못했다.         | 복구 실패를 전파한다.                        | 원본 오프셋이 넘어가지 않았는지 확인한다.  |

DLT(Dead Letter Topic)는 소비 중 처리할 수 없었던 레코드를 모으는 토픽이다. 예를 들어 파티션 2의 오프셋 41에서 오류가 나면 원본 토픽, 파티션 2, 오프셋 41과 오류 유형을 함께 남긴다.
M17을 해석할 수 없으면 아웃박스와 대조해 식별한 뒤 재전송한다.

Spring Kafka 3.3의 비트랜잭션 레코드 리스너에서는 `DefaultErrorHandler`와 `DeadLetterPublishingRecoverer`를 연결한다.
`setFailIfSendResultIsError(true)`와 발행 확인 제한 시간을 설정하고 DLT 전송에 실패한 41번이 재수신되는지 시험한다. 역직렬화 단계의 실패도 복구 경로로 넘기려면
`ErrorHandlingDeserializer` 등으로 실패 정보를 전달하고 원본 바이트를 발행할 수 있게 구성한다.

트랜잭션 리스너라면 롤백 뒤 `DefaultAfterRollbackProcessor`를 새 트랜잭션에서 실행하고 `commitRecovered`와 `kafkaTemplate`을 설정해 DLT 발행과 복구할 원본
오프셋을 묶을 수 있다. 실제 외부 알림 발송은 이 Kafka 트랜잭션에 포함되지 않는다.

> [!NOTE]
> **공식
문서** [Spring Kafka 3.3 · Handling Exceptions](https://docs.spring.io/spring-kafka/reference/3.3/kafka/annotation-error-handling.html) · [Kafka 4.3 · Design](https://kafka.apache.org/43/design/design/)

## 5. 확정 주문과 알림 작업을 정기 대사한다

주문당 확정 이벤트가 한 건이고 예시 테이블에 해당 기간의 아웃박스가 보존돼 있다고 가정한다. 다음 SQL은 확정 주문이 있는데 발행 기록이나 알림 작업이 없는 경우를 찾는다. 발행 후 2분은 소비 지연을 허용하는
예시다.

```sql
SELECT o.order_id, e.event_id, e.published_at,
       CASE WHEN e.event_id IS NULL THEN 'NO_OUTBOX'
            WHEN e.published_at IS NULL THEN 'NOT_PUBLISHED'
            ELSE 'NO_JOB' END AS reason
FROM ticket_order o
LEFT JOIN outbox e ON e.order_id = o.order_id
                  AND e.event_type = 'TicketConfirmed'
LEFT JOIN notification_job n ON n.event_id = e.event_id
WHERE e.event_id IS NULL OR e.published_at IS NULL
   OR (n.event_id IS NULL AND e.published_at <= now() - interval '2 minutes');
```

`NO_OUTBOX`이면 먼저 보존 기간과 주문 확정 코드를 점검한다. `NOT_PUBLISHED`는 릴레이가 재시도할 대상이다. `NO_JOB`이면 소비 지연과 DLT를 확인한 뒤 원래 이벤트를 다시 처리한다.
알림 작업이 이미 있으면 발행 기록만으로 외부 재전송을 지시하지 않는다.

마지막으로 대사 작업과 DLT 재처리를 동시에 시작한다. 두 작업이 모두 M17을 집어도 알림 작업은 한 건만 남아야 한다. 전송이 성공했는지는 별도로 알림 작업의 상태와 제공자 기록을 비교한다.

> [!NOTE]
> **공식
문서** [PostgreSQL 18 · Table Expressions](https://www.postgresql.org/docs/18/queries-table-expressions.html) · [AWS · Transactional Outbox](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/transactional-outbox.html) · [PostgreSQL 18 · INSERT](https://www.postgresql.org/docs/18/sql-insert.html)
