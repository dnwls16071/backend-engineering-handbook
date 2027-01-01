# Redis를 활용한 HTTP 세션 공유

민지가 로그인한 요청은 서버 A가 처리했고 다음 프로필 조회는 서버 B로 갔다. 두 서버에 같은 쿠키를 전달했는데 B에서만 다시 로그인을 요구한다면 쿠키가 도착했는지부터 저장소에서 어떤 세션을 읽었는지까지 순서대로
확인한다.

동일한 HTTPS 출처에서 트래픽을 받는 SNS API 복제본은 Spring Session 3.5로 Redis 기반 `HttpSession`을 공유한다. 브라우저는 세션 식별자를 쿠키로 전달하고, 로그인 시 복제본
A가 저장한 인증 정보를 후속 요청을 받은 복제본 B가 읽는다.

![Spring Boot 복제본 A가 로그인 세션을 공유 Redis에 저장하고 브라우저에 SESSION 쿠키를 보낸다. 같은 쿠키로 복제본 B가 세션을 읽는다. 삭제·만료된 세션과 Redis 조회 실패는 인증 경계에서 각각 처리한다.](image/04_redis_shared_session_lifecycle.png)

## 1. 동일 출처에서 세션을 읽고 쓴다

`spring-session-data-redis`를 사용하는 Spring Boot 3.5의 Redis 세션 자동 구성을 적용하면 `springSessionRepositoryFilter`가 요청을 감싸 이후 필터가
Redis에 연결된 `HttpSession`을 사용하게 한다. 이 필터는 Spring Security가 세션을 쓰는 경로보다 먼저 실행되어야 한다. 복제본은 같은 Redis,
`spring.session.redis.namespace`, 세션 직렬화 규약을 사용하고 저장 속성은 복원에 필요한 최소 인증 정보로 제한한다.

브라우저의 쿠키 예시는 `SESSION`으로 두고, 공개 HTTPS 경로에서 `Secure`, `HttpOnly`, `SameSite=Lax`와 경로 범위를 확인한다. Spring Boot의 서블릿 자동 구성에서는
`spring.session.timeout`을 우선 적용하고 이 값이 없으면 `server.servlet.session.timeout`을 사용한다. 서버의 세션 유휴 시간과 브라우저의 쿠키 보관 기간을 구분한다.
유휴 시간이 지나 Redis에 유효한 세션이 없으면 이전 쿠키를 받아도 재로그인 경로로 보낸다.

두 인스턴스에 적용하는 설정 예시다. 공유 Redis의 주소와 접속 정보는 실행 환경에서 제공한다.

```properties
spring.session.redis.namespace=sns:session
spring.session.timeout=30m
```

10:00에 로그인하고 10:20에 B가 동일 세션으로 인증된 요청을 처리했다면 마지막 접근은 10:20이다. 이후 요청이 없다면 10:51에는 30분의 유휴 시간을 넘었다. 로그인한 시각부터 30분을 세면 중간의
정상 접근을 놓친다. 테스트 중 자동 새로고침 요청이 세션을 연장하지 않도록 중지한다.

> [!NOTE]
> **공식
문서** [Spring Session 3.5 · Redis](https://docs.spring.io/spring-session/reference/3.5/guides/boot-redis.html) · [Spring Session 3.5 · HttpSession Integration](https://docs.spring.io/spring-session/reference/3.5/http-session.html) · [Spring Session 3.5 · Redis Configuration](https://docs.spring.io/spring-session/reference/3.5/configuration/redis.html) · [Spring Session 3.5 · Cookie Configuration](https://docs.spring.io/spring-session/reference/3.5/configuration/common.html) · [Spring Boot 3.5 · Spring Session](https://docs.spring.io/spring-boot/3.5/reference/web/spring-session.html) · [OWASP · Session Management](https://cheatsheetseries.owasp.org/cheatsheets/Session_Management_Cheat_Sheet.html)

## 2. 만료·로그아웃과 저장소 장애를 분리한다

CSRF 보호가 적용된 `POST /logout`으로 서버 세션을 무효화하고 인증 컨텍스트를 비운다. 로그아웃 응답이 같은 이름과 경로의 쿠키를 만료시키는지, 이후 다른 복제본에서도 예전 식별자를 로그인으로 인정하지
않는지 확인한다.

정상적으로 조회했는데 세션이 없거나 만료되면 비인증으로 처리한다. Redis 연결 또는 조회에 실패해 로그인 상태를 판단할 수 없으면 보호된 요청을 중단하고, 이 예제에서는 오류 경계에서
`503 Service Unavailable`로 매핑한다. 세션 미발견과 Redis 오류는 지표를 분리하고, 로그에 세션 식별자 원문이 들어가지 않도록 한다.

| B의 관측                               | 응답 정책      | 운영자가 확인할 것                            |
|----------------------------------------|----------------|-----------------------------------------------|
| 요청에 세션 쿠키가 없다                | 로그인 안내    | 브라우저가 사용하는 호스트, HTTPS와 쿠키 경로 |
| 쿠키가 있고 Redis 조회 성공, 세션 없음 | 로그인 안내    | 로그아웃·만료 여부와 A, B의 네임스페이스      |
| Redis 연결 시간 초과                   | 보호 API는 503 | 연결 오류와 요청 지연, 복구 시각              |
| 세션은 있지만 인증 속성 복원 실패      | 보호 작업 중지 | 배포 버전별 직렬화 방식과 principal 타입      |

503은 이 서비스가 정한 처리 방식이다. 일시적인 Redis 오류를 로그아웃으로 간주해 쿠키를 일괄 삭제하면 저장소가 복구된 뒤에도 정상 사용자가 다시 로그인해야 한다.

> [!NOTE]
> **공식
문서** [Spring Session 3.5 · RedisSessionRepository](https://docs.spring.io/spring-session/reference/3.5/api/java/org/springframework/session/data/redis/RedisSessionRepository.html) · [Spring Security 6.5 · Handling Logouts](https://docs.spring.io/spring-security/reference/6.5/servlet/authentication/logout.html) · [Spring Security 6.5 · CSRF](https://docs.spring.io/spring-security/reference/6.5/servlet/exploits/csrf.html) · [RFC 9110 · 503 Service Unavailable](https://www.rfc-editor.org/rfc/rfc9110.html#section-15.6.4) · [OWASP · Logging](https://cheatsheetseries.owasp.org/cheatsheets/Logging_Cheat_Sheet.html#data-to-exclude)

## 3. 복제본 교차와 장애 조건을 시험한다

같은 Redis를 쓰는 두 복제본에서 세션이 이어지는지 검증한다. A에서 로그인한 직후 B에서 같은 사용자가 확인되는지, B에서 로그아웃한 다음 A에서 권한이 없어지는지 검사한다. 만료 직후와 Redis 중단 중의
응답을 각각 확인하고, 롤링 배포를 가정해 이전 버전이 저장한 인증 속성도 새 버전에서 정상 복원하는지 확인한다.

1. 같은 출처의 테스트 프록시에서 로그인 요청만 A로 보낸다. 쿠키 저장소를 유지하고 `GET /me`를 B로 보내 응답의 `userId`가 101인지 확인한다.
2. A를 재시작하고 B에서 같은 계정을 다시 읽는다. A의 프로세스 메모리에만 세션을 두었다면 이 경로를 통과하기 어렵다.
3. B에서 유효한 CSRF 토큰으로 로그아웃한 뒤 A에 이전 식별자를 다시 전달한다. 사용자 101의 정보가 반환되지 않아야 한다.
4. 별도 회차에서 A의 네임스페이스만 바꿔 보거나 테스트 Redis를 중단한다. 앞의 경우는 세션 미발견, 뒤의 경우는 저장소 오류로 구분돼야 한다.

> [!NOTE]
> **공식
문서** [Spring Boot 3.5 · Testcontainers](https://docs.spring.io/spring-boot/3.5/reference/testing/testcontainers.html) · [Spring Session 3.5 · Redis Configuration](https://docs.spring.io/spring-session/reference/3.5/configuration/redis.html) · [Spring Security 6.5 · Handling Logouts](https://docs.spring.io/spring-security/reference/6.5/servlet/authentication/logout.html) · [Spring Security 6.5 · Persisting Authentication](https://docs.spring.io/spring-security/reference/6.5/servlet/authentication/persistence.html)
