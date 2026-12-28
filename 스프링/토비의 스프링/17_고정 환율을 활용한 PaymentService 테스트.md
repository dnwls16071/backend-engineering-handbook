# 고정 환율을 활용한 PaymentService 테스트

결제 준비 결과가 어제는 2,600원이고 오늘은 2,800원이다. 환산식이 바뀌었을까, 환율이 달라진 걸까? 이 질문을 한 번에 풀려고 매번 시세를 조회하면 실패 원인을 구별하기 어렵다. 환율을 제공하는 객체와
환율을 적용하는 객체를 분리해 한쪽씩 바꿔 본다.

## 1. 서비스가 환율의 출처를 결정하던 코드

아래 두 블록은 Java 21, JUnit Jupiter 5.12.2용 `Chapter17Test.java`다. 변경 전에는 결제 서비스가 직접 환율표를 만든다. 예제의 환율표는 네트워크 대신 고정값을 사용하지만,
호출자가 조회 결과를 선택할 수 없다는 제약은 같다. [공통 실행 설정](01_객체와%20의존%20관계의%20이해.md#5-47편의-예제를-같은-프로젝트에서-실행한다)

```java
import java.math.BigDecimal;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.*;

class Chapter17Test {
    static class RateTable {
        BigDecimal read() { return new BigDecimal("1300"); }
    }

    static class Before {
        BigDecimal prepare(BigDecimal usd) {
            return usd.multiply(new RateTable().read());
        }
    }

    interface ExRateProvider {
        BigDecimal usdToKrw();
    }

    record PaymentService(ExRateProvider rates) {
        BigDecimal prepare(BigDecimal usd) {
            return usd.multiply(rates.usdToKrw());
        }
    }
```

변경 후에는 생성자가 `ExRateProvider`를 받는다. 기존 환율표를 유지할 때는 `new RateTable()::read`를 연결한다. 1,400원으로 바꿔 보려면 테스트가 해당 값을 반환하는 함수를
넣는다. `prepare`의 호출자는 두 경우 모두 달러 금액만 전달한다. 제공자의 선택 시점은 객체 조립으로, 실제 조회 시점은 결제 준비 호출로 떨어져 있다.

> [!NOTE]
>
**근거** [Martin Fowler · 생성자 주입](https://martinfowler.com/articles/injection.html) · [Martin Fowler · 테스트 대역](https://martinfowler.com/articles/mocksArentStubs.html) · [Java 21 · BigDecimal](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/math/BigDecimal.html)

## 2. 한 입력은 유지하고 환율만 바꾼다

```java
    @Test
    void preservesTheOriginalTableResult() {
        var usd = new BigDecimal("2");
        var service = new PaymentService(new RateTable()::read);
        var expected = new BigDecimal("2600");
        assertEquals(expected, new Before().prepare(usd));
        assertEquals(expected, service.prepare(usd));
    }

    @Test
    void usesTheInjectedRate() {
        var service = new PaymentService(() -> new BigDecimal("1400"));
        assertEquals(new BigDecimal("2800"),
                service.prepare(new BigDecimal("2")));
    }

    @Test
    void keepsTheDecimalRepresentationOfTheProduct() {
        var service = new PaymentService(() -> new BigDecimal("1300"));
        var amount = service.prepare(new BigDecimal("2.00"));
        assertEquals(0, amount.compareTo(new BigDecimal("2600")));
        assertEquals(new BigDecimal("2600.00"), amount);
    }

    @Test
    void propagatesRateFailure() {
        var outage = new IllegalStateException("rate unavailable");
        var service = new PaymentService(() -> { throw outage; });
        var usd = new BigDecimal("2");
        var actual = assertThrows(IllegalStateException.class,
                () -> service.prepare(usd));
        assertSame(outage, actual);
    }
}
```

첫 테스트는 변경 전후에 같은 결과가 나오는지, 두 번째 테스트는 새로 넣은 환율이 실제 계산에 쓰이는지 구분한다. 첫 테스트만 통과한 상태에서 서비스가 여전히 `new RateTable()`을 호출하는 실수를 할
수 있다. 두 번째 테스트에서 2,800원 대신 2,600원이 나오면 연결한 제공자를 건너뛴 곳부터 찾는다.

마지막 테스트는 조회 예외를 그대로 전달하기로 한 예시 계약이다. 예외를 잡아 0원을 반환하면 환율 조회 장애가 정상 금액으로 보인다. 호출자에게 별도 결제 예외를 약속한다면 그 타입과 원인을 단언하도록 바꾼다. 이
코드는 계산값만 반환하므로 저장이나 외부 발행 여부까지 증명하지는 않는다.

> [!NOTE]
>
**근거** [JUnit 5.12.2 · 단언](https://docs.junit.org/5.12.2/user-guide/#writing-tests-assertions) · [JUnit 5.12.2 · 예외 검증](https://docs.junit.org/5.12.2/api/org.junit.jupiter.api/org/junit/jupiter/api/Assertions.html) · [Martin Fowler · 테스트 대역](https://martinfowler.com/articles/mocksArentStubs.html)

## 3. 2,600과 2,600.00은 언제 같은 결과인가?

`BigDecimal`을 별도의 반올림 없이 곱하면 결과의 스케일은 두 피연산자 스케일의 합이다. `2.00`과 `1300`을 곱한 `2600.00`은 `2600`과 수치가 같아 `compareTo`가 0을
돌려준다. 반면 `equals`는 스케일도 비교하므로 두 객체를 다르다고 본다.

| 검사하려는 계약    | 예시 입력과 기대        | 단언을 고르는 이유                                |
|--------------------|-------------------------|---------------------------------------------------|
| 환산한 수치        | 2.00달러에서 2,600원    | 수치만 중요하면 `compareTo`의 결과를 검사한다.    |
| 표현을 포함한 계산 | 2.00달러에서 `2600.00`  | 소수 자릿수도 계약이면 객체를 직접 비교한다.      |
| 실제 청구 단위     | 소수 금액이 생기는 환율 | 자릿수와 반올림 시점을 정한 뒤 경계값을 추가한다. |

이 실습은 환산 원값만 계산한다. 정산 과정의 반올림 규칙, 외부 제공자의 응답 형식, 시세의 유효 기간은 각각 다른 입력이 있어야 확인할 수 있다. 특히 반환값을 임의로 정한 스텁으로 외부 서비스의 통화 방향까지
검증했다고 볼 수 없다.

![어떤 값까지 같아야 하는가. 계산 결과 2600.00을 정수 표기의 기대값 2600과 비교한다. 표시 자릿수까지 요구한다면 기대값을 2600.00으로 써서 equals로 검사한다.](image/17_decimal_scale.png)

> [!NOTE]
>
**근거** [Java 21 · BigDecimal](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/math/BigDecimal.html) · [JUnit 5.12.2 · 단언](https://docs.junit.org/5.12.2/user-guide/#writing-tests-assertions) · [Martin Fowler · 테스트 대역](https://martinfowler.com/articles/mocksArentStubs.html)
