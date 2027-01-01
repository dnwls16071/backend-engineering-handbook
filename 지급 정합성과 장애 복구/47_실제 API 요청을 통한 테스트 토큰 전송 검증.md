# 실제 API 요청을 통한 테스트 토큰 전송 검증

테스트 체인에서 송신·수신 계정을 준비하고, 배포된 ERC-20 테스트 토큰과 기대하는 최소 단위 금액을 기록한다. 가스 비용은 송신 계정의 네이티브 잔액에 영향을 주므로 토큰 잔액과 나누어 본다.

로컬 노드의 테스트 토큰을 직접 전송하는 API가 준비됐다고 가정한다. 이번에는 HTTP 응답, 거래 영수증, 수신자 잔액 세 곳에서 같은 지급 한 건을 확인한다.

## 1. 한 건을 요청하고 거래 해시를 수집한다

`POST /payouts`에 새로운 멱등 키를 보내고 요청 ID를 얻는다. 상태 조회와 DB 시도 기록에서 해시를 추적해 receipt를 조회한다. 테스트가 다루는 생성 ID와 해시는 시나리오별로 남긴다.

테스트용 M1으로 다음 요청을 한 번만 보낸다. 로컬 API의 별칭 T와 B가 실제 배포한 계약과 테스트 계정에 연결됐는지 먼저 확인한다.

```http
POST /payouts HTTP/1.1
Idempotency-Key: K1
Content-Type: application/json

{"chainId":31337,"asset":"T","recipient":"B","amount":"12345678"}
```

최초 응답에서 `Location: /payouts/po_123`을 기록한다. 아직 해시가 없다면 해당 주소로 상태를 읽고 DB에서 `po_123`의 시도가 생성되기를 기다린다. 폴링 중에는 새 POST를 만들지
않는다.

> [!NOTE]
> **공식
문서** [RFC 9110의 202](https://www.rfc-editor.org/rfc/rfc9110.html#section-15.3.3) · [Microsoft 비동기 요청-응답](https://learn.microsoft.com/en-us/azure/architecture/patterns/asynchronous-request-reply) · [Ethereum eth_getTransactionReceipt](https://ethereum.org/developers/docs/apis/json-rpc/#eth-gettransactionreceipt)

## 2. 체인 데이터로 전송을 검증한다

성공 영수증에서 로그를 발행한 계약 주소와 `Transfer`의 송신자·수취인·금액이 일치하는지 확인한다. 수수료 차감이 없는 시험 토큰이며 수취인에게 동시 변경이 없다면 전후 `balanceOf` 차이가 전송 최소
단위 금액과 같은지도 비교한다.

구간 내 다른 입출금이 없는 일반 전송 토큰 T의 기대 잔액이다. `balanceOf`는 T 계약에 호출하고 가스 비용은 별도로 ETH 잔액에서 확인한다.

| 계정 | 전송 전 최소 단위 | 전송 후 최소 단위 | 차이      |
|------|-------------------|-------------------|-----------|
| A    | 50000000          | 37654322          | −12345678 |
| B    | 1000000           | 13345678          | +12345678 |

같은 블록에서 B가 다른 입금도 받으면 잔액 차이가 더 커질 수 있다. 이때는 H1의 영수증에 들어 있는 T의 전송 로그로 개별 지급을 대조한다.

> [!NOTE]
> **공식
문서** [ERC-20 표준](https://eips.ethereum.org/EIPS/eip-20) · [ERC-20 Transfer](https://eips.ethereum.org/EIPS/eip-20#events) · [Ethereum · eth_call](https://ethereum.org/en/developers/docs/apis/json-rpc/#eth-call) · [Ethereum · eth_getBalance](https://ethereum.org/en/developers/docs/apis/json-rpc/#eth-getbalance)

## 3. 같은 요청을 다시 보낸다

동일 키와 페이로드로 다시 접수하고 같은 요청을 조회한다. 테스트 호출의 전후 로그 범위와 시도 테이블을 확인하여 둘째 전송이 생기지 않았는지 확인한다.

![API 호출로 생성한 요청을 Outbox와 Worker를 거쳐 receipt와 완료 응답까지 추적한다.](image/19_end_to_end.png)

재호출 직전 블록 번호와 현재 시도 수를 기록한다. 같은 키로 다시 보낸 뒤 워커가 실행될 기회를 주고 새 블록까지 생성한다. 최초 지급 번호가 유지되고 추가 시도 0건, 해당 지급의 추가 전송 0건, B의 잔액
13345678을 기대한다. 최초 응답이 같다는 검사만으로는 비동기 중복을 놓칠 수 있다.

> [!NOTE]
> **공식
문서** [AWS 멱등 재시도](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/) · [Ethereum JSON-RPC · 로그 조회](https://ethereum.org/developers/docs/apis/json-rpc/#eth-getlogs) · [Ethereum eth_getTransactionReceipt](https://ethereum.org/developers/docs/apis/json-rpc/#eth-gettransactionreceipt)
