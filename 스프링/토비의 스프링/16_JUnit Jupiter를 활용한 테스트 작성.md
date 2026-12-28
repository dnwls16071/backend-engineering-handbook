# JUnit Jupiter를 활용한 테스트 작성

정수 나눗셈에서 10을 2로 나누면 5가 나온다. 그런데 0으로 나누는 검사가 아무 예외에도 실패하지 않는다면 테스트가 통과한 사실만으로 무엇을 보장할 수 있을까? JUnit Jupiter가 테스트를 발견하고 단언을
실행하는 과정과 예외가 발생해야 할 구간을 함께 살펴보자.

## 1. 예외를 잡기만 하는 검사에서 빠진 조건

Java 21과 JUnit Jupiter 5.12.2 기준이다. 두 Java 블록을 차례로 `Chapter16Test.java`에 넣는다. 변경 전 `oldCheck`는 0으로 나눌 때 발생한 오류를 받아들인다.
구현자가 0을 반환하도록 바꿨다고 가정해 보자. 이번에는 `catch`에 들어가지 않아도 메서드가 그대로
종료된다. [공통 실행 설정](01_객체와%20의존%20관계의%20이해.md#5-47편의-예제를-같은-프로젝트에서-실행한다)

```java
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.*;

class Chapter16Test {
    static int divide(int dividend, int divisor) {
        return dividend / divisor;
    }

    void oldCheck() {
        try {
            divide(10, 0);
        } catch (ArithmeticException expected) {
		}
    }

    private int dividend;

    @BeforeEach
    void setUp() {
        dividend = 10;
    }
```

또 다른 문제는 실행 경로다. 위의 `oldCheck`를 호출하는 코드가 없고 테스트 애너테이션도 없다. 클래스 이름이 `Test`로 끝난다고 모든 메서드를 테스트로 실행하지는 않는다. 이 실습에서는 JUnit
Jupiter 엔진이 `@Test` 메서드를 실행하도록 하고, 실행 보고서에서 실제 검사 수를 확인한다.

> [!NOTE]
>
**근거** [JUnit 5.12.2 · 테스트 작성](https://docs.junit.org/5.12.2/user-guide/#writing-tests) · [Java 21 · 정수 나눗셈](https://docs.oracle.com/javase/specs/jls/se21/html/jls-15.html#jls-15.17.2) · [JUnit 5.12.2 · 예외 검증](https://docs.junit.org/5.12.2/api/org.junit.jupiter.api/org/junit/jupiter/api/Assertions.html)

## 2. 성공값과 실패 타입을 별도로 고정한다

```java
    @Test
    void dividesEvenly() {
        assertEquals(5, divide(dividend, 2));
    }

    @Test
    void truncatesTheRemainderForPositiveInputs() {
        assertEquals(3, divide(dividend, 3));
    }

    @Test
    void rejectsZeroDivisor() {
        int divisor = 0;
        assertThrows(ArithmeticException.class,
                () -> divide(dividend, divisor));
    }
}
```

`assertEquals(expected, actual)`에서 5는 기대값, 실제 나눗셈 결과는 두 번째 인자다. 순서를 바꿔도 이 비교의 통과 여부는 같지만 실패 메시지에서 어느 쪽이 원래 요구사항인지 거꾸로
보인다. 두 번째 사례는 나누어떨어지는 입력만으로는 드러나지 않던 나머지 처리를 고정한다.

`assertThrows`는 지정한 타입이나 그 하위 타입의 예외가 발생해야 통과한다. 아무 예외가 없거나 다른 타입이면 실패한다. 정확히 같은 타입을 요구하는 계약에는 `assertThrowsExactly`를
사용할 수 있다. 특히 `Exception.class`로 범위를 넓히고 람다 안에서 입력 파싱까지 한다면 파싱 오류가 나눗셈 거절처럼 보일 수 있다. 그래서 입력은 바깥에서 만들고 람다에는 의도한 호출만 둔다.

![0으로 나눴는데 예외가 발생하지 않는다면. divide가 잘못 수정되어 숫자를 돌려주는 상황을 가정한다. 정상 구현은 ArithmeticException을 던지므로 assertThrows가 통과한다.](image/16_exception_assertion.png)

> [!NOTE]
>
**근거** [JUnit 5.12.2 · 단언](https://docs.junit.org/5.12.2/user-guide/#writing-tests-assertions) · [JUnit 5.12.2 · 예외 검증](https://docs.junit.org/5.12.2/api/org.junit.jupiter.api/org/junit/jupiter/api/Assertions.html) · [Java 21 · 정수 나눗셈](https://docs.oracle.com/javase/specs/jls/se21/html/jls-15.html#jls-15.17.2)

## 3. 테스트 인스턴스가 새로 만들어져도 공유되는 것

기본 수명 주기 `PER_METHOD`에서는 각 테스트 메서드마다 새 인스턴스를 만든다. 이 설정에서 위 세 테스트를 한 번씩 실행하면 `Chapter16Test` 인스턴스가 세 개 생기고 각 인스턴스의
`@BeforeEach`에서 `dividend`가 10이 된다. 클래스 또는 실행 환경에서 수명 주기를 바꾸면 이 가정도 달라진다.

| 저장 위치                 | 다음 테스트의 관찰 결과             | 격리 방법                                |
|---------------------------|-------------------------------------|------------------------------------------|
| 이 예제의 인스턴스 필드   | 매번 10에서 시작한다.               | 준비가 공통일 때만 초기화 메서드에 둔다. |
| 변경 가능한 `static` 필드 | 이전 실행이 남긴 값을 읽을 수 있다. | 각 테스트가 새 협력자를 만들게 한다.     |
| 외부 DB의 커밋된 행       | 인스턴스를 교체해도 행은 남는다.    | 독립 데이터나 정리 절차를 준비한다.      |

입력만 다른 정상 사례가 계속 늘어나면 `@ParameterizedTest`와 입력 공급자로 기대값 표를 옮길 수 있다. 예외 경로는 실패가 의미하는 바가 다르므로 여기서는 별도 테스트 이름을 유지한다. 정상 두
건과 거절 한 건의 실행 기록을 확인한 뒤 `oldCheck`는 제거해도 된다.

> [!NOTE]
>
**근거** [JUnit 5.12.2 · 테스트 인스턴스](https://docs.junit.org/5.12.2/user-guide/#writing-tests-test-instance-lifecycle) · [JUnit 5.12.2 · 테스트 작성](https://docs.junit.org/5.12.2/user-guide/#writing-tests) · [JUnit 5.12.2 · 매개변수화 테스트](https://docs.junit.org/5.12.2/user-guide/#writing-tests-parameterized-tests)
