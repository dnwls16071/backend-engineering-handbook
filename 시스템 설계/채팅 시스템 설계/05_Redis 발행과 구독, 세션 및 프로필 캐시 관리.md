# Redis 발행과 구독, 세션 및 프로필 캐시 관리

민지가 보낸 9번이 서버 A에서는 즉시 보이는데 서버 B에 연결한 준호의 두 기기에서는 모두 사라졌다. 그런데 같은 시간에 준호가 프로필을 열자 표시 이름은 정상적으로 보인다. Redis가 두 기능에 사용돼도 장애가
드러나는 방식은 다르다.

![Redis Pub/Sub은 서버별 로컬 소켓에 알린다. Redis의 별도 프로필 캐시는 TTL을 적용하고 미스는 PostgreSQL에서 조회한다.](image/05_pubsub_sessions_and_profile_cache.png)

## 1. Redis는 현재 구독자에게 변경을 알린다

### Redis가 세는 구독자와 사용자가 보는 메시지 수

A와 B가 각각 연결 하나로 `chat:messages` 채널을 직접 구독한다고 가정한다. Spring Data Redis의 `RedisMessageListenerContainer`가 구독 연결과 리스너 실행을
관리한다. 한 서버가 관리하는 WebSocket이 100개여도 Redis에서는 구독 연결 하나로 보일 수 있다.

독립된 실습 Redis에서 터미널 두 개를 열어 각각 `SUBSCRIBE chat:messages`를 실행한다. 두 터미널에 구독 확인이 나타난 뒤 세 번째 터미널에서 아래 명령을 실행한다. 본문을 생략한 이벤트로
구독 동작만 확인한다.

```text
PUBSUB NUMSUB chat:messages
PUBLISH chat:messages '{"roomId":42,"seq":9}'
```

| 조작                          | 직접 구독자 수 | 두 번째 터미널에서 보이는 순번 |
|-------------------------------|---------------:|--------------------------------|
| 두 구독을 유지하고 9번 발행   |              2 | 9                              |
| 두 번째 구독을 끊고 10번 발행 |              1 | 연결이 없어 수신하지 못한다.   |
| 다시 구독한 후 11번 발행      |              2 | 11만 새로 도착한다.            |

Redis Pub/Sub은 구독이 끊긴 동안의 발행을 보관했다가 다시 보내지 않는다. 이를 최대 한 번 전달(at-most-once)이라고 한다. `PUBLISH`가 2를 반환해도 준호의 두 기기가 메시지를
표시했다는 뜻은 아니다. B가 10번을 놓쳤다면 PostgreSQL에서 9번 이후를 조회한다.

> [!NOTE]
> **공식
문서** [Spring Data Redis 3.5 · Pub/Sub Messaging](https://docs.spring.io/spring-data/redis/reference/3.5/redis/pubsub.html) · [Redis · Delivery semantics](https://redis.io/docs/latest/develop/pubsub/#delivery-semantics) · [Redis · PUBSUB NUMSUB](https://redis.io/docs/latest/commands/pubsub-numsub/) · [Redis · PUBLISH](https://redis.io/docs/latest/commands/publish/)

## 2. WebSocket 세션의 수명은 각 서버 연결과 맞춘다

서버 B가 `42 → {B1, B2}`, `77 → {B3}`를 보관한다. B1은 준호의 휴대전화, B2는 준호의 노트북이다. 사용자 ID 하나에 소켓 하나만 보관하면 노트북으로 접속하는 순간 휴대전화가 목록에서
사라진다.

1. 연결을 승인하면 방 ID와 세션 ID로 등록한다. 준비 중인 연결에는 `ready`가 먼저 나가도록 전송을 조율한다.
2. 42번 방 이벤트를 받으면 B1과 B2만 선택한다. B3가 같은 서버에 있어도 77번 방으로는 보내지 않는다.
3. 휴대전화가 재접속해 B4를 만들고 뒤늦게 B1의 종료 통지가 도착했다면 B1만 제거한다. 새 B4와 노트북 B2가 남아야 한다.
4. 재시작한 서버의 로컬 목록은 비어 있다. 클라이언트는 새 연결을 등록하고 마지막 연속 순번부터 이력을 맞춘다.

### 한 세션에 ACK와 이벤트가 동시에 도착한다면

요청 처리 스레드와 Redis 리스너가 같은 소켓에 동시에 쓰지 않도록 두 경로 모두 동일한 송신 객체를 사용한다. Spring의 `ConcurrentWebSocketSessionDecorator`를 사용한다면
세션마다 하나만 만들고 공유한다.

예를 들어 버퍼 상한이 64 KiB이고 전송을 기다리는 메시지의 페이로드가 각각 2 KiB라면 32개로 상한에 닿는다. 이후에도 전송이 막히면 설정한 버퍼·송신 시간 한도와 초과 정책을 적용한다. 연결을 종료하는
정책을 쓴다면 느린 기기만 재접속시켜 이력을 복구하고 다른 기기의 전달이 계속되는지 검사한다.

> [!NOTE]
> **공식
문서** [Spring Framework · ConcurrentWebSocketSessionDecorator](https://docs.spring.io/spring-framework/docs/6.2.x/javadoc-api/org/springframework/web/socket/handler/ConcurrentWebSocketSessionDecorator.html) · [Spring Framework 6.2 · WebSocketSession](https://docs.spring.io/spring-framework/docs/6.2.x/javadoc-api/org/springframework/web/socket/WebSocketSession.html) · [Spring Framework · WebSocket API](https://docs.spring.io/spring-framework/reference/web/websocket/server.html)

## 3. 사용자 프로필 캐시와 권한 조회를 구분한다

공개 표시 이름은 실습에서 생성 뒤 바뀌지 않는다. 예시 캐시 키 `profile::7`에 민지의 공개 프로필을 5분 동안 저장한다. 서버가 18:15:00에 채웠고 중간에 덮어쓰거나 갱신하지 않았다면 18:19:
00에는 TTL이 약 60초 남는다.

| 상황                             | 프로필 API                                 | 42번 방의 송신 권한               |
|----------------------------------|--------------------------------------------|-----------------------------------|
| 캐시 적중                        | 저장한 표시 이름을 돌려준다.               | PostgreSQL에서 멤버십을 확인한다. |
| 캐시 만료                        | DB에서 읽고 캐시를 다시 채운다.            | 같은 검사를 수행한다.             |
| Redis 읽기 실패                  | 오류를 기록하고 DB에서 공개 정보를 읽는다. | 멤버십이 확인돼야 전송한다.       |
| 프로필은 남아 있지만 방에서 탈퇴 | 공개 범위에 맞춰 표시할 수 있다.           | 송신과 이력 조회를 거절한다.      |

Spring Cache의 기본 `SimpleCacheErrorHandler`는 캐시 오류를 다시 던진다. 위 표의 장애 시 동작을 구현하려면 공개 프로필 캐시의 읽기 실패를 캐시 미스로 처리하고, DB 조회 뒤
캐시를 다시 쓰는 작업까지 실패했을 때도 조회 결과를 반환하도록 별도 예외 처리가 필요하다. DB 자체의 조회 실패나 권한 검증 실패까지 무시하지 않도록 범위를 구분한다.

> [!NOTE]
> **공식
문서** [Spring Data Redis 3.5 · Redis Cache](https://docs.spring.io/spring-data/redis/reference/3.5/redis/redis-cache.html) · [Spring Framework 6.2 · CacheErrorHandler](https://docs.spring.io/spring-framework/docs/6.2.x/javadoc-api/org/springframework/cache/interceptor/CacheErrorHandler.html) · [Spring Framework 6.2 · SimpleCacheErrorHandler](https://docs.spring.io/spring-framework/docs/6.2.x/javadoc-api/org/springframework/cache/interceptor/SimpleCacheErrorHandler.html) · [Redis · TTL](https://redis.io/docs/latest/commands/ttl/)
