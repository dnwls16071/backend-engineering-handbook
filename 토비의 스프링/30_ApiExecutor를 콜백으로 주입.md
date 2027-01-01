# ApiExecutor를 콜백으로 주입

같은 URI로 환율을 읽되 결제 화면에서는 실시간 조회를, 정산 재현에서는 전날 보관한 응답을 사용한다고 하자. 두 경우의 숫자가 다를 수 있다. 한 객체의 실행자를 정산용으로 잠깐 바꿨다가 복구하는 방식이라면 그
사이 들어온 결제 요청도 전날 환율로 계산할 수 있다.

## 1. 객체가 생성될 때 실행 정책을 고정한 경우

다음 예에서 `ApiExecutor`는 성공 본문을 돌려주고 조회 실패는 `RateUnavailable`로 알린다. 실시간과 보관용 실행자를 나타내는 람다는 실습용 대역이다. URI와 응답 형식은 동일하게 유지한다.
Java 21과 JUnit Jupiter 5.12.2에서 세 코드 블록을 한 파일로 실행한다. [공통 실행 설정](01_객체와%20의존%20관계의%20이해.md#5-47편의-예제를-같은-프로젝트에서-실행한다)

```java
import java.math.BigDecimal;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.*;
import java.net.URI;
import java.net.http.HttpTimeoutException;

class Chapter30Test {
    static final URI URL = URI.create("https://rates.example.invalid/usd");

    @FunctionalInterface
    interface ApiExecutor { String fetch(URI uri); }
    static class RateUnavailable extends RuntimeException {
        RateUnavailable(Throwable cause) { super(cause); }
    }
    static BigDecimal extractRate(String body) {
        if (body == null || !body.startsWith("USD/KRW="))
            throw new IllegalArgumentException("pair");
        return new BigDecimal(body.substring(8));
    }

    record FixedProvider(ApiExecutor executor) {
        BigDecimal usdToKrw() {
            return extractRate(executor.fetch(URL));
        }
    }
```

`FixedProvider`를 실시간용과 정산용으로 하나씩 만들어도 된다. 용도가 호출자마다 고정되어 있다면 이 구성이 잘못된 선택을 줄인다. 반면 비교 보고서 하나를 만드는 동안 같은 계산을 여러 실행자에 적용해야
한다면 호출별 선택을 메서드의 인자로 드러내는 편이 이해하기 쉽다.

> [!NOTE]
>
**근거** [Fowler · 의존성 주입](https://martinfowler.com/articles/injection.html) · [Spring 6.2 · 생성자 주입](https://github.com/spring-projects/spring-framework/blob/v6.2.19/framework-docs/modules/ROOT/pages/core/beans/dependencies/factory-collaborators.adoc)

## 2. 콜백을 받는 쪽이 호출 순서를 정한다

```java
    static class RateLookup {
        BigDecimal execute(URI target, ApiExecutor executor) {
            String body = executor.fetch(target);
            return extractRate(body);
        }
    }
```

콜백은 호출자가 전달하고, 언제 실행할지는 `execute`의 본문이 정한다. `executor.fetch`가 반환해야 `extractRate`가 호출된다. 이 예제는 같은 호출 스택에서 실행되고 메서드가 끝나면
다음 호출에 쓸 실행자 필드가 남지 않는다. 콜백이라는 용어만으로 비동기 동작이 생기는 것은 아니다.

| 호출        | 실행자의 동작              | 관찰할 결과 |
|-------------|----------------------------|-------------|
| 결제        | 실시간 표본 `USD/KRW=1300` | 1,300       |
| 정산 재현   | 보관 표본 `USD/KRW=1280`   | 1,280       |
| 결제 재조회 | 다시 실시간 표본 사용      | 1,300       |

### 호출이 겹칠 때 공유 필드가 만드는 오류

실행자 선택을 `lookup.setExecutor(...)`와 `lookup.execute(...)` 두 호출로 쪼갰다고 가정하자. 다음 순서는 한 번의 실행자 교체가 다른 요청의 결제액까지 바꾸는 경로다.

1. 결제 요청 A가 실시간 실행자를 설정하고 잠시 멈춘다.
2. 보고서 B가 같은 객체에 보관 실행자를 설정한다.
3. A가 실행을 재개한다. 보관 실행자가 1,280을 반환하므로 2달러 견적은 2,560원이 된다. 고객이 받아야 할 실시간 견적과 40원 차이다.

호출 인자로 실행자를 받은 구조에서는 B가 무엇을 넘기든 A의 인자가 바뀌지 않는다. 반면 하나의 가변 실행자 내부에 날짜를 넣어 두 요청이 함께 바꾼다면 같은 문제가 더 안쪽에서 다시 생긴다.

실시간 요청이 실패했을 때 보관 응답을 자동으로 대신 사용하면 성공 횟수는 늘 수 있다. 하지만 견적의 기준 시각이 바뀐다. 여기에 그런 정책을 넣으려면 어느 시각까지의 응답을 허용하는지, 화면에서 출처를
표시할지부터 결정해야 한다. 실습은 대체 없이 실패를 전달한다.

> [!NOTE]
>
**근거** [Java 21 · 함수형 인터페이스](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/lang/FunctionalInterface.html) · [Fowler · 의존성 주입](https://martinfowler.com/articles/injection.html)

## 3. 호출 사이에 정책이 남는지, 실패가 바뀌는지 시험한다

```java
    @Test void selectPerCall() {
        ApiExecutor live = u -> "USD/KRW=1300";
        ApiExecutor saved = u -> "USD/KRW=1280";
        var lookup = new RateLookup();
        assertEquals(new FixedProvider(live).usdToKrw(), lookup.execute(URL, live));
        assertEquals(new BigDecimal("1280"), lookup.execute(URL, saved));
        assertEquals(new BigDecimal("1300"), lookup.execute(URL, live));
    }

    @Test void distinguishTimeoutFromMalformedData() {
        var cause = new HttpTimeoutException("rate request");
        ApiExecutor unavailable = u -> { throw new RateUnavailable(cause); };
        var lookup = new RateLookup();
        var failure = assertThrows(RateUnavailable.class,
            () -> lookup.execute(URL, unavailable));
        assertSame(cause, failure.getCause());
        assertThrows(NumberFormatException.class,
            () -> lookup.execute(URL, u -> "USD/KRW=?"));
    }
}
```

두 번째 테스트에서는 실제로 기다리지 않는다. 실행자 경계에서 이미 변환한 시간 초과를 전달하고, 같은 조회 코드가 본문 오류까지 시간 초과로 포장하지 않는지 본다. 콜백 자체가 공유된 가변 데이터를 읽는다면 인자로
전달해도 간섭할 수 있다. 호출별 값이 어느 객체에 저장되는지까지 확인해야 한다.

![하나의 RateLookup에 전달한 세 번의 콜백. 화살표는 시간 순서다. execute를 부를 때마다 그 호출에 쓸 실행자를 넘긴다. 세 번째 결과가 1,280원이면 앞선 호출의 선택이 남아 있는지 살펴본다.](image/30_per_call.png)

> [!NOTE]
>
**근거** [JUnit 5.12.2 · 예외 검증](https://docs.junit.org/5.12.2/user-guide/) · [Java 21 · Throwable](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/lang/Throwable.html)
