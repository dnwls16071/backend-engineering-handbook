# Spring Boot의 Temporal 워커 설정

Kafka 리스너가 Workflow 시작 요청을 보냈지만 주문 처리 행이 생기지 않는다. 리스너와 Worker가 같은 애플리케이션에 있어도 각각 어느 서버와 큐를 사용하는지 확인해야 한다.

## 1. Worker를 등록한 뒤 시작한다

![한 Spring Boot 앱에서 리스너는 WorkflowClient로 실행을 요청한다. Worker는 같은 namespace와 큐 이름을 사용해 Workflow 작업과 Activity 작업을 각각 폴링한다.](image/18_temporal_worker_routing.png)

### 누가 Java 코드를 실행하는가

로컬 개발 서버를 띄워도 서버에는 우리가 작성한 `OrderWorkflowImpl` 클래스가 없다. 서버는 어느 실행에 무슨 작업이 필요한지 관리하고, 그 코드를 가진 애플리케이션이 작업을 가져가 실행한다. 작업을
요청하는 쪽을 **클라이언트**, 실제 구현을 실행하는 쪽을 **Worker**라고 한다. 한 JVM 안에 두 역할을 함께 둘 수도 있고 별도 프로세스로 나눌 수도 있다.

이 구분은 요청이 흐르는 방향에서 드러난다. 리스너는 서버에 실행을 만들어 달라고 요청한다. Worker도 서버를 향해 ‘내가 처리할 수 있는 작업을 달라’고 요청한다. 준비된 작업이 없을 때는 서버가 요청을 일정
시간 열어 두는 롱 폴링 방식을 쓴다. 서버가 앱의 HTTP 주소를 알아내 콜백을 보내는 과정은 없다. 따라서 `web-application-type: none`인 앱에서도 Worker가 동작한다.

### 실행 이름과 작업 큐 이름을 바꾸면 무엇이 달라질까?

식별자는 서로 다른 질문에 답한다. `default`는 어느 namespace에서 실행을 찾는지, `order-processing`은 어떤 Worker에게 일을 보낼지, `ProcessOrder`는 그 Worker가
등록한 구현 중 어떤 Workflow를 사용할지 정한다. 마지막으로 `order-event-…`는 같은 유형의 주문 처리 중에서 **어느 사건에 대한 실행인지**를 구별한다.

큐 이름만 바꾸면 작업을 기다리는 Worker와 만나지 못할 수 있다. 반대로 같은 큐를 사용해도 Worker에 요청한 유형이 등록돼 있지 않으면 작업을 받아 놓고도 해당 구현을 실행할 수 없다. 앞의 문제는 작업을
가져가기 전, 뒤의 문제는 작업을 가져간 뒤에 발생한다. 이 차이를 염두에 두고 빈을 조립한다.

`src/main/kotlin/workflowlab/TemporalConfig.kt`에 다음 빈을 정의한다. 19번의 `OrderWorkflowImpl`과 `OrderActivitiesImpl`이 있어야 컴파일할 수
있다.

| 조립 순서                   | 이 실습에서 설정하는 값 | 담당하는 일                                                        |
|-----------------------------|-------------------------|--------------------------------------------------------------------|
| 1. `WorkflowServiceStubs`   | `127.0.0.1:7233`        | 로컬 Temporal 서버로 gRPC 요청을 보낸다.                           |
| 2. `WorkflowClient`         | `default` namespace     | 리스너가 실행을 시작할 때 쓰고 WorkerFactory에도 전달한다.         |
| 3. `WorkerFactory`와 Worker | `order-processing`      | Workflow 구현 클래스와 Spring이 만든 Activity 인스턴스를 등록한다. |
| 4. Spring 빈 초기화         | `start`                 | 등록이 끝난 뒤 작업 폴링을 시작한다.                               |

```kotlin
// TemporalConfig.kt
package workflowlab

import io.temporal.client.WorkflowClient
import io.temporal.client.WorkflowClientOptions
import io.temporal.serviceclient.WorkflowServiceStubs
import io.temporal.serviceclient.WorkflowServiceStubsOptions
import io.temporal.worker.WorkerFactory
import org.springframework.beans.factory.annotation.Value
import org.springframework.context.annotation.Bean
import org.springframework.context.annotation.Configuration

const val ORDER_QUEUE = "order-processing"

@Configuration
class TemporalConfig {
    @Bean(destroyMethod = "shutdown")
    fun temporalStubs(
        @Value("\${TEMPORAL_TARGET:127.0.0.1:7233}") target: String,
    ): WorkflowServiceStubs = WorkflowServiceStubs.newServiceStubs(
        WorkflowServiceStubsOptions.newBuilder().setTarget(target).build(),
    )

    @Bean
    fun temporalClient(
        stubs: WorkflowServiceStubs,
        @Value("\${TEMPORAL_NAMESPACE:default}") namespace: String,
    ): WorkflowClient = WorkflowClient.newInstance(
        stubs, WorkflowClientOptions.newBuilder().setNamespace(namespace).build(),
    )

    @Bean(initMethod = "start", destroyMethod = "shutdown")
    fun orderWorkerFactory(client: WorkflowClient, activities: OrderActivitiesImpl): WorkerFactory {
        val factory = WorkerFactory.newInstance(client)
        val worker = factory.newWorker(ORDER_QUEUE)
        worker.registerWorkflowImplementationTypes(OrderWorkflowImpl::class.java)
        worker.registerActivitiesImplementations(activities)
        return factory
    }
}
```

`registerWorkflowImplementationTypes`에는 Workflow **클래스**를 넘긴다. Activity는 `JdbcTemplate`을 주입받아야 하므로 Spring이 만든 **인스턴스**를
넘긴다. 여러 작업이 같은 Activity 인스턴스를 사용할 수 있어 현재 주문 ID는 인스턴스 필드에 보관하지 않고 메서드 인자로 전달한다.

예를 들어 Activity 인스턴스의 `currentOrderId` 필드에 주문 번호를 넣고 사용한다고 하자. 첫 호출이 주문 A를 넣은 뒤 DB 연결을 기다리는 사이 두 번째 호출이 같은 필드에 B를 덮어쓸 수
있다. 첫 호출이 연결을 얻어 필드를 읽으면 A의 실행에서 B를 처리하게 된다. 실습 코드가 `event.orderId`를 호출마다 전달하고 Activity 객체에는 JDBC 의존성만 보관하는 이유다.

### 시작 요청이 수락됐는데 실행이 멈춰 있을 때

20번의 리스너가 `order-processing`에 실행을 요청하고 Worker만 `order-process`를 폴링한다고 가정하자. 서버는 실행을 접수할 수 있지만 원래 큐의 작업을 이 Worker가 가져가지
못한다. 22번에서 앱을 실행한 뒤 다음 명령으로 실제 폴링 대상을 확인한다.

```bash
temporal task-queue describe --task-queue order-processing --namespace default
```

`Pollers`에서 `workflow`와 `activity`를 따로 확인한다. 같은 큐 이름을 사용해도 작업 유형이 다르다. 최근 폴링 시각과 실행 이력을 함께 본다. 첫 Workflow 작업이 시작되지 않았는지,
Workflow가 Activity를 예약한 뒤 대기하는지에 따라 확인할 등록 코드가 달라진다.

앱 종료 시 Spring이 `shutdown`을 호출하도록 구성했다. 진행 중인 외부 쓰기가 끝났는지까지 이 호출만으로 판단할 수는 없다. 재시작 시의 중복 쓰기는 19번에서 이벤트 키로 처리한다.

> [!NOTE]
> **공식
문서** [Temporal SDK 1.31.0 · WorkerFactory](https://github.com/temporalio/sdk-java/blob/v1.31.0/temporal-sdk/src/main/java/io/temporal/worker/WorkerFactory.java) · [Temporal SDK 1.31.0 · WorkflowClient](https://github.com/temporalio/sdk-java/blob/v1.31.0/temporal-sdk/src/main/java/io/temporal/client/WorkflowClient.java) · [Temporal SDK 1.31.0 · WorkflowServiceStubs](https://raw.githubusercontent.com/temporalio/sdk-java/v1.31.0/temporal-serviceclient/src/main/java/io/temporal/serviceclient/WorkflowServiceStubs.java) · [Temporal · Task Queues](https://docs.temporal.io/task-queue) · [Temporal CLI · Task Queue](https://docs.temporal.io/cli/command-reference/task-queue) · [Temporal · Worker와 작업 처리](https://docs.temporal.io/workers) · [Temporal Java · Activity 구현과 동시 실행](https://docs.temporal.io/develop/java/activities/basics)
