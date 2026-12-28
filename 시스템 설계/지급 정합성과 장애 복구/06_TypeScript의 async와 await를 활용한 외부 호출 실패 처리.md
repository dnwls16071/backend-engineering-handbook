# TypeScript의 async와 await를 활용한 외부 호출 실패 처리

워커가 거래를 제출했을 때 연결 오류, HTTP 500, HTTP 200 안의 RPC 오류가 모두 발생할 수 있다. 각 경우에 프로그램이 어떤 분기로 들어가는지부터 확인한다.

## 1. 같은 함수 안에서 거부와 HTTP 오류를 구분한다

`await`는 Promise가 거부되면 해당 지점에서 예외를 발생시킨다. 표준 `fetch`는 네트워크 오류 등에서 거부되며, 서버에서 HTTP `4xx`나 `5xx` 응답을 받으면 `Response`를 반환한다.
따라서 `try/catch`와 `response.ok` 검사가 각각 필요하다.

`fetch`로 응답 헤더까지 받았더라도 본문을 읽는 도중 연결이 닫힐 수 있다. 예를 들어 서버가 `200`과 JSON의 앞부분만 보냈다면 첫 번째 `await`는 성공하고 두 번째
`await response.json()`에서 예외가 발생한다. 오류 기록에는 호출한 메서드, 응답 상태와 요청 ID를 남기고 서명된 전송 본문은 제외한다.

> [!NOTE]
> **공식
문서** [ECMAScript Await](https://tc39.es/ecma262/multipage/control-abstraction-objects.html#await) · [Fetch 표준](https://fetch.spec.whatwg.org/#fetch-method) · [TypeScript catch 타입](https://www.typescriptlang.org/tsconfig/useUnknownInCatchVariables.html)

## 2. 전송 결과와 RPC 결과를 따로 읽는다

HTTP 성공 상태에서도 JSON-RPC 응답에 `error`가 들어갈 수 있다. 본문을 런타임에서 검사해 응답의 `id`, `result` 또는 `error`를 구분하고, 오류의 의미는 RPC 메서드의 계약으로
해석한다. `catch`의 변수를 `unknown`으로 다루면 오류 정보를 읽기 전에 값을 좁혀야 한다.

```ts
async function receiveRpc(url: URL, init: RequestInit) {
  let response: Response;
  try {
    response = await fetch(url, init);
  } catch (error: unknown) {
    return { kind: "transport_error", error } as const;
  }
  if (!response.ok) {
    return { kind: "http_error", status: response.status } as const;
  }
  try {
    const body: unknown = await response.json();
    return { kind: "rpc_body", body } as const;
  } catch (error: unknown) {
    return { kind: "unreadable_body", error } as const;
  }
}
```

![원격 처리가 먼저 완료되더라도 await 중인 호출자가 타임아웃을 받을 수 있는 흐름](image/03_http_timeout.png)

### HTTP 200에서 한 단계 더 검사한다

요청 ID가 17이고 메서드가 `eth_getTransactionReceipt`인 경우를 생각하자. 위 함수에서 `rpc_body`가 나온 뒤 호출하는 쪽이 아래 결과를 구분해야 한다.

| JSON 본문 일부                                                                 | 해석                                                      |
|--------------------------------------------------------------------------------|-----------------------------------------------------------|
| `{"jsonrpc":"2.0","id":17,"result":null}`                                      | 조회 자체는 성공했다. 영수증이 아직 보이지 않는다.        |
| `{"jsonrpc":"2.0","id":17,"error":{"code":-32602,"message":"Invalid params"}}` | 인자를 확인해야 한다. 같은 잘못된 호출을 반복하지 않는다. |
| `{"jsonrpc":"2.0","id":18,"result":null}`                                      | 요청 ID가 다르다. 17번 관측으로 저장하지 않는다.          |

> [!NOTE]
> **공식
문서** [Fetch 표준](https://fetch.spec.whatwg.org/#fetch-method) · [JSON-RPC 2.0](https://www.jsonrpc.org/specification#response_object) · [TypeScript catch 타입](https://www.typescriptlang.org/tsconfig/useUnknownInCatchVariables.html)

## 3. 예외 처리와 업무 상태 전이를 연결한다

위 함수의 `kind`는 호출자가 받은 정보다. 서명된 거래 제출 뒤 전송 오류나 읽을 수 없는 본문을 만났다면 Worker는 `BROADCAST_UNKNOWN`을 기록하고, 이미 영속화한 거래 해시로 확인을
시작한다. 로컬 응답을 연결 끊김·HTTP 500·JSON-RPC 오류로 바꿔 세 분기가 구분되는지 점검한다.

모의 응답에서 연결 종료는 `transport_error`, HTTP 500은 `http_error`, 손상된 JSON은 `unreadable_body`가 된다. 유효한 RPC 오류는 `rpc_body`로 들어간다.
특히 영수증 조회 실패와 송금 제출 실패를 같은 오류 코드로 덮어쓰지 않는다. 이미 포함된 거래의 정기 조회가 실패했다면 기존 블록 정보를 보존하고 관측 실패 시각만 추가한다.

> [!NOTE]
> **공식
문서** [Ethereum eth_getTransactionReceipt](https://ethereum.org/developers/docs/apis/json-rpc/#eth-gettransactionreceipt) · [AWS 타임아웃과 재시도](https://aws.amazon.com/builders-library/timeouts-retries-and-backoff-with-jitter/) · [JSON-RPC 2.0](https://www.jsonrpc.org/specification#response_object)
