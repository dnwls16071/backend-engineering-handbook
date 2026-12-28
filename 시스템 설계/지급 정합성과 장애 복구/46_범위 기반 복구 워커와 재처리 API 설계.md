# 범위 기반 복구 워커와 재처리 API 설계

정기 실행은 시간과 상태 범위를 기준으로 대상 작업을 고른다. 수동 API는 지정된 기존 `payout_id`의 재처리 작업을 요청한다. 두 진입점은 같은 복구 Worker와 중복 방지 규칙을 사용한다.

정기 복구 작업이 H1을 조회하는 동안 운영자도 같은 지급의 재확인 버튼을 눌렀다. 두 경로에서 같은 시도를 찾아도 하나의 유효한 결과만 반영해야 한다.

## 1. 배치 크기와 작업 범위를 제한한다

예제에서는 `next_check_at`이 지난 활성 시도를 `(next_check_at, attempt_id)` 순서로 읽고 `FOR UPDATE SKIP LOCKED`로 제한된 수만 선점한다. 임대 만료와 재시도
시각은 DB에 기록하고 RPC 조회는 선점 트랜잭션을 닫은 뒤 실행한다.

예를 들어 10:00에 배치 한도가 두 건이다. `a-1`과 `a-2`는 09:59에 확인 예정이었고 `a-3`은 10:01에 확인 예정이다. `a-1`을 다른 작업자가 유효하게 선점했다면 이번 실행의 대상은
`a-2` 한 건이다. 빈자리를 채우려고 아직 기한이 오지 않은 `a-3`을 당겨 오지 않는다. 여기서 세 시도는 각각 다른 지급에 속한다.

> [!NOTE]
> **공식
문서** [PostgreSQL 18 SELECT](https://www.postgresql.org/docs/18/sql-select.html) · [PostgreSQL 18 · 행 잠금](https://www.postgresql.org/docs/18/sql-select.html#SQL-FOR-UPDATE-SHARE) · [PostgreSQL 18 · 시각 함수](https://www.postgresql.org/docs/18/functions-datetime.html)

## 2. 관리 API도 같은 복구 경로를 쓴다

`POST /admin/payouts/{payout_id}/rechecks`는 기존 요청의 재확인 작업을 접수하고 작업 ID를 반환하는 예시다. 명령과 승인 주체를 이력에 남기고 반복 요청은 동일 작업으로 연결한다.

아래는 권한 확인이 끝난 관리 요청의 예다. 명령 키 R1은 원래 지급 접수 키 K1과 다른 범위에서 관리한다.

```http
POST /admin/payouts/po_123/rechecks HTTP/1.1
Idempotency-Key: R1
Content-Type: application/json

{"reason":"RPC_TIMEOUT"}
```

응답 예시는 `202`와 `{"job_id":"job_7","payout_id":"po_123"}`이다. 같은 R1으로 다시 호출하면 `job_7`을 돌려준다. 다른 명령 키로 요청해도 기존 활성 확인 작업이 있으면
그 작업에 연결한다. 금액과 수신자는 기존 요청에서 읽는다.

> [!NOTE]
> **공식
문서** [RFC 9110 POST](https://www.rfc-editor.org/rfc/rfc9110.html#section-9.3.3) · [RFC 9110의 202](https://www.rfc-editor.org/rfc/rfc9110.html#section-15.3.3) · [AWS 멱등 재시도](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/) · [Microsoft 비동기 요청-응답](https://learn.microsoft.com/en-us/azure/architecture/patterns/asynchronous-request-reply)

## 3. 늦게 반환된 Worker 결과를 구분한다

임대를 잃은 Worker가 이전 상태를 덮어쓰지 않도록 작업의 임대 식별자나 상태 버전을 갱신 조건에 포함한다. 동일 요청을 스케줄러와 API로 동시에 실행하고, 유효한 작업 소유자만 상태와 이력을 반영하는지
확인한다.

![스케줄러와 운영 API가 기존 요청을 같은 Worker로 보내고 Worker가 조건부 DB 변경과 체인 조회를 수행한다.](image/18_recovery_worker.png)

10:00:00에 A가 버전 7과 선점 토큰 L1을 읽고 조회를 시작한다. 임대가 끝난 뒤 B가 L2로 재선점해 버전 8의 완료 결과를 커밋했다. 뒤늦게 A가 받은 `null`을 반영하려면 현재 토큰, 임대 만료
시각, 버전이 모두 조건에 맞아야 한다. 결과가 0행이면 A는 상태와 다음 확인 시각을 수정하지 않는다.

> [!NOTE]
> **공식
문서** [PostgreSQL 18 UPDATE](https://www.postgresql.org/docs/18/sql-update.html) · [PostgreSQL 18 잠금](https://www.postgresql.org/docs/18/explicit-locking.html#LOCKING-ROWS) · [PostgreSQL 18 트랜잭션](https://www.postgresql.org/docs/18/tutorial-transactions.html)
