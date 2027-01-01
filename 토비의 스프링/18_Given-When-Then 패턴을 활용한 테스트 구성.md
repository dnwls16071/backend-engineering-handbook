# Given-When-Then 패턴을 활용한 테스트 구성

“2달러를 환산하면 2,600원이 나온다”라는 테스트 이름만 보면 달러당 1,300원이라는 전제가 사라진다. 환율이 다른 두 계정에서 같은 테스트를 읽어야 한다면 어떤 값이 조건이고 무엇이 보장할 결과인지 코드에서
바로 찾을 수 있어야 한다.

## 1. 한 번 실행한 결과를 한 사례의 근거로 쓴다

변경 전에는 준비, 결제 호출, 결과 검사가 한 줄에 들어 있다. 두 번째 검사를 추가한 뒤에는 같은 메서드를 두 번 호출한다. 첫 호출이 정상이고 다음 호출에서 시세가 바뀌면 두 단언은 서로 다른 견적을 검사한다.

Java 21과 JUnit Jupiter 5.12.2로 실행한다. 두 블록을 순서대로 `Chapter18Test.java`에 넣는다. `before`는 비교를 위해 남긴 기존 검사이며 아래에서 새 테스트만
실행한다. [공통 실행 설정](01_객체와%20의존%20관계의%20이해.md#5-47편의-예제를-같은-프로젝트에서-실행한다)

```java
import java.math.BigDecimal;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.*;

class Chapter18Test {
    interface ExRateProvider { BigDecimal usdToKrw(); }

    record Quote(BigDecimal rate, BigDecimal krw) {}

    record PaymentService(ExRateProvider provider) {
        Quote prepare(BigDecimal usd) {
            if (usd.signum() <= 0) throw new IllegalArgumentException("usd");
            var rate = provider.usdToKrw();
            return new Quote(rate, usd.multiply(rate));
        }
    }

    void before() {
        var service = new PaymentService(() -> new BigDecimal("1300"));
        assertEquals(new BigDecimal("1300"),
                service.prepare(new BigDecimal("2")).rate());
        assertEquals(new BigDecimal("2600"),
                service.prepare(new BigDecimal("2")).krw());
    }
```

17편에서 원화 금액만 반환하던 예를 확장해 이 장에서는 적용한 환율도 견적에 담는다. 0 이하의 달러 금액은 환율을 조회하기 전에 거절한다고 정한다. 이 두 가지 업무 조건을 먼저 명시해야 어떤 동작을 한 번
수행할지 정할 수 있다.

> [!NOTE]
>
**근거** [Martin Fowler · Given When Then](https://martinfowler.com/bliki/GivenWhenThen.html) · [Java 21 · BigDecimal](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/math/BigDecimal.html)

## 2. Given, When, Then을 하나의 업무 질문에 맞춘다

```java
    @Test
    void quoteShowsTheRateUsedForConversion() {
        // Given
        var usd = new BigDecimal("2");
        var rate = new BigDecimal("1300");
        var service = new PaymentService(() -> rate);

        // When
        Quote quote = service.prepare(usd);

        // Then
        assertAll("한 견적에 표시된 환율과 금액",
                () -> assertEquals(rate, quote.rate()),
                () -> assertEquals(new BigDecimal("2600"), quote.krw()));
    }

    @Test
    void rejectsZeroBeforeRateLookup() {
        var service = new PaymentService(() -> {
            throw new AssertionError("환율 조회 전에 거절해야 한다");
        });

        var error = assertThrows(IllegalArgumentException.class,
                () -> service.prepare(BigDecimal.ZERO));

        assertEquals("usd", error.getMessage());
    }
}
```

첫 테스트의 `When`에서는 새 견적을 정확히 한 번 만든다. `assertAll`에 넘긴 두 검사는 같은 객체를 읽는다. 예를 들어 응답에서 환율은 1,300으로 맞지만 금액이 2,700이라면 계산식을 살펴본다.
환율도 1,350으로 다르면 왜 준비한 환율이 사용되지 않았는지부터 조사한다.

두 번째 테스트에서 업무상 거절은 성공한 테스트다. `assertThrows`가 호출을 감싸므로 실행과 관찰이 한 문장에 붙는다. 이때도 실행할 업무는 한 가지다. 조회가 일어나면 대역은
`AssertionError`를 던진다. 이 오류를 금액 오류로 오인하지 않도록 기대 타입은 `IllegalArgumentException`으로 한정한다.

![하나의 견적에 대한 두 가지 검증. Given에서 2달러와 환율 1,300원을 준비하고 When에서 견적을 한 번만 만든다. Then의 두 검사는 같은 Quote를 읽는다. 검증하는 도중 새 견적을 만들지 않는다.](image/18_one_quote.png)

> [!NOTE]
>
**근거** [JUnit 5.12.2 · 단언](https://docs.junit.org/5.12.2/user-guide/#writing-tests-assertions) · [JUnit 5.12.2 · 예외 검증](https://docs.junit.org/5.12.2/api/org.junit.jupiter.api/org/junit/jupiter/api/Assertions.html) · [Martin Fowler · Given When Then](https://martinfowler.com/bliki/GivenWhenThen.html)

## 3. 새 조건이 생기면 어느 부분을 바꿀까?

| 변경할 요구사항                   | 손댈 부분                                  | 그대로 둘 부분     |
|-----------------------------------|--------------------------------------------|--------------------|
| 새 환율 1,400원을 적용한다.       | Given의 환율과 Then의 2,800원              | 한 번의 견적 요청  |
| 조회 실패를 결제 오류로 전환한다. | 실패하는 대역과 기대 예외                  | 유효한 2달러 입력  |
| 환율을 캐시에서 가져온다.         | 캐시를 별도로 시험할 때만 준비 조건을 추가 | 환율과 금액의 관계 |

금액과 환율처럼 한 결과를 함께 설명하는 값은 같은 테스트에 둔다. 반대로 조회 실패 후 다시 시도하는 시나리오는 앞선 실패가 다음 호출에 어떤 영향을 주는지 보여줘야 하므로 별도 사례가 낫다. 주석을 지워도 준비한
조건, 일어난 사건, 남은 결과를 설명할 수 있는지 확인하면 불필요하게 긴 공통 준비 코드를 찾기 쉽다.

> [!NOTE]
>
**근거** [Martin Fowler · Given When Then](https://martinfowler.com/bliki/GivenWhenThen.html) · [Martin Fowler · 테스트 대역](https://martinfowler.com/articles/mocksArentStubs.html)
