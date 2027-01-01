# Temporal 워크플로와 액티비티의 역할

주문 처리 중 Worker가 재시작됐다. 재시작 후에 주문 처리 코드를 다시 실행하는 것과 이미 저장한 주문 결과를 한 번 더 쓰는 것은 어떤 차이가 있을까?

## 1. 재생이 가능한 코드로 흐름을 작성한다

`ProcessOrder`는 주문 이벤트를 입력으로 받아 `recordProcessed`라는 Activity를 예약한다. Workflow는 어느 작업을 언제 요청할지 결정하고, Activity는 JDBC를 통해
MySQL에 처리 행을 쓴다. 이 경계를 정할 때는 Worker가 중단된 시점에 이력에 무엇이 남았는지 살펴본다.

### 함수 한 줄이 두 종류의 작업으로 나뉘는 과정

19번의 Workflow 본문은 `activities.recordProcessed(event)` 한 줄이다. 일반적인 객체 호출이라면 같은 스레드가 메서드 본문에 들어가 SQL을 실행하고 반환한다. 여기서
`activities`는 SDK가 만든 대리 객체다. 호출하는 코드에선 동기 함수처럼 보이지만, SQL을 실행할 기회는 다음 과정을 거쳐 따로 주어진다.

1. Worker가 첫 **Workflow Task**를 받는다. 지금까지 일어난 일은 주문 입력과 실행 시작이다. Workflow 코드는 이 정보를 바탕으로 ‘이 입력으로 처리 결과를 기록하라’는 명령을 만든다.
2. Worker가 명령을 서버에 보내면 서버는 Activity를 예약한 사실을 이력에 남긴다. Workflow 함수는 결과가 필요한 호출 지점에서 기다린다. 이 시점에는 SQL을 실행한 적이 없다.
3. **Activity Task**를 받은 Worker가 실제 `OrderActivitiesImpl`을 호출한다. JDBC로 처리 행을 쓰고 결과를 서버에 보고한다. 앞에서 명령을 만든 Worker와 같은
   프로세스일 필요는 없다.
4. 완료 보고를 받은 서버는 결과를 이력에 남기고 다음 Workflow Task를 예약한다. 이제 Workflow 코드는 앞선 호출이 끝났다는 사실을 바탕으로 다음 단계를 결정한다. 실습에는 후속 단계가 없으므로
   실행을 완료한다.

따라서 `WorkflowTaskCompleted`라는 이력 한 줄로는 주문 처리가 끝났다고 판단할 수 없다. 첫 번째 Workflow Task도 Activity를 예약하라는 결정을 내리고 나면 완료된다. 실행 전체의
완료를 뜻하는 이벤트는 `WorkflowExecutionCompleted`다.

### 이력을 읽으면 왜 같은 SQL을 다시 실행하지 않을까?

4단계에서 새 Worker에게는 이전 Worker의 지역 변수나 호출 스택이 없다. SDK는 입력으로 Workflow 코드를 다시 실행하면서 코드가 만드는 명령과 이력에 남아 있는 사건을 차례로 맞춘다. 이미
예약하고 완료한 Activity와 일치하면 그 결과를 호출 지점에 돌려준다. 반환값이 없는 실습의 경우에는 정상 완료했다는 사실만으로 다음 줄로 진행할 수 있다. 아직 완료 결과가 없으면 그 결과를 기다린다.

이처럼 이력에서 진행 상태를 복원하는 과정을 **재생**이라고 한다. 한편 **재시도**는 성공을 확인하지 못한 작업을 실제로 다시 수행하는 일이다. 어느 쪽이 필요한지는 Worker가 중단된 시각보다 서버가
어디까지 기록했는지에 달려 있다.

| Worker가 멈춘 시점               | Temporal에 남은 단서                    | 다시 실행할 때 일어나는 일                                                                           |
|----------------------------------|-----------------------------------------|------------------------------------------------------------------------------------------------------|
| Activity를 예약하기 전           | Workflow 입력과 처리할 작업             | 새 Worker가 입력으로부터 다음 명령을 계산한다.                                                       |
| MySQL 저장 후 완료 보고 전       | Activity가 예약됐지만 완료 결과가 없다. | 타임아웃과 재시도 정책에 따라 같은 쓰기를 다시 시도할 수 있다.                                       |
| Activity 완료가 이력에 반영된 뒤 | 완료 이벤트와 결과                      | 재생 중 같은 호출 지점에서 기록된 결과를 사용한다. 재생 자체가 완료된 쓰기를 다시 요청하지는 않는다. |

Workflow가 DB에서 현재 주문 상태를 직접 읽어 분기한다고 가정하자. 최초 실행에서는 `ACCEPTED`였던 값이 재생 시점에 `CANCELLED`라면 예전에 예약한 명령을 이번에는 건너뛸 수 있다. 이
조회를 Activity로 옮겨 결과를 이력에 남긴다. 시간에 따라 작업을 예약할 때도 시스템 시계와 스레드 대기 대신 Workflow가 제공하는 시각과 타이머를 사용한다.

같은 이유로 배포 시 코드 변경도 주의해야 한다. 과거에는 결과 기록이 첫 번째 명령이었는데 새 코드에서는 그 앞에 승인 대기 타이머를 넣었다고 하자. 실행 중이던 주문의 이력에는 Activity 예약이 남아 있는데
새 코드는 타이머를 요청한다. 과거 명령을 재현할 수 없으므로 재생 중 불일치가 생길 수 있다. 새 주문으로 테스트하는 것만으로는 이 문제를 찾기 어렵다. 변경 전 시작했던 주문의 이력으로도 재생을 확인해야 한다.

> [!NOTE]
> **공식
문서** [Temporal · Workflows](https://docs.temporal.io/workflows) · [Temporal Java · Workflow Basics](https://docs.temporal.io/develop/java/workflows/basics) · [Temporal Java · Activity Basics](https://docs.temporal.io/develop/java/activities/basics) · [Temporal · 실행 이력과 재생](https://docs.temporal.io/workflow-execution) · [Temporal · 결정론과 코드 변경](https://docs.temporal.io/workflow-definition)

## 2. Activity 시도와 전체 시간 예산을 정한다

![Start-to-Close는 Worker가 시작한 개별 Activity 시도 한 번을 제한한다. Schedule-to-Close는 예약 시점부터 대기와 재시도를 포함한 전체 시간을 제한한다.](image/15_temporal_activity_timeout_budgets.png)

실습의 `Start-to-Close`는 10초, `Schedule-to-Close`는 2분, `maximumAttempts`는 4다. 아래 시각은 대기 시간과 실행 시간이 어떻게 합산되는지 보여 주는 예다.

1. 0초에 Activity가 예약되고 4초에 Worker가 실행을 시작한다. 처음 4초는 전체 시간 예산에 포함된다.
2. 14초까지 완료 보고가 도착하지 않아 첫 시도에 허용한 10초가 끝난다. DB 반영 여부는 이 사실만으로 판단할 수 없다.
3. 재시도 간격과 대기를 합쳐 3초 뒤인 17초에 다음 실행이 시작되고, 20초에 완료 보고가 도착한다. 두 번째 시도의 실행 시간은 3초이고 총 소요 시간은 20초다.

최대 4회는 최초 시도와 추가 시도 3회를 합친 값이다. 대기가 길어져 117초에 새 시도를 시작한다면 전체 기한까지 남은 시간은 3초뿐이다. 시도 횟수가 남아 있어도 120초를 넘겨 계속 재시도할 수는 없다.

### 제한 시간이 끝났는데 첫 시도가 아직 실행 중일 수 있다

첫 Worker가 13초에 DB 쓰기를 끝냈지만 서버로 나가는 연결이 끊겼다고 하자. 서버가 14초에 아는 사실은 정해진 시간 안에 완료 보고를 받지 못했다는 것뿐이다. 두 번째 시도가 17초에 실행될 때 DB에는
이미 결과가 있다. 반대로 첫 시도가 DB 연결도 얻지 못하고 멈췄다면 결과가 없다. 두 상황 모두 서버에서는 같은 시간 초과로 보인다.

이 때문에 시간 제한을 짧게 잡는 것만으로 장애를 해결하기는 어렵다. 정상 작업이 자주 12초가 걸리는데 제한이 10초라면 정상 실행까지 반복하고 하위 시스템에 부하를 더한다. 반대로 제한을 지나치게 늘리면
Worker가 사라져도 오래 기다린다. 실행 시간 분포를 본 뒤 한 시도의 기한을 정하고, 재시도 간격과 대기까지 합쳐 고객에게 약속한 전체 기한 안에 들어오는지 확인한다.

긴 파일을 나누어 처리한다면 마지막으로 저장을 마친 조각 번호를 Heartbeat에 담고 재시도 때 이어갈 수 있다. 저장 직후 Heartbeat가 전달되지 않으면 같은 조각을 다시 읽을 수 있으므로 조각 번호와
파일 ID로 중복 쓰기도 검사한다.

> [!NOTE]
> **공식
문서** [Temporal Java · Activity Timeouts](https://docs.temporal.io/develop/java/activities/timeouts) · [Temporal · Retry Policies](https://docs.temporal.io/encyclopedia/retry-policies) · [Temporal · Activities](https://docs.temporal.io/activities) · [Temporal · Activity 실패 감지](https://docs.temporal.io/encyclopedia/detecting-activity-failures)
