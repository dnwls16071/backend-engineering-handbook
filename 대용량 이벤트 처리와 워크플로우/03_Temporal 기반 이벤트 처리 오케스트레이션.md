# Temporal 기반 이벤트 처리 오케스트레이션

주문 접수 이벤트를 읽은 리스너가 결과 저장까지 기다린다면 DB가 느려질 때 다음 주문의 수신도 늦어진다. 이 실습에서는 리스너가 워크플로 시작을 요청하고 워커가 후속 기록을 맡는다. 두 역할은 같은 Spring
Boot 프로세스 안에 있어도 종료 조건이 다르다.

## 1. 시작과 실행을 분리한다

![리스너는 Temporal이 시작을 수락하면 반환한다. 워커는 워크플로 작업을 받아 Activity를 예약하고 별도 Activity 작업에서 MySQL에 처리 행을 남긴다.](image/03_workflow_activity_boundaries.png)

`workflow.orders`에서 주문을 읽은 뒤 어떤 정보가 남는지 시간 순서로 따라가 보자.

1. 리스너가 `eventId` 앞에 `order-event-`를 붙여 Workflow ID를 만든다. `ProcessOrder` 실행을 요청할 때 Task Queue 이름으로 `order-processing`을
   지정한다.
2. Temporal이 시작을 수락하면 리스너가 반환한다. 자동 커밋을 끄고 `ack-mode: record`를 설정한 실습에서는 Spring Kafka 컨테이너가 반환 뒤 해당 레코드의 소비 위치를 커밋한다.
3. 워커가 워크플로 작업을 가져와 `recordProcessed` Activity를 예약한다. Activity 작업을 받은 워커가 JDBC로 처리 행을 저장하고 결과를 보고한다. 워크플로는 이 결과를 받아
   종료한다.

### 왜 작업을 두 종류로 나누는가

워크플로는 ‘다음에 무슨 일을 시킬까’를 결정한다. 워크플로 작업을 받은 워커가 `recordProcessed`를 호출하는 코드에 도달하면 SDK는 Activity 실행을 예약하는 명령을 만든다. Temporal은
그 결정을 이력에 남긴다. 워크플로 코드가 결과를 기다리는 동안 주문마다 DB 연결을 쥐고 있을 필요가 없다.

이제 Activity 작업을 폴링하는 워커가 입력을 받아 DB 연결을 얻고 INSERT를 실행한다. 성공 결과가 Temporal에 기록되면 다음 워크플로 작업에서 그 결과를 이용해 실행을 끝낼 수 있다. 이름이 같은
작업 큐를 쓰더라도 워크플로 작업과 Activity 작업은 구분된다. 하나의 워커 프로세스가 두 역할을 맡을 수도 있고, 앞선 작업을 처리한 프로세스가 없어져도 다른 워커가 이력을 바탕으로 이어 갈 수 있다.

그림은 가능한 실행 순서 중 하나다. 워커가 일을 시작하기 전에 Kafka의 커밋이 끝나야 한다는 제약은 없다. **워커가 기다리는 것은 Temporal의 작업이고 리스너가 기다리는 것은 시작 요청에 대한
응답이다.** 작업을 가져갈 워커가 없어도 시작 이력만 먼저 남을 수 있다.

> [!NOTE]
> **공식
문서** [Temporal SDK 1.31.0 · WorkflowClient](https://github.com/temporalio/sdk-java/blob/v1.31.0/temporal-sdk/src/main/java/io/temporal/client/WorkflowClient.java) · [Spring Kafka 3.3 · 오프셋 커밋](https://docs.spring.io/spring-kafka/reference/3.3/kafka/receiving-messages/message-listener-container.html) · [Temporal · 작업 큐](https://docs.temporal.io/task-queue) · [Temporal · 이벤트 이력](https://docs.temporal.io/encyclopedia/event-history) · [Temporal · 워크플로 결정성](https://docs.temporal.io/workflow-definition)

## 2. 장애 경계마다 멱등 키를 사용한다

| 끊긴 시점                                                 | 다시 실행될 수 있는 일                  | 중복을 구분하는 기준                                        |
|-----------------------------------------------------------|-----------------------------------------|-------------------------------------------------------------|
| Temporal은 실행을 만들었지만 리스너가 응답을 받지 못했다. | 같은 이벤트의 시작 요청                 | 같은 네임스페이스의 Workflow ID와 기존 실행 상태            |
| 워커가 작업 도중 종료됐다.                                | 저장된 이력에 따른 워크플로 코드 재실행 | 이력에 기록된 명령과 완료된 Activity 결과                   |
| 결과 행을 커밋한 뒤 Activity 응답이 유실됐다.             | 재시도 정책에 따른 DB 쓰기              | `processed_order_events.event_id` 기본 키와 기존 `order_id` |

### 재생과 재시도의 차이

처리 행을 기록한 뒤 워커가 종료된 두 경우를 비교해 보자. 첫 번째는 성공 결과가 Temporal에 도착했고, 워크플로를 종료하는 다음 작업이 남은 경우다. 새 워커가 처음부터 워크플로 코드를 실행하다가 같은
Activity 호출에 이르면 SDK가 이력에 남은 결과를 돌려준다. 코드의 해당 줄은 다시 거쳤지만 INSERT를 다시 실행할 필요는 없다. 이를 재생이라고 한다.

두 번째는 DB만 커밋을 마치고 Temporal에는 성공이 기록되지 않은 경우다. 이력만 보면 DB 요청이 수행되기 전에 워커가 종료된 경우와 구별할 수 없다. 타임아웃이 지나고 재시도 조건을 충족하면
Activity 본문이 다시 실행될 수 있다. 이때 DB에 남은 이벤트 ID를 확인해야 앞선 실행의 효과를 알아낸다.

이 차이에서 워크플로 코드의 결정성 조건도 나온다. 예를 들어 워크플로 코드가 현재 DB를 직접 조회해서 행이 없을 때만 Activity를 예약하도록 만들었다고 하자. 첫 실행에서는 행이 없었고 재생 시점에는 행이
있다. 똑같은 이력에서 처음에 만들었던 예약 명령이 이번에는 사라진다. 바뀔 수 있는 외부 조회를 Activity에 맡기면 완료 결과를 기록해 두고 재생할 때 같은 판단을 내릴 수 있다.

실습에서는 실행 중인 ID의 충돌과 이력이 보존된 종료 실행의 ID 재사용을 모두 거절한다. 이미 시작됐다는 사실만으로 성공을 판정할 수는 없다. 기존 실행이 실패로 끝났다면 재전달만 기다려도 새 실행이 만들어지지
않으므로 실패 이력과 처리 행을 함께 확인해야 한다.

> [!NOTE]
> **공식
문서** [Temporal · Workflow ID와 Run ID](https://docs.temporal.io/workflow-execution/workflowid-runid) · [Temporal · 이벤트 이력](https://docs.temporal.io/encyclopedia/event-history) · [Temporal · Activity 실행](https://docs.temporal.io/activities) · [MySQL 8.4 · 중복 키 처리](https://dev.mysql.com/doc/refman/8.4/en/insert-on-duplicate.html) · [Temporal · 워크플로 결정성](https://docs.temporal.io/workflow-definition)
