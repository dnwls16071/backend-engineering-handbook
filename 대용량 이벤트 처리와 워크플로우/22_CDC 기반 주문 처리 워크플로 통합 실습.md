# CDC 기반 주문 처리 워크플로 통합 실습

주문 하나를 접수한 뒤 같은 이벤트를 재발행한다. Kafka에서 읽은 레코드 수는 늘어나지만 같은 사건의 실행과 처리 결과는 하나로 유지되는지 확인한다. 마지막에는 Worker를 정지해 Kafka 소비와
Workflow 진행을 분리해서 관찰한다.

## 1. 로컬 서버와 앱을 실행한다

![주문과 아웃박스 커밋부터 Kafka 소비, Temporal 시작과 완료, MySQL 처리 기록까지 한 이벤트를 추적한다. 재발행하면 소비 위치만 바뀐다.](image/22_order_evidence.png)

21번의 컨테이너와 커넥터가 실행 중이고 초기 스냅샷이 끝났는지 확인한다. 아래 두 명령은 각각 다른 셸에서 실행한다. 첫 번째 셸의 개발 서버는 실습을 마칠 때까지 계속 켜 둔다. 두 번째 셸은 16~20번에서
작성한 Gradle 프로젝트 루트에서 시작한다.

```bash
# 셸 1
temporal server start-dev

# 셸 2
WORKFLOW_DB_PASSWORD=local-workflow-app ./gradlew bootRun
```

### 무엇이 준비돼야 첫 주문의 결과를 볼 수 있을까?

여기에는 서로 다른 두 실행 경로가 있다. MySQL에 주문을 넣으면 먼저 Debezium과 Kafka가 사건을 전달한다. 이때 앱이 꺼져 있어도 커넥터는 레코드를 발행할 수 있다. 두 번째 경로는 앱이 그 사건을
읽고 Temporal에 실행을 요청한 뒤 Worker가 결과를 쓰는 과정이다. 첫 경로만 정상이라면 토픽에 입력은 있어도 처리 행은 생기지 않는다.

처음에는 두 경로를 모두 켠 상태에서 같은 주문을 끝까지 추적한다. 이후에는 한 번에 한 조건만 바꾼다. 재발행 실험에서는 이벤트 ID를 고정하고 Kafka 레코드를 하나 더 넣는다. Worker 중단 실험에서는
Kafka를 거치지 않고 서버에 직접 시작을 요청한다. 두 실험의 진입점을 다르게 잡아야 중복 시작을 막는 장치와 작업 전달을 기다리는 동작을 각각 관찰할 수 있다.

앱의 시작 로그에서 `order-workflow` 그룹의 파티션 할당을 확인한다. 별도 확인용 셸에서 `temporal task-queue describe --task-queue order-processing`을
실행해 Workflow 작업과 Activity 작업을 받는 Worker가 있는지도 확인한다. 이후 Docker 명령은 `compose.yaml`이 있는 디렉터리에서 실행한다.

재현에 사용한 조합은 JDK 21, Gradle 8.13, Spring Boot 3.5.8, Temporal Java SDK 1.31.0, Temporal CLI 1.11.0, MySQL 8.4, Kafka 브로커
4.3.2, Debezium Connect 3.6이다. 로컬 개발 서버와 단일 브로커를 사용하므로 서버 장애 시의 데이터 내구성은 이 실습으로 검증할 수 없다.

> [!NOTE]
> **공식
문서** [Temporal CLI · Server](https://docs.temporal.io/cli/command-reference/server) · [Temporal SDK 1.31.0 · WorkerFactory](https://github.com/temporalio/sdk-java/blob/v1.31.0/temporal-sdk/src/main/java/io/temporal/worker/WorkerFactory.java) · [Spring Boot 3.5 · System Requirements](https://docs.spring.io/spring-boot/3.5/system-requirements.html) · [Temporal CLI · Task Queue](https://docs.temporal.io/cli/command-reference/task-queue)

## 2. 하나의 로컬 트랜잭션으로 주문을 발행한다

주문 ID와 이벤트 UUID를 각각 한 번만 정하고 주문 행, 아웃박스 행과 본문에 일관되게 사용한다. 첫 실행에만 다음 SQL을 실행한다. 트랜잭션 도중 오류가 발생하면 두 쓰기를 함께 롤백한다.

```bash
docker compose exec -T mysql-source sh -c 'exec mysql -uroot -p"$MYSQL_ROOT_PASSWORD" workflow_lab' <<'SQL'
SET @order_id = 'lab-order-01';
SET @event_id = 'c895b567-390b-47bd-9ac0-cde78bf31c15';
START TRANSACTION;
INSERT INTO orders (id, status) VALUES (@order_id, 'ACCEPTED');
INSERT INTO order_outbox (id, aggregatetype, aggregateid, type, payload)
VALUES (@event_id, 'orders', @order_id, 'OrderRequested',
        JSON_OBJECT('eventId', @event_id, 'orderId', @order_id, 'type', 'OrderRequested'));
COMMIT;
SQL
```

### COMMIT이 끝난 직후에 확실한 사실

같은 트랜잭션 안에서 주문 ID가 `orders.id`와 `order_outbox.aggregateid`에 들어간다. 아웃박스의 `id`는 이벤트 UUID이고, 본문의 `eventId`에도 같은 값을 복사한다. 주문
번호는 원래 업무 대상을 찾는 데 쓰고, 이벤트 번호는 그 주문에서 발생한 특정 사건을 찾아가는 데 쓴다.

두 INSERT를 커밋한 직후 다른 DB 연결에서는 두 행을 함께 읽을 수 있다. 아직 바이너리 로그를 읽지 못한 커넥터가 있어도 이 사실은 변하지 않는다. 이 시점의 성공은 ‘후속 처리가 필요한 주문을 잃지 않게
기록했다’는 뜻이다. Activity의 결과까지 같은 시점에 요구하면 정상적인 비동기 지연과 실패를 구별할 수 없다.

### 한쪽 쓰기만 남을 수 있는지 시험한다

다음은 별도 주문으로 수행하는 대조 실험이다. 같은 세션에서 두 행이 보이는 것을 확인하고 커밋 대신 롤백한다. 정상 주문의 UUID와 섞이지 않도록 별도 값을 사용한다.

```bash
docker compose exec -T mysql-source sh -c 'exec mysql -uroot -p"$MYSQL_ROOT_PASSWORD" workflow_lab' <<'SQL'
SET @test_event = UUID();
START TRANSACTION;
INSERT INTO orders (id, status) VALUES ('lab-rollback', 'ACCEPTED');
INSERT INTO order_outbox (id, aggregatetype, aggregateid, type, payload)
VALUES (@test_event, 'orders', 'lab-rollback', 'OrderRequested',
        JSON_OBJECT('eventId', @test_event, 'orderId', 'lab-rollback', 'type', 'OrderRequested'));
SELECT (SELECT COUNT(*) FROM orders WHERE id = 'lab-rollback') AS orders_found,
       (SELECT COUNT(*) FROM order_outbox WHERE id = @test_event) AS events_found;
ROLLBACK;
SELECT (SELECT COUNT(*) FROM orders WHERE id = 'lab-rollback') AS orders_found,
       (SELECT COUNT(*) FROM order_outbox WHERE id = @test_event) AS events_found;
SQL
```

롤백 전에는 같은 세션이 자신이 쓴 값을 읽으므로 두 값이 모두 1이다. 롤백 후에는 둘 다 0이다. 이번에는 반대로 주문 INSERT 직후 커밋하고 두 번째 트랜잭션에서 아웃박스만 롤백했다고 가정하자. 앞선
커밋까지 취소되지는 않으므로 주문만 남는다. 아웃박스를 읽는 커넥터는 이런 누락을 스스로 찾아서 채울 수 없다.

또한 두 번째 INSERT가 기본 키 중복으로 실패했을 때 해당 문장의 실패만으로 앞선 INSERT까지 항상 취소된다고 가정해서는 안 된다. 애플리케이션이 실패를 잡아 무시한 뒤 커밋하면 주문만 저장될 수 있다. 두
쓰기 중 하나라도 실패하면 전체 트랜잭션을 롤백하도록 예외 처리를 정해야 한다.

### 원본과 전송 결과를 대조한다

비어 있던 실습 토픽에서 첫 레코드의 키와 값을 한 건만 확인한다. 이 조회에는 앱이 사용하는 `order-workflow` 그룹을 지정하지 않는다.

```bash
docker compose exec -T kafka /opt/kafka/bin/kafka-console-consumer.sh \
  --bootstrap-server kafka:29092 --topic workflow.orders \
  --from-beginning --max-messages 1 --timeout-ms 10000 \
  --formatter-property print.key=true --formatter-property print.partition=true \
  --formatter-property print.offset=true
```

키는 `lab-order-01`, 본문의 `type`은 `OrderRequested`이며 `eventId`는 아웃박스의 `id`와 같아야 한다. 이전 실습 레코드가 남아 있다면 첫 번째 레코드가 이번 주문과 다를 수
있다. 해당 주문의 키와 이벤트 UUID를 함께 대조한다.

### 실행 상태와 처리 행을 각각 확인한다

```bash
wid=order-event-c895b567-390b-47bd-9ac0-cde78bf31c15
temporal workflow describe --workflow-id "$wid"
docker compose exec -T mysql-source sh -c 'exec mysql -uroot -p"$MYSQL_ROOT_PASSWORD" workflow_lab' <<'SQL'
SELECT o.id, o.status, e.id AS event_id, p.order_id, p.processed_at
FROM orders o JOIN order_outbox e ON e.aggregateid = o.id
LEFT JOIN processed_order_events p ON p.event_id = e.id
WHERE o.id = 'lab-order-01' AND e.id = 'c895b567-390b-47bd-9ac0-cde78bf31c15';
SQL
```

조회에서 `orders`와 `order_outbox`는 내부 조인하고 결과 테이블은 `LEFT JOIN`했다. 주문과 사건은 함께 저장한 대상이므로 둘 다 있어야 한 행을 만든다. 처리 결과가 아직 없더라도 왼쪽
행은 유지하고 `p.order_id`와 `p.processed_at`만 `NULL`로 보여 주기 위해 마지막 조인의 종류를 달리했다.

- **조회 결과가 0행**이면 주문과 이벤트 조합부터 확인한다. UUID를 잘못 복사한 경우와 주문이나 사건이 없는 경우를 구별하려면 두 테이블을 각각 조회한다.
- **주문과 사건이 보이고 결과 열만 비어 있으면** 접수 기록은 확인됐다. 토픽에 같은 UUID가 있는지, Workflow 시작 이력이 있는지를 확인해 전달 구간과 실행 구간을 구분한다.
- **결과 열이 채워졌는데 실행 중이면** DB 쓰기와 완료 보고 사이일 수 있다. 이벤트 ID와 저장된 주문이 맞는지 확인하고 이력이 어떻게 이어지는지 본다.

실행이 아직 보이지 않거나 `Pending Activities`가 있으면 잠시 뒤 **조회만** 반복한다. 정상 완료 시 `Status`는 `COMPLETED`이고 처리 행의 `order_id`는
`lab-order-01`이다. `orders.status`는 `ACCEPTED`로 남는다. 이 실습의 Activity는 처리 테이블만 변경한다. Run ID와 `processed_at`을 적어 둔다.

> [!NOTE]
> **공식
문서** [AWS · Transactional Outbox](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/transactional-outbox.html) · [Debezium 3.6 · MySQL Connector](https://debezium.io/documentation/reference/3.6/connectors/mysql.html) · [Debezium 3.6 · Outbox Event Router](https://raw.githubusercontent.com/debezium/debezium/v3.6.0.Final/documentation/modules/ROOT/pages/transformations/outbox-event-router.adoc) · [Temporal CLI · Workflow](https://docs.temporal.io/cli/command-reference/workflow) · [MySQL 8.4 · INSERT ON DUPLICATE KEY UPDATE](https://dev.mysql.com/doc/refman/8.4/en/insert-on-duplicate.html) · [MySQL 8.4 · InnoDB 트랜잭션과 자동 커밋](https://dev.mysql.com/doc/refman/8.4/en/innodb-autocommit-commit-rollback.html) · [MySQL 8.4 · 기본 키 위반 시 문장 롤백](https://dev.mysql.com/doc/refman/8.4/en/constraint-primary-key.html) · [MySQL 8.4 · 조인과 외부 조인](https://dev.mysql.com/doc/refman/8.4/en/join.html)

## 3. 재전달과 대기 상태에서 결과를 검증한다

### 같은 이벤트를 다시 발행한다

같은 주문을 SQL로 또 삽입하면 주문 기본 키에서 실패한다. 대신 아래처럼 같은 키와 본문을 Kafka에 새 레코드로 보낸다. 최초 실행이 완료된 뒤 같은 개발 서버에서 진행한다.

```bash
printf '%s\n' 'lab-order-01|{"eventId":"c895b567-390b-47bd-9ac0-cde78bf31c15","orderId":"lab-order-01","type":"OrderRequested"}' |
  docker compose exec -T kafka /opt/kafka/bin/kafka-console-producer.sh \
    --bootstrap-server kafka:29092 --topic workflow.orders \
    --reader-property parse.key=true --reader-property 'key.separator=|'
docker compose exec -T kafka /opt/kafka/bin/kafka-consumer-groups.sh \
  --bootstrap-server kafka:29092 --group order-workflow --describe
```

다음은 빈 토픽에 첫 주문을 넣고 같은 이벤트를 두 차례 더 발행한 실행 결과다. 그룹 조회가 먼저 끝나면 `--describe` 명령만 다시 실행한다. 파티션 번호와 시작 오프셋은 환경에 따라 달라질 수 있다.

| 관찰 시점      | 파티션 0의 CURRENT-OFFSET | LOG-END-OFFSET | Temporal Run ID | 해당 이벤트의 처리 행 |
|----------------|---------------------------|----------------|-----------------|-----------------------|
| 최초 완료      | 1                         | 1              | 최초 실행값     | 1행                   |
| 첫 재발행 후   | 2                         | 2              | 동일            | 1행, 처리 시각 유지   |
| 둘째 재발행 후 | 3                         | 3              | 동일            | 1행, 처리 시각 유지   |

새 레코드가 읽혔다는 근거는 소비 위치다. 같은 실행을 유지했다는 근거는 Run ID다. 업무 결과가 늘어나지 않았다는 근거는 해당 이벤트의 행 수와 처리 시각이다. 세 결과를 구별해야 Kafka에서 전달 자체가 한
번뿐이었다고 오해하지 않는다.

이 결과로 어디까지 검증할 수 있을까? 새 레코드가 기존 Workflow ID와 충돌하면 리스너에서 처리가 끝나므로 Activity가 두 번째 INSERT를 시도할 기회가 없을 수 있다. 따라서 행이 한 개라는
결과만 놓고 MySQL의 중복 방어까지 시험했다고 결론 내리기는 어렵다. 그 지점을 검증하려면 19번의 두 세션 실험처럼 같은 키가 실제로 DB까지 두 번 도착하게 만들어야 한다.

### Worker가 없는 동안 시작한 실행을 복구한다

두 번째 셸의 앱만 종료한다. 이 앱에는 리스너와 Worker가 같이 있어 Kafka로 메시지를 보내면 리스너까지 멈춘다. Worker의 대기만 따로 보려면 다음처럼 CLI로 다른 Workflow를 직접 시작한다.
이 단계에서는 주문과 아웃박스 행이 생기지 않는다.

```bash
wid=order-event-c895b567-390b-47bd-9ac0-cde78bf31c16
temporal workflow start --workflow-id "$wid" --type ProcessOrder \
  --task-queue order-processing \
  --input '{"eventId":"c895b567-390b-47bd-9ac0-cde78bf31c16","orderId":"lab-order-02","type":"OrderRequested"}'
temporal workflow show --workflow-id "$wid"
```

Worker가 없는 동안 이력은 `WorkflowExecutionStarted`와 `WorkflowTaskScheduled`까지 진행됐다. 두 번째 셸에서 앱을 다시 시작한 다음
`temporal workflow show --workflow-id "$wid"`를 다시 실행한다. `WorkflowTaskStarted`, `ActivityTaskCompleted`를 거쳐
`WorkflowExecutionCompleted`에 도달하는지 본다. 별도로 `processed_order_events`에서 `order_id = 'lab-order-02'`인 행을 확인한다. 이때 첫 주문과의
조인 쿼리를 사용하면 두 번째 결과는 보이지 않는다.

### 실행 이력에 두 번 나타나는 Workflow Task를 해석한다

실습에서 관찰한 정상 경로는 다음과 같았다. 작업 실패나 재시도가 있으면 사건 수와 위치가 달라질 수 있으므로 번호보다 사건 이름과 앞뒤 관계를 본다.

| 이력 순서 | 사건                                                                                                     | 어느 시점까지 진행됐는가                                                                     |
|-----------|----------------------------------------------------------------------------------------------------------|----------------------------------------------------------------------------------------------|
| 1~2       | `WorkflowExecutionStarted` → `WorkflowTaskScheduled`                                                     | 서버가 입력을 보관하고 첫 결정을 내릴 작업을 예약했다. 앱이 꺼져 있던 동안 남은 두 사건이다. |
| 3~5       | `WorkflowTaskStarted` → `WorkflowTaskCompleted` → `ActivityTaskScheduled`                                | Worker가 코드를 실행해 처리 행을 쓰라는 명령을 만들었다. 아직 SQL 성공의 증거는 없다.        |
| 6~7       | `ActivityTaskStarted` → `ActivityTaskCompleted`                                                          | Activity 실행 결과가 서버에 전달됐다.                                                        |
| 8~11      | `WorkflowTaskScheduled` → `WorkflowTaskStarted` → `WorkflowTaskCompleted` → `WorkflowExecutionCompleted` | Worker가 Activity 결과를 바탕으로 더 진행할 단계가 없다고 결정했고 서버가 실행을 닫았다.     |

첫 Workflow Task에서 이미 실행을 끝낼 수 없는 이유는 당시에는 Activity의 결과가 없었기 때문이다. 마지막 세 개의 Workflow Task 관련 사건은 결과를 반영하기 위한 새 작업이다. 같은
주문을 두 번 DB에 기록했다는 뜻으로 읽으면 안 된다.

> [!NOTE]
> **공식
문서** [Temporal · Workflow ID and Run ID](https://docs.temporal.io/workflow-execution/workflowid-runid) · [Temporal · Activities](https://docs.temporal.io/activities) · [MySQL 8.4 · INSERT ON DUPLICATE KEY UPDATE](https://dev.mysql.com/doc/refman/8.4/en/insert-on-duplicate.html) · [Apache Kafka 4.3 · Design](https://kafka.apache.org/43/design/design/) · [Temporal · Task Queues](https://docs.temporal.io/task-queue) · [Temporal CLI · Workflow](https://docs.temporal.io/cli/command-reference/workflow) · [Kafka 4.3 · 소비 그룹 조회](https://kafka.apache.org/43/operations/basic-kafka-operations/)
