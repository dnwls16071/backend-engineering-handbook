# MySQL 아웃박스 커넥터 등록

같은 Kafka 브로커를 Compose의 Connect 컨테이너는 `kafka:29092`로, 호스트의 Spring 앱은 `127.0.0.1:19092`로 찾는다. 커넥터를 등록하기 전에 어느 프로세스가 어떤
이름으로 접속하는지부터 구분한다.

## 1. 로컬 인프라의 연결 지점을 구성한다

![호스트의 Spring Boot와 관리 셸이 게시 포트로 접근한다. Compose 내부의 Debezium 커넥터는 mysql-source:3306에서 변경을 읽고 kafka:29092로 발행한다.](image/21_cdc_compose_routes.png)

실습 디렉터리에 `compose.yaml`과 2절의 `db-init.sql`을 함께 둔다. 브로커 한 대와 복제 계수 1을 사용하는 로컬 구성이다. 아래 계정과 평문 연결 설정은 외부에 노출하지 않는다.

| 연결을 시작하는 위치 | 접속할 주소                          | 용도                                |
|----------------------|--------------------------------------|-------------------------------------|
| 호스트의 관리 셸     | `127.0.0.1:18083`                    | Connect 플러그인과 태스크 상태 확인 |
| 호스트의 Spring 앱   | `127.0.0.1:19092`, `127.0.0.1:13306` | 이벤트 소비와 처리 결과 저장        |
| Connect 컨테이너     | `mysql-source:3306`, `kafka:29092`   | 바이너리 로그 읽기와 Kafka 발행     |

```yaml
services:
  mysql-source:
    image: mysql:8.4
    command: ["--server-id=101", "--log-bin=mysql-bin", "--binlog-format=ROW", "--binlog-row-image=FULL"]
    environment:
      MYSQL_ROOT_PASSWORD: local-workflow-root
    ports: ["127.0.0.1:13306:3306"]
    volumes:
      - ./db-init.sql:/docker-entrypoint-initdb.d/10-workflow.sql:ro
    healthcheck:
      test: ["CMD", "mysqladmin", "ping", "-h", "127.0.0.1", "--silent"]
      interval: 3s
      timeout: 2s
      retries: 30
  kafka:
    image: apache/kafka:4.3.2
    ports: ["127.0.0.1:19092:19092"]
    environment:
      CLUSTER_ID: MkU3OEVBNTcwNTJENDM2Qk
      KAFKA_NODE_ID: "1"
      KAFKA_PROCESS_ROLES: broker,controller
      KAFKA_LISTENERS: INTERNAL://:29092,EXTERNAL://:19092,CONTROLLER://:29093
      KAFKA_ADVERTISED_LISTENERS: INTERNAL://kafka:29092,EXTERNAL://127.0.0.1:19092
      KAFKA_LISTENER_SECURITY_PROTOCOL_MAP: INTERNAL:PLAINTEXT,EXTERNAL:PLAINTEXT,CONTROLLER:PLAINTEXT
      KAFKA_CONTROLLER_LISTENER_NAMES: CONTROLLER
      KAFKA_INTER_BROKER_LISTENER_NAME: INTERNAL
      KAFKA_CONTROLLER_QUORUM_VOTERS: 1@kafka:29093
      KAFKA_OFFSETS_TOPIC_REPLICATION_FACTOR: "1"
      KAFKA_TRANSACTION_STATE_LOG_REPLICATION_FACTOR: "1"
      KAFKA_TRANSACTION_STATE_LOG_MIN_ISR: "1"
    healthcheck:
      test: ["CMD", "/opt/kafka/bin/kafka-topics.sh", "--bootstrap-server", "kafka:29092", "--list"]
      interval: 5s
      timeout: 5s
      retries: 20
  connect-cdc:
    image: quay.io/debezium/connect:3.6
    depends_on:
      kafka: { condition: service_healthy }
      mysql-source: { condition: service_healthy }
    ports: ["127.0.0.1:18083:8083"]
    environment:
      BOOTSTRAP_SERVERS: kafka:29092
      GROUP_ID: workflow-connect
      CONFIG_STORAGE_TOPIC: workflow-connect-configs
      OFFSET_STORAGE_TOPIC: workflow-connect-offsets
      STATUS_STORAGE_TOPIC: workflow-connect-status
      CONFIG_STORAGE_REPLICATION_FACTOR: "1"
      OFFSET_STORAGE_REPLICATION_FACTOR: "1"
      STATUS_STORAGE_REPLICATION_FACTOR: "1"
```

### 브로커 주소를 이미 적었는데 왜 주소가 한 번 더 필요할까?

`bootstrap.servers`는 클라이언트가 클러스터 정보를 처음 요청할 출발점이다. 특정 파티션의 리더가 어느 브로커인지 알아내면 그 브로커가 알려 준 주소로 실제 읽기와 쓰기를 수행한다. 브로커가 한 대인
실습도 같은 과정을 거친다.

1. 호스트 앱이 `127.0.0.1:19092`로 접속한다. Compose가 이를 컨테이너의 `EXTERNAL` 리스너로 연결한다.
2. 브로커가 이 리스너에 광고한 `127.0.0.1:19092`를 알려 준다. 주소를 받은 앱은 호스트에서 실행 중이므로 이 주소에 다시 연결할 수 있다.
3. Connect는 같은 브로커에 `kafka:29092`로 들어간다. `INTERNAL` 리스너에서 받은 주소도 `kafka:29092`이므로 Compose 네트워크 안에서 찾을 수 있다.

만약 두 번째 단계에서 `kafka:29092`를 돌려주면 첫 TCP 연결 검사는 성공해도 호스트 앱은 다음 연결에서 실패할 수 있다. 반대로 Connect 안에서 `127.0.0.1`은 Connect 자신이다.
같은 브로커를 두 이름으로 광고하는 이유는 클라이언트가 서 있는 네트워크가 다르기 때문이다.

호스트의 19092 포트를 바꾸면 포트 매핑의 호스트 쪽 번호와 `EXTERNAL`에 광고하는 주소, 앱의 `KAFKA_BOOTSTRAP`을 맞춘다. 최초 접속만 성공하고 메타데이터에 담긴 주소로 재접속하지 못하면
토픽을 읽을 수 없다. `depends_on`은 두 서비스가 지정된 상태 검사를 통과할 때까지 Connect 시작을 늦춘다.

> [!NOTE]
> **공식
문서** [Docker Compose · Networking](https://docs.docker.com/compose/how-tos/networking/) · [Docker Compose · Startup Order](https://docs.docker.com/compose/how-tos/startup-order/) · [Apache Kafka · Single-Broker Docker Compose](https://github.com/apache/kafka/blob/4.3.2/docker/examples/docker-compose-files/single-node/plaintext/docker-compose.yml) · [Kafka 4.3 · listeners와 advertised.listeners](https://kafka.apache.org/43/configuration/broker-configs/)

## 2. 주문, 아웃박스, 처리 결과 스키마를 만든다

`db-init.sql`의 세 테이블은 각기 다른 질문에 답한다. `orders`는 주문을 접수했는지, `order_outbox`는 전달할 사건이 무엇인지, `processed_order_events`는 해당 사건의
후속 처리가 기록됐는지 보여 준다.

```sql
CREATE DATABASE workflow_lab;
USE workflow_lab;

CREATE TABLE orders (
    id VARCHAR(64) CHARACTER SET ascii COLLATE ascii_bin PRIMARY KEY,
    status VARCHAR(24) NOT NULL
) ENGINE=InnoDB;

CREATE TABLE order_outbox (
    id CHAR(36) CHARACTER SET ascii COLLATE ascii_bin PRIMARY KEY,
    aggregatetype VARCHAR(64) NOT NULL,
    aggregateid VARCHAR(64) NOT NULL,
    type VARCHAR(64) NOT NULL,
    payload JSON NOT NULL
) ENGINE=InnoDB;

CREATE TABLE processed_order_events (
    event_id CHAR(36) CHARACTER SET ascii COLLATE ascii_bin PRIMARY KEY,
    order_id VARCHAR(64) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
    processed_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;

CREATE USER 'cdc'@'%' IDENTIFIED BY 'local-workflow-cdc';
GRANT SELECT, RELOAD, SHOW DATABASES, REPLICATION SLAVE, REPLICATION CLIENT, LOCK TABLES ON *.* TO 'cdc'@'%';
CREATE USER 'workflow_app'@'%' IDENTIFIED BY 'local-workflow-app';
GRANT SELECT, INSERT, UPDATE ON workflow_lab.processed_order_events TO 'workflow_app'@'%';
```

### 주문 테이블을 직접 읽으면 어떤 정보가 빠질까?

한 행의 상태가 `ACCEPTED`로 바뀐 것을 읽으면 주문이 현재 어떤 상태인지 알 수 있다. 하지만 신규 주문 접수, 관리자에 의한 데이터 복원, 잘못된 상태의 정정이 모두 같은 값을 쓸 수 있다. 이 세 경우에
동일한 후속 처리를 시작해도 될지는 값만 보고 판단할 수 없다. 아웃박스는 주문을 접수한 코드가 후속 처리의 원인이 되는 사건을 명시적으로 남기는 곳이다.

그렇다면 왜 메시지를 직접 보낸 뒤 주문을 저장하지 않을까? 메시지가 먼저 전달되고 DB 쓰기에 실패하면 주문이 없는 상태로 후속 작업이 시작된다. 순서를 바꿔 DB에 먼저 저장하면 커밋 직후 프로세스가 멈춰 발행할
일을 잊을 수 있다. 같은 DB 트랜잭션 안에 주문과 발행할 사건을 함께 넣으면 **둘 다 확정되거나 둘 다 남지 않게 할 수 있다**. Kafka 발행까지 이 트랜잭션에서 확정되는 것은 아니다. 그 뒤의 전달
지연과 재전달 문제는 여전히 다뤄야 한다.

`order_outbox.id`는 사건마다 발급한 UUID다. `aggregateid`에는 주문 번호를 넣는다. 같은 주문에서 사건 두 개가 생기면 주문 번호는 같아도 기본 키가 다르다. 처리 테이블도
`event_id`를 기본 키로 삼아 사건별로 결과를 남긴다.

초기화 SQL은 MySQL 이미지가 빈 데이터 디렉터리를 초기화할 때 실행한다. 이미 초기화한 뒤 SQL을 수정했다면 컨테이너만 재시작해도 변경 사항은 적용되지 않는다. 먼저 아래 명령으로 실제 테이블과 초기화
로그를 확인한다. 기존 데이터가 필요한 환경은 스키마 변경을 별도 적용한다.

```bash
docker compose config -q
docker compose up -d --wait
docker compose exec -T mysql-source sh -c 'exec mysql -uroot -p"$MYSQL_ROOT_PASSWORD" workflow_lab -e "SHOW TABLES"'
```

> [!NOTE]
> **공식
문서** [Docker Official Image · MySQL](https://hub.docker.com/_/mysql) · [AWS · Transactional Outbox](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/transactional-outbox.html) · [Debezium 3.6 · MySQL Connector](https://debezium.io/documentation/reference/3.6/connectors/mysql.html) · [MySQL 8.4 · InnoDB 트랜잭션과 자동 커밋](https://dev.mysql.com/doc/refman/8.4/en/innodb-autocommit-commit-rollback.html)

## 3. 커넥터를 등록하고 변환된 토픽의 계약을 확인한다

`workflow-connector.json`을 작성한다. `table.include.list`에는 아웃박스만 포함한다. Activity가 처리 결과를 저장해도 그 변경은 이 커넥터에서 새 주문 이벤트로 발행되지
않는다.

```json
{
  "connector.class": "io.debezium.connector.mysql.MySqlConnector",
  "tasks.max": "1",
  "database.hostname": "mysql-source",
  "database.port": "3306",
  "database.user": "cdc",
  "database.password": "local-workflow-cdc",
  "database.server.id": "184054",
  "topic.prefix": "workflow-cdc",
  "database.include.list": "workflow_lab",
  "table.include.list": "workflow_lab[.]order_outbox",
  "snapshot.mode": "initial",
  "include.schema.changes": "false",
  "tombstones.on.delete": "false",
  "schema.history.internal.kafka.bootstrap.servers": "kafka:29092",
  "schema.history.internal.kafka.topic": "workflow-schema-history",
  "key.converter": "org.apache.kafka.connect.storage.StringConverter",
  "value.converter": "org.apache.kafka.connect.json.JsonConverter",
  "value.converter.schemas.enable": "false",
  "transforms": "outbox",
  "transforms.outbox.type": "io.debezium.transforms.outbox.EventRouter",
  "transforms.outbox.route.topic.replacement": "workflow.${routedByValue}",
  "transforms.outbox.table.expand.json.payload": "true"
}
```

### 한 행이 토픽의 한 레코드가 되기까지

Debezium이 바이너리 로그에서 읽는 것은 테이블의 행 변경이다. 일반적인 변경 이벤트에는 변경 전후의 값과 원본 위치 같은 정보가 있다. `EventRouter`는 이 중 아웃박스의 약속된 열을 이용해
토픽·키·값을 다시 구성한다. 이 때문에 리스너는 Debezium의 변경 전후 구조를 전부 해석하지 않고 업무 본문을 읽을 수 있다.

예를 들어 `aggregatetype`이 `orders`이면 `workflow.${routedByValue}`의 변수 부분에 `orders`가 들어간다. `table.expand.json.payload=true`는
JSON 형식의 본문을 다시 구조화하게 하고, `value.converter.schemas.enable=false`는 JSON 변환기가 바깥에 스키마와 값을 묶은 구조를 붙이지 않도록 한다. 두 설정은 각각 본문의
모양과 바깥을 감싸는 형식에 영향을 준다. 필드가 보이지 않을 때 어느 층부터 확인할지 이 순서로 결정할 수 있다.

| 아웃박스의 값                | 변환 후 레코드                         | 확인 포인트                                            |
|------------------------------|----------------------------------------|--------------------------------------------------------|
| `aggregatetype = orders`     | 토픽 `workflow.orders`                 | 라우팅 규칙의 접두사가 `workflow.`인지 본다.           |
| `aggregateid = lab-order-01` | 키 `lab-order-01`                      | 주문 번호와 이벤트 UUID를 바꿔 넣지 않는다.            |
| `payload`의 JSON             | 값에 `eventId`, `orderId`, `type` 포함 | JSON 객체가 따옴표로 한 번 더 감싸져 있지 않아야 한다. |

Connect의 설정·오프셋·상태 토픽과 Debezium의 스키마 이력 토픽은 용도가 다르다. 아래에서는 스키마 이력은 파티션 하나에 순서대로 보존하고, 주문 이벤트는 파티션 세 개에 나눈다. 등록 명령은 같은
셸에서 순서대로 실행한다.

```bash
connect_url=http://127.0.0.1:18083
curl -fsS --retry 30 --retry-all-errors --retry-delay 1 "$connect_url/connector-plugins"
docker compose exec -T kafka /opt/kafka/bin/kafka-topics.sh \
  --bootstrap-server kafka:29092 --create --if-not-exists \
  --topic workflow-schema-history --partitions 1 --replication-factor 1 \
  --config cleanup.policy=delete --config retention.ms=-1 --config retention.bytes=-1
docker compose exec -T kafka /opt/kafka/bin/kafka-topics.sh \
  --bootstrap-server kafka:29092 --create --if-not-exists \
  --topic workflow.orders --partitions 3 --replication-factor 1
curl -fsS -o /dev/null -X PUT -H 'Content-Type: application/json' \
  --data-binary @workflow-connector.json "$connect_url/connectors/workflow-cdc/config"
curl -fsS --retry 15 --retry-all-errors --retry-delay 1 "$connect_url/connectors/workflow-cdc/status"
```

### 커넥터를 재시작하면 무엇을 읽고 이어 갈까?

Connect가 저장한 **소스 오프셋**은 MySQL 로그를 어디까지 읽었는지 복원하는 단서다. **스키마 이력**에는 그 위치의 행을 어떤 열 구조로 해석해야 하는지 복원할 정보가 있다. 예를 들어 어제 기록된
행 뒤에 오늘 열이 추가됐다면, 커넥터가 어제 위치에서 다시 시작할 때 오늘의 테이블 정의만으로 과거 레코드를 해석할 수 있다고 가정하면 안 된다.

소비 그룹 `order-workflow`의 오프셋은 또 다른 값이다. 이미 Kafka에 있는 레코드를 앱이 어디까지 받았는지 나타낸다. 이 값을 바꿔도 Debezium이 과거 바이너리 로그부터 다시 읽지는 않는다.
앱의 소비 문제를 조사하면서 Connect의 내부 토픽을 초기화하면 재시작에 필요한 기록을 지워 문제를 키울 수 있다.

상태 응답에서 `connector.state`와 `tasks[0].state`를 각각 확인한다. 둘 다 `RUNNING`이어도 초기 스냅샷이 진행 중일 수 있다. 첫 등록 직후 404가 잠시 보인다면 상태가 생성될
때까지 재조회한다.

```bash
docker compose logs --tail=200 connect-cdc | grep -E 'Snapshot completed|Connected to binlog|ERROR'
```

빈 DB에서 최초로 실행한 경우 스냅샷이 완료되고 바이너리 로그에 연결되면 22번의 주문을 넣는다. 저장된 오프셋으로 재시작한 경우에는 초기 스냅샷을 다시 수행할 필요가 없어 같은 로그가 나타나지 않을 수 있다.

> [!NOTE]
> **공식
문서** [Debezium 3.6 · MySQL Connector](https://debezium.io/documentation/reference/3.6/connectors/mysql.html) · [Debezium 3.6 · Outbox Event Router](https://raw.githubusercontent.com/debezium/debezium/v3.6.0.Final/documentation/modules/ROOT/pages/transformations/outbox-event-router.adoc) · [Apache Kafka 4.3 · Connect User Guide](https://kafka.apache.org/43/kafka-connect/user-guide/)
