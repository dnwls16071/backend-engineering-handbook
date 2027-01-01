# API 트래픽 제어와 동시성 관리

메신저에서 한정 수량의 선물을 판매한다. 판매 시작 직후 한 서버에 조회가 몰리고, 결제 화면이 멈춘 사용자는 구매 버튼을 다시 누른다. 서로 다른 구매자가 남은 선물 한 개를 동시에 주문하기도 한다.

요청을 어느 서버로 보낼지, 얼마까지 받아들일지, 같은 주문을 어떻게 알아볼지, 마지막 수량을 누구에게 배정할지를 차례로 결정해 보자. 아래의 요청량과 시간은 처리 조건을 비교하기 위해 정한 값이다.

## 1. API 게이트웨이와 L4·L7 로드 밸런싱

![연결 단위로 분산하면 한 연결의 모든 호출이 같은 서버로 가고, 호출 단위로 분산하면 개별 요청이 서로 다른 서버로 갈 수 있다.](image/22.png)

선물 목록을 만드는 API 서버가 상품 서비스에 gRPC로 가격을 조회한다. 상품 서버는 열 대인데 그중 한 대의 CPU만 한계에 도달했다. 로드 밸런서가 정상적으로 동작하더라도 **분산하는 단위**에 따라 이런
일이 생긴다.

### 한 연결에 여러 요청이 들어간다

하나의 HTTP/2 연결에서 초당 1,000개의 짧은 RPC를 시작한다고 가정하자. 각 호출이 별도 스트림을 사용해도 전송 계층에서 보면 모두 같은 TCP 연결에 속한다.

| 분산 위치                   | 대상을 고르는 시점                       | 이 예시에서 나타나는 결과                                                |
|-----------------------------|------------------------------------------|--------------------------------------------------------------------------|
| L4 로드 밸런서              | TCP 연결을 맺을 때                       | 한 연결의 1,000개 호출이 한 서버로 향한다.                               |
| HTTP/2를 해석하는 L7 프록시 | 새 RPC를 시작할 때                       | 열 대가 같은 가중치로 순환 배정되면 각 서버에 초당 100건씩 보낼 수 있다. |
| gRPC 클라이언트             | 확인한 서버 목록에서 호출 대상을 고를 때 | 클라이언트가 각 서버에 연결하고 선택 정책에 따라 호출을 분배한다.        |

L7 프록시도 이미 열어 둔 양방향 스트림의 메시지 하나하나를 다른 서버로 옮겨 주지는 않는다. 수명이 긴 스트림 하나가 전체 메시지의 절반을 담당한다면 호출 건수가 같아도 처리량은 달라진다.

### 게이트웨이에서 확인할 지표

API 게이트웨이는 외부 요청의 인증과 경로 선택, 사용량 제한 같은 공통 처리를 맡을 수 있다. 게이트웨이 뒤의 서비스가 다른 서비스로 연결할 때도 분산 단위를 확인한다. 외부 요청만 고르게 나뉘고 내부의 상품
조회는 한곳으로 몰릴 수 있다.

서버별로 연결 수, 활성 스트림 수, 새 RPC 수, 전송 바이트와 지연을 함께 비교한다. 서버를 추가한 뒤 새 호출만 분산되는지, 기존 장기 연결이 여전히 대부분의 부하를 차지하는지 확인한다.

### 서버 열 대의 평균이 가리는 문제

서버 한 대가 초당 250건까지 안정적으로 처리할 수 있다고 하자. 한 연결에서 시작한 초당 1,000건이 모두 첫 서버로 향하면 다른 아홉 대가 놀고 있어도 첫 서버에는 매초 750건이 쌓인다. 대기를 허용하면
4초 뒤 미처리량은 약 3,000건이다.

시험에서는 먼저 연결 하나로 부하를 만든 뒤 전체 요청률을 유지한 채 연결 수만 늘린다. 서버별 활성 연결 수, 초당 시작한 RPC 수, 실행 중인 스트림 수를 함께 기록한다. 새 연결을 만들었을 때만 편중이
풀린다면 호출마다 대상을 선택하는 경로가 어디까지 적용됐는지 살펴본다.

> [!NOTE]
> **공식
문서** [Microsoft · API Gateway](https://learn.microsoft.com/en-us/azure/architecture/microservices/design/gateway) · [gRPC · 부하 분산](https://grpc.io/blog/grpc-load-balancing/) · [RFC 9113 · HTTP/2 스트림](https://www.rfc-editor.org/rfc/rfc9113.html) · [gRPC · 서비스와 호출 유형](https://grpc.io/docs/what-is-grpc/core-concepts/)

## 2. 고정 구간과 이동 구간, 토큰 버킷의 차이

![59초와 61초 직전에 각각 60건이 들어오면 고정 구간에서 120건, 정확한 이동 구간에서 60건이 허용된다.](image/23.png)

한 사용자의 상품 조회를 분당 60건으로 제한한다고 하자. 첫 60건이 59초에 도착했고 다음 60건은 60.9초에 도착했다. 직전 요청은 없었다. 두 묶음 사이의 간격은 1.9초다.

### 짧은 시간에 허용할 수 있는 요청 수

| 방식                               | 판정에 필요한 상태                |   첫 60건 | 다음 60건 |
|------------------------------------|-----------------------------------|----------:|----------:|
| 고정 구간(Fixed Window)            | 매분 정각에 바뀌는 구간의 사용량  | 60건 허용 | 60건 허용 |
| 이동 구간 로그(Sliding Window Log) | 직전 60초 동안 허용한 요청의 시각 | 60건 허용 |  0건 허용 |
| 토큰 버킷(Token Bucket)            | 남은 토큰과 마지막 보충 시각      | 60건 허용 |  1건 허용 |

고정 구간은 카운터 하나로 계산하지만 경계에서 두 구간의 한도가 연달아 쓰일 수 있다. 이동 구간 로그는 범위 밖의 기록을 제거하고 남은 요청 수를 센다. 같은 시각에 여러 요청이 들어올 수 있으므로 시각이 같아도
서로 다른 기록으로 보관한다.

토큰 버킷은 최대 60개를 담고 초당 1개씩 연속해서 보충한다. 처음에 가득 차 있었다면 60건을 처리한 직후 0개가 남는다. 1.9초 뒤에는 1.9개가 있으므로 비용이 1개인 요청 한 건을 처리하고 0.9개가
남는다.

### 사용량과 동시 처리량은 별도로 제어한다

짧은 시간에 검색어를 여러 번 바꿀 수 있는 화면에는 일정량을 모아 쓸 수 있는 토큰 버킷이 유용하다. 반대로 어느 60초 구간에서도 허용량을 초과하면 안 되는 연동 API라면 정확한 이동 구간이 적합하다.

한도를 넘으면 `429 Too Many Requests`와 함께 다시 시도할 시점을 `Retry-After`로 알릴 수 있다. 처리 시간이 길어지면 같은 요청률에서도 처리 중인 작업이 누적된다. 비용이 큰 기능은
동시에 실행할 건수와 대기열 길이에도 상한을 둔다.

요청률 제한과 동시 실행 제한의 차이도 숫자로 확인할 수 있다. 초당 한 건씩 균등하게 도착하고 매 요청이 100 ms 만에 끝나는 상황에서는 앞선 요청이 끝난 뒤 다음 요청을 받는다. 같은 유입률에서 외부 서비스가
10초씩 걸리면 정상 상태에서 약 10건이 겹친다.

동시 실행 한도가 4건이면 처음 네 건이 끝나기 전 다섯 번째 요청이 도착한다. 분당 허용량은 남아 있지만 실행 자리는 없다. 시험에서는 실행 중인 건수와 대기 시간, 요청률 초과로 거절한 횟수를 각각 기록한다.

> [!NOTE]
> **공식
문서** [Redis · 처리율 제한 방식](https://redis.io/docs/latest/develop/use-cases/rate-limiter/) · [RFC 6585 · 요청 한도 초과](https://www.rfc-editor.org/rfc/rfc6585.html) · [Google SRE · 지연과 처리량](https://sre.google/sre-book/monitoring-distributed-systems/)

## 3. Redis Lua로 여러 서버의 사용량을 함께 제한한다

![서버 열 대가 한 건씩 허용하면 총 열 건이 통과하지만 공용 카운터를 원자적으로 갱신하면 한 건만 통과한다.](image/24.png)

각 API 서버가 계정마다 분당 60건을 독립적으로 허용하면 사용자가 열 대를 모두 거칠 때 최대 600건까지 통과할 수 있다. 전체 한도를 지키기 위해 같은 계정의 같은 기능은 공용 카운터를 참조하도록 한다.

### 조회와 증가를 하나의 연산으로 묶는다

카운터가 59일 때 두 서버가 동시에 `GET`을 실행하면 둘 다 한 건이 남았다고 판단할 수 있다. 이후 각각 `INCR`을 실행하면 값은 61이다. 개별 명령이 원자적으로 실행돼도 조회 결과를 바탕으로 허용
여부를 결정하는 사이에 다른 요청이 들어올 수 있다.

아래 예시는 해당 계정의 첫 허용 요청이 들어온 시점부터 60초 동안 하나의 구간을 유지한다. 구간 시작을 매분 정각으로 맞추는 앞 절의 방식과는 경계가 다르다. `KEYS[1]`은 계정과 기능별 키이고
`ARGV[1]`은 서버가 정한 양의 정수 한도다.

```lua
local used = tonumber(redis.call('GET', KEYS[1]) or '0')
local quota = tonumber(ARGV[1])
if used >= quota then
  return 0
end
local count = redis.call('INCR', KEYS[1])
if count == 1 then
  redis.call('EXPIRE', KEYS[1], 60)
end
return 1
```

첫 증가 때만 만료 시간을 설정한다. 매 요청마다 다시 60초를 부여하면 처음 정한 구간의 끝이 계속 뒤로 밀린다. 스크립트가 실행되는 동안 다른 요청의 명령은 기다리므로 처리할 키와 연산 수를 작게 유지한다.

### 검증할 경계와 장애 상황

Redis 8.0.1에서 사용량 59, 한도 60으로 설정하고 같은 키에 요청 열 건을 병렬로 보냈다. 한 건만 1을 반환했고 아홉 건은 0을 반환했다. 최종 사용량은 60이었다.

Redis에 연결할 수 없을 때는 기능별로 정책을 정한다. 예를 들어 공개 상품 검색은 서버별 임시 한도로 제공하고, 외부 연동 한도를 초과할 수 있는 요청은 잠시 중단한다. 스크립트 응답이 유실되면 카운터가 이미
증가했을 수 있으므로 무조건 재호출했을 때의 중복 차감도 고려한다.

### 한도와 만료 시간을 함께 검사한다

별도의 실습 Redis에 아래 값으로 시작한다. `EX 60`은 최초 카운터를 만들 때 부여한 만료 시간을 재현한다.

```redis
SET quota:gift:101 59 EX 60
PTTL quota:gift:101
```

앞의 Lua를 `quota.lua`로 저장하면 같은 실습 Redis가 로컬 기본 포트에서 실행 중일 때 `redis-cli --eval quota.lua quota:gift:101 , 60`으로 요청 하나를 시험할
수 있다. 한 번 더 실행하면 차례로 1과 0을 받는다. 이후 `GET`으로 읽은 값은 60이고 `PTTL`은 요청이 들어올 때마다 60,000 ms로 돌아가지 않아야 한다.

키가 존재하는데 `PTTL`이 −1이면 만료가 빠진 상태다. 이미 값이 60이면 이 스크립트는 증가시키기 전에 거절하므로 다음 구간에도 계속 막힐 수 있다. 실습용 카운터를 초기화할 때도 만료를 함께 설정하는
이유다.

> [!NOTE]
> **공식
문서** [Redis · 처리율 제한 방식](https://redis.io/docs/latest/develop/use-cases/rate-limiter/) · [Redis · INCR](https://redis.io/docs/latest/commands/incr/) · [Redis · 스크립트 실행](https://redis.io/docs/latest/develop/programmability/eval-intro/) · [Redis · EXPIRE](https://redis.io/docs/latest/commands/expire/) · [Redis · PTTL](https://redis.io/docs/latest/commands/pttl/) · [Redis · SET](https://redis.io/docs/latest/commands/set/) · [Redis · GET](https://redis.io/docs/latest/commands/get/)

## 4. 결제 재시도와 멱등성 키

![첫 승인 결과를 저장한 뒤 응답이 유실돼도 같은 키로 재시도하면 추가 승인 없이 저장한 결과를 돌려준다.](image/25.png)

친구에게 5,000원짜리 선물을 보냈다. 결제사는 승인을 완료했지만 구매자에게 응답이 도착하기 전에 연결이 끊겼다. 앱에서 시간이 초과됐다는 사실만으로 승인 결과를 알 수 없다.

### 결제 의도가 생길 때 키를 한 번 만든다

앱은 구매를 시작할 때 고유한 멱등성 키를 생성해 주문과 함께 보관한다. 같은 주문의 결과를 확인하기 위한 재시도에는 같은 키를 사용하고, 사용자가 선물을 하나 더 구매하려는 경우에는 새 키를 만든다.

```http
POST /v1/gift-orders HTTP/1.1
Host: chat.example
Content-Type: application/json
Idempotency-Key: 69d5b218-0f17-4d24-9c71-37fe06ac6621

{"recipientId":"minji","productId":"coffee","quantity":1}
```

서버는 인증된 구매자, 작업 종류, 멱등성 키를 묶어 처리 기록을 찾는다. 수신자와 상품, 수량 등 주문 의도를 비교할 수 있게 저장하고 실제 결제 금액은 서버에서 확정한다.

| 같은 키가 다시 들어온 시점 | 이 API의 응답 정책                                          |
|----------------------------|-------------------------------------------------------------|
| 주문이 완료됐다.           | 기존 주문 ID와 승인 결과를 돌려준다.                        |
| 외부 승인을 기다리고 있다. | 진행 중 상태와 결과를 확인할 조회 주소를 반환한다.          |
| 수신자나 상품이 달라졌다.  | `409 Conflict`로 거절하고 기존 주문은 유지한다.             |
| 결제사 응답이 유실됐다.    | 승인 여부를 먼저 조회하고 확인 전까지 추가 승인을 보류한다. |

### 내부 주문과 외부 승인을 연결한다

DB에서 주문을 한 건만 만들어도 결제사에 서로 다른 승인 요청을 보내면 중복 결제가 가능하다. 외부 결제 요청에도 같은 주문에 종속된 고정 키를 사용하고 결제사가 보관하는 키의 수명과 결과 재사용 조건을 확인한다.

예를 들어 Stripe API v1은 실행을 시작한 요청의 상태 코드와 본문을 저장해 같은 키의 재시도에 반환하며 `500` 응답도 포함할 수 있다. 키가 제거된 뒤에는 새 요청으로 처리될 수 있으므로 장기적인 중복
검증에는 주문과 결제사 거래 기록도 남긴다.

주문을 만들 때 입력한 키를 K1이라고 줄여 쓰자. 앱이 통신 오류 후 장바구니를 다시 열었을 때 세 경우를 구분한다.

| 구매자의 행동                                    | 사용할 키 | 서버의 기대 동작                       |
|--------------------------------------------------|-----------|----------------------------------------|
| 동일한 커피 한 잔 주문의 결과 확인               | K1        | 기존 주문 상태를 읽는다.               |
| 수량만 두 잔으로 바꿔 이전 요청을 재전송         | K1        | 내용 불일치로 409를 반환한다.          |
| 앞선 주문의 승인을 확인한 뒤 한 잔을 추가로 선물 | 새 키 K2  | 구매자가 의도한 두 번째 주문을 만든다. |

두 번째 구매까지 막지 않으려면 수신자·상품·수량의 조합만 중복 키로 쓰지 않는다. 주문 의도마다 발급한 키를 앱의 발신 기록에 보관하고 재시작 뒤에도 같은 주문에 재사용한다.

> [!NOTE]
> **공식
문서** [Stripe · 멱등성 키](https://docs.stripe.com/api/idempotent_requests) · [RFC 9110 · HTTP 의미론](https://www.rfc-editor.org/rfc/rfc9110.html) · [AWS · 멱등성 있는 재시도](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/)

## 5. 동시에 도착한 같은 요청의 처리권을 결정한다

![0밀리초에 처음 등록한 요청만 외부 승인을 시작하고 10밀리초 뒤 도착한 중복 요청에는 진행 상태를 반환한다.](image/26.png)

첫 요청이 결제사 응답을 기다리는 동안 10 ms 뒤에 같은 키가 다른 서버에 도착했다. 두 서버가 완료 기록만 조회하면 양쪽 모두 처리 이력이 없다고 판단할 수 있다. 결제를 시작하기 전에 어느 요청이 실행을
맡을지 결정해야 한다.

### 유일성 제약으로 최초 요청을 구분한다

PostgreSQL 18에서 `gift_payment`에 `buyer_id`, `request_key` 두 열의 복합 기본 키를 둔다. 선물 결제 전용 테이블이므로 작업 종류는 테이블로 구분한다. `order_id`
는 주문별 고유 식별자이고 `payload`는 비교에 필요한 주문 내용이다.

```sql
CREATE TABLE gift_payment
(
    buyer_id    text  NOT NULL,
    request_key uuid  NOT NULL,
    order_id    text  NOT NULL UNIQUE,
    payload     jsonb NOT NULL,
    state       text  NOT NULL,
    PRIMARY KEY (buyer_id, request_key)
);
```

4절의 키와 본문을 그대로 사용한다. 구매자 `hyunwoo`가 보낸 첫 요청은 `order-41`, 두 번째 요청은 `order-42`를 후보 번호로 준비했다고 하자.

```sql
INSERT INTO gift_payment (buyer_id, request_key, order_id, payload, state)
VALUES (:buyer_id, :request_key, :order_id, :payload, 'PROCESSING')
ON CONFLICT (buyer_id, request_key) DO NOTHING
RETURNING order_id;
```

1. 행이 반환된 요청은 처리 기록을 커밋한 뒤 외부 승인을 시작한다. 커밋이 실패했다면 승인을 시작하지 않는다.
2. 충돌한 요청은 반환 행이 없다. 기존 행을 별도 조회해 입력이 같은지 확인하고 저장된 상태에 맞춰 응답한다.
3. 승인이 끝나면 최초 요청이 주문 ID와 기존 상태를 조건으로 결과를 갱신한다. 성공한 주문은 뒤늦게 도착한 실패 응답으로 덮어쓰지 않는다.

`READ COMMITTED`에서는 같은 키를 삽입한 상대 트랜잭션의 결과를 기다릴 수 있다. 충돌로 삽입을 건너뛰었어도 그 문장의 스냅샷에는 상대 행이 보이지 않을 수 있다. 이어지는 별도 조회는 새 스냅샷을
사용한다.

첫 요청이 삽입한 뒤 커밋을 잠시 미룬다. 두 번째 요청이 대기하는 상태에서 첫 요청을 커밋하면 두 번째 요청은 `order-42`를 버리고 기존 `order-41`을 읽는다. 반대로 첫 요청을 롤백하면 두 번째
요청이 `order-42`로 진행할 수 있다.

승인 결과를 확인한 경로에서만 아래 갱신을 실행한다. 같은 승인 통지를 두 번 받으면 반환 행 수가 1, 0 순으로 나와야 한다.

```sql
UPDATE gift_payment
SET state = 'APPROVED'
WHERE order_id = 'order-41'
  AND state = 'PROCESSING' RETURNING order_id;
```

### 진행 중 상태로 멈춘 주문을 복구한다

처리 기록을 커밋한 직후와 결제사 승인 직후에 서버를 각각 종료해 본다. 둘 다 내부에는 `PROCESSING`만 남을 수 있다. 복구 작업은 외부 거래 식별자로 먼저 상태를 확인하고 승인된 건은 결과만 복원한다.
승인 여부가 불명확하면 기한이 지났다는 이유로 새 키를 발급하지 않는다.

> [!NOTE]
> **공식
문서** [PostgreSQL 18 · INSERT](https://www.postgresql.org/docs/18/sql-insert.html) · [PostgreSQL 18 · 트랜잭션 격리](https://www.postgresql.org/docs/18/transaction-iso.html) · [Stripe · 멱등성 키](https://docs.stripe.com/api/idempotent_requests) · [PostgreSQL 18 · 제약 조건](https://www.postgresql.org/docs/18/ddl-constraints.html) · [PostgreSQL 18 · UPDATE](https://www.postgresql.org/docs/18/sql-update.html)

## 6. 마지막 재고 한 개를 지키는 동시성 제어

![같은 재고 버전 7을 읽은 두 구매자 중 먼저 조건을 만족한 요청만 수량을 줄이고 다른 요청은 재고를 다시 확인한다.](image/27.png)

서로 다른 1,000명이 한정 판매 상품 한 개를 주문했다. 각 요청은 고유한 멱등성 키가 있으므로 중복 제거를 통과한다. 이때 지켜야 하는 조건은 상품별로 판매 가능한 수량을 넘겨 예약하지 않는 것이다.

### 비관적 잠금과 낙관적 갱신

여러 조건을 차례로 확인해야 한다면 트랜잭션에서 `SELECT ... FOR UPDATE`로 상품 행을 잠그고 재고를 확인한다. 예약 기록과 수량 변경을 같은 트랜잭션에서 커밋한다. 대기 중인 다른 구매자가 많을 때
결제사 응답까지 기다리면 잠금이 길어지므로 외부 승인은 예약을 확정한 뒤 시작한다.

낙관적 방식은 먼저 읽은 버전이 유지되는 경우에만 수량을 변경한다. 다음 쿼리는 상품 ID가 기본 키이며 수량과 버전이 모두 정수라고 가정한다.

```sql
CREATE TABLE inventory
(
    product_id text PRIMARY KEY,
    remaining  integer NOT NULL CHECK (remaining >= 0),
    version    bigint  NOT NULL
);
CREATE TABLE gift_reservation
(
    order_id   text PRIMARY KEY,
    product_id text NOT NULL REFERENCES inventory (product_id),
    state      text NOT NULL
);
INSERT INTO inventory
VALUES ('coffee', 1, 7);
```

아래 갱신에 상품 ID `coffee`와 버전 7을 바인딩한다. 트랜잭션 안에서 성공한 요청만 `gift_reservation`에 `('order-41', 'coffee', 'RESERVED')`를 추가하고
커밋한다. 예약 기록 삽입이 실패하면 차감까지 롤백한다.

```sql
UPDATE inventory
SET remaining = remaining - 1, version = version + 1
WHERE product_id = :product_id
  AND remaining > 0
  AND version = :observed_version
RETURNING remaining, version;
```

재고 1개, 버전 7을 함께 읽었다면 먼저 커밋한 요청이 재고를 0으로, 버전을 8로 바꾼다. PostgreSQL의 `READ COMMITTED`에서 뒤따른 갱신은 변경된 행에 조건을 다시 적용한다. 반환 행이
없으면 품절과 버전 변경을 구분한다. 재고가 0이면 재시도를 끝낸다.

수량만 검사하면 되는 단순 예약이라면 버전 비교 없이 `remaining > 0`을 조건으로 한 번에 차감할 수 있다. 이 경우에도 수량 차감과 주문별 예약 기록은 함께 확정해야 한다.

### Redis 분산 잠금을 추가하는 경우

여러 서버의 경합을 줄이려고 `SET key token NX PX 3000`으로 3초간 작업권을 얻었다고 하자. 첫 서버가 4초간 멈추면 다른 서버가 이미 잠금을 획득했을 수 있다. 잠금 해제는 소유 토큰 비교와
삭제를 원자적으로 실행한다. 그래도 이전 작업자의 늦은 쓰기는 남으므로 DB에서도 재고 조건을 확인한다.

결제를 취소할 때도 예약 상태가 처음으로 취소된 경우에만 재고를 복원한다. 같은 취소 알림이 두 번 도착하는 상황까지 시험해야 판매 가능 수량이 늘어나는 오류를 찾을 수 있다.

### 취소가 중복으로 도착할 때

```sql
WITH cancelled AS (
UPDATE gift_reservation
SET state = 'CANCELLED'
WHERE order_id = 'order-41'
  AND state = 'RESERVED' RETURNING product_id
)
UPDATE inventory AS i
SET remaining = remaining + 1,
    version   = version + 1 FROM cancelled AS c
WHERE i.product_id = c.product_id
    RETURNING i.remaining
    , i.version;
```

예약 직후의 값이 `(0, 8)`이면 첫 취소는 `(1, 9)`를 반환한다. 두 번째 취소에서는 예약 상태가 이미 `CANCELLED`이므로 재고도 버전도 바뀌지 않는다. 다음 구매자는 최신 버전 9로 새 예약을
시도해야 한다.

> [!NOTE]
> **공식
문서** [PostgreSQL 18 · 행 잠금](https://www.postgresql.org/docs/18/explicit-locking.html) · [PostgreSQL 18 · UPDATE](https://www.postgresql.org/docs/18/sql-update.html) · [PostgreSQL 18 · 트랜잭션 격리](https://www.postgresql.org/docs/18/transaction-iso.html) · [Redis · 분산 잠금](https://redis.io/docs/latest/develop/clients/patterns/distributed-locks/) · [PostgreSQL 18 · 데이터 변경 CTE](https://www.postgresql.org/docs/18/queries-with.html) · [PostgreSQL 18 · 트랜잭션](https://www.postgresql.org/docs/18/tutorial-transactions.html) · [PostgreSQL 18 · 제약 조건](https://www.postgresql.org/docs/18/ddl-constraints.html)
