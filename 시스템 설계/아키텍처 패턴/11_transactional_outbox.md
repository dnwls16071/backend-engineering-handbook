# 트랜잭셔널 아웃박스 패턴

주문 서비스가 주문을 접수하면 재고 서비스는 주문 수량만큼 재고를 차감한다. 트랜잭셔널 아웃박스(Transactional Outbox)는 주문과 ‘발행할 이벤트’를 같은 DB 트랜잭션에 기록하는 패턴이다. 커밋이 끝나면 별도 프로세스인 릴레이가 이벤트를 브로커에 보낸다. 주문 접수가 성공한 시점에 재고 차감은 아직 대기 중일 수 있다. [Chris Richardson · Transactional Outbox](https://microservices.io/patterns/data/transactional-outbox.html)

![폴링 방식의 전체 아키텍처. 주문 서비스가 주문과 이벤트를 함께 저장하고 릴레이가 브로커로 발행한다. 재고 서비스는 처리 기록과 재고 차감을 함께 커밋한다.](image/11_transactional_outbox_architecture.png)

그림은 폴링 방식을 예로 든다. 주문 DB의 커밋, 브로커의 발행 수락, 재고 DB의 커밋은 각각 다른 시점이다. 아웃박스의 발행 시각은 릴레이가 브로커의 수락을 확인한 시각이고, 재고 차감 여부는 재고 서비스의 처리 기록에서 확인한다. [Transactional Outbox](https://microservices.io/patterns/data/transactional-outbox.html) · [Idempotent Consumer](https://microservices.io/patterns/communication-style/idempotent-consumer.html)

![Debezium CDC 방식의 전체 아키텍처. 주문 DB의 WAL에서 아웃박스 삽입을 읽고 Kafka Connect가 주문 이벤트와 소스 오프셋을 서로 다른 토픽에 기록한다. 재고 소비자는 이벤트 ID와 재고 차감을 함께 저장한다.](image/11_transactional_outbox_cdc.png)

CDC 그림은 PostgreSQL, Debezium 3.6, Kafka Connect 4.3 분산 모드에서 초기 스냅샷을 마친 뒤의 흐름이다. 실선은 주문 이벤트의 경로이고 점선은 커넥터가 다시 읽을 위치를 저장하는
경로다. 아래 장애 예시는 소스 커넥터의 전달 보장이 최소 한 번(at-least-once)인 경우를 가정한다.

## 1. 주문 저장과 이벤트 발행 사이에서 무엇이 실패하는가

주문을 먼저 커밋하고 이벤트를 보내면, 커밋 직후 프로세스가 종료됐을 때 주문만 남는다. 순서를 바꿔 이벤트를 먼저 보내면, 재고 서비스가 이미 재고를 차감한 뒤 주문 트랜잭션이 롤백될 수 있다. 두 시스템에 각각
쓰는 방식에는 어느 쪽을 먼저 실행해도 한쪽만 성공하는 순간이 있다.

## 2. 발행할 이벤트도 주문과 함께 커밋한다

주문 `O-42`로 상품 두 개를 접수한다고 하자. 주문 서비스는 한 트랜잭션에서 `orders`에 주문을 넣고 `outbox`에 주문 번호, 상품, 수량을 담은 `OrderPlaced` 이벤트를 넣는다. 아웃박스
삽입이 실패하면 주문도 롤백한다. 두 행이 함께 커밋되면 서비스가 즉시 종료돼도 릴레이가 나중에 읽을 이벤트가 남는다.

## 3. 아웃박스 테이블은 이벤트 한 건을 어떻게 표현하는가

아웃박스 한 행은 한 번 발생한 업무 이벤트를 나타낸다. 아래는 Debezium의 기본 열 이름을 따른 PostgreSQL 예시다. `id`는 이벤트마다 발급하는 UUID로 기본 키를 삼는다. 주문 접수와 취소는
같은 `aggregateid`(주문 번호)를 공유하므로 이 열의 중복은 허용한다. `aggregatetype`은 이벤트가 속한 업무 대상의 종류, `type`은 그 대상에서 발생한 사건의 종류다.

```sql
CREATE TABLE outbox (
    id            uuid PRIMARY KEY,
    aggregatetype text NOT NULL,
    aggregateid   text NOT NULL,
    type          text NOT NULL,
    payload       jsonb NOT NULL
);
```

주문 서비스는 아래 행을 주문과 같은 트랜잭션에서 삽입한다. `payload`에는 접수 당시의 상품과 수량을 담는다. 이 예시는 소비자가 메시지 본문만 읽어도 접수와 취소를 구별하도록 `eventType`을 본문에도
넣었다. Debezium 기본 설정에서 Kafka 메시지 값으로 전달되는 열은 `payload`다.

```sql
INSERT INTO outbox (id, aggregatetype, aggregateid, type, payload)
VALUES (
    '6b42e520-1f3d-4c1d-a09e-b8e5d6e5ca01', 'orders', 'O-42', 'OrderPlaced',
    '{"eventType":"OrderPlaced","orderId":"O-42","productId":"P-7","quantity":2}'
);
```

폴링 그림처럼 발행 이력을 보관한다면 아래 두 열을 추가한다. `created_at`은 폴링 작업자가 읽을 후보를 정렬하는 데 쓰고, `published_at`은 브로커가 해당 이벤트를 수락한 뒤에만 채운다. 미발행
행이 전체의 일부라면 부분 인덱스에 그 행만 담을 수 있다. 예시의 정렬은 한 배치에서 읽을 후보를 고르는 기준이며 같은 주문의 업무 순서는 6절에서 다룬다.

```sql
ALTER TABLE outbox
    ADD COLUMN created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
    ADD COLUMN published_at timestamptz;

CREATE INDEX outbox_pending_idx ON outbox (created_at, id)
    WHERE published_at IS NULL;

SELECT id, aggregateid, type, payload
FROM outbox
WHERE published_at IS NULL
ORDER BY created_at, id
LIMIT 100;
```

## 4. 릴레이는 커밋된 이벤트를 어떻게 찾는가

| 비교 항목 | 폴링 릴레이 | Debezium CDC 릴레이 | 근거 |
| --- | --- | --- | --- |
| 이벤트를 어디서 읽는가 | 주문 DB에서 `published_at IS NULL`인 아웃박스 행을 주기적으로 조회한다. | PostgreSQL의 논리 복제 슬롯을 통해 WAL에 커밋된 변경을 받는다. 아웃박스의 `INSERT`를 Outbox Event Router가 주문 이벤트로 변환한다. | [폴링](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/transactional-outbox.html) · [WAL 스트리밍](https://debezium.io/documentation/reference/3.6/connectors/postgresql.html) · [Event Router](https://raw.githubusercontent.com/debezium/debezium/v3.6.0.Final/documentation/modules/ROOT/pages/transformations/outbox-event-router.adoc) |
| 발행 진척을 어디에 기록하는가 | 브로커의 수락을 확인한 뒤 해당 행의 `published_at`을 채운다. 이벤트 ID로 그 행의 발행 표시를 조회할 수 있다. | Connect가 WAL 위치(LSN)를 포함한 소스 오프셋을 `offset.storage.topic`으로 지정한 내부 토픽에 주기적으로 저장한다. 이 예시의 아웃박스 행에는 발행 시각을 쓰지 않는다. | [폴링](https://microservices.io/patterns/data/transactional-outbox.html) · [소스 오프셋](https://debezium.io/documentation/reference/3.6/connectors/postgresql.html) · [Connect 분산 모드](https://kafka.apache.org/43/kafka-connect/user-guide/) |
| 브로커가 `OrderPlaced`를 받은 직후 릴레이가 종료되면 | 발행 시각을 쓰기 전이었다면 다음 조회에서 같은 행이 다시 선택된다. | 오프셋을 저장하기 전이었다면 마지막으로 저장한 WAL 위치에서 재개하면서 같은 이벤트가 다시 발행될 수 있다. | [폴링 재발행](https://microservices.io/patterns/data/transactional-outbox.html) · [Connect 프로세스 장애](https://debezium.io/documentation/reference/3.6/connectors/postgresql.html) |

주문 `O-42`의 재고가 실제로 차감됐는지 확인하려면 재고 DB에서 해당 이벤트 ID의 처리 기록을 찾는다. Connect의 소스 오프셋은 주문 DB에서 읽은 위치를, 재고 소비자 그룹의 Kafka 오프셋은 주문
이벤트 토픽에서 다음에 읽을 위치를 나타낸다. 재고 차감의 근거는 소비자가 재고 수량과 함께 커밋한 처리
기록이다. [Idempotent Consumer](https://microservices.io/patterns/communication-style/idempotent-consumer.html)

Debezium의 Outbox Event Router를 예로 들면, 기본 설정에서 `aggregatetype`이 `orders`인 행은 `outbox.event.orders` 토픽으로 간다. `aggregateid`
에는 주문 번호 `O-42`를 넣어 Kafka 메시지 키로 쓰고, `id`에는 이벤트마다 고유한 값을 넣어 `id` 헤더로 전달한다. 메시지 값은 `payload`다. 라우터는 새 이벤트의 `INSERT`를
기대하며, 기존 행의 `UPDATE`는 기본 설정에서 경고를 남긴다.

## 5. 같은 이벤트가 두 번 와도 재고는 한 번만 차감한다

폴링 릴레이가 `OrderPlaced`를 보냈고 브로커도 수락했는데, 릴레이가 완료 표시 직전에 종료됐다고 하자. 재시작한 릴레이에는 같은 행이 여전히 미발행으로 보인다. 이때 원래 이벤트 ID로 다시 보내야 소비자가 두 메시지를 같은 주문 접수 건으로 식별할 수 있다. [Chris Richardson · Transactional Outbox](https://microservices.io/patterns/data/transactional-outbox.html)

재고 소비자는 `(소비자 이름, 이벤트 ID)`를 처리 기록의 기본 키로 둔다. 한 트랜잭션에서 처리 기록을 먼저 삽입하고 재고 두 개를 차감한 뒤 커밋한다. 같은 이벤트를 다시 받으면 기본 키가 이미 있으므로 차감을 건너뛴다. 첫 시도에서 재고 갱신이 실패해 롤백됐다면 처리 기록도 사라져 다음 시도에서 정상 처리할 수 있다. [Chris Richardson · Idempotent Consumer](https://microservices.io/patterns/communication-style/idempotent-consumer.html)

## 6. 같은 주문의 서로 다른 이벤트는 순서를 지킨다

`O-42`의 `OrderPlaced`와 `OrderCancelled`는 주문 번호가 같아도 둘 다 처리해야 하는 서로 다른 이벤트다. 이벤트 ID는 중복을 판별하고, 주문 번호는 순서를 지킬 대상을 묶는다. 두 작업자가 같은 주문의 행을 병렬로 가져갈 수 있다면, 앞선 접수 이벤트의 발행이 지연될 때 뒤의 취소 이벤트가 먼저 나가지 않도록 릴레이에서 조정해야 한다. 같은 Kafka 키를 붙여도 브로커에 이미 뒤바뀌어 도착한 업무 순서는 복원되지 않는다. [Chris Richardson · Transactional Outbox](https://microservices.io/patterns/data/transactional-outbox.html)

### 생산자가 주문별 순번을 부여한다

릴레이 A가 `O-42`의 접수 이벤트를 잠갔다고 하자. 릴레이 B가 단순히 `ORDER BY created_at LIMIT 1 FOR UPDATE SKIP LOCKED`로 조회하면 바로 뒤의 취소 이벤트를 집을 수
있다. 이를 막으려면 생산자가 주문별 업무 순번을 부여하고, 릴레이는 각 주문의 가장 오래된 미발행 순번만 후보로 삼아야 한다. 그러면 `O-42`의 접수가 지연되는 동안에도 다른 주문은 진행할 수
있다. [Transactional Outbox](https://microservices.io/patterns/data/transactional-outbox.html)

아래 DDL은 3절의 폴링 스키마를 빈 아웃박스에 적용하는 예시다. `orders(id, status)`에 마지막 이벤트 순번을 두고, 아웃박스에는 주문과 순번의 조합을 유일하게 둔다. 기존 이벤트가 있는 시스템에
적용하려면 먼저 신뢰할 수 있는 업무 이력에서 순번을 채우고 주문별 마지막 순번을 맞춘 뒤 제약을 적용한다. 생성 시각이나 UUID만으로 과거 업무 순서를 확정할 수는
없다. [Transactional Outbox · 주문별 발행 순서](https://microservices.io/patterns/data/transactional-outbox.html)

```sql
ALTER TABLE orders ADD COLUMN event_seq bigint NOT NULL DEFAULT 0;

ALTER TABLE outbox
    ADD COLUMN event_seq bigint NOT NULL CHECK (event_seq > 0),
    ADD UNIQUE (aggregatetype, aggregateid, event_seq);
```

주문이 `DRAFT`에서 `PLACED`로 바뀔 때 `OrderPlaced`, 이후 `PLACED`에서 `CANCELLED`로 바뀔 때 `OrderCancelled`를 기록한다. 아래 `:'변수명'`은 psql의 값
바인딩 표기다. 같은 주문을 갱신하는 트랜잭션은 주문 행 잠금에서 직렬화되므로, 앞선 이벤트가 커밋된 뒤에 다음 순번을 부여한다. 상태 조건이 맞지 않아 `UPDATE`가 0행이면 이벤트도 0행이다. 이 예제는
이벤트를 만드는 모든 쓰기 경로가 같은 규칙을 사용한다고 가정한다.

```sql
BEGIN;

WITH changed AS (
    UPDATE orders
       SET status = :'to_status', event_seq = event_seq + 1
     WHERE id = :'order_id' AND status = :'from_status'
    RETURNING id, event_seq
)
INSERT INTO outbox (id, aggregatetype, aggregateid, event_seq, type, payload)
SELECT :'event_id'::uuid, 'orders', id, event_seq, :'event_type', :'payload'::jsonb
FROM changed;

COMMIT;
```

### 릴레이는 주문마다 선두 행 하나만 발행한다

각 릴레이는 아래 트랜잭션을 열고 한 행을 고른다. `NOT EXISTS` 안의 일반 조회는 다른 릴레이가 잠근 미발행 선행 행도 볼 수 있다. `SKIP LOCKED`는 바깥쪽 후보 `e`에만 적용한다. 따라서
A가 `O-42/1`을 잠그면 B는 그 행을 건너뛰고, `O-42/2`는 선행 행이 있어 후보에서 빠진다. `ORDER BY`는 서로 다른 주문의 후보 중 하나를 고르는 데 쓰인다.

```sql
BEGIN ISOLATION LEVEL READ COMMITTED;

SELECT e.id, e.aggregateid, e.event_seq, e.type, e.payload
FROM outbox AS e
WHERE e.aggregatetype = 'orders'
  AND e.published_at IS NULL
  AND NOT EXISTS (
      SELECT 1
      FROM outbox AS earlier
      WHERE earlier.aggregatetype = e.aggregatetype
        AND earlier.aggregateid = e.aggregateid
        AND earlier.event_seq < e.event_seq
        AND earlier.published_at IS NULL
  )
ORDER BY e.created_at, e.id
LIMIT 1
FOR UPDATE OF e SKIP LOCKED;
```

행을 받으면 릴레이는 같은 DB 연결과 트랜잭션을 유지한 채 주문 ID를 Kafka 키로, 이벤트 ID와 순번을 헤더로 보내고 브로커의 수락을 기다린다. 수락을 확인한 경우에만 아래 SQL에 방금 잠근 ID를 넣고
한 행이 갱신됐는지 확인한 뒤 커밋한다. 후보가 없으면 즉시 트랜잭션을 끝낸다. 전송 실패나 응답 타임아웃이면 롤백하고 다음 시도에서 같은 ID를 사용한다. 브로커 대기 동안 DB 연결과 잠금을 점유하므로 한 번에
한 건만 처리하고 전송 대기 시간을
제한한다. [Transactional Outbox · 릴레이 재시도](https://microservices.io/patterns/data/transactional-outbox.html)

```sql
UPDATE outbox
SET published_at = clock_timestamp()
WHERE id = :'claimed_id'::uuid AND published_at IS NULL
RETURNING id;

COMMIT;
```

이 방식이 지키는 경계는 앞 순번의 브로커 수락을 확인하고 DB에 커밋한 뒤에만 다음 순번을 선택한다는 것이다. 수락 응답이 유실되거나 수락 직후 릴레이가 죽으면 이미 보낸 이벤트가 재전송될 수 있다. 원래 전송의 결과가 늦게 도착해도 재고가 두 번 바뀌지 않도록 5절의 이벤트 ID 중복 제거를 적용한다. 같은 주문을 소비자 내부에서도 병렬 처리한다면, 마지막 반영 순번의 바로 다음 이벤트만 업무 변경과 함께 커밋하고 앞 순번이 비면 후속 처리를 보류한다. 계속 실패하는 선두 이벤트는 해당 주문의 후속 이벤트를 막는다. [Transactional Outbox](https://microservices.io/patterns/data/transactional-outbox.html) · [Idempotent Consumer](https://microservices.io/patterns/communication-style/idempotent-consumer.html)

PostgreSQL 18.4에서 두 세션으로 위 SQL을 실행했다. A가 `O-42/1`을 잠근 동안 B는 `O-43/1`을 가져갔고, 그 발행 표시를 커밋한 뒤 다시 조회하면 0행이었다. A가 롤백하자 B는 원래
이벤트 ID로 `O-42/1`을 다시 가져갔다. B가 그 행의 발행 표시를 커밋한 다음 조회에서 `O-42/2`가 처음 반환됐다. 이 검증에서는 브로커 수락을 가정하고 DB의 잠금과 커밋 순서를 확인했다.

## 7. 어떤 경우에 아웃박스를 두고, 어떤 경우에 CDC를 쓰는가

주문 서비스에서 먼저 정할 것은 소비자가 받아야 할 정보다. 검색 화면은 주문 행의 최신 상태가 필요하고, 재고 서비스는 재고를 차감할 계기인 `OrderPlaced`가 필요하다. 트랜잭셔널 아웃박스는 발행할 업무
이벤트를 주문과 함께 기록하는 설계다. 로그 기반 CDC는 커밋된 변경을 전달하는 방법이므로, 캡처 대상을 `orders`로 잡을 수도 있고 `outbox`로 잡을 수도
있다. [Transactional Outbox](https://microservices.io/patterns/data/transactional-outbox.html)

### 업무 테이블을 직접 캡처할 때

주문 검색 색인이라면 `orders`를 직접 캡처해 배송지 수정까지 색인에 반영할 수 있다. 주문을 저장하는 코드에 이벤트 삽입을 추가할 필요가 없다. 그 대신 변경 레코드의 구조는 원본 테이블을 따르므로, 배송지
열의 이름이나 구조를 바꾸면 색인 변환 코드도 영향을 받는다. 같은 스트림으로 재고까지 차감하려면 어느 변경이 실제 주문 접수인지 판별하는 규칙이 필요하다.

### 업무 이벤트를 아웃박스에 기록할 때

재고 서비스가 주문 접수에만 반응해야 한다면 생산자가 주문 트랜잭션 안에서 `OrderPlaced`와 필요한 상품·수량을 명시할 수 있다. 배송지 열을 바꿔도 이 이벤트의 본문을 유지하면 재고 소비자는 그대로
동작한다. 그 대가는 발행 대상마다 행을 한 번 더 쓰고 이벤트 형식을 관리하는 일이다. 주문을 생성하는 경로가 여러 개라면 각 경로가 이벤트도 기록해야 한다. 아웃박스 삽입을 빠뜨린 주문은 릴레이가 발견할 수
없다. [Transactional Outbox](https://microservices.io/patterns/data/transactional-outbox.html)

### 아웃박스 릴레이를 선택할 때

- 폴링은 SQL로 미발행 건을 찾고 주문별 발행 상태를 조회하기 쉽다. 3절의 고정 주기 방식에서는 조회 직후 커밋된 이벤트가 다음 조회까지 기다린다. 주기를 줄이면 대기는 짧아지지만 이벤트가 없는 동안에도 DB
  조회 횟수가 늘어난다. 복제 슬롯을 운영하기 어렵고 업무가 이 대기를 허용한다면 폴링이 적합하다.
- Debezium으로 아웃박스를 캡처하면 평상시에는 WAL을 따라가므로 미발행 행을 반복 조회하거나 각 행에 발행 시각을 쓰는 작업을 줄일 수 있다. 대신 커넥터와 복제 슬롯을 운영해야 한다. 커넥터가 오래 멈추면
  슬롯이 필요로 하는 WAL이 쌓여 주문 DB의 디스크 여유까지 줄어들 수 있다. 짧은 전달 지연이 중요하고 팀이 커넥터 지연과 WAL 보존량을 감시할 수 있다면 이 방식을 고려한다.

> **공식
> 문서** [Debezium · Streaming changes](https://debezium.io/documentation/reference/3.6/connectors/postgresql.html) · [Kafka Connect · Source connectors](https://kafka.apache.org/43/kafka-connect/user-guide/) · [AWS · Transactional Outbox](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/transactional-outbox.html) · [Debezium 3.6.0.Final · Basic outbox table](https://raw.githubusercontent.com/debezium/debezium/v3.6.0.Final/documentation/modules/ROOT/pages/transformations/outbox-event-router.adoc) · [Debezium 3.6.0.Final · Outbox message structure](https://raw.githubusercontent.com/debezium/debezium/v3.6.0.Final/documentation/modules/ROOT/pages/transformations/outbox-event-router.adoc) · [PostgreSQL 18 · Partial Indexes](https://www.postgresql.org/docs/18/indexes-partial.html) · [PostgreSQL 18 · Indexes and ORDER BY](https://www.postgresql.org/docs/18/indexes-ordering.html) · [폴링](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/transactional-outbox.html) · [WAL 스트리밍](https://debezium.io/documentation/reference/3.6/connectors/postgresql.html) · [Event Router](https://raw.githubusercontent.com/debezium/debezium/v3.6.0.Final/documentation/modules/ROOT/pages/transformations/outbox-event-router.adoc) · [소스 오프셋](https://debezium.io/documentation/reference/3.6/connectors/postgresql.html) · [Connect 분산 모드](https://kafka.apache.org/43/kafka-connect/user-guide/) · [Connect 프로세스 장애](https://debezium.io/documentation/reference/3.6/connectors/postgresql.html) · [Kafka · Delivery semantics](https://kafka.apache.org/43/design/design/) · [Debezium 3.6.0.Final · Outbox Event Router](https://raw.githubusercontent.com/debezium/debezium/v3.6.0.Final/documentation/modules/ROOT/pages/transformations/outbox-event-router.adoc) · [PostgreSQL 18 · 잠금 절](https://www.postgresql.org/docs/18/sql-select.html#SQL-FOR-UPDATE-SHARE) · [PostgreSQL 18 · 유일 제약](https://www.postgresql.org/docs/18/ddl-constraints.html#DDL-CONSTRAINTS-UNIQUE-CONSTRAINTS) · [PostgreSQL 18 · Read Committed](https://www.postgresql.org/docs/18/transaction-iso.html#XACT-READ-COMMITTED) · [PostgreSQL 18 · 행 잠금](https://www.postgresql.org/docs/18/explicit-locking.html#LOCKING-ROWS) · [PostgreSQL 18 · SELECT](https://www.postgresql.org/docs/18/sql-select.html#SQL-FOR-UPDATE-SHARE) · [Debezium · Data change events](https://debezium.io/documentation/reference/3.6/connectors/postgresql.html) · [Outbox Event Router](https://raw.githubusercontent.com/debezium/debezium/v3.6.0.Final/documentation/modules/ROOT/pages/transformations/outbox-event-router.adoc) · [Debezium 3.6 · Data change events](https://debezium.io/documentation/reference/3.6/connectors/postgresql.html) · [Debezium · Outbox Event Router](https://raw.githubusercontent.com/debezium/debezium/v3.6.0.Final/documentation/modules/ROOT/pages/transformations/outbox-event-router.adoc) · [AWS · Using an outbox table](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/transactional-outbox.html) · [Debezium 3.6 · Streaming changes](https://debezium.io/documentation/reference/3.6/connectors/postgresql.html) · [PostgreSQL 18 · Replication Slots](https://www.postgresql.org/docs/18/logicaldecoding-explanation.html)
