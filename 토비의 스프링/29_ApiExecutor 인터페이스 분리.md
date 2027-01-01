# ApiExecutor 인터페이스 분리

원화 환율 숫자를 읽는 코드를 확인하려고 매번 HTTP 클라이언트를 준비해야 한다면 테스트의 경계가 너무 넓다. 반대로 항상 고정 문자열만 반환하면 실제 요청 주소가 잘못되거나 503을 정상 응답으로 취급해도 알아낼
수 없다. 두 시험에 필요한 입력이 다르므로 호출 경계를 분리한다.

## 1. 클라이언트가 계산 클래스에 노출되는 위치

변경 전에는 어댑터가 `RestClient` 요청을 만들고, 본문을 환율로 바꾸고, 클라이언트 예외까지 해석한다. 첫 구현에서 `RestClient`를 다른 HTTP 기술로 바꾸면 `usdToKrw`의 요청 체인과
예외 타입이 함께 바뀐다.

아래 세 Java 블록은 한 파일이다. Java 21, Spring Web·Test 6.2.19와 JUnit Jupiter 5.12.2를
사용한다. [공통 실행 설정](01_객체와%20의존%20관계의%20이해.md#5-47편의-예제를-같은-프로젝트에서-실행한다)

```java
import java.math.BigDecimal;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.*;
import java.net.URI;
import org.springframework.web.client.RestClient;
import org.springframework.web.client.RestClientException;
import org.springframework.test.web.client.MockRestServiceServer;
import org.springframework.http.MediaType;
import static org.springframework.test.web.client.response.MockRestResponseCreators.*;
import org.springframework.http.HttpMethod;
import static org.springframework.test.web.client.match.MockRestRequestMatchers.*;

class Chapter29Test {
    static final URI URL = URI.create("https://rates.example.invalid/usd");
    static class RateUnavailable extends RuntimeException {
        RateUnavailable(Throwable cause) { super(cause); }
    }
    static BigDecimal extractRate(String body) {
        if (body == null || !body.startsWith("USD/KRW="))
            throw new IllegalArgumentException("pair");
        return new BigDecimal(body.substring(8));
    }

    record Before(RestClient client) {
        BigDecimal usdToKrw() {
            try {
                return extractRate(client.get().uri(URL)
                    .accept(MediaType.TEXT_PLAIN).retrieve().body(String.class));
            } catch (RestClientException e) {
                throw new RateUnavailable(e);
            }
        }
    }
```

> [!NOTE]
>
**근거** [Cockburn · Ports and Adapters](https://alistair.cockburn.us/hexagonal-architecture) · [Spring 6.2 · RestClient](https://github.com/spring-projects/spring-framework/blob/v6.2.19/framework-docs/modules/ROOT/pages/integration/rest-clients.adoc)

## 2. 실행자에게 URI를 넘기고 본문을 받는다

`ApiExecutor`는 호출자 쪽에서 정한 동기 실행 계약이다. URI가 입력이고 성공 본문이 출력이다. 본문이 없는 응답은 추출기에서 거절하고, 클라이언트 실패는 `RateUnavailable`로 감싸서 원인을
남긴다. HTTP 헤더와 요청 생성 방법은 실행자가 소유한다.

```java
    interface ApiExecutor {
        String fetch(URI uri);
    }

    record SpringExecutor(RestClient client) implements ApiExecutor {
        public String fetch(URI uri) {
            try {
                return client.get().uri(uri).accept(MediaType.TEXT_PLAIN)
                    .retrieve().body(String.class);
            } catch (RestClientException e) {
                throw new RateUnavailable(e);
            }
        }
    }

    record WebApiExRateProvider(ApiExecutor executor) {
        BigDecimal usdToKrw() {
            return extractRate(executor.fetch(URL));
        }
    }
```

본문을 문자열로 제한하면 제공자가 문자 데이터만 주는 동안에는 편리하다. 그러나 상태 304의 응답 헤더로 캐시를 갱신해야 한다면 문자열 하나로 그 정보를 전달할 수 없다. 이때는 상태와 필요한 헤더가 있는 별도
응답 객체를 쓰거나 캐시 처리를 실행자 안에 맡기는 등 계약을 다시 선택한다.

> [!NOTE]
>
**근거** [Spring 6.2 · 생성자 주입](https://github.com/spring-projects/spring-framework/blob/v6.2.19/framework-docs/modules/ROOT/pages/core/beans/dependencies/factory-collaborators.adoc) · [Spring 6.2 · RestClient](https://github.com/spring-projects/spring-framework/blob/v6.2.19/framework-docs/modules/ROOT/pages/integration/rest-clients.adoc) · [Cockburn · Ports and Adapters](https://alistair.cockburn.us/hexagonal-architecture)

## 3. 두 시험이 잡아내는 결함을 구별한다

```java
    @Test void parserUsesOnlyTheBody() {
        var good = new WebApiExRateProvider(uri -> "USD/KRW=1300");
        assertEquals(new BigDecimal("1300"), good.usdToKrw());
        var bad = new WebApiExRateProvider(uri -> "USD/KRW=?");
        assertThrows(NumberFormatException.class, bad::usdToKrw);
    }

    @Test void actualRequestAndFailurePolicy() {
        var builder = RestClient.builder();
        var server = MockRestServiceServer.bindTo(builder).build();
        for (int status : new int[]{200, 200, 503}) {
            server.expect(requestTo("https://rates.example.invalid/usd"))
                .andExpect(method(HttpMethod.GET))
                .andExpect(header("Accept", "text/plain"))
                .andRespond(withRawStatus(status).contentType(MediaType.TEXT_PLAIN)
                    .body("USD/KRW=1300"));
        }
        RestClient client = builder.build();
        var old = new Before(client);
        var current = new WebApiExRateProvider(new SpringExecutor(client));
        assertEquals(old.usdToKrw(), current.usdToKrw());
        var failure = assertThrows(RateUnavailable.class, current::usdToKrw);
        assertInstanceOf(RestClientException.class, failure.getCause());
        server.verify();
    }
}
```

첫 테스트는 클라이언트 설정에 무관하게 숫자 변환을 검증한다. 두 번째는 변경 전 한 번, 변경 후 두 번 요청하는 순서다. `Accept`를 제거해 보면 첫 테스트는 그대로 통과하지만 둘째 테스트는 요청 생성
단계에서 실패한다. 반대로 숫자 형식을 잘못 읽는 문제라면 HTTP 설정을 살피기 전에 첫 테스트에서 바로 재현할 수 있다.

### 어느 쪽 테스트를 먼저 실행할까?

| 변경 내용                       | 먼저 확인할 시험                                | 그 시험만으로 알 수 없는 것              |
|---------------------------------|-------------------------------------------------|------------------------------------------|
| 숫자 뒤에 통화 코드가 추가됨    | 새 본문을 넣은 추출 시험                        | 실제 요청이 새 버전으로 가는지           |
| 서버가 특정 `Accept`를 요구함   | 요청 헤더를 검사하는 실행자 시험                | 운영 서버가 그 헤더에서 보내는 실제 본문 |
| 503의 본문이 숫자 문자열로 바뀜 | 오류 상태와 정상처럼 보이는 본문을 함께 준 시험 | 일시 장애가 끝나는 시점                  |

교체 비용을 보려면 실행자를 하나 더 붙였다고 가정하면 된다. 새 클라이언트가 실패를 빈 문자열로 돌려주면 기존 추출기는 이를 통화 오류로 해석한다. 새 구현도 503 표본에서 `RateUnavailable`을
던지는지 먼저 확인해야 같은 자리에 안전하게 꽂을 수 있다.

`MockRestServiceServer`는 네트워크 전송을 대신한다. 실제 소켓의 연결 제한이나 운영 환경의 인증서가 맞는지는 여기서 확인하지 않는다. 이 차이를 기록해야 대역을 통과한 결과를 외부 시스템의 응답
보장으로 확대하지 않게 된다.

![실행자 경계 양쪽에서 확인할 동작. WebApiExRateProvider는 선택한 ApiExecutor에 URI를 넘긴다. 대역으로는 파싱 규칙을 확인한다. HTTP 상태와 예외 변환은 실제 실행자에 모의 응답을 보내 확인한다.](image/29_executor_contract.png)

> [!NOTE]
>
**근거** [Spring 6.2 · MockRestServiceServer](https://github.com/spring-projects/spring-framework/blob/v6.2.19/spring-test/src/main/java/org/springframework/test/web/client/MockRestServiceServer.java) · [Spring 6.2 · MockRestServiceServer](https://github.com/spring-projects/spring-framework/blob/v6.2.19/framework-docs/modules/ROOT/pages/testing/spring-mvc-test-client.adoc) · [JUnit 5.12.2 · 예외 검증](https://docs.junit.org/5.12.2/user-guide/) · [Spring 6.2 · RestClient](https://github.com/spring-projects/spring-framework/blob/v6.2.19/framework-docs/modules/ROOT/pages/integration/rest-clients.adoc)
