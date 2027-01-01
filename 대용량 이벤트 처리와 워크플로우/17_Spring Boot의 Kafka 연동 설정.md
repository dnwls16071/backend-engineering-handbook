# Spring Boot의 Kafka 연동 설정

주문 서비스가 아웃박스에 쓴 JSON은 Kafka의 `workflow.orders` 토픽을 지나 리스너에 문자열로 도착한다. 리스너가 해야 할 일은 `ProcessOrder` 실행을 시작하는 것이다. 처리 결과를
MySQL에 남기는 일은 Activity가 맡는다.

## 1. Kafka와 Activity DB의 설정을 분리한다

`src/main/resources/application.yml`에 다음 설정을 저장한다. 기본 주소는 호스트에서 앱을 실행하고 MySQL과 Kafka는 Compose에서 실행하는 경우다. 비밀번호는 앱 실행 시
`WORKFLOW_DB_PASSWORD`로 전달한다.

```yaml
spring:
  main:
    web-application-type: none
  kafka:
    bootstrap-servers: ${KAFKA_BOOTSTRAP:127.0.0.1:19092}
    consumer:
      group-id: order-workflow
      auto-offset-reset: earliest
      enable-auto-commit: false
      key-deserializer: org.apache.kafka.common.serialization.StringDeserializer
      value-deserializer: org.apache.kafka.common.serialization.StringDeserializer
    listener:
      ack-mode: record
  datasource:
    url: ${WORKFLOW_DB_URL:jdbc:mysql://127.0.0.1:13306/workflow_lab}
    username: ${WORKFLOW_DB_USER:workflow_app}
    password: ${WORKFLOW_DB_PASSWORD}
```

### 문자열이 주문 객체가 되기까지

Kafka 레코드의 키와 값은 바이트로 전달된다. 이 예제에서는 Connect가 키를 주문 번호 문자열로, 값을 JSON으로 직렬화한다. Spring 앱의 Kafka 컨슈머는 `StringDeserializer`로
각각의 바이트를 문자열로 바꾼다. 여기까지만으로는 어떤 필드가 UUID인지, 주문 번호가 비어 있는지 알 수 없다. 20번의 `onOrder(payload: String)`가 문자열을 받아 Jackson으로
`OrderRequested`를 만드는 시점에 비로소 필드를 구별한다.

예를 들어 값이 `{"orderId":"lab-order-01"}`이라면 문자열로 읽는 단계는 통과한다. 하지만 생성자가 요구하는 `eventId`와 `type`이 없어 객체를 만들 수 없다. 따라서 이 레코드
때문에 소비가 멈췄다면 브로커에 다시 연결하기 전에 Connect가 발행한 JSON과 Kotlin 생성자의 입력을 대조해야 한다. 반대로 JDBC 연결 실패는 그 객체로 실행을 시작하고 Activity가 동작한 뒤의
문제다.

키와 값의 역할도 다르다. Kafka 키는 같은 주문의 사건을 어느 파티션으로 보낼지 정할 때 사용한다. 여기서 리스너 메서드는 본문만 인자로 받으므로 키와 본문의 주문 번호가 일치하는지 검사하지 않는다. 실습에서는
두 항목을 같은 원본에서 생성해 맞춘다.

| 항목                | 이 실습에서의 의미                                                         | 잘못 설정하면 나타나는 현상                                                     |
|---------------------|----------------------------------------------------------------------------|---------------------------------------------------------------------------------|
| `bootstrap-servers` | 호스트에서 Kafka의 게시 포트 19092로 연결한다.                             | 호스트 앱에 `kafka:29092`를 주면 Compose 내부 이름을 찾지 못할 수 있다.         |
| `group-id`          | `order-workflow` 그룹의 파티션별 커밋 위치를 사용한다.                     | 새 그룹 이름으로 바꾸면 기존 그룹의 위치를 이어받지 않는다.                     |
| `auto-offset-reset` | 저장된 위치가 없거나 유효하지 않을 때 남아 있는 가장 이른 위치부터 읽는다. | 유효한 커밋 위치가 있는데 `earliest`만 바꿔도 과거 레코드는 다시 읽히지 않는다. |
| 키·값 역직렬화      | 키 `lab-order-01`과 JSON 본문을 각각 문자열로 읽는다.                      | 본문이 이중 인코딩되면 문자열은 읽어도 객체 변환에서 실패할 수 있다.            |
| `datasource`        | 처리 테이블에 쓰고 조회할 `workflow_app` 계정으로 연결한다.                | Kafka 소비가 끝나도 JDBC 권한이 없으면 Activity가 실패할 수 있다.               |

> [!NOTE]
> **공식
문서** [Spring Boot 3.5 · Application Properties](https://docs.spring.io/spring-boot/3.5/appendix/application-properties/index.html) · [Kafka 3.9 · Consumer Configs](https://kafka.apache.org/39/configuration/consumer-configs/) · [Debezium 3.6 · Outbox Event Router](https://raw.githubusercontent.com/debezium/debezium/v3.6.0.Final/documentation/modules/ROOT/pages/transformations/outbox-event-router.adoc) · [Docker Compose · Networking](https://docs.docker.com/compose/how-tos/networking/) · [Spring Boot 3.5 · Kafka 구성과 리스너](https://docs.spring.io/spring-boot/3.5/reference/messaging/kafka.html)

## 2. 정상 반환과 실패를 오프셋 정책에 연결한다

![파티션 0의 오프셋 41을 처리한 리스너가 정상 반환하면 다음 위치 42를 커밋한다. 42에서 시작 요청에 실패하면 재시작 시 42부터 다시 읽는다.](image/17_listener_commit_position.png)

### 이미 가져온 레코드를 왜 다시 받을까?

파티션 0에서 오프셋 41, 42, 43 세 건이 한 번의 `poll()`로 반환됐다고 하자. Kafka 컨슈머가 다음에 가져올 **현재 위치**는 44까지 갈 수 있다. Spring의 리스너 컨테이너는 이미 가져온
세 건을 한 건씩 `onOrder`에 전달한다. 이때 그룹이 장애 후 복구에 사용할 **커밋 위치**는 아직 41일 수 있다.

만약 가져오자마자 44를 커밋해 버리고 첫 번째 주문을 처리하다가 프로세스가 종료되면 새 컨슈머는 44부터 읽는다. 아직 리스너에 전달하지 않은 42와 43까지 건너뛴다. 실습에서는 리스너가 각 사건을
Temporal에 넘겼다고 판단한 뒤 해당 위치를 진행하도록 다음 두 설정을 조합한다.

`enable-auto-commit: false`로 클라이언트의 주기적 자동 커밋을 끄고, Spring Kafka의 레코드 리스너에 `ack-mode: record`를 사용한다. 예를 들어 파티션 0의 현재 커밋
위치가 41이면 다음에 읽을 오프셋이 41이다.

- **오프셋 41**에서 Temporal이 시작을 수락하고 리스너가 정상 반환한다. 컨테이너가 다음 위치 42를 커밋한다. 아직 처리 결과 행이 없어도 가능하다.
- **오프셋 42**에서 JSON 변환 예외가 발생한다. 20번에서 등록하는 `CommonContainerStoppingErrorHandler`가 리스너 컨테이너를 멈춘다. 앞선 커밋이 성공했다면 재시작할 때
  42를 다시 읽는다.
- **같은 42에서 다시 실패**한다면 원본 키와 본문, 기대한 필드 이름을 대조한다. 잘못된 데이터가 그대로라면 앱만 재시작해도 같은 곳에서 멈춘다. 실패 토픽으로 옮기는 운영 정책을 쓴다면 원본
  토픽·파티션·오프셋과 실패 원인을 보존한 뒤 다음 위치로 진행한다.

여기서 ‘정상 반환’의 의미는 애플리케이션이 정한다. 시작 요청이 실패해도 예외를 로그에만 남기고 `return`하면 컨테이너는 그 레코드가 처리됐다고 간주할 수 있다. 반대로 시작이 성공하고 커밋 전에 프로세스가
종료되면 같은 입력을 다시 받는다. 앞의 경우는 작업을 잃을 수 있고, 뒤의 경우는 중복을 처리해야 한다. 20번에서 동일 이벤트의 중복 시작만 구별해서 처리하는 이유다.

### 오프셋을 커밋한 순서로 주문 처리가 끝날까?

같은 파티션에서 한 주문의 ‘접수’와 ‘취소’를 차례로 읽는 확장 사례를 보자. 접수 실행의 시작 응답을 받으면 리스너는 먼저 다음 위치를 커밋하고 취소를 읽을 수 있다. 접수 Activity가 DB 연결을 기다리는
동안 취소용 Workflow가 먼저 끝날 수도 있다. **읽은 순서, 시작을 요청한 순서, 업무 결과가 저장된 순서는 서로 다른 사실이다.** 둘을 반드시 순서대로 적용해야 한다면 주문 상태의 이전 버전을 조건으로
쓰기를 허용하거나, 한 주문의 상태 전이를 한 실행에서 조정하는 설계가 필요하다. 현재 실습은 `OrderRequested`만 처리한다.

커밋 위치와 토픽 끝 위치가 같다는 사실은 리스너가 따라잡았다는 뜻이다. 주문 후속 처리까지 끝났는지는 Temporal 실행 상태와 처리 테이블에서 확인한다.

> [!NOTE]
> **공식
문서** [Spring Kafka 3.3 · Listener Containers](https://docs.spring.io/spring-kafka/reference/3.3/kafka/receiving-messages/message-listener-container.html) · [Spring Kafka 3.3 · Handling Exceptions](https://docs.spring.io/spring-kafka/reference/3.3/kafka/annotation-error-handling.html) · [Kafka 3.9 · Consumer Configs](https://kafka.apache.org/39/configuration/consumer-configs/) · [Kafka 3.9 · 소비 위치와 커밋 위치](https://kafka.apache.org/39/javadoc/org/apache/kafka/clients/consumer/KafkaConsumer.html) · [Temporal · 실행 이력과 재생](https://docs.temporal.io/workflow-execution)
