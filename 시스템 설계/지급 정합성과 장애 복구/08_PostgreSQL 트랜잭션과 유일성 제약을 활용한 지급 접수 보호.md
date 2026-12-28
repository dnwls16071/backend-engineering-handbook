# PostgreSQL 트랜잭션과 유일성 제약을 활용한 지급 접수 보호

가맹점 M1이 요청 키 K1으로 지급을 접수했는데 응답이 오지 않아 같은 내용을 한 번 더 보냈다. 먼저 도착한 요청이 아직 처리 중이어도 최초 접수는 한 번만 기록해야 한다.

## 1. 지급 요청과 작업 의도를 함께 커밋한다

PostgreSQL 18에서는 같은 트랜잭션 블록의 변경이 함께 커밋되거나 함께 롤백된다. StablePay의 새 지급을 접수할 때는 `payout_request`, 최초 `payout_status_history`,
`outbox`를 한 트랜잭션에 기록한다.

![지급 요청과 작업 의도는 같은 PostgreSQL 커밋에 들어가고 외부 호출은 트랜잭션 경계 밖에서 실행되는 구조](image/04_postgresql_boundary.png)

| 테이블                  | 첫 커밋에서 읽혀야 하는 값                            |
|-------------------------|-------------------------------------------------------|
| `payout_request`        | `po_123`, M1, K1, 최소 단위 금액 12345678, `ACCEPTED` |
| `payout_status_history` | `po_123`의 첫 번째 전이, 이전 상태 없음 → `ACCEPTED`  |
| `outbox`                | E1, `po_123`, `PayoutAccepted`, `published_at = NULL` |

Relay를 멈춘 상태에서 Outbox 삽입만 실패시켜 본다. 전체 트랜잭션을 롤백했다면 다른 세션에서 세 테이블 모두 해당 지급의 행이 0건이다. 이때는 접수 번호를 성공 응답으로 보내지 않는다.

> [!NOTE]
> **공식
문서** [PostgreSQL 18 트랜잭션](https://www.postgresql.org/docs/18/tutorial-transactions.html) · [AWS Transactional Outbox](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/transactional-outbox.html)

## 2. 호출자 범위의 키와 요청 내용을 함께 검사한다

`UNIQUE (merchant_id, idempotency_key)`로 키 조합의 중복을 막고 두 열에 `NOT NULL`을 선언한다. PostgreSQL의 기본 유일성 규칙에서는 두 NULL을 서로 다른 값으로
취급한다.

기존 테이블에 제약을 추가하는 예시다. 35번의 새 테이블 정의에는 같은 제약이 이미 들어 있으므로 두 예제를 중복 적용하지 않는다.

```sql
ALTER TABLE payout_request
  ALTER COLUMN merchant_id SET NOT NULL,
  ALTER COLUMN idempotency_key SET NOT NULL,
  ADD CONSTRAINT payout_request_merchant_key_unique UNIQUE (merchant_id, idempotency_key);
```

`INSERT ... ON CONFLICT (merchant_id, idempotency_key) DO NOTHING RETURNING payout_id`가 행을 반환할 때만 새 상태 이력과 Outbox를 삽입한다.
충돌한 요청은 `READ COMMITTED`에서 다음 SQL 문으로 기존 행을 조회한다. 정규화한 요청 내용이 같으면 같은 `payout_id`를 반환하고, 다르면 충돌로 응답한다.

예를 들어 두 세션이 각각 `po_123`과 `po_124`를 후보 번호로 준비한다. `po_123`을 먼저 삽입한 세션이 커밋하면 나머지 쪽의 `RETURNING` 결과는 비어 있다. 이때 후보 번호
`po_124`를 응답하면 고객은 존재하지 않는 지급을 조회하게 된다. 반드시 M1과 K1으로 저장된 번호를 다시 읽는다.

> [!NOTE]
> **공식
문서** [PostgreSQL 18 유일성 제약](https://www.postgresql.org/docs/18/ddl-constraints.html#DDL-CONSTRAINTS-UNIQUE-CONSTRAINTS) · [PostgreSQL 18 INSERT](https://www.postgresql.org/docs/18/sql-insert.html) · [PostgreSQL 18 READ COMMITTED](https://www.postgresql.org/docs/18/transaction-iso.html#XACT-READ-COMMITTED) · [HTTP 409 Conflict](https://www.rfc-editor.org/rfc/rfc9110.html#name-409-conflict)

## 3. 두 접수를 동시에 보내 제약을 확인한다

같은 호출자와 같은 키로 동일 입력을 동시에 접수한다. 요청 행과 최초 상태 이력, 작업 이벤트가 한 건씩 생성되는지 확인한 뒤, 같은 키에 다른 금액을 넣어 기존 요청이 수정되지 않는지 확인한다.

두 번째 요청의 금액을 12345679로 바꾸면 응답은 `409`이고 DB에는 12345678이 남아야 한다. 이어서 다른 가맹점 M2가 K1을 보내면 별도 지급을 접수한다. M1과 M2를 구분하는 값은 인증된
호출자 정보에서 얻는다.

> [!NOTE]
> **공식
문서** [PostgreSQL 18 유일성 검사](https://www.postgresql.org/docs/18/index-unique-checks.html) · [AWS 멱등 재시도](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/)
