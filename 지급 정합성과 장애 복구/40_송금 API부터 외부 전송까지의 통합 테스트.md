# 송금 API부터 외부 전송까지의 통합 테스트

송금 생성은 `POST /payouts`, 상태 조회는 `GET /payouts/{payout_id}`로 두는 StablePay 예시다. 접수 응답은 `202 Accepted`와 조회 위치를 반환한다.

테스트가 202 응답에서 끝나면 Relay를 아예 실행하지 않아도 통과할 수 있다. 접수 직후부터 실제 지급이 반영될 때까지 각 단계에 독립적인 검사를 둔다.

## 1. 직접 호출로 접수 계약을 확인한다

테스트 계정과 테스트 토큰으로 전송을 요청한 뒤 응답의 `Location`을 조회한다. 같은 `Idempotency-Key`와 같은 요청 본문을 다시 보내 같은 `payout_id`가 반환되고, 금액을 바꿔 보내면
충돌하는지 확인한다.

인증한 M1의 요청으로 아래 세 호출을 차례로 실행한다. T와 B는 테스트 환경이 해석하는 별칭이고 금액은 최소 단위다.

| 호출           | 입력                      | 예상 결과                        |
|----------------|---------------------------|----------------------------------|
| 최초 POST      | K1, 31337, T, B, 12345678 | 202, `Location: /payouts/po_123` |
| 같은 POST      | 동일 입력                 | 202, 같은 위치와 최초 응답       |
| 금액 변경 POST | K1, 31337, T, B, 12345679 | 409, 기존 요청 유지              |

> [!NOTE]
> **공식
문서** [HTTP 202 Accepted](https://www.rfc-editor.org/rfc/rfc9110.html#name-202-accepted) · [Microsoft 비동기 요청-응답](https://learn.microsoft.com/en-us/azure/architecture/patterns/asynchronous-request-reply) · [HTTP 409 Conflict](https://www.rfc-editor.org/rfc/rfc9110.html#name-409-conflict) · [AWS 멱등 재시도](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/)

## 2. 비동기 실행의 관측 지점을 잡는다

API에서 응답을 받은 직후 DB에 요청과 발행 의도가 함께 존재하는지 조회한다. 이후 Relay·Worker를 실행하고 시도의 해시로 체인 receipt와 토큰 이동을 확인한다. API 응답만으로 전송 여부를
판정하지 않는다.

1. Relay를 멈추고 세 호출을 마친 뒤 M1과 K1의 요청 1건, 미발행 E1 한 건을 센다.
2. Relay만 켜고 E1의 발행 표시를 기다린다. 워커가 꺼져 있으면 시도는 아직 0건이다.
3. 워커를 켜고 `a-1`이 저장한 H1으로 영수증을 읽는다. 최종 처리 전까지 Confirmer를 멈춰 두면 외부 성공과 내부 처리 중 상태를 동시에 관찰할 수 있다.
4. 확정 조건을 충족한 뒤 Confirmer를 실행하고 최초 조회 주소에서 완료를 확인한다.

> [!NOTE]
> **공식
문서** [AWS Transactional Outbox](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/transactional-outbox.html) · [PostgreSQL 18 트랜잭션](https://www.postgresql.org/docs/18/tutorial-transactions.html) · [Ethereum eth_getTransactionReceipt](https://ethereum.org/developers/docs/apis/json-rpc/#eth-gettransactionreceipt) · [ERC-20 Transfer](https://eips.ethereum.org/EIPS/eip-20#events)

## 3. 통합 테스트의 종료 기준을 둔다

같은 내부 요청에 성공한 전송이 1건인지 검증하고, 시간 한도 안에 확정 증거가 없으면 마지막 DB 및 체인 관측을 출력한다. 로컬 환경에 PoS 최종성이 없을 때는 블록 진행을 제어하는 테스트 정책을 따로
사용한다.

![클라이언트의 접수 응답과 Worker·Confirmer의 외부 전송 확인을 개별 단계로 검증한다.](image/19_end_to_end.png)

예를 들어 30초 안에 끝나지 않았을 때 아래 진단값을 출력한다. 이 경우 로컬의 세 블록 기준까지 한 블록이 남았다. 테스트 시간 초과를 지급 실패로 저장하지 않는다.

```text
payout=po_123 request=PROCESSING attempt=a-1 state=INCLUDED
chain=31337 hash=H1 receipt_block=100 canonical_hash=B100
head=101 confirmations=2 required=3 matching_transfers=1
```

> [!NOTE]
> **공식
문서** [Foundry Anvil 명령](https://www.getfoundry.sh/reference/anvil/anvil) · [Ethereum RPC 블록 조회](https://ethereum.org/developers/docs/apis/json-rpc/#eth-getblockbynumber) · [Ethereum · eth_blockNumber](https://ethereum.org/en/developers/docs/apis/json-rpc/#eth-blocknumber) · [Ethereum PoS 확정성](https://ethereum.org/developers/docs/consensus-mechanisms/pos/#finality)
