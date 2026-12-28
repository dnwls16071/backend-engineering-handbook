# WebSocket 연결 전환과 프레임 및 세션 처리

준호의 노트북에서 WebSocket 연결 성공 로그가 찍혔다. 그런데 연결 직후 전송한 첫 메시지만 실패한다. HTTP에서 WebSocket으로 전환한 시점, 서버가 채팅방 등록을 마친 시점, 메시지가 저장된 시점을
구분하면 어디에서 실패했는지 좁힐 수 있다.

![핸드셰이크에서 방 접근을 확인하고, 허용하면 업그레이드·세션 등록·ready를 거쳐 실시간 프레임을 교환한다.](image/06_websocket_lifecycle.png)

## 1. HTTP의 요청·응답과 지속 연결을 조합한다

사용자 생성, 방 생성, 과거 이력 조회는 HTTP로 요청하고 결과를 받는다. 방을 열어 둔 동안에는 상대가 새 메시지를 보낼 때마다 서버가 먼저 알려 줄 수 있도록 WebSocket 연결을 유지한다.

### HTTP/1.1에서 연결을 전환하는 과정

아래는 로컬에서 사용자 8이 42번 방을 여는 요청의 예시다. 실제 WebSocket 클라이언트는 연결할 때마다 새 키를 만든다.

```http
GET /ws/chat/42?userId=8 HTTP/1.1
Host: localhost:18087
Upgrade: websocket
Connection: Upgrade
Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==
Sec-WebSocket-Version: 13
```

서버가 요청과 접근 권한을 확인한 뒤 다음과 같이 전환을 수락한다.

```http
HTTP/1.1 101 Switching Protocols
Upgrade: websocket
Connection: Upgrade
Sec-WebSocket-Accept: s3pPLMBiTxaQ9kYGzzhZRbK+xOo=
```

### 텍스트 메시지 한 건이 프레임 두 개로 나뉜다면

| 순서 | FIN | opcode | 의미                                              |
|------|----:|--------|---------------------------------------------------|
| 1    |   0 | `0x1`  | 텍스트 메시지가 시작됐고 뒤에 내용이 더 온다.     |
| 2    |   1 | `0x9`  | 중간에 Ping이 들어왔다. 제어 프레임으로 처리한다. |
| 3    |   1 | `0x0`  | 앞선 텍스트의 마지막 조각이다.                    |

클라이언트가 서버로 보내는 프레임에는 마스킹이 적용된다. 각 프레임의 길이는 해당 조각의 페이로드 길이다. 예를 들어 JSON 한 건이 두 조각으로 나뉘었다면 첫 조각만 파싱해 잘못된 JSON이라고 처리해서는 안
된다. 여기서는 프레임 처리를 WebSocket 구현에 맡기고 애플리케이션 핸들러는 완성된 텍스트 메시지를 해석한다.

> [!NOTE]
> **공식
문서** [RFC 6455 · Opening Handshake and Data Framing](https://www.rfc-editor.org/rfc/rfc6455.html#section-4) · [RFC 6455 · Data Framing](https://www.rfc-editor.org/rfc/rfc6455.html#section-5) · [RFC 6455 · Ping과 Pong](https://www.rfc-editor.org/rfc/rfc6455.html#section-5.5.2)

## 2. 핸드셰이크와 연결 핸들러의 책임을 나눈다

| 시점          | 서버가 확인하거나 기록하는 값                          | 클라이언트가 할 수 있는 일                                   |
|---------------|--------------------------------------------------------|--------------------------------------------------------------|
| 업그레이드 전 | 경로의 42, 실습 사용자 8, 방 멤버십                    | 입력 형식이 잘못되면 HTTP 400, 권한이 없으면 403을 확인한다. |
| `101` 직후    | 연결을 처리할 노드와 소켓 ID가 결정된다.               | 채팅방의 `ready`를 기다린다.                                 |
| `ready` 수신  | 서버 B에 `42 → B2` 등록이 완료됐다.                    | 실시간 이벤트를 임시 보관하고 끊긴 구간의 이력을 조회한다.   |
| `send` 처리   | 세션에서 꺼낸 사용자와 방, 요청 UUID, 본문을 검증한다. | `ack`로 저장 여부를 확인하거나 `error`의 이유를 확인한다.    |
| 종료          | B2만 등록 목록에서 제거한다.                           | 미확인 요청 ID와 마지막 연속 순번을 보존한다.                |

`101`은 프로토콜 전환 성공이고 `ready`는 이 서비스의 준비 신호다. 전환이 끝난 뒤 같은 소켓으로 보낸 `send`의 입력 오류는 새 HTTP 응답을 보낼 수 없으므로 애플리케이션의 오류 메시지로 알린다.

쿼리의 `userId`와 HTTP의 `X-Chat-User`는 루프백 실습에서 사용자를 바꿔 가며 시험하기 위한 값이다. 운영 서비스에서는 인증된 HTTP 요청의 `Principal`에서 사용자 ID를 얻고 방
멤버십을 검사한다. 발신자 ID를 JSON에 추가한다고 다른 사람의 계정으로 보낼 수 있어서는 안 된다.

> [!NOTE]
> **공식
문서** [Spring Framework 6.2 · HandshakeInterceptor](https://docs.spring.io/spring-framework/docs/6.2.x/javadoc-api/org/springframework/web/socket/server/HandshakeInterceptor.html) · [Spring Framework 6.2 · TextWebSocketHandler](https://docs.spring.io/spring-framework/docs/6.2.x/javadoc-api/org/springframework/web/socket/handler/TextWebSocketHandler.html) · [Spring Security · WebSocket Authentication](https://docs.spring.io/spring-security/reference/6.5/servlet/integrations/websocket.html) · [Spring Framework 6.2 · WebSocketSession](https://docs.spring.io/spring-framework/docs/6.2.x/javadoc-api/org/springframework/web/socket/WebSocketSession.html)

## 3. Raw WebSocket과 STOMP의 추상화 수준을 비교한다

이 예제에서는 `/ws/chat/42`로 연결하면 수신할 방이 정해진다. 서버가 직접 `type=send`를 읽고 구독 중인 세션을 찾아 `message`를 보낸다. 방 하나를 보여 주는 화면에서는 이 규칙만으로
전달 경로를 추적할 수 있다.

하나의 연결로 여러 방과 개인 알림을 동시에 구독해야 한다고 하자. STOMP를 쓰면 예를 들어 `SUBSCRIBE /topic/rooms/42`로 수신 목적지를 선택하고
`SEND /app/rooms/42/messages`로 명령을 보낼 수 있다. 이 경로는 애플리케이션이 정하는 예시다. 각 목적지의 구독과 송신에 권한 검사가 필요하다.

STOMP에서 수신자가 보내는 ACK와 이 서비스의 저장 ACK는 서로 다른 사건이다. 외부 브로커 릴레이를 쓰더라도 보낸 메시지가 DB에 커밋됐는지, 끊긴 구간을 어느 순번부터 읽을지는 저장과 재접속 계약에 남겨
둔다.

> [!NOTE]
> **공식
문서** [Spring Framework · STOMP Overview](https://docs.spring.io/spring-framework/reference/web/websocket/stomp/overview.html) · [Spring Framework · External Broker](https://docs.spring.io/spring-framework/reference/web/websocket/stomp/handle-broker-relay.html) · [RFC 6455 · Data Framing](https://www.rfc-editor.org/rfc/rfc6455.html#section-5)
