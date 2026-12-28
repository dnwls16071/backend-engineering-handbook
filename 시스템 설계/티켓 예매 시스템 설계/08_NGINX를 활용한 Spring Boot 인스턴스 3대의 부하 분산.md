# NGINX를 활용한 Spring Boot 인스턴스 3대의 부하 분산

민지가 선점 요청을 보낸 직후 API 1이 종료됐다. 새 요청은 API 2로 전달된다. API 2가 이전 요청의 성공 여부를 알 수 없다면 고객은 결제 화면으로 넘어갈 수도, 마음 놓고 다시 좌석을 고를 수도 없다.
세 인스턴스가 어떤 값을 공유해야 이 상황을 복구할 수 있을까?

![Nginx가 조회·선점 한도를 적용하고 허용된 요청을 Spring Boot 세 인스턴스에 분산한다. 각 인스턴스는 좌석과 결제 상태를 같은 PostgreSQL에서 읽고 쓴다.](image/08_nginx_load_balancing_and_shared_ticket_state.png)

## 1. 인스턴스를 늘려도 요청 상태를 이어간다

NGINX의 기본 라운드 로빈으로 요청을 분산한다. 아래는 요청별로 서로 다른 서버가 선택된 한 가지 예다. 특정 사용자가 반드시 이 순서로 배정된다는 보장은 없다.

| 요청                   | 처리한 인스턴스 | 공유 DB에서 확인할 값                                |
|------------------------|-----------------|------------------------------------------------------|
| K1로 A01 선점          | API 1           | 사용자·작업·K1에 E1, A01, H1과 기한을 저장한 뒤 커밋 |
| 응답 유실 후 K1 재전송 | API 2           | 원래 입력과 비교하고 기존 H1 반환                    |
| H1에 대해 K2로 결제    | API 3           | 인증 사용자와 H1 소유자가 일치하는지 검사 후 P1 저장 |
| P1 조회                | API 2           | P1의 처리 상태와 확정 주문 ID 확인                   |

세 인스턴스가 동일한 인증 정보를 같은 구매자로 해석해야 한다. API 1의 메모리에만 사용자 세션이나 K1 처리 결과를 보관하면 API 2에서 재전송을 식별할 수 없다. 원래 요청이 커밋되기 전이라면 요청 키의
고유 제약으로 결과를 조정하고 독립 선점을 만들지 않는다.

> [!NOTE]
> **공식
문서** [Nginx · Load Balancing](https://nginx.org/en/docs/http/load_balancing.html) · [AWS · Making Retries Safe](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/) · [PostgreSQL 18 · Transactions](https://www.postgresql.org/docs/18/tutorial-transactions.html)

## 2. 엣지 제한과 업무별 재시도를 정한다

### 좌석 조회가 선점 한도를 소모하지 않도록 분리한다

다음은 `http` 블록 안에 들어가는 예시다. 테스트에서는 클라이언트 IP마다 조회 초당 20회, 선점 초당 2회를 기준으로 둔다. 실제 서비스에서 여러 사용자가 같은 IP를 공유한다면 사용자별 입장 정책도 별도로
필요하다.

```nginx
upstream ticket_api {
    server api1:8080;
    server api2:8080;
    server api3:8080;
}

limit_req_zone $binary_remote_addr zone=seat_reads:10m rate=20r/s;
limit_req_zone $binary_remote_addr zone=seat_holds:10m rate=2r/s;

server {
    listen 8080;
    limit_req_status 429;
    location ~ ^/events/[^/]+/seats$ {
        limit_req zone=seat_reads burst=10 nodelay;
        proxy_pass http://ticket_api;
    }
    location ~ ^/events/[^/]+/holds$ {
        limit_req zone=seat_holds burst=1 nodelay;
        proxy_pass http://ticket_api;
    }
    location / {
        proxy_pass http://ticket_api;
    }
}
```

한동안 요청하지 않은 IP에서 선점 요청 세 건을 거의 동시에 보내 보자. 첫 요청과 초과 여유 한 건은 지연 없이 통과할 수 있고 여유가 회복되기 전 세 번째 요청은 `429`를 받는다. 그 직후의 조회 요청은
별도 영역에서 판정한다.

통과한 두 건도 입장권이 없으면 애플리케이션에서 `403`을 받을 수 있다. 이 경우 선점 응답이 `403, 403, 429`이고 조회는 `200`인 이유가 설명된다. `429`는 요청 속도, `403`은 입장
자격, `409`는 좌석이나 요청 키의 충돌을 조사한다.

> [!NOTE]
> **공식
문서** [Nginx · limit_req](https://nginx.org/en/docs/http/ngx_http_limit_req_module.html) · [Nginx · Load Balancing](https://nginx.org/en/docs/http/load_balancing.html) · [NGINX · 프록시 재시도](https://nginx.org/en/docs/http/ngx_http_proxy_module.html) · [RFC 6585 · 429](https://www.rfc-editor.org/rfc/rfc6585.html)

## 3. 두 대가 남은 상태에서도 측정한다

1. 세 대에 같은 조건의 조회 부하를 보내고 처리한 서버 주소, 응답 코드, 요청 지연을 기록한다. 초당 600건을 고르게 나누면 한 대당 약 200건이다.
2. 한 대를 중지하고 같은 부하를 유지한다. 살아 있는 두 대에 모두 전달되면 한 대당 약 300건으로 50% 늘어난다. 장애 직후 실패한 요청도 별도로 센다.
3. 선점 커밋 직후 응답이 끊기도록 재현한다. 클라이언트가 같은 K1로 재전송했을 때 H1과 원래 기한을 받는지 확인한다. 프록시에서 모든 쓰기를 무조건 재전송하는 방식은 피한다.
4. 앱의 CPU는 여유가 있지만 A01의 잠금 대기가 늘어난다면 서버를 복원해도 한 좌석의 쓰기는 계속 순서대로 처리된다. 서로 다른 좌석으로 시험을 반복해 병목을 분리한다.

> [!NOTE]
> **공식
문서** [Nginx · Load Balancing](https://nginx.org/en/docs/http/load_balancing.html) · [NGINX · 프록시 재시도](https://nginx.org/en/docs/http/ngx_http_proxy_module.html) · [Google SRE · Monitoring Distributed Systems](https://sre.google/sre-book/monitoring-distributed-systems/) · [AWS · Making Retries Safe](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/)
