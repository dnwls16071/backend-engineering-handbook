# 지급 생성 API의 멱등성 키 설계

가맹점의 정산 프로그램이 원장 항목 하나를 처리하다 연결이 끊어졌다. 프로그램은 재시작하면서 그 항목에 저장해 둔 K1을 다시 읽어 같은 지급을 접수한다.

## 1. 가맹점이 같은 지급 의도를 다시 전달할 수 있게 한다

`POST /payouts`의 StablePay 계약은 `Idempotency-Key`로 재전송을 식별한다. 키는 인증으로 확인한 가맹점과 API 경로의 범위에서 유효하다. 같은 키에 같은 요청이면 처음 저장된
`202 Accepted` 접수 응답과 기존 `payout_id`를 반환하고, 같은 키에 다른 요청이면 `409 Conflict`를 반환한다.

금액은 최소 단위 정수로, 자산은 체인 ID와 컨트랙트 주소로 정규화한다. 수신인과 지급에 영향을 주는 다른 필드도 일관되게 정규화한 뒤 이 값을 저장하거나 이 값들의 정규 직렬화에 대한 해시를 저장해 새 요청과
비교한다. 키 보존 기간과 늦은 재전송의 처리 정책도 API 계약에 공개한다.

예를 들어 K1으로 최초 응답 `{"payout_id":"po_123","status":"ACCEPTED"}`를 저장했다. 하루 뒤 지급이 완료된 상태에서 같은 본문을 재전송해도 이 API는 보관 중인 최초 응답을
돌려준다. 최신 상태는 `GET /payouts/po_123`으로 읽는다. 키가 만료된 뒤에도 재전송할 가능성이 있으면 가맹점 원장에 저장한 지급 번호로 먼저 조회한다.

> [!NOTE]
> **공식
문서** [AWS 멱등 재시도](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/) · [Stripe 멱등 요청](https://docs.stripe.com/api/idempotent_requests) · [HTTP 202 Accepted](https://www.rfc-editor.org/rfc/rfc9110.html#name-202-accepted) · [HTTP 409 Conflict](https://www.rfc-editor.org/rfc/rfc9110.html#name-409-conflict)

## 2. 동시 요청의 승자는 고유 제약으로 정한다

`POST /payouts`에 전용인 `payout_request`에는 `(merchant_id, idempotency_key)` 복합 `UNIQUE`를 둔다. 여러 경로가 접수 테이블을 공유한다면 경로도 키에
포함한다. 키 구성 열은 `NOT NULL`로 둔다. 새 요청에는 `INSERT … ON CONFLICT DO NOTHING RETURNING`을 수행한다. 삽입한 세션만 지급과 최초 접수 응답을 커밋한다.

PostgreSQL의 `READ COMMITTED`에서는 다른 세션의 충돌 행이 INSERT 문장의 스냅숏에 보이지 않아도 `DO NOTHING`이 실행될 수 있다. 반환 행이 없으면 후속 SELECT 문장으로 기존
행을 읽어 요청 내용을 비교하고, 이미 저장된 응답 또는 충돌 응답을 돌려준다.

| 순서 | 세션 A                        | 세션 B                                  |
|------|-------------------------------|-----------------------------------------|
| 1    | M1, K1 삽입 성공. 아직 미커밋 | 같은 조합으로 삽입 시도 후 대기         |
| 2    | 최초 응답과 E1 저장 후 커밋   | 충돌로 삽입 0행                         |
| 3    | 응답 전 연결 종료             | 새 SELECT로 `po_123`과 정규화 입력 확인 |

반대로 A가 롤백하면 B가 삽입에 성공할 수 있다. 실제 삽입 결과로 생성 분기를 결정한다.

> [!NOTE]
> **공식
문서** [PostgreSQL 18 유일성 제약](https://www.postgresql.org/docs/18/ddl-constraints.html#DDL-CONSTRAINTS-UNIQUE-CONSTRAINTS) · [PostgreSQL 18 INSERT](https://www.postgresql.org/docs/18/sql-insert.html) · [PostgreSQL 18 READ COMMITTED](https://www.postgresql.org/docs/18/transaction-iso.html#XACT-READ-COMMITTED)

## 3. 응답 유실과 서로 다른 요청의 경합을 재현한다

두 클라이언트가 같은 키로 동시에 호출한다. 한 번은 같은 본문으로 보내 지급 행이 한 건이며 두 응답의 `payout_id`가 같은지 확인한다. 다음에는 금액만 바꿔 새 지급 없이 `409`가 나오는지 확인한다.
최초 커밋 직후 응답을 끊고 원래 요청을 보내면 같은 `payout_id`로 상태를 조회할 수 있어야 한다.

![같은 가맹점의 Idempotency-Key에 같은 지급 내용이 오면 기존 접수를 반환하고 다른 내용이면 충돌로 처리하는 흐름](image/08_idempotency_key.png)

두 요청이 **서로 다른 금액으로 동시에 처음 도착**하는 경우에는 특정 클라이언트를 승자로 가정하지 않는다. 202를 받은 입력의 금액만 DB에 남고 다른 요청은 409를 받는지 검사한다. 키가 가리키는 기존 행을
읽지 못했다면 임의로 새 키를 만들어 송금하지 않는다.

> [!NOTE]
> **공식
문서** [HTTP 409 Conflict](https://www.rfc-editor.org/rfc/rfc9110.html#name-409-conflict) · [AWS 멱등 재시도](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/) · [PostgreSQL 18 READ COMMITTED](https://www.postgresql.org/docs/18/transaction-iso.html#XACT-READ-COMMITTED)
