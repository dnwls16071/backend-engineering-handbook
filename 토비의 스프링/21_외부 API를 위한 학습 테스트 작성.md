# 외부 API를 위한 학습 테스트 작성

환율 공급자가 404를 보냈다. 우리 서비스는 이를 “지원하지 않는 통화”로 해석해야 할까, 요청 경로가 잘못됐다고 보아야 할까? 먼저 HTTP 클라이언트가 상태 코드를 어떻게 전달하는지 알아야 한다. 그 다음에야
특정 공급자의 404를 업무 예외로 바꿀 위치를 정할 수 있다.

## 1. 실제 요청 생성부터 상태 처리까지의 경로를 남긴다

`ExRateProvider`가 예외를 던지도록 만든 테스트는 결제 서비스의 반응을 확인한다. 반면 지금은 `RestClient`가 어떤 요청을 만들고 어떤 응답을 예외로 바꾸는지가 질문이다. 클라이언트를 그대로
사용하고 HTTP 요청을 보내는 경계에 `MockRestServiceServer`를 붙인다.

Java 21, Spring Framework 6.2.19의 `spring-web`과 `spring-test`, JUnit Jupiter 5.12.2 기준이다. 세 블록을 차례로 `Chapter21Test.java`
에 넣는다. 주소는 예시이며 실제 서버에 연결하지 않는다. [공통 실행 설정](01_객체와%20의존%20관계의%20이해.md#5-47편의-예제를-같은-프로젝트에서-실행한다)

```java
import java.math.BigDecimal;
import java.net.URI;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.http.*;
import org.springframework.test.web.client.MockRestServiceServer;
import org.springframework.web.client.*;
import static org.junit.jupiter.api.Assertions.*;
import static org.springframework.test.web.client.response.MockRestResponseCreators.*;

class Chapter21Test {
    private RestClient client;
    private MockRestServiceServer server;

    @BeforeEach
    void connect() {
        var builder = RestClient.builder().baseUrl("https://rates.example.invalid");
        server = MockRestServiceServer.bindTo(builder).build();
        client = builder.build();
    }

    private void respond(HttpStatus status, String body) {
        server.expect(request -> {
            assertEquals(HttpMethod.GET, request.getMethod());
            assertEquals(URI.create("https://rates.example.invalid/rates/USD"),
                    request.getURI());
        }).andRespond(withStatus(status).contentType(MediaType.TEXT_PLAIN).body(body));
    }
```

같은 빌더에 모의 서버를 연결한 다음 그 빌더에서 클라이언트를 만든다. 요청이 나가면 먼저 HTTP 메서드와 완성된 주소를 검사하고, 일치할 때 준비한 응답을 반환한다. `server.verify()`는 약속한
요청이 실제로 수행됐는지 확인한다. 매 테스트마다 새 빌더와 기대 요청 목록을 사용한다.

> [!NOTE]
>
**근거** [Spring 6.2.19 · MockRestServiceServer](https://docs.spring.io/spring-framework/docs/6.2.19/javadoc-api/org/springframework/test/web/client/MockRestServiceServer.html) · [Spring 6.2.19 · MockRestResponseCreators](https://docs.spring.io/spring-framework/docs/6.2.19/javadoc-api/org/springframework/test/web/client/response/MockRestResponseCreators.html) · [JUnit 5.12.2 · 테스트 작성](https://docs.junit.org/5.12.2/user-guide/#writing-tests)

## 2. 변경 전의 기본 동작을 먼저 고정한다

```java
    private BigDecimal before() {
        var body = client.get().uri("/rates/{code}", "USD")
                .retrieve().body(String.class);
        return new BigDecimal(body);
    }

    @Test
    void readsPlainTextOnSuccess() {
        respond(HttpStatus.OK, "1300");
        assertEquals(new BigDecimal("1300"), before());
        server.verify();
    }

    @Test
    void defaultMappingPreservesNotFoundStatus() {
        respond(HttpStatus.NOT_FOUND, "unsupported currency");
        var error = assertThrows(HttpClientErrorException.class, this::before);
        assertEquals(HttpStatus.NOT_FOUND, error.getStatusCode());
        server.verify();
    }
```

`retrieve()`로 얻은 응답 명세에서 `body(String.class)`를 호출해야 본문을 읽는 경로까지 실행된다. 예제는 성공 응답이 비어 있지 않은 십진수 문자열이라고 가정한다. 404일 때는 기본 상태
처리기가 예외를 던져 문자열을 숫자로 바꾸는 줄에 도달하지 않는다. 오류 응답도 본문 문자열로 받는다고 예상해 숫자 변환 오류만 잡으면 이 경로를 놓친다.

> [!NOTE]
>
**근거** [Spring 6.2.19 · RestClient.ResponseSpec](https://docs.spring.io/spring-framework/docs/6.2.19/javadoc-api/org/springframework/web/client/RestClient.ResponseSpec.html) · [Spring 6.2.19 · 기본 오류 처리](https://github.com/spring-projects/spring-framework/blob/v6.2.19/spring-web/src/main/java/org/springframework/web/client/StatusHandler.java) · [JUnit 5.12.2 · 단언](https://docs.junit.org/5.12.2/user-guide/#writing-tests-assertions)

## 3. 공급자가 의미를 보장한 상태만 업무 예외로 바꾼다

이번 실험에서는 해당 주소에서 404가 미지원 통화를 뜻한다고 가정한다. 범위를 모든 4xx와 5xx로 넓히면 접근 권한 문제나 공급자 장애를 사용자 입력 오류로 안내할 수 있다. 404만 바꾸고 503은 기본
분류를 유지한다.

```java
    static class UnsupportedCurrency extends RuntimeException {}

    private BigDecimal after() {
        var body = client.get().uri("/rates/{code}", "USD")
                .retrieve()
                .onStatus(s -> s.value() == 404, (request, response) -> {
                    throw new UnsupportedCurrency();
                })
                .body(String.class);
        return new BigDecimal(body);
    }

    @Test
    void stillReadsTheSameSuccessBody() {
        respond(HttpStatus.OK, "1300");
        assertEquals(new BigDecimal("1300"), after());
        server.verify();
    }

    @Test
    void mapsOnlyNotFoundToUnsupportedCurrency() {
        respond(HttpStatus.NOT_FOUND, "unsupported currency");
        assertThrows(UnsupportedCurrency.class, this::after);
        server.verify();
    }

    @Test
    void serviceUnavailableRemainsAServerError() {
        respond(HttpStatus.SERVICE_UNAVAILABLE, "try later");
        var error = assertThrows(HttpServerErrorException.class, this::after);
        assertEquals(HttpStatus.SERVICE_UNAVAILABLE, error.getStatusCode());
        server.verify();
    }
}
```

성공 사례가 유지되면서 같은 404가 변경 전후에 다른 타입으로 전달되고, 503은 서버 오류로 남는다. `onStatus` 조건을 `s.isError()`로 바꿔 보면 마지막 검사에서 잘못된 분류를 잡을 수 있다.

고정한 응답으로 확인한 것은 클라이언트의 요청 구성과 응답 처리다. 실제 공급자가 여전히 같은 경로와 본문을 제공하는지, 연결 시간이 초과될 때 어떤 일이 일어나는지는 별도 시험이 필요하다. 200이지만 본문이
비었거나 숫자로 해석되지 않는 경우도 상태 코드 검사만으로는 걸러지지 않는다.

![모의 응답이 호출자에게 도달하는 경로. GET 요청은 같고 응답 상태만 다르다. 이 예제에서 공급자는 404를 미지원 통화로 정의했다. 404의 의미는 공급자와의 계약에 따른다. 503까지 미지원 통화로 바꾸면 원인을 구분할 수 없다.](image/21_status_handlers.png)

> [!NOTE]
>
**근거** [Spring 6.2.19 · RestClient.ResponseSpec](https://docs.spring.io/spring-framework/docs/6.2.19/javadoc-api/org/springframework/web/client/RestClient.ResponseSpec.html) · [Spring 6.2.19 · 기본 오류 처리](https://github.com/spring-projects/spring-framework/blob/v6.2.19/spring-web/src/main/java/org/springframework/web/client/StatusHandler.java) · [Spring 6.2.19 · MockRestServiceServer](https://docs.spring.io/spring-framework/docs/6.2.19/javadoc-api/org/springframework/test/web/client/MockRestServiceServer.html)
