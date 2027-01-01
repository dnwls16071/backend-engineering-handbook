# Temporal 워크플로와 액티비티 구현

`lab-order-01` 주문의 후속 작업은 `processed_order_events`에 처리 결과 한 행을 남기는 일이다. 주문 상태 변경이나 결제 승인은 이 Activity의 책임에 포함하지 않는다. 같은
이벤트를 두 번 처리해도 첫 기록의 주문 번호와 처리 시각을 보존해야 한다.

## 1. 결정론적인 Workflow와 데이터 접근 Activity를 정의한다

`src/main/kotlin/workflowlab/OrderWorkflow.kt`에 아래 코드를 추가한다. `OrderRequested`는 Kafka 본문을 읽을 때와 Temporal이 이력에서 입력을 복원할 때
모두 쓰인다. 두 경로가 같은 변환기 설정을 공유한다고 가정하지 않고 생성자 인자에 JSON 필드 이름을 명시한다.

| 필드      | 예시                                   | 쓰이는 위치                                  |
|-----------|----------------------------------------|----------------------------------------------|
| `eventId` | `c895b567-390b-47bd-9ac0-cde78bf31c15` | Workflow ID의 뒷부분과 처리 테이블의 기본 키 |
| `orderId` | `lab-order-01`                         | 처리 행이 어느 주문의 것인지 대조하는 값     |
| `type`    | `OrderRequested`                       | 리스너가 지원하는 이벤트인지 판단하는 값     |

```kotlin
// OrderWorkflow.kt
package workflowlab

import com.fasterxml.jackson.annotation.JsonCreator
import com.fasterxml.jackson.annotation.JsonProperty
import io.temporal.activity.ActivityInterface
import io.temporal.activity.ActivityOptions
import io.temporal.common.RetryOptions
import io.temporal.workflow.Workflow
import io.temporal.workflow.WorkflowInterface
import io.temporal.workflow.WorkflowMethod
import java.time.Duration
import org.springframework.jdbc.core.JdbcTemplate
import org.springframework.stereotype.Component

const val ORDER_WORKFLOW_TYPE = "ProcessOrder"

data class OrderRequested @JsonCreator constructor(
    @param:JsonProperty("eventId") val eventId: String,
    @param:JsonProperty("orderId") val orderId: String,
    @param:JsonProperty("type") val type: String,
)

@WorkflowInterface
interface OrderWorkflow {
    @WorkflowMethod(name = ORDER_WORKFLOW_TYPE)
    fun process(event: OrderRequested)
}

class OrderWorkflowImpl : OrderWorkflow {
    private val activities = Workflow.newActivityStub(
        OrderActivities::class.java,
        ActivityOptions.newBuilder()
            .setStartToCloseTimeout(Duration.ofSeconds(10))
            .setScheduleToCloseTimeout(Duration.ofMinutes(2))
            .setRetryOptions(RetryOptions.newBuilder().setMaximumAttempts(4).build())
            .build(),
    )

    override fun process(event: OrderRequested) = activities.recordProcessed(event)
}

@ActivityInterface
interface OrderActivities {
    fun recordProcessed(event: OrderRequested)
}

@Component
class OrderActivitiesImpl(private val jdbc: JdbcTemplate) : OrderActivities {
    override fun recordProcessed(event: OrderRequested) {
        jdbc.update(
            "INSERT INTO processed_order_events (event_id, order_id) VALUES (?, ?) " +
                "ON DUPLICATE KEY UPDATE event_id = processed_order_events.event_id",
            event.eventId, event.orderId,
        )
        val owner = jdbc.queryForObject(
            "SELECT order_id FROM processed_order_events WHERE event_id = ?",
            String::class.java, event.eventId,
        )
        check(owner == event.orderId) { "event ID belongs to a different order" }
    }
}
```

### 호출이 반환되면 무엇이 끝난 것일까?

`Workflow.newActivityStub`은 Activity의 타입과 실행 정책을 묶는다. 이 객체를 만드는 줄에서 SQL이 실행되지는 않는다. 그 아래 `process`가
`activities.recordProcessed(event)`를 호출하면 SDK가 실행을 예약하고 **Workflow 코드는 결과를 기다린다**. 이 메서드 뒤에 다른 단계를 적으면 앞선 호출이 정상 완료된 뒤에만
그 단계에 도달한다. 반면 Kafka 리스너는 Workflow 시작만 확인하면 반환한다. 두 메서드가 서로 다른 작업의 완료를 기다리는 것이다.

Activity 안에서는 INSERT와 SELECT가 각각 다른 역할을 맡는다. 첫 문장은 이 사건의 처리 자리를 누가 차지하는지 기본 키로 결정한다. 충돌했을 때 `event_id`를 자기 자신으로 갱신하는 이유는
먼저 저장한 주문 번호를 지키기 위해서다. 여기서 기존 `order_id`를 새 입력으로 덮어쓰면 두 번째 문장으로 비교해도 충돌이 가려진다.

두 문장을 하나의 Spring 트랜잭션으로 묶는 코드는 없다. 이 실습에서는 다른 작업이 처리 행을 수정하거나 삭제하지 않는다고 가정한다. 따라서 INSERT가 커밋되고 SELECT에서 연결이 끊겨도 다음 시도에서
같은 키의 기존 행을 다시 검사할 수 있다. 이 가정은 처리 결과를 나중에 덮어쓰거나 지우는 테이블에는 적용할 수 없다.

`recordProcessed`의 JDBC 호출이 예외로 끝나면 한 번의 실행에 최대 10초, 대기와 재시도 전체에 최대 2분, 최초 시도를 포함해 최대 4회라는 제한이 적용된다. 호출 시간 제한이 지나도 이미
커밋된 DB 변경은 남을 수 있다.

> [!NOTE]
> **공식
문서** [Temporal Java · Workflow Basics](https://docs.temporal.io/develop/java/workflows/basics) · [Temporal Java · Activity Basics](https://docs.temporal.io/develop/java/activities/basics) · [Temporal Java · Activity Timeouts](https://docs.temporal.io/develop/java/activities/timeouts) · [Temporal · Retry Policies](https://docs.temporal.io/encyclopedia/retry-policies) · [MySQL 8.4 · InnoDB 트랜잭션과 자동 커밋](https://dev.mysql.com/doc/refman/8.4/en/innodb-autocommit-commit-rollback.html) · [MySQL 8.4 · 중복 키 처리](https://dev.mysql.com/doc/refman/8.4/en/insert-on-duplicate.html)

## 2. 재실행은 업무 키로 방어한다

![Temporal에서 받은 Activity가 MySQL에 처리 행을 저장한 뒤 결과 보고를 잃으면 같은 eventId로 다시 실행될 수 있다. MySQL의 event_id 기본 키가 중복 행을 막고 재실행 결과가 Temporal에 전달된다.](image/19_temporal_activity_result_loss.png)

첫 번째 실행에서 INSERT를 커밋한 직후 Worker가 종료됐다고 가정하자. Temporal이 완료 결과를 받지 못해 재시도하더라도 MySQL에는 첫 행이 이미 존재한다. 이때 SQL이 단순히 오류 없이 끝났다는
이유만으로 성공을 반환하면 입력 충돌을 놓칠 수 있다.

| 기존 처리 행 | 이번 입력             | SQL 이후 확인할 값과 판단                                                                |
|--------------|-----------------------|------------------------------------------------------------------------------------------|
| 없음         | 이벤트 E1, 주문 01    | 한 행을 삽입한다. 조회한 주문이 01이므로 성공한다.                                       |
| E1, 주문 01  | E1, 주문 01           | 기본 키가 겹쳐 기존 `event_id`를 유지한다. 원래 처리 시각도 유지된다.                    |
| E1, 주문 01  | E1, 주문 02           | 기존 행의 주문은 여전히 01이다. `check`가 실패하고 다른 주문의 성공으로 간주하지 않는다. |
| E1, 주문 01  | 새 이벤트 E2, 주문 01 | 이벤트 ID가 달라 별도 처리 행이 생긴다.                                                  |

E1과 E2는 서로 다른 UUID를 줄여 쓴 것이다. 세 번째 행은 Activity를 직접 호출해 확인할 수 있는 방어 조건이다. 리스너에서 동일 Workflow ID가 이미 존재한다고 판단하면 이 코드까지 도달하지
않는다. 따라서 이벤트 ID를 다른 입력에 재사용하지 않는 규칙은 발행 측에서도 지켜야 한다.

### 먼저 SELECT해서 없으면 INSERT해도 될까?

Worker A와 B가 거의 동시에 E1을 받았다고 하자. A가 읽을 때 E1이 없었고 B가 읽을 때도 없었다. ‘조회 결과가 비었다’는 사실은 다른 Worker가 그 뒤에 쓰지 못하게 막지 않는다. 두
Worker가 각각 재고를 차감한 뒤 처리 키를 쓰면 한쪽이 중복 키 오류를 만나더라도 앞선 차감이 이미 커밋돼 있을 수 있다.

반대로 같은 기본 키를 먼저 쓰게 하면 DB가 두 쓰기의 순서를 조정한다. A가 행을 삽입했지만 커밋하지 않은 동안 B는 충돌한 키에 대한 쓰기를 끝낼 수 없다. A가 커밋하면 B는 기존 행에 중복 키 처리를
적용한다. A가 롤백하면 B는 새 행을 만든다. 먼저 INSERT를 시작한 쪽이 무조건 최종 처리자가 되는 것은 아니다.

실습에서는 INSERT 한 번이 업무 효과의 전부다. 재고를 차감하는 예제로 확장한다면 최초 처리 키를 획득한 경우에만 재고를 차감하고 두 변경을 같은 트랜잭션에 넣어야 한다. 위의 중복 키 처리 뒤에 무조건 재고
차감 SQL을 붙이면 재시도마다 재고가 줄어든다.

> [!NOTE]
> **공식
문서** [MySQL 8.4 · INSERT ON DUPLICATE KEY UPDATE](https://dev.mysql.com/doc/refman/8.4/en/insert-on-duplicate.html) · [Temporal · Activities](https://docs.temporal.io/activities) · [AWS · Transactional Outbox](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/transactional-outbox.html) · [MySQL 8.4 · InnoDB의 문장별 잠금](https://dev.mysql.com/doc/refman/8.4/en/innodb-locks-set.html)

## 3. 두 세션에서 같은 사건을 기록해 본다

21번의 `processed_order_events` 테이블까지 준비한 뒤, `compose.yaml`이 있는 디렉터리에서 터미널 두 개를 연다. 각각 다음 명령으로 접속한다. 비밀번호를 묻는 프롬프트에는 21번에서
만든 로컬 실습용 `workflow_app` 계정의 암호를 입력한다. 이 계정은 처리 테이블에만 접근할 수 있다.

```bash
docker compose exec mysql-source mysql -uworkflow_app -p workflow_lab
```

### 첫 번째 쓰기가 아직 확정되지 않은 동안

세션 A에서 아래 문장을 실행하고 커밋하지 않은 채 멈춘다. 기존 행과 겹치지 않는 실습용 ID를 사용한다.

```sql
START TRANSACTION;
INSERT INTO processed_order_events(event_id, order_id)
VALUES ('c895b567-390b-47bd-9ac0-cde78bf31c17', 'lab-order-03');
```

세션 B에서는 아래 INSERT를 실행한다. 두 번째 문장으로 넘어가기 전에 쓰기가 대기하는지 확인한다. 대기가 길어져 잠금 대기 제한에 걸리지 않도록 바로 세션 A로 돌아간다.

```sql
INSERT INTO processed_order_events(event_id, order_id)
VALUES ('c895b567-390b-47bd-9ac0-cde78bf31c17', 'lab-order-03')
ON DUPLICATE KEY UPDATE event_id = processed_order_events.event_id;
```

세션 A에서 `COMMIT;`을 실행하면 B의 문장이 끝난다. 세션 B에서 바로 다음 쿼리로 직전 문장의 영향과 저장된 주문을 확인한다.

```sql
SELECT ROW_COUNT() AS affected, order_id, processed_at
FROM processed_order_events
WHERE event_id = 'c895b567-390b-47bd-9ac0-cde78bf31c17';
```

### 첫 번째 쓰기가 취소되면

세션 A와 B에서 이벤트 UUID의 마지막 두 자리를 모두 `18`로 바꿔 같은 순서로 반복한다. B가 대기할 때 A에서 이번에는 `ROLLBACK;`을 실행한다. B의 조회 조건도 새 UUID로 바꾼다.

기본 MySQL 명령행 클라이언트에서 첫 실험은 `affected = 0`, 두 번째는 `affected = 1`로 확인할 수 있다. 첫 실험은 기존 행의 값을 그대로 유지했고 두 번째는 B가 새로 삽입했다. 두
경우 모두 해당 ID의 최종 행은 하나다. 클라이언트의 `CLIENT_FOUND_ROWS` 설정에 따라 값이 바뀌지 않은 갱신도 1로 보고될 수 있으므로 JDBC의 영향 행 수만으로 업무 처리자를 판별하면 안 된다.

이 실험은 기본 키가 지키는 범위를 확인하기 위해 SQL을 직접 실행한다. Kafka에 메시지를 재발행하는 22번 실험에서는 이미 존재하는 Workflow ID가 먼저 중복 실행을 막을 수 있어 두 SQL이 경쟁하는
상황까지 도달하지 않을 수 있다.

> [!NOTE]
> **공식
문서** [MySQL 8.4 · 중복 기본 키와 잠금](https://dev.mysql.com/doc/refman/8.4/en/innodb-locks-set.html) · [MySQL 8.4 · 중복 처리의 영향 행 수](https://dev.mysql.com/doc/refman/8.4/en/insert-on-duplicate.html) · [MySQL 8.4 · 트랜잭션 종료](https://dev.mysql.com/doc/refman/8.4/en/innodb-autocommit-commit-rollback.html)
