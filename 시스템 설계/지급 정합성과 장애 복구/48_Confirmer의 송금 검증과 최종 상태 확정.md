# Confirmer의 송금 검증과 최종 상태 확정

송금 Worker는 제출과 해시 추적을 담당하고, Confirmer는 기존 해시를 조회해 블록 포함, 계약 이벤트, 최종성을 검증한 뒤 업무 상태에 반영한다.

두 Confirmer가 H1을 조회했다. 늦게 시작한 쪽은 이미 확정된 성공을 봤고 먼저 시작한 쪽은 과거의 대기 응답을 들고 돌아왔다. 응답 도착 순서가 최종 상태를 결정하지 않도록 한다.

## 1. Confirmer의 관측 입력을 모은다

후보는 기존 `tx_hash`가 있는 `BROADCAST_UNKNOWN`, `PENDING`, `INCLUDED` 시도다. `INCLUDED`의 영수증이 사라지면 확정을 보류하고 정규 블록과 거래를 다시 조회한다.

확인 작업이 시작할 때 `a-1`의 버전과 기대값 `(31337, H1, T, A, B, 12345678)`을 읽는다. RPC에서는 영수증, 같은 높이의 정규 블록, 최종화 높이를 읽는다. 영수증만 사라진 경우와
100번의 정규 해시가 실제로 바뀐 경우를 구분한다. 전자는 추가 대조가 필요하고 후자는 기존 포함을 무효화할 근거다.

> [!NOTE]
> **공식
문서** [Ethereum eth_getTransactionReceipt](https://ethereum.org/developers/docs/apis/json-rpc/#eth-gettransactionreceipt) · [Ethereum RPC 블록 조회](https://ethereum.org/developers/docs/apis/json-rpc/#eth-getblockbynumber) · [Ethereum RPC 트랜잭션 조회](https://ethereum.org/developers/docs/apis/json-rpc/#eth-gettransactionbyhash) · [ERC-20 Transfer](https://eips.ethereum.org/EIPS/eip-20#events)

## 2. 최종 상태와 이력을 함께 커밋한다

전송 내용, 성공 receipt, 최종성이 일치할 때 같은 PostgreSQL 트랜잭션에서 시도를 `FINALIZED`, 요청을 `COMPLETED`로 갱신하고 상태 이력을 기록한다. 완료 알림이 필요하면 같은
트랜잭션에 Outbox 행도 남긴다.

```text
BEGIN
  지급 행을 잠그고 현재 상태와 대상 시도를 재확인
  관측을 시작할 때 읽은 버전과 INCLUDED 상태로 시도 갱신
  PROCESSING인 요청을 COMPLETED로 변경
  완료 이력과 알림용 E2 삽입
COMMIT
```

두 갱신 중 하나라도 기대한 한 행을 변경하지 못하면 트랜잭션 전체를 롤백하고 최신 기록을 읽는다. E2 삽입이 실패해도 시도만 `FINALIZED`로 남기지 않는다. 네트워크 조회는 이 트랜잭션에 진입하기 전에
끝낸다.

> [!NOTE]
> **공식
문서** [PostgreSQL 18 트랜잭션](https://www.postgresql.org/docs/18/tutorial-transactions.html) · [PostgreSQL 18 UPDATE](https://www.postgresql.org/docs/18/sql-update.html) · [AWS Transactional Outbox](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/transactional-outbox.html) · [PostgreSQL 18 잠금](https://www.postgresql.org/docs/18/explicit-locking.html#LOCKING-ROWS)

## 3. 반복 관측과 느린 응답을 테스트한다

Confirmer 두 개에 같은 해시를 넘겨도 조건부 갱신을 통과한 작업만 완료를 반영하는지 확인한다. 먼저 시작한 조회의 늦은 결과가 완료 상태를 `PROCESSING`으로 되돌리지 않아야 한다.

![체인 receipt·로그·블록과 DB 실행 기록을 대조한 Confirmer가 허용된 상태 전이만 반영한다.](image/17_reconciliation.png)

| 주입한 상황                              | 기대 결과                                  |
|------------------------------------------|--------------------------------------------|
| A와 B가 같은 버전의 성공을 확인          | 완료 전이 한 번, E2 한 건                  |
| B가 먼저 완료한 뒤 A가 대기 응답을 반영  | A의 갱신 0행, 기존 완료 유지               |
| 완료 이력 삽입 후 E2 삽입 실패           | 시도·요청·이력 모두 이전 상태, 재확인 가능 |
| 커밋 직후 종료하고 같은 관측을 다시 읽음 | 완료 이력과 이벤트 증가분 모두 0           |

> [!NOTE]
> **공식
문서** [PostgreSQL 18 READ COMMITTED](https://www.postgresql.org/docs/18/transaction-iso.html#XACT-READ-COMMITTED) · [PostgreSQL 18 UPDATE](https://www.postgresql.org/docs/18/sql-update.html) · [PostgreSQL 18 트랜잭션](https://www.postgresql.org/docs/18/tutorial-transactions.html)
