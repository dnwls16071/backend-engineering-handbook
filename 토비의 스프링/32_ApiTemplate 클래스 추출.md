# ApiTemplate 클래스 추출

환율 조회는 본문에서 `BigDecimal`을 얻고, 같은 응답을 확인하는 점검 도구는 원문 일부를 문자열로 표시한다. 두 기능 모두 URI로 한 번 호출하고 결과를 변환한다. 공통 호출 순서를 묶되 템플릿에 통화
이름이나 반환 타입을 고정하지 않으려면 무엇을 인자로 받아야 할까?

## 1. 두 호출자가 각각 실행 순서를 소유한다

아래는 Java 21과 JUnit Jupiter 5.12.2에서 한 파일로 실행할 세 블록이다. 실행자와 추출기의 함수 모양은 각각 `URI → String`과 `String → 결과`다. 중복된 부분을 찾기 위해
결과를 지역 변수에 풀어 썼다. [공통 실행 설정](01_객체와%20의존%20관계의%20이해.md#5-47편의-예제를-같은-프로젝트에서-실행한다)

```java
import java.math.BigDecimal;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.*;
import java.net.URI;
import java.util.ArrayList;
import java.util.List;
import java.util.function.Function;

class Chapter32Test {
    static BigDecimal extractRate(String body) {
        if (body == null || !body.startsWith("USD/KRW="))
            throw new IllegalArgumentException("pair");
        return new BigDecimal(body.substring(8));
    }
    static final URI URL = URI.create("https://rates.example.invalid/usd");

    static BigDecimal beforeQuote(URI url, Function<URI, String> fetch) {
        String body = fetch.apply(url);
        return extractRate(body);
    }

    static String beforePreview(URI url, Function<URI, String> fetch) {
        String body = fetch.apply(url);
        return body.substring(0, 3);
    }
```

두 메서드에는 `fetch.apply(url)` 한 줄만 겹친다. 이 정도의 중복만으로 객체를 늘릴 필요는 적다. 여기서는 다음 요구가 추가됐다고 하자. 두 경로 모두 응답이 없는 경우 변환을 시작하지 않고 같은
오류를 남겨야 한다. 중복된 한 줄을 지나고 나서 검사해야 하므로 실행과 추출 사이를 누가 관리할지가 중요해진다.

> [!NOTE]
>
**근거** [Fowler · Extract Function](https://refactoring.com/catalog/extractFunction.html) · [Java 21 · Function](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/function/Function.html)

## 2. 순서를 먼저 옮기고 빈 본문 규칙을 추가한다

```java
    static class ApiTemplate {
        <T> T execute(URI uri, Function<URI, String> fetch,
                     Function<String, T> extract) {
            String body = fetch.apply(uri);
            if (body == null || body.isBlank())
                throw new IllegalArgumentException("empty");
            return extract.apply(body);
        }
    }
```

![호출자가 URI, 실행자와 추출기를 ApiTemplate에 전달한다. 템플릿은 실행자에 URI를 넘겨 본문을 받고, 본문을 추출기에 넘겨 변환된 값을 받은 뒤 호출자에게 반환한다.](image/32_api_template_callbacks.png)

첫 단계에서는 검사문 없이 실행과 추출만 옮기고, 이전의 정상값과 숫자 오류를 확인한다. 두 번째 단계에서만 공백 검사를 넣는다. 예전 점검 도구는 공백 세 개를 그대로 표시할 수 있었다. 이제 같은 입력을
거부한다. 이 차이는 **의도한 계약 변경**이므로 기존 기능이 유지되는 테스트와 별개로 기록한다.

`T`는 호출별로 결정된다. 환율 계산은 `BigDecimal`을, 점검 도구는 `String`을 받는다. 본문 세 글자를 읽는 규칙은 점검 도구에만 있으므로 두 글자짜리 잘못된 본문을 처리하는 책임도 해당 추출기에
남는다. 템플릿이 모든 응답 구조를 미리 알아야 한다면 이 경계를 다시 검토한다.

> [!NOTE]
>
**근거** [Java 21 · Function](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/function/Function.html) · [Fowler · Extract Function](https://refactoring.com/catalog/extractFunction.html)

## 3. 무엇을 반환했는지와 무엇을 실행하지 않았는지 검사한다

```java
    final ApiTemplate template = new ApiTemplate();

    @Test void compareBothClients() {
        Function<URI, String> fetch = u -> "USD/KRW=1300";
        BigDecimal rate = template.execute(URL, fetch, Chapter32Test::extractRate);
        String preview = template.execute(URL, fetch, b -> b.substring(0, 3));
        assertEquals(beforeQuote(URL, fetch), rate);
        assertEquals(beforePreview(URL, fetch), preview);
        assertThrows(NumberFormatException.class, () ->
            template.execute(URL, u -> "USD/KRW=?", Chapter32Test::extractRate));
    }

    @Test void fetchOnceThenParseOnce() {
        var calls = new ArrayList<String>();
        BigDecimal rate = template.execute(URL,
            u -> { calls.add("fetch"); return "USD/KRW=1300"; },
            b -> { calls.add("parse"); return extractRate(b); });
        assertEquals(List.of("fetch", "parse"), calls);
        assertEquals(new BigDecimal("1300"), rate);
    }

    @Test void stopBeforeExtraction() {
        assertEquals("   ", beforePreview(URL, uri -> "   "));
        assertThrows(IllegalArgumentException.class,
            () -> template.execute(URL, uri -> "   ", b -> fail("parse")));
        var failure = new IllegalStateException("offline");
        assertSame(failure, assertThrows(IllegalStateException.class,
            () -> template.execute(URL, uri -> { throw failure; }, b -> fail("parse"))));
    }
}
```

### 재시도 위치가 결과를 바꾸는 예

조회 시각에 따라 환율이 달라지는 실행자를 가정한다. 첫 호출은 `USD/KRW=1300`, 다음 호출은 `USD/KRW=1305`를 돌려준다. 첫 추출 도중 결함이 발생했다면 무엇을 재현하고 싶은지에 따라 입력이
다르다.

| 목적                           | 다시 실행할 부분               | 2달러 기준 관찰 |
|--------------------------------|--------------------------------|-----------------|
| 원래 표본으로 수정한 파서 확인 | 보존한 첫 본문을 추출기에 전달 | 2,600원         |
| 최신 환율로 새 견적 생성       | 템플릿 전체 실행               | 2,610원         |

두 결과의 차이는 파서 수정 효과가 아니다. 두 번째 호출은 다른 시각의 자료를 읽었다. 변환 오류를 진단할 때 실제 응답을 재요청하기보다 비밀과 개인정보를 제외한 고정 표본을 준비해야 변경의 영향을 분리할 수
있다.

정상 호출에서는 `fetch → parse`가 한 번씩 남는다. 본문이 비면 추출기가 실행되지 않고, 실행자가 실패한 경우에는 원래 예외가 그대로 전달된다. 호출 횟수를 함께 검사하면 템플릿에서 모르고 실행을 두 번
해도 알아낼 수 있다. 실패한 변환을 다시 시도하려고 전체 `execute`를 반복하면 원격 요청까지 반복된다는 점도 이 순서에서 드러난다.

> [!NOTE]
>
**근거** [JUnit 5.12.2 · 예외 검증](https://docs.junit.org/5.12.2/user-guide/) · [Java 21 · Function](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/function/Function.html)
