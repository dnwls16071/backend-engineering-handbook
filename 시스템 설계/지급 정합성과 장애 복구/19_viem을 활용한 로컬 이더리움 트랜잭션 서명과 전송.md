# viem을 활용한 로컬 이더리움 트랜잭션 서명과 전송

이번 실습은 로컬 계정끼리 0.000001 ETH를 전송한다. 토큰 계약을 배포할 필요 없이 서명 직후, 제출 직후, 영수증 수신 뒤에 각각 무엇을 알 수 있는지 확인할 수 있다.

## 1. 로컬 테스트 네트워크를 준비한다

Anvil을 시작하고 출력의 첫 번째 테스트 계정 개인키와 두 번째 계정 주소를 복사한다. 실습에서는 Anvil이 기본 지급한 테스트 ETH와 루프백 RPC를 사용한다.

```sh
anvil --host 127.0.0.1 --port 8545 --chain-id 31337
```

다른 터미널의 빈 실습 디렉터리에서 `npm install viem@2.57.16`을 실행한다. 아래 스크립트를 `send-local.mjs`로 저장하고 해당 테스트 값을 `TEST_PRIVATE_KEY`,
`TEST_RECIPIENT` 환경 변수로 전달해 `node send-local.mjs`를 실행한다.

실습 전용 노드에서만 진행한다. 테스트 개인키를 소스, 셸 기록이나 저장소에 남기지 않는다. 실행 전 `eth_chainId`가 `0x7a69`인지 확인하고 수신 계정의 `eth_getBalance` 값을 wei
단위로 기록한다. 송신자와 수신자를 다른 계정으로 선택해야 수신액과 송신자가 부담한 가스 비용을 분리하기 쉽다.

> [!NOTE]
> **공식
문서** [Foundry Anvil 명령](https://www.getfoundry.sh/reference/anvil/anvil) · [Ethereum 개발 네트워크](https://ethereum.org/developers/docs/development-networks/) · [viem 로컬 테스트 계정](https://viem.sh/docs/accounts/local/privateKeyToAccount)

## 2. 준비, 서명, 전송을 분리해서 실행한다

`prepareTransactionRequest`는 nonce·가스 한도·수수료 등을 채우고, `signTransaction`은 서명된 직렬 바이트를 돌려준다. 타입 2 트랜잭션의 해시를 그 바이트에서 계산할 수
있으므로 실제 서비스에서는 `payout_attempt`와 해시, 재전송용 바이트의 보호된 저장을 전송보다 먼저 커밋한다.

```js
import assert from 'node:assert/strict'
import {
  createPublicClient, createWalletClient, http, isAddress, keccak256,
} from 'viem'
import { privateKeyToAccount } from 'viem/accounts'
import { foundry } from 'viem/chains'

const privateKey = process.env.TEST_PRIVATE_KEY
const recipient = process.env.TEST_RECIPIENT
assert.match(privateKey ?? '', /^0x[0-9a-fA-F]{64}$/)
assert.ok(recipient && isAddress(recipient))

const account = privateKeyToAccount(privateKey)
const transport = http('http://127.0.0.1:8545', { retryCount: 0 })
const publicClient = createPublicClient({ chain: foundry, transport })
const walletClient = createWalletClient({ account, chain: foundry, transport })
assert.equal(await publicClient.getChainId(), 31337)

const request = await walletClient.prepareTransactionRequest({
  to: recipient,
  value: 1_000_000_000_000n,
  type: 'eip1559',
})
const serializedTransaction = await walletClient.signTransaction(request)
const expectedHash = keccak256(serializedTransaction)
console.log({ expectedHash, nonce: request.nonce })

if (!process.argv.includes('--sign-only')) {
  const hash = await walletClient.sendRawTransaction({ serializedTransaction })
  assert.equal(hash, expectedHash)
  const receipt = await publicClient.waitForTransactionReceipt({ hash, timeout: 10_000 })
  assert.equal(receipt.status, 'success')
  console.log({ hash, blockHash: receipt.blockHash, gasUsed: receipt.gasUsed.toString() })
}
```

첫 번째 출력의 `expectedHash`와 `nonce`는 서명이 끝난 시점에 이미 정해진다. 두 번째 출력의 `hash`는 제출 응답으로 확인한 값이다. 두 값이 같아도 위 스크립트로 받은 첫 성공 영수증만으로
서비스의 최종화 절차까지 끝난 것은 아니다. 스크립트를 다시 실행하면 다음 논스로 새 거래가 준비될 수 있다.

> [!NOTE]
> **공식
문서** [viem prepareTransactionRequest](https://viem.sh/docs/actions/wallet/prepareTransactionRequest) · [viem signTransaction](https://viem.sh/docs/actions/wallet/signTransaction) · [viem keccak256](https://viem.sh/docs/utilities/keccak256) · [viem sendRawTransaction](https://viem.sh/docs/actions/wallet/sendRawTransaction) · [viem waitForTransactionReceipt](https://viem.sh/docs/actions/public/waitForTransactionReceipt)

## 3. 전송 응답을 잃어도 해시로 조회한다

한 번은 일반 실행으로 지급을 보낸 뒤 응답이 유실됐다고 가정한다. 전송 전 출력한 해시로 `eth_getTransactionReceipt`를 호출하고 수신인 잔액을 관찰한다. 이어
`node send-local.mjs --sign-only`로 서명 단계에서 종료해 새 해시의 영수증 조회 결과가 `null`임을 확인한다. 실제로 제출을 시작한 시도의 결과가 불명확하면
`BROADCAST_UNKNOWN`에서 같은 해시로 대조를 이어 간다.

![로컬 테스트 계정에서 트랜잭션을 준비해 서명하고 해시를 계산한 뒤 RPC로 전송하는 실습](image/05_ethereum_signing.png)

| 실행 순서                   | 영수증                | 수신자 잔액의 누적 증가분 |
|-----------------------------|-----------------------|---------------------------|
| 일반 실행 한 번             | 첫 해시의 성공 영수증 | 1000000000000 wei         |
| 같은 해시로 영수증만 재조회 | 같은 거래를 다시 읽음 | 1000000000000 wei         |
| 이어서 `--sign-only` 실행   | 두 번째 해시는 `null` | 1000000000000 wei         |

다른 거래가 없는 환경에서 시작 잔액을 뺀 값으로 비교한다. 두 번째 해시에 영수증이 없는 이유는 이 실행에서 제출 분기를 건너뛰었다는 사실로 확인할 수 있다.

> [!NOTE]
> **공식
문서** [Ethereum eth_getTransactionReceipt](https://ethereum.org/developers/docs/apis/json-rpc/#eth-gettransactionreceipt) · [Ethereum · eth_getBalance](https://ethereum.org/en/developers/docs/apis/json-rpc/#eth-getbalance) · [viem waitForTransactionReceipt](https://viem.sh/docs/actions/public/waitForTransactionReceipt)
