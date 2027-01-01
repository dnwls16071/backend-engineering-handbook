# WebApiExRateProvider 리팩터링

2달러 견적이 2,600원으로 계산되는 테스트가 통과해도 환율을 조회하는 URL이 틀릴 수 있다. 반대로 올바른 주소를 호출해도 서버의 오류 본문에서 숫자를 꺼내면 잘못된 견적이 생긴다.
`WebApiExRateProvider`를 나누기 전에 이 둘을 따로 감지하는 테스트를 준비한다.

## 1. 편집 전에 호출자가 관찰한 동작을 기록한다

| 입력                       | 기대 결과                  | 구별하려는 실패                  |
|----------------------------|----------------------------|----------------------------------|
| 200과 `USD/KRW=1300`       | 1달러당 1,300원            | 정상 변환                        |
| 200과 `EUR/KRW=1300`       | `IllegalArgumentException` | 통화쌍 불일치                    |
| 200과 `USD/KRW=?`          | `NumberFormatException`    | 숫자 표현 오류                   |
| 503과 정상처럼 보이는 본문 | `RateUnavailable`          | HTTP 오류를 환율로 사용하지 않음 |

이 표는 예제 서비스의 계약이다. Spring 6.2의 `RestClient`에서 `retrieve()` 뒤에 `body`로 응답을 읽으면 기본 오류 처리기가 4xx와 5xx를 예외로 처리한다. 변경 전에는 HTTP
호출, 오류 변환과 본문 해석이 한 메서드에 있다.

Java 21, Spring Web·Test 6.2.19, JUnit Jupiter 5.12.2를 사용한다. Java 블록 세 개를 위에서부터 한 파일에 이어
붙인다. [공통 실행 설정](01_객체와%20의존%20관계의%20이해.md#5-47편의-예제를-같은-프로젝트에서-실행한다)

```java
import java.math.BigDecimal;

import org.junit.jupiter.api.Test;

import static org.junit.jupiter.api.Assertions.*;

import java.net.URI;

import org.springframework.web.client.RestClient;
import org.springframework.web.client.RestClientException;
import org.springframework.test.web.client.MockRestServiceServer;
import org.springframework.http.MediaType;

import static org.springframework.test.web.client.match.MockRestRequestMatchers.requestTo;
import static org.springframework.test.web.client.response.MockRestResponseCreators.*;

class Chapter26Test {
	static final URI URL = URI.create("https://rates.example.invalid/usd");

	static class RateUnavailable extends RuntimeException {
		RateUnavailable(Throwable cause) {
			super(cause);
		}
	}

	interface ExRateProvider {
		BigDecimal usdToKrw();
	}

	record Before(RestClient client) implements ExRateProvider {
		public BigDecimal usdToKrw() {
			try {
				String body = client.get().uri(URL).retrieve().body(String.class);
				if (body == null || !body.startsWith("USD/KRW="))
					throw new IllegalArgumentException("pair");
				return new BigDecimal(body.substring(8));
			} catch (RestClientException e) {
				throw new RateUnavailable(e);
			}
		}
	}
```

> [!NOTE]
>
**근거** [Fowler · Extract Function](https://refactoring.com/catalog/extractFunction.html) · [Spring 6.2 · MockRestServiceServer](https://github.com/spring-projects/spring-framework/blob/v6.2.19/framework-docs/modules/ROOT/pages/testing/spring-mvc-test-client.adoc) · [Spring 6.2 · RestClient](https://github.com/spring-projects/spring-framework/blob/v6.2.19/framework-docs/modules/ROOT/pages/integration/rest-clients.adoc)

## 2. 응답 획득과 환율 변환 사이에 경계를 긋는다

먼저 `fetch`가 URI 하나를 받아 본문을 돌려주게 한다. 숫자 해석은 그 호출이 끝난 뒤 실행한다. 이 위치가 중요한 이유는 `NumberFormatException`까지 서버 장애로 포장하면 호출자가
재시도해도 같은 데이터를 계속 받기 때문이다.

```java
    record WebApiExRateProvider(RestClient client) implements ExRateProvider {
	public BigDecimal usdToKrw() {
		String body = fetch(URL);
		if (body == null || !body.startsWith("USD/KRW="))
			throw new IllegalArgumentException("pair");
		return new BigDecimal(body.substring(8));
	}

	private String fetch(URI uri) {
		try {
			return client.get().uri(uri).retrieve().body(String.class);
		} catch (RestClientException e) {
			throw new RateUnavailable(e);
		}
	}
}
```

여기서는 기존 `RestClientException` 전체를 감싸는 정책을 유지했다. 이 타입에는 상태 오류 외의 실패도 포함될 수 있으므로 `RateUnavailable`이라는 이름만으로 재시도 여부를 정하지
않는다. 오류를 더 세분화하는 작업은 기존 계약을 고정한 뒤 별도로 한다.

> [!NOTE]
>
**근거** [Fowler · Extract Function](https://refactoring.com/catalog/extractFunction.html) · [Java 21 · BigDecimal](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/math/BigDecimal.html)

## 3. 두 구현에 같은 요청과 응답을 통과시킨다

`MockRestServiceServer`를 빌더에 먼저 연결한 뒤 클라이언트를 만든다. 기대 URI는 운영 코드의 상수를 재사용하지 않는다. 그래야 경로를 잘못 고친 경우 테스트도 함께 바뀌는 일을 피할 수 있다.

변경 전과 후를 비교할 때 한 클라이언트에 기대 요청을 미리 여덟 건 쌓아 놓으면 앞쪽의 실패가 뒤쪽 시험까지 흔들 수 있다. 아래 `check`는 매번 독립된 서버와 클라이언트를 만든다. 입력 네 종류를 각 구현에
한 번씩 전달하므로 한 호출이 실수로 두 번 실행돼도 다음 표본의 응답을 가져가지 못한다.

정확한 예외 타입도 고정한다. `NumberFormatException`은 `IllegalArgumentException`을 상속한다. 둘을 넓은 타입 하나로만 검사하면 환율 숫자가 틀렸는데 통화쌍 오류로 처리하는
변경을 놓친다. 이 실습은 입력 오류를 구분하는 것이 호출 계약인 경우다. 실제 공개 API가 한 종류로만 약속했다면 내부 예외의 세부 타입까지 고정할 필요는 없다.

```java
    void check(boolean changed, int status, String body,
	Class<? extends Throwable> failure) {
	var builder = RestClient.builder();
	var server = MockRestServiceServer.bindTo(builder).build();
	server.expect(requestTo("https://rates.example.invalid/usd"))
		.andRespond(withRawStatus(status).contentType(MediaType.TEXT_PLAIN).body(body));
	var client = builder.build();
	ExRateProvider provider = changed
		? new WebApiExRateProvider(client) : new Before(client);
	if (failure == null)
		assertEquals(new BigDecimal("1300"), provider.usdToKrw());
	else
		assertThrowsExactly(failure, provider::usdToKrw);
	server.verify();
}

@Test
void amountAndFormat() {
	for (boolean changed : new boolean[] {false, true}) {
		check(changed, 200, "USD/KRW=1300", null);
		check(changed, 200, "EUR/KRW=1300", IllegalArgumentException.class);
		check(changed, 200, "USD/KRW=?", NumberFormatException.class);
	}
}

@Test
void statusWinsOverPlausibleBody() {
	for (boolean changed : new boolean[] {false, true})
		check(changed, 503, "USD/KRW=1300", RateUnavailable.class);
}
}
```

503에 정상처럼 보이는 본문을 넣었기 때문에 상태 처리를 누락한 구현은 1,300을 반환하며 실패한다. `verify()`는 기대한 요청이 실제로 있었는지 확인한다. 연결 자체를 대체한 테스트이므로 TLS 연결이나
소켓 시간 제한까지 확인하지는 않는다. 그런 문제는 실제 전송 계층을 쓰는 별도 시험에서 재현한다.

![요청 실패와 응답 해석 실패의 구분. 같은 URI에 대한 모의 응답에서 상태, 통화쌍, 숫자를 각각 바꾼다. 200 응답에 USD와 KRW의 환율 1300이 오면 세 검사를 통과하고 숫자 1300을 반환한다.](image/26_fetch_parse.png)

> [!NOTE]
>
**근거** [Spring 6.2 · MockRestServiceServer](https://github.com/spring-projects/spring-framework/blob/v6.2.19/spring-test/src/main/java/org/springframework/test/web/client/MockRestServiceServer.java) · [Spring 6.2 · MockRestServiceServer](https://github.com/spring-projects/spring-framework/blob/v6.2.19/framework-docs/modules/ROOT/pages/testing/spring-mvc-test-client.adoc) · [JUnit 5.12.2 · 예외 검증](https://docs.junit.org/5.12.2/user-guide/)
