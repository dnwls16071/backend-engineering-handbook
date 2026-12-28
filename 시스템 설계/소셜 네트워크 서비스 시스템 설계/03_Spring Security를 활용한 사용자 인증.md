# Spring Security를 활용한 사용자 인증

민지가 로그인한 뒤 준의 글 501을 읽을 수 있지만 수정할 수는 없다. 비밀번호 확인, 세션 복원, 글 소유자 검사가 각각 어느 요청에서 실행되는지 따라가 본다.

Spring Boot 3.5의 서블릿 애플리케이션에 Spring Security 6.5의 폼 로그인을 적용한다. 로그인 요청은 자격 증명을 확인하고, 이어지는 SNS 요청은 서버가 저장한 인증 정보를 복원한다.

![로그인 요청에서 Spring Security가 계정과 비밀번호 해시를 검증하고 인증 정보를 세션에 저장한다. 이후 요청의 세션 식별자로 인증 정보를 복원하고, 요청 권한을 확인한 뒤 SNS 컨트롤러로 전달한다.](image/03_login_and_security_context_flow.png)

## 1. 로그인 요청에서 자격 증명을 확인한다

`POST /login`에 자격 증명과 CSRF 토큰을 제출한다. `UsernamePasswordAuthenticationFilter`가 로그인 입력을 읽고, `AuthenticationManager`를 거쳐
`DaoAuthenticationProvider`에 위임한다. `UserDetailsService`가 정규화 핸들로 계정을 조회하면 `PasswordEncoder`가 제출한 비밀번호를 저장된 해시와 대조한다. 실패
화면에는 계정 존재 여부를 드러내는 메시지를 사용하지 않는다.

| 단계             | 입력                                          | 다음 단계로 넘기는 값                    |
|------------------|-----------------------------------------------|------------------------------------------|
| 로그인 폼 제출   | `username=Min_Ji`, 비밀번호, 유효한 CSRF 토큰 | 인증 요청                                |
| 계정 조회        | 정규화한 `min_ji`                             | 계정 101의 인증용 정보                   |
| 비밀번호 검증    | 제출한 값과 저장된 인코딩 결과                | 성공하면 사용자 101을 식별하는 인증 객체 |
| 로그인 성공 처리 | 인증 객체와 기존 세션                         | 후속 요청에서 복원할 인증 상태           |

이 설계에서는 사용자 번호를 담은 커스텀 principal을 사용한다. 기본 사용자 이름을 숫자로 해석하면 `min_ji`를 101과 연결할 수 없다. 인증에 실패한 경우에는 성공 처리와 세션 저장 경로로 들어가지
않는다.

> [!NOTE]
> **공식
문서** [Spring Security 6.5 · Form Login](https://docs.spring.io/spring-security/reference/6.5/servlet/authentication/passwords/form.html) · [Spring Security 6.5 · DaoAuthenticationProvider](https://docs.spring.io/spring-security/reference/6.5/servlet/authentication/passwords/dao-authentication-provider.html) · [Spring Security 6.5 · Password Storage](https://docs.spring.io/spring-security/reference/6.5/features/authentication/password-storage.html) · [Spring Security 6.5 · CSRF](https://docs.spring.io/spring-security/reference/6.5/servlet/exploits/csrf.html) · [Spring Boot 3.5 · Managed Dependencies](https://docs.spring.io/spring-boot/3.5/appendix/dependency-versions/coordinates.html)

## 2. 세션에서 복원한 사용자로 요청을 검사한다

폼 로그인 성공 경로에서 인증 정보를 `SecurityContextRepository`에 저장하고, 이미 세션이 있다면 세션 고정 보호로 로그인 전 ID를 교체한다. 후속 요청은 저장소가 복원한
`SecurityContext`를 사용한다. 커스텀 로그인 경로를 만들 경우에도 세션 인증 전략과 컨텍스트 저장 동작을 명시적으로 재현하는지 확인한다.

`SecurityFilterChain`에 공개 경로와 인증 필수 경로를 모아 정의한다. 게시글 수정 등 자원별 권한은 서비스의 소유자 검사까지 적용한다. SNS 작업의 수행자는 서버가 복원한 principal의
`userId`를 사용한다. 요청 본문이나 브라우저가 추가한 임의의 사용자 헤더는 신원 근거로 사용하지 않는다.

예제에서 `PATCH /posts/501`이 들어오면 필터는 로그인 여부를 확인한다. 서비스는 원본 글의 `author_id = 202`와 복원한 `userId = 101`을 비교한다. 민지가 보낸 본문에
`authorId: 202`가 있어도 소유자가 달라 변경을 거절한다. 작성자를 수정 가능한 입력 필드에서 제외하고, 실제 갱신 조건에도 작성자 ID를 넣는다.

```sql
UPDATE posts
SET body = '수정한 본문'
WHERE post_id = 501 AND author_id = 101 AND status = 'PUBLISHED'
RETURNING post_id;
```

08번의 예시 데이터에서는 결과가 0행이다. 이 결과만으로 글이 없었는지, 삭제됐는지, 다른 작성자인지 구별할 수 없다. 서비스는 조회 권한이 있는 이용자의 수정 거절과 존재를 공개할 수 없는 글의 응답 정책을
구분한다.

> [!NOTE]
> **공식
문서** [Spring Security 6.5 · Persisting Authentication](https://docs.spring.io/spring-security/reference/6.5/servlet/authentication/persistence.html) · [Spring Security 6.5 · Session Management](https://docs.spring.io/spring-security/reference/6.5/servlet/authentication/session-management.html) · [Spring Security 6.5 · Authorize HTTP Requests](https://docs.spring.io/spring-security/reference/6.5/servlet/authorization/authorize-http-requests.html) · [OWASP · 권한 검증](https://cheatsheetseries.owasp.org/cheatsheets/Authorization_Cheat_Sheet.html#validate-the-permissions-on-every-request) · [PostgreSQL 18 · UPDATE](https://www.postgresql.org/docs/18/sql-update.html)

## 3. 로그인·권한·CSRF 경계의 실패를 확인한다

인증 테스트에서는 정상 및 실패 로그인, 로그인 전후 ID 교체, 쿠키가 있는 후속 요청의 principal, 다른 사용자의 자원 수정 거절을 검증한다. 브라우저 세션을 사용하는 가입·로그인·로그아웃과 게시글·팔로우
변경 요청에는 CSRF 보호를 적용하고 토큰 누락 및 오류를 각각 확인한다.

### 권한 검사까지 도달한 테스트인지 확인한다

로그인에 성공하면 이전 CSRF 토큰이 지워질 수 있다. 다음 변경 요청은 새 토큰으로 보낸다. 아래는 세션 기반 폼 로그인과 기본 CSRF 거절 응답을 사용하는 예다.

| 로그인 상태 | CSRF 입력           | 작업                  | 기대 결과                                    |
|-------------|---------------------|-----------------------|----------------------------------------------|
| 로그인 전   | 유효                | 올바른 자격 증명 제출 | 인증 성공, 기존 세션이 있었다면 ID 변경 확인 |
| 민지        | 누락 또는 잘못된 값 | 자신의 글 수정        | 403, 서비스 호출 0회                         |
| 민지        | 유효                | 준의 글 수정          | 소유자 검사에서 거절, 본문 유지              |
| 준          | 유효                | 자신의 글 수정        | 변경 1건                                     |

MockMvc의 `formLogin()`은 유효한 CSRF 토큰을 포함한다. 누락 사례는 변경 요청에 토큰을 넣지 않고 잘못된 값은 `csrf().useInvalidToken()`으로 검사한다. 다른 사람의 글을
수정하는 시험에서 토큰까지 빼면 소유자 검사를 지워도 시험이 통과할 수 있다.

> [!NOTE]
> **공식
문서** [Spring Security 6.5 · CSRF](https://docs.spring.io/spring-security/reference/6.5/servlet/exploits/csrf.html) · [Spring Security 6.5 · Testing CSRF](https://docs.spring.io/spring-security/reference/6.5/servlet/test/mockmvc/csrf.html) · [Spring Security 6.5 · MockMvc 로그인](https://docs.spring.io/spring-security/reference/6.5/servlet/test/mockmvc/form-login.html) · [Spring Security 6.5 · Session Management](https://docs.spring.io/spring-security/reference/6.5/servlet/authentication/session-management.html) · [Spring Security 6.5 · Handling Logouts](https://docs.spring.io/spring-security/reference/6.5/servlet/authentication/logout.html)
