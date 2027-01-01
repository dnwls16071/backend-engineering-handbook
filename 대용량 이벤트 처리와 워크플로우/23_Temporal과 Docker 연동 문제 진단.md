# Temporal과 Docker 연동 문제 진단

주문이 접수됐는데 `processed_order_events`에 행이 없다. 먼저 주문 번호와 아웃박스의 이벤트 ID를 확보한다. 같은 주문에서 사건이 여러 번 발생할 수 있으므로 주문 번호만으로 특정 실행을 고르면
다른 사건의 성공을 보고 장애가 끝났다고 판단할 수 있다.

## 1. Docker와 Kafka 연결부터 확인한다

![Workflow가 없는 경우에는 Connect와 Kafka 전달 구간을, 실행이 있는 경우에는 Worker 폴링과 Activity 기록 구간을 확인한다.](image/23_workflow_diagnosis.png)

### ‘토픽에 없다’와 ‘소비하지 못했다’를 구별한다

`lab-order-01`을 조사하면서 `order-workflow`의 lag이 0인 것을 봤다고 하자. 첫 번째 가능성은 커넥터가 아웃박스를 읽지 못해 아직 Kafka에 새 레코드가 없다는 것이다. 두 번째
가능성은 레코드가 이미 들어왔고 앱이 Temporal에 시작을 요청한 뒤 커밋까지 마쳤다는 것이다. 두 경우에 Kafka에서 더 읽을 레코드가 없다는 관찰은 같다. 원인이 서로 다른 두 상황을 가르는 첫 단서는
**이번 사건의 UUID가 토픽에 있는가**다.

아웃박스에서 확인한 UUID가 Kafka의 어느 파티션과 오프셋에 있는지 기록한다. 이때 같은 주문 번호를 가진 다른 사건을 골라서는 안 된다. 이미 보존 기간이 지난 레코드는 지금 토픽에 없더라도 과거에 전달됐을
가능성이 있다. 원본이 남아 있는 실습과 장기간 운영한 시스템에서 ‘찾지 못했다’는 결과의 의미가 다르다.

21번 실습의 `compose.yaml`이 있는 디렉터리에서 실행한다. 컨테이너가 떠 있는지와 CDC 태스크가 일하는지 따로 확인한다.

```bash
docker compose ps
curl -fsS http://127.0.0.1:18083/connectors/workflow-cdc/status
docker compose logs --tail=100 connect-cdc
docker compose exec -T kafka /opt/kafka/bin/kafka-consumer-groups.sh \
  --bootstrap-server kafka:29092 --group order-workflow --describe
```

| 마지막으로 확인된 사실                   | 다음으로 확인할 것                                               | 판단 기준                                                                        |
|------------------------------------------|------------------------------------------------------------------|----------------------------------------------------------------------------------|
| 아웃박스에 행이 있다.                    | `connector.state`와 `tasks[0].state`                             | 커넥터가 `RUNNING`이어도 태스크가 `FAILED`면 태스크의 오류와 로그를 먼저 읽는다. |
| 태스크가 실행 중이다.                    | 아웃박스 테이블 필터, 스냅샷 완료, `workflow.orders`의 키와 본문 | `orders` 행만 있고 아웃박스 INSERT가 없다면 커넥터에서 전달할 주문 사건도 없다.  |
| 호스트에서 최초 연결은 됐다.             | 브로커가 이후에 알려 주는 주소                                   | 호스트는 `127.0.0.1:19092`, Connect는 `kafka:29092`로 연결해야 한다.             |
| 토픽에 레코드가 있고 소비 위치가 멈췄다. | 리스너의 파티션 할당과 예외 로그                                 | 형식이 깨진 JSON이나 시작 요청 실패로 소비 컨테이너가 멈췄는지 본다.             |

예를 들어 해당 이벤트가 파티션 0의 오프셋 41에 있고 그룹의 `CURRENT-OFFSET`이 41에 머물면 41을 지나도록 커밋하지 못한 상태다. 42로 이동했다면 이 실습의 리스너가 해당 위치를 통과한 것이다.
수동으로 위치를 옮겼거나 실패 레코드를 건너뛰는 다른 정책을 쓰면 같은 숫자의 의미가 달라진다.

### 위치 하나를 직접 읽어서 확인한다

예를 들어 장애 기록에 `workflow.orders`의 파티션 0, 오프셋 41이 남아 있다면 아래처럼 그 위치에서 한 건을 읽는다. 22번의 빈 토픽에서 처음 관찰한 레코드는 0번 파티션의 오프셋 0이었다.
실습을 그대로 따라왔다면 아래 `offset`을 0으로 바꾼다.

```bash
partition=0
offset=41
docker compose exec -T kafka /opt/kafka/bin/kafka-console-consumer.sh \
  --bootstrap-server kafka:29092 --topic workflow.orders \
  --partition "$partition" --offset "$offset" --max-messages 1 --timeout-ms 10000 \
  --formatter-property print.partition=true --formatter-property print.offset=true \
  --formatter-property print.key=true
```

출력된 실제 위치와 본문의 UUID를 대조한다. 요청한 오프셋이 비어 있다면 다음에 읽을 수 있는 레코드가 반환되거나 범위 밖이라는 오류가 발생할 수 있다. 레코드가 한 건 출력됐다는 사실만으로 대상 사건을 찾았다고
보면 안 된다. 조회용 명령에는 실습 앱의 소비 그룹을 지정하지 않는다.

> [!NOTE]
> **공식
문서** [Apache Kafka 4.3 · Connect User Guide](https://kafka.apache.org/43/kafka-connect/user-guide/) · [Docker Compose · Logs](https://docs.docker.com/reference/cli/docker/compose/logs/) · [Docker Compose · Networking](https://docs.docker.com/compose/how-tos/networking/) · [Apache Kafka · Single-Broker Docker Compose](https://github.com/apache/kafka/blob/4.3.2/docker/examples/docker-compose-files/single-node/plaintext/docker-compose.yml) · [Kafka 3.9 · Consumer Configs](https://kafka.apache.org/39/configuration/consumer-configs/) · [Spring Kafka 3.3 · 예외 처리](https://docs.spring.io/spring-kafka/reference/3.3/kafka/annotation-error-handling.html) · [Kafka 4.3.2 · 콘솔 컨슈머의 파티션과 오프셋 옵션](https://github.com/apache/kafka/blob/4.3.2/tools/src/main/java/org/apache/kafka/tools/consumer/ConsoleConsumerOptions.java) · [Kafka 4.3 · 소비 그룹 조회](https://kafka.apache.org/43/operations/basic-kafka-operations/) · [Kafka 3.9 · 소비 위치와 커밋 위치](https://kafka.apache.org/39/javadoc/org/apache/kafka/clients/consumer/KafkaConsumer.html)

## 2. 관측 키를 연결해 복구한 결과를 확인한다

### 시작 요청과 작업 실행을 분리해서 확인한다

```bash
wid=order-event-c895b567-390b-47bd-9ac0-cde78bf31c15
temporal workflow describe --namespace default --workflow-id "$wid"
temporal workflow show --namespace default --workflow-id "$wid"
temporal task-queue describe --namespace default --task-queue order-processing
```

| 관찰한 상태                               | 다음 점검과 복구                                                                                                                                            |
|-------------------------------------------|-------------------------------------------------------------------------------------------------------------------------------------------------------------|
| 해당 Workflow를 찾지 못했다.              | 앱과 CLI가 같은 서버와 namespace를 보는지, 이벤트 UUID에 `order-event-`를 붙였는지 확인한다. 시작 요청이 실패했다면 연결을 복구하고 리스너를 다시 시작한다. |
| `WorkflowTaskScheduled` 이후 진행이 없다. | `order-processing`의 Workflow 폴러와 최근 접근 시각을 본다. 해당 큐를 처리하는 Worker를 복구한다.                                                           |
| Activity가 예약됐는데 시작이 늦다.        | Activity 폴러와 실행 슬롯을 확인한다. 실행 중인 시도는 `describe`의 `Pending Activities`도 함께 본다.                                                       |
| Activity의 시도 횟수가 증가한다.          | 마지막 실패 원인, 연결 풀 대기, `workflow_app`의 SELECT·INSERT·UPDATE 권한과 타임아웃을 대조한다.                                                           |
| 처리 행은 있지만 Workflow가 실패했다.     | DB 커밋 뒤 결과 보고가 끊겼는지 확인한다. 이미 완료된 업무를 다시 수행하기 전에 저장된 주문 번호를 대조한다.                                                |

### 같은 증상에서 복구 방법이 달라지는 사례

주문 A와 B의 소비 위치가 모두 해당 사건을 지났고 처리 결과는 비어 있다. A의 마지막 이력은 `WorkflowTaskScheduled`다. B에는 `ActivityTaskScheduled`까지 있으며
`describe`에 JDBC 권한 오류와 두 번째 시도가 보인다. 두 주문 모두 Kafka를 다시 읽어야 할까?

A는 아직 첫 결정을 내릴 작업을 실행하지 못했다. 앱에서 `WorkflowTaskStarted`를 찾을 수 있도록 서버 주소, namespace, 큐 이름과 해당 Worker의 폴링 상태를 확인한다. 이미 예약된
작업을 가져갈 수 있다면 새 실행을 만들 필요가 없다.

B는 첫 결정을 마치고 DB에 접근한 흔적까지 있다. Worker 인스턴스를 늘려도 모두 같은 잘못된 계정을 쓰면 오류만 반복한다. 먼저 해당 계정이 처리 행을 쓰고 조회할 수 있는지 점검한다. 권한을 복구한 시점에
아직 시도 횟수와 시간이 남았다면 진행 중인 실행이 다음 시도에서 성공할 수 있다. 이미 실패로 닫혔다면 권한을 고쳤다는 사실과 주문이 복구됐다는 사실을 따로 확인해야 한다.

두 경우 모두 소비 위치를 옛날로 되돌리면 정상 주문까지 다시 읽을 수 있다. 그 사이에 기존 실행 ID가 남아 있으면 리스너는 중복 시작을 거절당하고 다시 소비 위치만 진행할 수 있다. 그러면 원래의 Worker
설정이나 JDBC 문제는 그대로 남는다.

### 복구를 판정한다

실행 중이던 Worker만 복구했다면 같은 Run ID에서 이력이 이어지고 해당 이벤트의 처리 행이 하나인지 확인한다. 이미 실패로 닫힌 실행은 Worker를 켜기만 해도 자동으로 이어지는 상태가 아니다. 20번의
ID 재사용 정책 때문에 똑같은 Kafka 이벤트를 재발행하는 방법으로도 새 실행이 거절될 수 있다. 기존 이력과 DB 결과를 보존하고 실패 지점에서 어떤 작업을 다시 해야 하는지 먼저 정한다.

`temporal server start-dev`의 기본 저장소는 메모리에 있다. Worker 중단을 실험하는 동안에는 서버를 계속 켜 둔다. 서버 재시작 전후의 이력을 비교할 목적이라면 처음부터
`temporal server start-dev --db-filename ./workflow-lab.db`로 시작하고 이후에도 같은 파일을 지정한다. 이미 사라진 메모리 이력은 새 파일을 지정해도 복구되지 않는다.

> [!NOTE]
> **공식
문서** [Temporal CLI · Workflow](https://docs.temporal.io/cli/command-reference/workflow) · [Temporal CLI · Task Queue](https://docs.temporal.io/cli/command-reference/task-queue) · [Temporal · Task Queues](https://docs.temporal.io/task-queue) · [Temporal Java · Activity Timeouts](https://docs.temporal.io/develop/java/activities/timeouts) · [Temporal CLI · Server](https://docs.temporal.io/cli/command-reference/server) · [Temporal · Workflow ID and Run ID](https://docs.temporal.io/workflow-execution/workflowid-runid) · [MySQL 8.4 · INSERT ON DUPLICATE KEY UPDATE](https://dev.mysql.com/doc/refman/8.4/en/insert-on-duplicate.html) · [Temporal · Activity 실패 감지](https://docs.temporal.io/encyclopedia/detecting-activity-failures)
