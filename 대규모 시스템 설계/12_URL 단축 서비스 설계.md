# URL 단축 서비스 설계

행사 안내문에 인쇄한 `https://go.example/K7m2`를 하루 동안 10만 명이 연다고 하자. 운영자는 행사장을 옮겨도 같은 코드를 쓰고 싶다. 링크를 만들 때는 코드 하나를 확정하면 되지만, 방문할
때마다 현재 유효한 목적지로 안내해야 한다. [RFC 9110 · 리다이렉트](https://www.rfc-editor.org/rfc/rfc9110.html)

![생성 API가 단축 코드와 원래 URL을 원본 DB에 저장한다. 리다이렉트 API는 조회 캐시나 원본 데이터를 사용해 목적지를 반환하고 클릭 통계는 응답 경로 밖으로 보낸다.](image/12_url_shortener_architecture.png)

그림의
근거 · [RFC 9110 HTTP Semantics](https://www.rfc-editor.org/rfc/rfc9110.html) · [PostgreSQL 18 Constraints](https://www.postgresql.org/docs/18/ddl-constraints.html) · [Microsoft Cache-Aside](https://learn.microsoft.com/en-us/azure/architecture/patterns/cache-aside) · [RFC 9111 HTTP Caching](https://www.rfc-editor.org/rfc/rfc9111.html)

## 1. 코드 충돌과 생성 요청 재전송을 구별한다

생성 API는 `POST /links`로 소유자, 요청 키, 목적지와 만료 시각을 받는다. 목적지는 이 예에서 HTTP 또는 HTTPS로 제한한다. 숫자와 영문 대소문자로 구성된 62개 문자(Base62) 중에서
무작위로 네 글자를 뽑으면 가능한 코드는 `62⁴ = 14,776,336`개다. 코드 길이는 예시를 위해 짧게 잡았다. A와 a를 서로 다른 코드로 취급한다.

PostgreSQL 18에 다음 두 고유 제약을 두고 키에 쓰는 열은 모두 `NOT NULL`로
만든다. [PostgreSQL 18 · 고유 제약](https://www.postgresql.org/docs/18/ddl-constraints.html)

| 고유 제약                       | 막으려는 문제                                           | 충돌했을 때                            |
|---------------------------------|---------------------------------------------------------|----------------------------------------|
| `UNIQUE(code)`                  | 서로 다른 링크가 같은 짧은 주소를 갖는다.               | 별개 생성 요청이면 다른 후보를 뽑는다. |
| `UNIQUE(owner_id, request_key)` | 생성 응답을 잃은 사용자가 재시도해 링크가 두 개 생긴다. | 이미 저장한 최초 요청과 비교한다.      |

소유자 A의 요청 R8로 K7m2를 저장한 직후 응답이 끊겼다. A가 R8을 다시 보내면 같은 입력일 때 K7m2를 돌려준다. 다른 목적지를 담아 R8을 재사용하면 거절한다. 소유자 B가 우연히 K7m2를 뽑았다면
B에게는 새 코드를 배정한다. 두 요청이 동시에 도착해도 DB의 제약을 통과해 커밋한 행을 기준으로
판단한다. [AWS · 동일한 요청의 의미](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/) · [PostgreSQL 18 · 고유 제약](https://www.postgresql.org/docs/18/ddl-constraints.html)

## 2. 브라우저와 서비스 내부 캐시는 따로 동작한다

브라우저가 `GET /K7m2`를 보내면 서비스는 유효한 링크에 다음과 같이 답한다. 브라우저가 `Location`을 따라가면 그때 행사 사이트로 새 요청이 나간다. 목적지가 바뀔 수 있어 임시 이동인 302를
쓴다. 목적지가 영구히 바뀌었다는 뜻의 301은 향후 요청도 새 주소로 보내도 되는 경우에만
검토한다. [RFC 9110 §§15.4.2–3](https://www.rfc-editor.org/rfc/rfc9110.html)

```http
HTTP/1.1 302 Found
Location: https://event.example/hall-a
Cache-Control: no-store
```

`no-store`는 HTTP 캐시가 이 응답을 저장해 다음 방문에 재사용하지 않도록 한다. 하지만 링크 서비스가 DB 조회를 줄이려고 따로 보관한 `K7m2 → hall-a` 값까지 지워 주지는
않는다. [RFC 9111 §5.2.2.5](https://www.rfc-editor.org/rfc/rfc9111.html)

오후 2시에 운영자가 행사장을 B관으로 바꾼다. DB를 먼저 변경하고 K7m2의 내부 캐시를 지운 뒤 다음 조회에서 B관으로 채운다. 삭제 알림이 유실되면 기존 항목의 남은 수명 동안 A관으로 안내할 수 있다. 변경
직전에 A관을 읽은 요청이 캐시 삭제 뒤 그 값을 다시 채우는 경우도
시험한다. [Microsoft · Cache-Aside의 일관성 한계](https://learn.microsoft.com/en-us/azure/architecture/patterns/cache-aside)

## 3. 만료 시각 직전과 직후를 비교한다

오후 6시에 만료되는 링크를 5시 59분 55초에 내부 캐시에 넣는다. 기본 TTL이 60초여도 남은 5초로 제한한다. 조회할 때도 저장한 만료 시각을 확인한다. 이 예에서는 5시 59분 59초에는 B관 주소를
반환하고, 6시 정각부터는 `Location`을 보내지 않는다. 예정에 없던 즉시 폐기까지 보장해야 하는 링크라면 원본의 활성 상태를 매번 확인하는 비용을
감수한다. [Microsoft · 만료와 데이터 최신성](https://learn.microsoft.com/en-us/azure/architecture/patterns/cache-aside)

한 코드로 초당 1,000건의 요청을 보낼 때 HTTP 응답은 캐시하지 않으므로 내부 캐시 적중 수와 DB 조회 수를 따로 센다. 클릭 통계는 큐로 보내 집계가 끝날 때까지 브라우저를 기다리게 하지 않는다. 여기서
센 클릭은 단축 주소로 들어온 요청이다. 방문자가 행사 페이지를 끝까지 열었는지는 행사 사이트의 기록과 대조해야
한다. [Microsoft · 큐로 처리 속도 분리](https://learn.microsoft.com/en-us/azure/architecture/patterns/queue-based-load-leveling)

> [!NOTE]
> **공식
문서** [RFC 9110 HTTP Semantics](https://www.rfc-editor.org/rfc/rfc9110.html) · [RFC 9111 HTTP Caching](https://www.rfc-editor.org/rfc/rfc9111.html) · [Microsoft Cache-Aside](https://learn.microsoft.com/en-us/azure/architecture/patterns/cache-aside) · [PostgreSQL 18 Constraints](https://www.postgresql.org/docs/18/ddl-constraints.html) · [AWS Idempotent APIs](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/) · [Microsoft Queue-Based Load Leveling](https://learn.microsoft.com/en-us/azure/architecture/patterns/queue-based-load-leveling) · [Google SRE · Monitoring Distributed Systems](https://sre.google/sre-book/monitoring-distributed-systems/)
