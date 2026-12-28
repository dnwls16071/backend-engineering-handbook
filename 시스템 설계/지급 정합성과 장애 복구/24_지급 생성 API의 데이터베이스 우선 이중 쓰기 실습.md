# 지급 생성 API의 데이터베이스 우선 이중 쓰기 실습

첫 번째 실험에서는 DB에 접수만 남겨 본다. 응답을 잃은 가맹점이 같은 요청을 반복해도 왜 지급이 진행되지 않는지 코드의 분기 조건을 따라간다.

## 1. 검증과 요청 커밋을 먼저 실행한다

`POST /payouts`에서 가맹점 권한, 자산, 수신인, 최소 단위 금액을 확인하고 `Idempotency-Key` 충돌을 검사한다. 이 실습은 직접 전송의 장애를 관찰하기 위해 `payout_request`에
`ACCEPTED`를 커밋한 뒤 별도 단계에서 Worker 전송 함수를 호출한다. 이 경로에는 전송 의도를 보존하는 `outbox` 기록을 생략한다.

```text
request, created = commit_payout_request(merchant, key, normalized_body)
if created:
    fail_if_enabled("after_db_commit")
    attempt = commit_signed_attempt(request.payout_id)
    submit_signed_attempt(attempt)
return request.original_accept_response
```

M1과 K1의 첫 호출에서 `created = true`가 되고 요청 `po_123`이 커밋된다. 곧바로 `after_db_commit`에서 중단한다. 재접수에서는 `created = false`가 되므로 시도
생성과 제출을 모두 건너뛴다. 접수 응답을 다시 돌려주는 동작이 성공해도 중단된 작업이 복구되지는 않는다.

> [!NOTE]
> **공식
문서** [PostgreSQL 18 트랜잭션](https://www.postgresql.org/docs/18/tutorial-transactions.html) · [AWS 멱등 재시도](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/) · [RFC 9110의 202](https://www.rfc-editor.org/rfc/rfc9110.html#section-15.3.3)

## 2. 커밋과 Worker 호출 사이에서 실패시킨다

DB 트랜잭션 안에서 실패를 주입하면 생성 행이 롤백된다. 커밋이 성공한 직후, Worker 진입 전 예외를 던지면 `ACCEPTED` 요청과 최초 접수 응답이 남고 전송은 시작되지 않는다. 이 경로에서 같은 키를
재전송하면 기존 접수 결과가 반환되므로, 직접 전송을 다시 시작할 별도 복구 경로가 필요하다.

또 다른 실행에서는 시도·해시를 기록한 뒤 로컬 노드에게 서명 거래를 넘기고 응답만 끊는다. 이번에는 같은 DB 요청과 시도가 남고, 블록 채굴 뒤 RPC에서 지급을 관측할 수 있다. 저장된 해시로 두 장애를
구분한다.

장애를 주입한 직후 `payout_id`로 시도 테이블을 읽는다. 첫 실험처럼 0행일 때는 작업을 시작할 근거를 찾는다. 두 번째처럼 H1을 가진 행이 있으면 기존 거래를 확인한다. 두 경우를 단순히
`ACCEPTED` 요청 전체에 대한 일괄 전송으로 처리하면 두 번째 지급이 중복될 수 있다.

> [!NOTE]
> **공식
문서** [AWS Transactional Outbox](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/transactional-outbox.html) · [Ethereum eth_sendRawTransaction](https://ethereum.org/developers/docs/apis/json-rpc/#eth-sendrawtransaction) · [Ethereum eth_getTransactionReceipt](https://ethereum.org/developers/docs/apis/json-rpc/#eth-gettransactionreceipt)

## 3. 행 수와 외부 지급을 함께 검증한다

로컬 DB와 Anvil을 사용해 정상 실행, 커밋 전 예외, 커밋 직후 예외, 제출 응답 유실을 순서대로 실행한다. 실행마다 새 키와 별도 초기 상태를 사용해 요청·시도 행 수 및 수신인 잔액 변화와 영수증을
기록한다. DB 우선 경로에서 측정할 대표 불일치는 요청 한 건과 외부 지급 0건이다.

![DB 커밋을 먼저 실행했을 때 다음 외부 호출에 도달하기 전에 실패하는 구간](image/01_dual_write.png)

아래는 다른 입출금이 없고 제출된 테스트 거래가 성공하도록 설정했을 때의 기대값이다. 금액은 T의 최소 단위다.

| 중단 위치              | 요청 | 시도 | B의 증가분 | 같은 키로 재접수했을 때       |
|------------------------|------|------|------------|-------------------------------|
| 정상 종료              | 1    | 1    | 12345678   | 기존 응답                     |
| 커밋 전                | 0    | 0    | 0          | 처음부터 접수 가능            |
| 커밋 직후              | 1    | 0    | 0          | 기존 응답, 작업은 여전히 누락 |
| 노드 수락 후 응답 유실 | 1    | 1    | 12345678   | 기존 응답, H1 대조 필요       |

> [!NOTE]
> **공식
문서** [Ethereum 개발 네트워크](https://ethereum.org/developers/docs/development-networks/) · [Ethereum eth_getTransactionReceipt](https://ethereum.org/developers/docs/apis/json-rpc/#eth-gettransactionreceipt) · [ERC-20 표준](https://eips.ethereum.org/EIPS/eip-20)
