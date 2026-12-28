# 결제 API의 멱등성과 재시도 제어

고객이 카드로 10만 원을 충전했다. 승인 문자는 왔는데 앱의 잔액은 그대로다. 고객이 충전 버튼을 다시 눌렀을 때 서버는 새 충전과 앞선 요청의 재시도를 어떻게 구별할까?

한 번의 충전 의도를 `C-71`, 승인할 금액을 100,000원으로 두고 서버가 중단되는 위치를 바꿔 본다. 상태 이름과 시간 제한은 이 서비스에서 정한 예시다.

## 1. 결제 API의 성공 조건

![카드 승인이 끝나도 지갑 잔액에는 아직 반영되지 않을 수 있다.](image/01.png)

AI가 만든 승인 핸들러가 주문을 조회하고 결제대행사(PG)를 호출한 뒤 성공을 반환한다. 정상 응답만 검사하는 테스트는 통과한다. 그런데 승인 직후 프로세스를 종료하면 고객의 카드에는 청구가 남고 우리 DB에는 주문만 남는다.

설계를 검토할 때는 먼저 다음 세 가지를 테스트로 옮긴다.

| 질문 | 지켜야 할 조건 | 확인 방법 |
| --- | --- | --- |
| 누가 얼마를 충전하는가? | 주문 소유자와 서버에 저장한 통화·금액이 일치한다. | 다른 사용자의 주문과 변조한 금액을 각각 거부한다. |
| 같은 요청이 두 번 오면? | 한 충전 의도에 유효한 승인과 충전 전표가 각각 최대 한 건이다. | 같은 주문을 동시에 전송하고 PG 거래와 전표를 센다. |
| 중간에 멈추면? | 처리 중인 건을 다시 찾아 최종 결과를 확인할 수 있다. | 승인 직후 서버를 종료한 뒤 복구 작업을 실행한다. |

### 고객에게 반환할 상태를 정한다

이 예제의 `COMPLETED`는 승인 결과와 원장 반영이 모두 저장됐다는 뜻이다. 카드 승인은 확인했지만 원장 반영이 남았다면 `PROCESSING`으로 표시하고 같은 충전 ID로 상태를 조회하게 한다. 한도 초과처럼 최종 거절이 확인되면 그때 실패를 표시한다.

> [!NOTE]
> **공식 문서** [토스페이먼츠 · 결제 흐름](https://docs.tosspayments.com/guides/v2/get-started/payment-flow) · [AWS · 멱등 API](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/) · [OWASP · 거래 승인](https://cheatsheetseries.owasp.org/cheatsheets/Transaction_Authorization_Cheat_Sheet.html)

## 2. 호출 경계에서 장애를 추적하는 방법

![고객이 똑같이 시간 초과를 보더라도 서버에 남은 기록은 다르다.](image/02.png)

앱에 5초 뒤 시간 초과가 표시됐다. 이 사실만으로는 서버가 요청을 받았는지, PG에서 승인이 났는지, 완료 응답이 돌아오다 사라졌는지 구별할 수 없다. 각 호출에서 **보낸 쪽의 마지막 기록과 받은 쪽의 첫 기록**을 나란히 놓는다.

| 시각 | 관측한 사건 | 여기까지 확정할 수 있는 사실 |
| --- | --- | --- |
| 09:00:00.010 | API 서버가 C-71 접수 행을 커밋 | 복구할 작업이 있다. |
| 09:00:00.030 | 승인 호출 시작 로그 | 호출을 시도했다. PG 수신 여부는 모른다. |
| 09:00:05.030 | 읽기 타임아웃 | 제한 시간 안에 응답을 읽지 못했다. |
| 09:00:06.100 | PG 조회에서 주문·금액과 승인 상태 확인 | 이 주문에 대응하는 승인이 존재한다. |

### 추적 ID와 거래 ID의 수명이 다르다

분산 추적의 `traceparent`는 한 요청이 어떤 서비스를 거쳤는지 연결한다. 다음 날 실행되는 복구 작업은 새 트레이스로 시작할 수 있다. 그래서 시도별 추적 ID와 함께 충전 ID, 시도 번호, PG 거래 식별자, 상태 전이 전후 값을 남긴다. 카드번호나 인증 토큰은 로그에서 제외한다.

장애 훈련에서는 PG의 테스트 대역이 성공을 저장한 뒤 연결을 닫게 한다. 복구 작업이 원거래를 조회하고 누락된 전표만 추가하는지 확인한다.

> [!NOTE]
> **공식 문서** [W3C · 분산 추적](https://www.w3.org/TR/trace-context/) · [토스페이먼츠 · 타임아웃](https://docs.tosspayments.com/resources/glossary/timeout) · [토스페이먼츠 · 결제와 정산 API](https://docs.tosspayments.com/reference)

## 3. 중복 요청과 별개의 결제를 구별하는 키

![금액이 같아도 고객이 새로 승인한 충전이라면 별개의 거래다.](image/03.png)

버튼 비활성화는 한 화면의 연속 클릭을 줄인다. 사용자가 앱을 다시 열거나 다른 기기에서 주문을 이어 가면 첫 요청과 새 요청은 서로 다른 연결로 도착한다. HTTP POST 요청을 보낸 횟수로는 결제 의도를 셀 수 없다.

### 요청 키와 업무 키를 함께 둔다

`Idempotency-Key`는 호출자가 같은 작업을 재시도한다는 표시다. 서버는 인증된 가맹점, 연산 종류, 요청 키의 조합으로 저장된 결과를 찾는다. 여기서 한 주문에 한 번만 충전할 수 있다는 조건은 별도로 `charge_id`에 걸어 둔다.

| 다시 들어온 요청 | 처리 |
| --- | --- |
| K1, C-71, 100,000원 | 진행 중이면 조회 경로를 주고 끝났으면 기존 결과를 돌려준다. |
| K1, C-71, 150,000원 | 키 재사용 충돌로 거부한다. |
| K2, C-71, 100,000원 | 주문의 기존 시도를 확인한다. 새 키만으로 재승인하지 않는다. |
| K2, C-72, 100,000원 | 별도로 생성하고 인증한 주문이면 신규 충전으로 처리한다. |

같은 키인지 검사하기 전에 요청자의 접근 권한을 확인한다. 요청 비교에는 정규화한 주문 ID, 금액, 통화, 수단 식별자를 쓴다. 전송 시각처럼 재시도 때 달라지는 값은 빼고, 키의 보관 기간이 지나도 이미 처리한 주문은 업무 기록으로 찾는다.

> [!NOTE]
> **공식 문서** [AWS · 멱등 API](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/) · [Stripe · 멱등 요청](https://docs.stripe.com/api/idempotent_requests) · [IETF · HTTP 멱등성](https://www.rfc-editor.org/rfc/rfc9110.txt)

## 4. 여러 파드가 동시에 실행하는 Check-Then-Act

![두 파드가 모두 빈 결과를 읽은 뒤 같은 키로 실행 권한을 얻으려 한다.](image/04.png)

파드 A가 `SELECT`로 기존 요청이 없음을 확인한다. A가 승인 API를 호출하기 전에 B도 같은 결과를 읽는다. 두 파드가 각자의 메모리에서 잠금을 얻어도 상대 파드에는 영향을 주지 않는다. PG 호출 뒤에 결과 행을 삽입하면 고유 제약으로 한 행을 거부해도 두 호출은 이미 나갔다.

### 삽입 자체로 실행 권한을 결정한다

`charge_id`를 기본 키로 두고 `(merchant_id, request_key)`에도 고유 제약을 둔다. 아래 예시는 충전 전용 테이블이며 식별자와 금액은 모두 `NOT NULL`이다. 복구 작업이 인수할 수 있는 시각인 `lease_until`의 기본값은 `now() + interval '30 seconds'`로 둔다.

```sql
INSERT INTO charge_attempt
    (charge_id, merchant_id, request_key, amount, state, generation)
VALUES
    ('C-71', 'M-1', 'K1', 100000, 'STARTED', 1)
ON CONFLICT DO NOTHING
RETURNING charge_id, generation;
```

PostgreSQL 18의 Read Committed에서 다른 트랜잭션이 같은 키를 먼저 삽입하면 그 결과를 기다릴 수 있다. 먼저 삽입한 쪽이 롤백하면 대기하던 쪽이 삽입에 성공할 수도 있다.

반환 행이 없으면 다음 문장에서 두 키에 대응하는 행을 조회한다. 두 키가 서로 다른 주문을 가리키면 충돌로 거부한다. 삽입에 성공한 쪽도 커밋이 확인되기 전에는 외부 호출을 시작하지 않는다.

> [!NOTE]
> **공식 문서** [PostgreSQL 18 · INSERT](https://www.postgresql.org/docs/18/sql-insert.html) · [PostgreSQL 18 · 제약 조건](https://www.postgresql.org/docs/18/ddl-constraints.html) · [PostgreSQL 18 · 트랜잭션 격리](https://www.postgresql.org/docs/18/transaction-iso.html)

## 5. Redis SET NX EX로 중복 요청 줄이기

![10초 동안 보관하는 키를 얻은 작업자가 12초 뒤에 돌아온다.](image/05.png)

같은 충전의 재전송이 한꺼번에 몰리면 모든 요청이 DB의 같은 고유 인덱스에 도달한다. 비용을 줄이기 위해 앞단에서 짧은 시간 동안 대표 요청 하나를 고른다.

```text
SET charge:M-1:C-71 owner-a NX EX 10
```

`NX`는 키가 없을 때만 쓰고 `EX 10`은 만료 시간을 10초로 설정한다. 두 조건을 한 명령으로 전달하면 값을 저장한 직후 프로세스가 죽어서 만료 시간 설정이 빠지는 틈을 없앨 수 있다. 성공하면 `OK`, 조건이 맞지 않으면 널 응답이 온다.

### 키를 얻지 못했을 때의 응답

키가 남아 있다는 사실은 처리 성공을 뜻하지 않는다. 먼저 영속 저장소에서 기존 상태를 읽는다. 아직 접수 행도 보이지 않으면 잠시 뒤 조회하도록 안내한다. 키를 얻은 작업자도 반드시 DB 접수 절차를 거친다.

일찍 해제하려면 획득할 때마다 새로 만든 소유자 값과 현재 값이 같은 경우에만 삭제한다. 비교와 삭제는 원자적으로 실행한다. A가 복귀해 무조건 `DEL`을 실행하면 B가 새로 얻은 키까지 지울 수 있다.

> [!NOTE]
> **공식 문서** [Redis · SET](https://redis.io/docs/latest/commands/set/) · [Redis · 분산 잠금](https://redis.io/docs/latest/develop/clients/patterns/distributed-locks/) · [토스페이먼츠 · 멱등성](https://docs.tosspayments.com/blog/what-is-idempotency)

## 6. Redis 장애에 대비한 세 단계 처리

![접수와 결과 반영 사이에는 DB 연결을 점유하지 않는다.](image/06.png)

Redis에 연결할 수 없을 때도 고유 제약과 처리 상태가 DB에 남아 있다. 이때 허용량 안에서 DB로 직접 접수한다. DB까지 사용할 수 없으면 복구할 식별자를 저장할 수 없으므로 새 승인을 보내지 않는다.

| 단계 | 저장하거나 실행할 내용 | 중단 시 확인할 것 |
| --- | --- | --- |
| 1. 접수 트랜잭션 | 주문 금액, 외부 조회 키, 실행 세대, 임대 만료 시각을 기록한다. | 커밋 응답을 잃었다면 같은 키로 행을 찾는다. |
| 2. 외부 호출 | 트랜잭션을 닫은 뒤 저장한 주문 정보로 승인한다. | 통신 오류가 나면 원거래 상태를 조회한다. |
| 3. 반영 트랜잭션 | 세대를 검사하고 승인 식별자, 충전 전표, 완료 상태, 후속 이벤트를 함께 커밋한다. | 커밋 후 응답만 잃었다면 기존 영수증을 반환한다. |

### 하나의 긴 트랜잭션으로 감싸면 생기는 문제

승인을 기다리는 2초 내내 DB 연결을 잡고 있다고 가정하자. 연결 50개를 이 작업에만 써도 초당 약 25건이 상한이다. 더 큰 문제는 PG가 승인한 뒤 DB 트랜잭션이 롤백되면 첫 단계의 접수 기록까지 사라진다는 점이다.

세 단계 사이에는 처리 중인 행이 남을 수 있다. 오래된 행을 다시 찾을 수 있도록 상태와 다음 확인 시각에 인덱스를 두고, 해당 건수와 가장 오래 기다린 시간을 함께 관측한다.

> [!NOTE]
> **공식 문서** [PostgreSQL 18 · 트랜잭션](https://www.postgresql.org/docs/18/tutorial-transactions.html) · [PostgreSQL 18 · INSERT](https://www.postgresql.org/docs/18/sql-insert.html) · [토스페이먼츠 · 결제와 정산 API](https://docs.tosspayments.com/reference) · [AWS · 트랜잭셔널 아웃박스](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/transactional-outbox.html)

## 7. STARTED 고착과 펜싱 토큰

![같은 충전에 대해 복구 작업자가 실행 세대를 7에서 8로 올렸다.](image/07.png)

카드 승인은 끝났지만 서버가 내려가 `STARTED`가 남았다. 임대 만료는 담당자가 제때 진행 상황을 기록하지 못했다는 신호다. 원래 작업자가 잠시 멈췄다가 돌아올 수도 있다.

### 복구 권한을 인계한다

`lease_until`은 DB 시각으로 설정한다. 다음 문장으로 만료된 행을 인수하고 커밋한 뒤 반환된 세대를 펜싱 토큰으로 사용한다. 동시에 두 작업자가 인수를 시도해도 먼저 연장된 임대 조건을 다시 검사한다.

```sql
UPDATE charge_attempt
SET generation = generation + 1,
    lease_until = now() + interval '30 seconds'
WHERE charge_id = 'C-71' AND state = 'STARTED'
  AND lease_until <= now()
RETURNING generation;
```

PG에서 같은 주문의 승인과 금액을 확인하고 새 세대가 8이라면 다음 갱신으로 최종 반영 트랜잭션을 시작한다.

```sql
UPDATE charge_attempt SET state = 'COMPLETED'
WHERE charge_id = 'C-71' AND state = 'STARTED' AND generation = 8
RETURNING charge_id;
```

한 행을 얻은 경우에만 같은 트랜잭션에서 전표를 기록한다. 전표 삽입에 실패하면 상태 변경도 롤백한다. 세대 7로 복귀한 작업자의 갱신 결과는 0건이다.

PG는 우리 DB의 세대를 모른다. 늦은 외부 호출까지 막으려면 해당 API가 보장하는 멱등 키와 원거래 조회를 함께 써야 한다. 조회 결과를 확정할 수 없으면 확인 대기 상태를 유지한다.

> [!NOTE]
> **공식 문서** [Redis · 분산 잠금](https://redis.io/docs/latest/develop/clients/patterns/distributed-locks/) · [PostgreSQL 18 · UPDATE](https://www.postgresql.org/docs/18/sql-update.html) · [토스페이먼츠 · 결제와 정산 API](https://docs.tosspayments.com/reference)

## 8. Full Jitter와 재시도 예산

![모든 요청이 1초를 기다리는 경우와 1초 안에 무작위로 분산하는 경우를 비교한다.](image/08.png)

장애 직후 요청 1만 건이 모두 1초를 기다렸다가 재시도하면 1초 뒤에도 같은 크기의 부하가 생긴다. 대기 시간을 두 배씩 늘려도 모두 같은 시각에 실패했다면 무리는 계속 함께 움직인다.

### 대기 구간과 요청 수를 따로 계산한다

Full Jitter는 재시도 번호 `n`을 0부터 세고 `0 ~ min(상한, 기본 간격 × 2ⁿ)`에서 균등하게 대기 시간을 뽑는다. 기본 간격이 250 ms이고 상한이 1초라면 세 번째 재시도는 0~1초 사이에 흩어진다. 100 ms 구간마다 기대하는 요청 수는 1,000건이다. 실제 수는 구간마다 달라진다. 아래 예산은 이 분산 효과와 별개로 적용한다.

| 제한 | 예시 정책 | 막으려는 상황 |
| --- | --- | --- |
| 개별 요청 | 최초 요청 포함 최대 3회, 전체 2초 | 이미 기한이 지난 작업의 누적 |
| 서비스 전체 | 초당 정상 요청 2,000건에 추가 시도 5% 허용 | 장애 중 재시도만으로 초당 100건을 초과하는 상황 |
| 호출 계층 | 외부 호출을 담당하는 한 계층에서 재시도 | 세 계층이 각각 3회씩 시도해 최대 27회 호출 |

잔여 시간으로 대기와 다음 호출을 마칠 수 없으면 동기 처리를 끝낸다. 명확한 거절은 그대로 반환하고 승인 여부가 불명확한 거래는 조회 대기열로 옮긴다. 복구 조회도 별도 처리량 한도를 둬야 장애 중 쌓인 작업이 정상 트래픽을 밀어내지 않는다.

> [!NOTE]
> **공식 문서** [AWS · 지수 백오프와 지터](https://aws.amazon.com/blogs/architecture/exponential-backoff-and-jitter/) · [Google SRE · 연쇄 장애 대응](https://sre.google/sre-book/addressing-cascading-failures/) · [IETF · HTTP 멱등성](https://www.rfc-editor.org/rfc/rfc9110.txt)
