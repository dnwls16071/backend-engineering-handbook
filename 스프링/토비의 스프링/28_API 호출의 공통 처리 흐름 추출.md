# API 호출의 공통 처리 흐름 추출

두 API의 결과는 모두 달러당 1,300원이다. 한 곳은 `USD/KRW=1300`, 다른 곳은 `USD/KRW,1300`을 돌려준다. 두 번째 API를 붙인 뒤 첫 번째에서만 빈 본문 검사를 고쳤다면 같은 장애가
두 번째에서 다시 나온다. 어느 수준까지 공유하면 이런 누락을 막을 수 있을까?

## 1. 두 구현을 나란히 놓고 변하는 줄을 찾는다

이 장에서 `fetch`는 성공한 응답의 본문을 돌려주거나 HTTP 오류를 예외로 전파한다. 두 제공자의 이용 계약은 모두 빈 본문을 허용하지 않는다. 통화쌍은 고정하고 구분자는 다르게 둔다.

| 단계      | 제공자 A                   | 제공자 B                   |
|-----------|----------------------------|----------------------------|
| 주소 선택 | `/usd`                     | `/quote`                   |
| 본문 획득 | URI로 한 번 실행           | URI로 한 번 실행           |
| 빈 값     | `IllegalArgumentException` | `IllegalArgumentException` |
| 해석      | 등호 뒤 숫자               | 쉼표 뒤 숫자               |

다음 세 Java 블록은 Java 21, JUnit Jupiter 5.12.2에서 한 파일로 실행한다. 변경 전에도 숫자 해석은 별도 메서드다. 그런데 실행과 공백 검사는 여전히 두 군데에
존재한다. [공통 실행 설정](01_객체와%20의존%20관계의%20이해.md#5-47편의-예제를-같은-프로젝트에서-실행한다)

```java
import java.math.BigDecimal;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.*;
import java.net.URI;
import java.util.function.Function;
import java.util.ArrayList;

class Chapter28Test {
    static final URI A = URI.create("https://a.example.invalid/usd");
    static final URI B = URI.create("https://b.example.invalid/quote");

    static BigDecimal parse(String body, String prefix) {
        if (!body.startsWith(prefix)) throw new IllegalArgumentException("pair");
        return new BigDecimal(body.substring(prefix.length()));
    }

    static BigDecimal beforeA(Function<URI, String> fetch) {
        String body = fetch.apply(A);
        if (body == null || body.isBlank()) throw new IllegalArgumentException("empty");
        return parse(body, "USD/KRW=");
    }

    static BigDecimal beforeB(Function<URI, String> fetch) {
        String body = fetch.apply(B);
        if (body == null || body.isBlank()) throw new IllegalArgumentException("empty");
        return parse(body, "USD/KRW,");
    }
```

> [!NOTE]
>
**근거** [Fowler · Extract Function](https://refactoring.com/catalog/extractFunction.html) · [Cockburn · Ports and Adapters](https://alistair.cockburn.us/hexagonal-architecture)

## 2. 실행과 검사를 묶고 해석은 마지막에 호출한다

```java
    static BigDecimal execute(URI uri, Function<URI, String> fetch,
                              Function<String, BigDecimal> extract) {
        String body = fetch.apply(uri);
        if (body == null || body.isBlank()) throw new IllegalArgumentException("empty");
        return extract.apply(body);
    }

    static BigDecimal afterA(Function<URI, String> fetch) {
        return execute(A, fetch, body -> parse(body, "USD/KRW="));
    }

    static BigDecimal afterB(Function<URI, String> fetch) {
        return execute(B, fetch, body -> parse(body, "USD/KRW,"));
    }
```

`afterB`를 호출하면 먼저 B의 URI와 두 함수가 준비된다. 이 시점에는 아직 숫자를 읽지 않았다. `execute` 안에서 `fetch.apply(B)`가 성공하고 공백 검사를 통과해야
`extract.apply(body)`가 호출된다. 실행자가 예외를 던지면 검사와 추출은 모두 건너뛴다.

문자열 치환으로 쉼표를 모두 등호로 바꾸면 어떨까? 구분자가 숫자 안에서도 쓰이는 형식이 들어오면 데이터까지 변한다. 예제에서는 문법을 아는 쪽에 해석을 남기고 공통 메서드는 본문의 존재만 확인한다.

![공통 실행 순서에서 본문 검사의 위치. 공급자별 주소와 추출기가 달라도 빈 본문 정책은 execute에 모인다. 접두사 검사에 도달하기 전에 비어 있는 응답을 가려낸다.](image/28_shared_validation.png)

> [!NOTE]
>
**근거** [Java 21 · Function](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/function/Function.html) · [Fowler · Extract Function](https://refactoring.com/catalog/extractFunction.html)

## 3. 성공값이 같아도 잘못된 선택을 잡는 테스트

```java
    @Test void sameAmountButDifferentEndpoints() {
        var calls = new ArrayList<URI>();
        Function<URI, String> fetch = uri -> {
            calls.add(uri);
            return uri.equals(A) ? "USD/KRW=1300" : "USD/KRW,1300";
        };
        assertEquals(beforeA(fetch), afterA(fetch));
        assertEquals(beforeB(fetch), afterB(fetch));
        assertEquals(java.util.List.of(A, A, B, B), calls);
        assertThrows(IllegalArgumentException.class, () -> afterA(u -> "USD/KRW,1300"));
    }

    @Test void emptyBodyStopsBeforeParsing() {
        var error = assertThrows(IllegalArgumentException.class,
            () -> execute(B, u -> " ", body -> fail("unexpected parse")));
        assertEquals("empty", error.getMessage());
        assertThrows(NumberFormatException.class, () -> afterA(u -> "USD/KRW=?"));
    }
}
```

두 주소가 모두 1,300을 반환하므로 결과값만 검사하면 B 요청이 A로 잘못 가도 통과할 수 있다. 주소 목록을 검사하면 호출을 두 번 한 결함까지 드러난다. 두 번째 테스트의 추출기는 한 번이라도 불리면 테스트를
실패시켜 잘못된 순서를 잡는다.

### 실패하는 입력을 순서대로 통과시켜 본다

실행자가 `USD/KRW=?`를 반환하면 공백 검사까지 통과하고 `BigDecimal`을 만드는 순간 실패한다. 이 경우에 호출 기록은 실행 한 번과 추출 한 번이다. 공백 하나라면 실행 한 번만 남고, 실행자가
HTTP 오류를 던지면 본문 자체가 없다. 세 상황을 모두 ‘환율 오류’로만 기록하면 운영 중 구분하기 어렵다.

공통 메서드에 실패 관측을 추가한다면 `실행 실패`, `빈 본문`, `추출 실패`를 분리해 본다. 예를 들어 A와 B 모두 실행에는 성공하고 B에서만 추출 오류가 증가한다면 공통 전송 설정보다 B의 최근 응답 표본과
문법 변경을 먼저 조사하는 편이 합리적이다.

이 구조의 한계는 오류 해석이 서로 달라질 때 보인다. A에서 빈 본문이 데이터 오류이고 B에서는 휴장일을 뜻한다면, 공통 검사에서 예외를 던지는 순간 B의 의미를 잃는다. 그때는 본문 검사를 각 추출기로 옮기거나
휴장일을 표현할 반환 계약부터 정해야 한다.

> [!NOTE]
>
**근거** [JUnit 5.12.2 · 예외 검증](https://docs.junit.org/5.12.2/user-guide/) · [Robert C. Martin · Open–Closed Principle](https://blog.cleancoder.com/uncle-bob/2014/05/12/TheOpenClosedPrinciple.html)
