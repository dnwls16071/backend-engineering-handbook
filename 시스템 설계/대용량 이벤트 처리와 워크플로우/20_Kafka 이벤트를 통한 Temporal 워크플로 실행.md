# Kafka 이벤트를 통한 Temporal 워크플로 실행

`workflow.orders`의 한 레코드에서 Temporal 실행 하나를 시작한다. 시작 요청은 성공했지만 Kafka 오프셋을 커밋하기 전에 앱이 멈추면 같은 레코드를 다시 받을 수 있다. 이때 처음 사용했던
실행 식별자를 재현할 수 있어야 한다.

## 1. 리스너에서 입력을 검사하고 멱등하게 시작한다

![Kafka가 주문 이벤트를 전송하면 Spring 리스너는 eventId로 고정 Workflow ID를 만들어 시작을 요청한다. 같은 이벤트가 재전달되면 동일 ID를 써서 실행 중인 ID의 충돌과 완료된 실행 ID의 재사용을 막는다. 리스너는 이미 시작됨을 같은 이벤트의 재전달로 처리한다.](image/20_kafka_temporal_workflow_start_deduplication.png)

### 먼저 어느 쪽에 성공을 기록해야 할까?

이 구간에는 서로 다른 두 기록이 있다. Kafka에는 ‘이 그룹이 다음에 읽을 위치’가 남고 Temporal에는 ‘이 사건으로 시작한 실행’이 남는다. 둘은 서로의 기록을 확인하고 한 번에 커밋하는 관계가 아니다.
프로세스가 두 작업 사이에서 멈출 수 있다고 놓고 순서를 정해 보자.

파티션 0의 오프셋 41에서 사건 E1을 읽었다. 먼저 Kafka에 42를 커밋하고 실행을 시작하려 했는데 앱이 종료됐다. 다시 시작한 리스너는 42부터 읽는다. E1의 실행은 어디에도 없고 E1을 다시 전달해 줄
정상적인 소비 기회도 지나갔다.

이번에는 E1의 실행을 먼저 시작한 뒤 42를 커밋하려다 종료됐다고 하자. Kafka의 커밋 위치가 여전히 41이라 리스너는 E1을 다시 받는다. 이때 두 번째 시작 요청이 첫 번째 요청과 같은 사건임을 알아볼 수
있다면 이미 만든 실행을 유지할 수 있다. 그래서 실습은 시작을 먼저 하고 그 사이에 생길 수 있는 중복을 식별자로 해결한다.

### 같은 사건을 다시 알아보는 기준

`src/main/kotlin/workflowlab/OrderEventListener.kt`를 추가한다. 본문에서 읽은 `eventId`가 `c895b567-390b-47bd-9ac0-cde78bf31c15`이면
Workflow ID는 항상 `order-event-c895b567-390b-47bd-9ac0-cde78bf31c15`가 된다.

- **주문 ID**는 여러 사건에서 같을 수 있다. 주문 번호만 사용하면 같은 주문에서 발생한 별개의 사건을 한 실행으로 합칠 수 있다.
- **Kafka 오프셋**은 같은 내용을 새 레코드로 발행하면 달라진다. 오프셋으로 ID를 만들면 재발행한 이벤트가 새 실행을 시작한다.
- **이벤트 ID**는 재전달과 재발행에도 유지한다. 아웃박스의 같은 ID가 같은 입력을 뜻한다는 전제에서 사용한다.

```kotlin
// OrderEventListener.kt
package workflowlab

import com.fasterxml.jackson.module.kotlin.jacksonObjectMapper
import com.fasterxml.jackson.module.kotlin.readValue
import io.temporal.api.enums.v1.WorkflowIdConflictPolicy
import io.temporal.api.enums.v1.WorkflowIdReusePolicy
import io.temporal.client.WorkflowClient
import io.temporal.client.WorkflowExecutionAlreadyStarted
import io.temporal.client.WorkflowOptions
import org.springframework.context.annotation.Bean
import org.springframework.context.annotation.Configuration
import org.springframework.kafka.annotation.KafkaListener
import org.springframework.kafka.listener.CommonContainerStoppingErrorHandler
import org.springframework.kafka.listener.CommonErrorHandler
import org.springframework.stereotype.Component
import java.util.UUID

@Component
class OrderEventListener(private val client: WorkflowClient) {
    private val mapper = jacksonObjectMapper()

    @KafkaListener(topics = ["workflow.orders"])
    fun onOrder(payload: String) {
        val event = mapper.readValue<OrderRequested>(payload)
        require(event.type == "OrderRequested" && event.orderId.length in 1..64)
        require(UUID.fromString(event.eventId).toString() == event.eventId)

        val stub = client.newUntypedWorkflowStub(
            ORDER_WORKFLOW_TYPE,
            WorkflowOptions.newBuilder()
                .setWorkflowId("order-event-" + event.eventId)
                .setTaskQueue(ORDER_QUEUE)
                .setWorkflowIdConflictPolicy(WorkflowIdConflictPolicy.WORKFLOW_ID_CONFLICT_POLICY_FAIL)
                .setWorkflowIdReusePolicy(WorkflowIdReusePolicy.WORKFLOW_ID_REUSE_POLICY_REJECT_DUPLICATE)
                .build(),
        )
        try {
            stub.start(event)
        } catch (_: WorkflowExecutionAlreadyStarted) {
            // The source outbox binds this event ID to one immutable input.
        }
    }
}

@Configuration
class KafkaFailureConfig {
    @Bean
    fun kafkaErrorHandler(): CommonErrorHandler = CommonContainerStoppingErrorHandler()
}
```

`onOrder`는 이벤트 유형, 주문 번호 길이와 UUID 표기를 검사한다. 같은 ID로 실행 중이면 `FAIL`이 충돌을 거절한다. 이미 닫힌 실행이 보존돼 있다면 `REJECT_DUPLICATE`가 재사용을
거절한다. 이때 발생하는 `WorkflowExecutionAlreadyStarted`만 잡고 리스너를 정상 종료한다.

### 왜 거절 정책을 두 개나 지정할까?

첫 리스너가 시작 요청을 보낸 뒤 응답을 받지 못했다고 하자. 연결 복구가 1초 만에 끝나면 기존 실행은 아직 처리 중일 수 있다. 1분 뒤라면 이미 끝났을 수도 있다. 입력은 같은데 두 번째 요청이 도착한 시각에
따라 서버가 판단할 대상이 달라진다.

- **충돌 정책**은 같은 namespace에 같은 Workflow ID로 열려 있는 실행이 있을 때의 선택이다. 여기서는 기존 실행을 중단시키지 않고 새 시작 요청을 거절한다.
- **재사용 정책**은 같은 Workflow ID로 이미 닫힌 실행이 남아 있을 때의 선택이다. 종료 상태가 성공인지 실패인지에 관계없이 이 실습은 새 시작을 거절한다.

Workflow ID는 발행된 사건으로부터 다시 만들 수 있는 이름이고 Run ID는 실제로 만들어진 한 실행을 구별하는 값이다. 중복 여부를 확인할 때는 같은 Workflow ID를 조회한 다음 원래의 Run
ID가 그대로인지 본다. Workflow ID만 같아도 실행이 새로 만들어졌을 가능성까지 배제할 수는 없다.

이 코드는 기존 실행의 본문과 새 본문을 비교하지 않는다. 같은 ID에 주문만 바뀐 메시지를 보내면 충돌을 재전달로 오인할 수 있다. 발행자가 ID와 본문을 불변으로 유지할 수 없는 환경에서는 기존 입력을 대조하고
불일치한 메시지를 격리하는 단계가 필요하다.

> [!NOTE]
> **공식
문서** [Spring Kafka 3.3 · KafkaListener](https://docs.spring.io/spring-kafka/reference/3.3/kafka/receiving-messages/listener-annotation.html) · [Temporal · Workflow ID and Run ID](https://docs.temporal.io/workflow-execution/workflowid-runid) · [Temporal SDK 1.31.0 · WorkflowClient](https://github.com/temporalio/sdk-java/blob/v1.31.0/temporal-sdk/src/main/java/io/temporal/client/WorkflowClient.java) · [Temporal SDK 1.31.0 · WorkflowOptions](https://github.com/temporalio/sdk-java/blob/v1.31.0/temporal-sdk/src/main/java/io/temporal/client/WorkflowOptions.java) · [AWS · Transactional Outbox](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/transactional-outbox.html) · [Kafka 3.9 · 소비 위치와 커밋 위치](https://kafka.apache.org/39/javadoc/org/apache/kafka/clients/consumer/KafkaConsumer.html)

## 2. 재전달과 실패를 복구할 수 있게 둔다

시작 요청에 대한 네트워크 시간 초과는 실패 여부를 알려 주지 않는다. 요청이 서버에 도착하기 전에 끊겼다면 실행이 없고, 서버가 요청을 기록한 직후 응답이 끊겼다면 실행이 있다. 두 상황을 클라이언트 로그 한 줄로
구별하기 어렵다. 그래서 요청을 보낼 때마다 새 ID를 만들지 않고 같은 입력에서 같은 ID를 계산한다. 첫 상황에서는 실행을 새로 만들고 두 번째 상황에서는 중복 거절을 받게 된다.

단, 이 결론은 **같은 서버와 namespace에서 기존 실행을 식별할 수 있고 같은 ID가 같은 입력을 의미하는 동안**에만 유효하다. 다른 namespace를 바라보며 재발행하거나 이력을 지운 개발 서버를 다시
띄우면 전제부터 달라진다.

| 중단 시점                                   | 재시작 시 관찰할 사실                               | 처리 기준                                                           |
|---------------------------------------------|-----------------------------------------------------|---------------------------------------------------------------------|
| JSON을 읽기 전에 입력이 깨졌다.             | 해당 위치에서 같은 변환 오류가 난다.                | 원본과 기대 스키마를 비교하고 복구하거나 격리한다.                  |
| 시작 요청을 보냈지만 응답이 유실됐다.       | 서버에 실행이 있을 수도 있다.                       | 예외를 전파한다. 연결을 복구한 뒤 같은 ID로 다시 시도한다.          |
| 시작은 수락됐지만 Kafka 커밋 전에 중단됐다. | 같은 레코드가 이미 시작한 ID를 만든다.              | 동일한 입력이라는 전제에서 기존 실행에 맡기고 소비 위치를 진행한다. |
| 시작 후 Activity가 재시도를 소진했다.       | Kafka lag은 0이어도 Workflow가 실패 상태일 수 있다. | 해당 Run ID의 이력과 처리 행을 대조하고 실패 원인을 복구한다.       |

`CommonContainerStoppingErrorHandler`가 리스너 예외를 받으면 소비 컨테이너를 멈춘다. 앱 프로세스와 Worker가 여전히 살아 있을 수 있으므로 프로세스 생존만 감시해서는 이 중단을
발견하지 못한다.

**이미 시작한 실행이 있다는 응답은 업무 성공을 뜻하지 않는다.** 실패로 닫힌 실행도 재사용 제한의 영향을 받는다. 반대로 이력 보존 기간이 지나 기존 실행을 찾을 수 없으면 같은 ID로 새 실행이 만들어질 수
있다. 장기 재처리 때에도 처리 테이블의 이벤트 키가 필요하다.

> [!NOTE]
> **공식
문서** [Spring Kafka 3.3 · Listener Containers](https://docs.spring.io/spring-kafka/reference/3.3/kafka/receiving-messages/message-listener-container.html) · [Spring Kafka 3.3 · Handling Exceptions](https://docs.spring.io/spring-kafka/reference/3.3/kafka/annotation-error-handling.html) · [Temporal · Workflow ID and Run ID](https://docs.temporal.io/workflow-execution/workflowid-runid) · [Temporal · Activities](https://docs.temporal.io/activities)
