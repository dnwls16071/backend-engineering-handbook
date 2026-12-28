# Docker Compose와 NGINX를 활용한 채팅 서비스 배포

두 브라우저를 모두 프록시에 연결해 메시지가 오갔다고 하자. 두 연결이 우연히 같은 서버에 붙었다면 서버 간 전달은 아직 검증하지 못했다. 먼저 각 앱에 직접 연결해 발신 서버와 수신 서버를 고정하고, 이후 프록시를
거쳐 연결 전환과 재접속을 확인한다.

![Nginx에서 WebSocket 업그레이드, HTTP 프록시, 연결 상태 경로를 처리한다. 연결은 두 Spring Boot 업스트림으로 분산된다.](image/08_nginx_http_ws_routing.png)

## 1. Compose에서 같은 애플리케이션을 두 번 실행한다

같은 Spring Boot 실행 JAR로 빌드한 이미지를 `app-a`와 `app-b`가 공유한다. 로그에 노드 ID를 남겨 어떤 인스턴스가 메시지를 저장하고 어느 인스턴스에서 소켓을 찾았는지 추적한다. 두 앱은
같은 DB와 같은 Redis 채널을 사용한다.

| 루프백 주소       | 컨테이너 안의 대상 예시 | 시험할 내용                                      |
|-------------------|-------------------------|--------------------------------------------------|
| `127.0.0.1:18085` | `app-a:8080`            | 민지의 송신을 A에서 처리한다.                    |
| `127.0.0.1:18086` | `app-b:8080`            | 준호의 수신을 B에서 처리한다.                    |
| `127.0.0.1:18087` | `nginx:80`              | 프록시가 HTTP와 WebSocket을 전달하는지 확인한다. |

다음은 이미지 빌드와 DB 접속 설정을 생략한 Compose 예시다. 앱이 환경 변수 `NODE_ID`를 읽어 로그에 표시한다고 가정한다. `postgres`와 `redis`에는 각각 상태 검사를 별도로 정의한다.

```yaml
services:
  app-a:
    image: chat:local
    ports: ["127.0.0.1:18085:8080"]
    environment:
      NODE_ID: A
    depends_on:
      postgres: {condition: service_healthy}
      redis: {condition: service_healthy}
  app-b:
    image: chat:local
    ports: ["127.0.0.1:18086:8080"]
    environment:
      NODE_ID: B
    depends_on:
      postgres: {condition: service_healthy}
      redis: {condition: service_healthy}
```

컨테이너 안에서 `localhost`는 해당 컨테이너 자신을 가리킨다. 따라서 NGINX에서 A로 연결할 때는 호스트용 `localhost:18085` 대신 Compose 네트워크의 `app-a:8080`을
사용한다. DB와 Redis가 준비된 뒤에도 두 앱이 모두 구독을 끝냈는지는 별도로 확인한다.

> [!NOTE]
> **공식
문서** [Docker Docs · Control startup and shutdown order in Compose](https://docs.docker.com/compose/how-tos/startup-order/) · [Docker Compose · 네트워크](https://docs.docker.com/compose/how-tos/networking/) · [Docker Compose · 서비스 설정](https://docs.docker.com/reference/compose-file/services/) · [Spring Boot 3.5 · 실행 JAR](https://docs.spring.io/spring-boot/3.5/maven-plugin/packaging.html)

## 2. WebSocket 업그레이드를 프록시에서 전달한다

### HTTP 요청은 성공하는데 소켓만 열리지 않는다면

일반 HTTP 요청이 성공해도 업그레이드에 필요한 헤더가 빠지면 WebSocket 전환이 실패할 수 있다. 다음은 NGINX의 `http` 블록에 넣을 설정 예시다. 상태 경로는 로컬 실습처럼 외부에 공개되지 않는
환경을 전제로 한다.

```nginx
map $http_upgrade $connection_upgrade {
    default upgrade;
    ''      close;
}

upstream chat_nodes {
    least_conn;
    server app-a:8080;
    server app-b:8080;
}

server {
    listen 80;

    location /ws/ {
        proxy_pass http://chat_nodes;
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection $connection_upgrade;
        proxy_read_timeout 65s;
    }

    location = /nginx-status {
        stub_status;
    }

    location / {
        proxy_pass http://chat_nodes;
    }
}
```

`least_conn`은 같은 가중치에서 활성 연결 수가 적은 서버를 우선한다. A에 20개, B에 12개가 연결된 상태라면 새 연결은 B가 우선이다. A의 기존 소켓을 B로 옮기지 않는다. A가 종료되면 해당
클라이언트가 재연결하고 마지막 연속 순번 이후를 복구해야 한다.

### 65초는 어디서부터 세는가?

`proxy_read_timeout 65s`는 NGINX가 업스트림에서 데이터를 연이어 읽는 사이의 제한이다. 20:00:00에 앱에서 마지막 데이터를 받고 이후 아무것도 읽지 못한다면 약 20:01:05에 연결이
끊길 수 있다. 서버가 30초마다 Ping을 보내면 정상 상태에서 그 간격 안에 업스트림 데이터가 도착한다. 클라이언트가 데이터를 보냈다는 사실만으로 서버에서 프록시로 흐르는 트래픽을 확인할 수는 없다.

> [!NOTE]
> **공식
문서** [Nginx · WebSocket proxying](https://nginx.org/en/docs/http/websocket.html) · [NGINX · 업스트림과 least_conn](https://nginx.org/en/docs/http/ngx_http_upstream_module.html) · [Nginx · proxy_read_timeout](https://nginx.org/en/docs/http/ngx_http_proxy_module.html#proxy_read_timeout) · [RFC 6455 · Ping과 Pong](https://www.rfc-editor.org/rfc/rfc6455.html#section-5.5.2)

## 3. 프록시 상태와 채팅 전달 지표를 함께 본다

다음 세 관측을 함께 기록한다. `stub_status`의 `Active connections`에는 상태 조회를 포함한 다른 HTTP 연결도 섞이므로 채팅방 참가자 수와 직접 일치하지 않는다.

| 관측 지점         | 확인할 값                                    | 실패할 때 확인할 곳                   |
|-------------------|----------------------------------------------|---------------------------------------|
| NGINX             | 업그레이드 `101`, 누적 요청과 활성 연결 변화 | 경로, 업스트림 주소, 업그레이드 헤더  |
| 앱 A와 B          | `ready`, 같은 방의 등록 세션, 송신 ACK       | 방 권한, 연결 등록, 저장 트랜잭션     |
| Redis와 수신 화면 | 채널 구독자 수, B에서 수신한 순번            | 구독 복구 여부, 방 ID 필터, 느린 소켓 |

먼저 18085에서 민지로, 18086에서 준호로 같은 방에 연결한다. 양쪽의 `ready`를 확인한 뒤 A에서 보낸 순번과 B에서 받은 순번을 비교한다. 이어서 18087로 다시 연결하고 한 브라우저만 잠시
끊는다. 다른 브라우저에서 세 건을 더 보낸 뒤 재접속한 화면에 세 순번이 빠짐없이 한 번씩 표시되는지 검사한다.

> [!NOTE]
> **공식
문서** [Nginx · ngx_http_stub_status_module](https://nginx.org/en/docs/http/ngx_http_stub_status_module.html) · [Grafana k6 · WebSockets](https://grafana.com/docs/k6/latest/using-k6/protocols/websockets/) · [Grafana k6 · Built-in metrics](https://grafana.com/docs/k6/latest/using-k6/metrics/reference/) · [Redis · PUBSUB NUMSUB](https://redis.io/docs/latest/commands/pubsub-numsub/)
