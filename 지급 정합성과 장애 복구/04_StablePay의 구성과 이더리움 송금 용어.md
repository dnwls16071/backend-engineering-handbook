# StablePay의 구성과 이더리움 송금 용어

StablePay에서 고객이 조회하는 지급 번호는 `po_123` 하나지만 내부에는 여러 식별자가 생긴다. API 응답이 사라졌을 때와 송금 응답이 사라졌을 때 찾을 기록이 서로 다르다.

## 1. 지급 접수, 송금 제출, 결과 확인을 분리한다

StablePay는 로컬 이더리움 체인과 테스트 계정에서 지급 흐름을 설명하는 예시다. API는 PostgreSQL에 `payout_request`와 `outbox`를 함께 저장하고, Relay는 커밋된 이벤트를
Queue로 보낸다. 송금 Worker가 `payout_attempt`를 준비해 Ethereum RPC로 제출하고, Confirmer가 영수증과 확정 기준을 확인해 요청과 `payout_status_history`를
갱신한다.

![StablePay의 API, PostgreSQL, Relay, Queue, 송금 Worker, Ethereum RPC 및 Confirmer 연결](image/02_stablepay_context.png)

| 담당      | 입력 → 출력                            | 중단 후 다시 찾을 키      |
|-----------|----------------------------------------|---------------------------|
| API       | 가맹점 M1과 요청 키 K1 → 지급 `po_123` | M1과 K1                   |
| Relay     | 발행할 이벤트 E1 → 큐 메시지           | E1                        |
| Worker    | `po_123` → 시도 `a-1`과 거래 H1        | `a-1`, 체인 ID와 H1       |
| Confirmer | H1의 영수증 → 최종 업무 상태           | `po_123`과 상태 변경 이력 |

> [!NOTE]
> **공식
문서** [AWS Transactional Outbox](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/transactional-outbox.html) · [PostgreSQL 18 트랜잭션](https://www.postgresql.org/docs/18/tutorial-transactions.html) · [Ethereum eth_sendRawTransaction](https://ethereum.org/developers/docs/apis/json-rpc/#eth-sendrawtransaction)

## 2. nonce, 해시, 영수증을 읽는다

Ethereum의 nonce는 발신 계정별로 증가하는 거래 번호다. 서명된 트랜잭션을 제출하면 RPC가 거래 해시를 반환할 수 있고, 영수증은 해당 해시로 조회한다. 영수증의 `status`는 실행 성공 `0x1`
또는 실패 `0x0`를 나타낸다.

처음 등장하는 H1, B100 같은 이름은 긴 해시를 줄인 표기다. 예를 들어 로컬 체인 31337에서 송신 계정 A의 논스가 17이라면 `(31337, A, 17)`로 배정 기록을 찾는다. 해당 시도의 H1으로
영수증을 읽고 영수증의 블록 번호 100과 블록 해시 B100을 기록한다. 번호가 같아도 체인이 바뀌면 블록 해시는 달라질 수 있다.

> [!NOTE]
> **공식
문서** [Ethereum 트랜잭션](https://ethereum.org/developers/docs/transactions/) · [Ethereum eth_sendRawTransaction](https://ethereum.org/developers/docs/apis/json-rpc/#eth-sendrawtransaction) · [Ethereum eth_getTransactionReceipt](https://ethereum.org/developers/docs/apis/json-rpc/#eth-gettransactionreceipt)

## 3. 포함과 확정을 따로 기록한다

StablePay 실습에서 제출 결과를 확인한 시도는 `PENDING`, 성공 또는 실패 영수증으로 블록 포함을 확인한 시도는 `INCLUDED`로 기록한다. 확정 기준을 충족하면 의도한 지급의 성공은
`FINALIZED`, 실행 실패는 `REVERTED`로 구분한다. 로컬 체인에서의 확정 규칙은 실습 환경에 명시하고, Ethereum PoS의 합의상 확정성은 공식 체크포인트 기준에서 확인한다.

로컬 체인의 블록 생성을 제어할 수 있는 구성에서 송금 한 건을 보낸다. 해시를 기록한 직후와 블록을 생성한 뒤에 각각 영수증을 조회하고, Confirmer의 확정 판정 시점을 비교한다.

이후 로컬 예시에서는 포함 블록을 첫 번째로 세고, 정규 체인에서 세 블록을 확인하면 실습상 확정한다고 가정한다. 100번에 포함된 뒤 최신 블록이 101이면 두 블록, 102이면 세 블록이다. 102에 도달해도
100번 블록의 해시가 B100과 달라졌다면 기존 영수증으로 완료하지 않는다. 이 숫자는 로컬 훈련용이며 실제 지분증명 네트워크의 최종성 기준과 구별한다.

> [!NOTE]
> **공식
문서** [Ethereum 개발 네트워크](https://ethereum.org/developers/docs/development-networks/) · [Ethereum PoS 확정성](https://ethereum.org/developers/docs/consensus-mechanisms/pos/#finality) · [Ethereum RPC 블록 조회](https://ethereum.org/developers/docs/apis/json-rpc/#eth-getblockbynumber) · [Ethereum eth_getTransactionReceipt](https://ethereum.org/developers/docs/apis/json-rpc/#eth-gettransactionreceipt)
