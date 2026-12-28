# Clock을 활용한 시간 의존 로직 테스트

견적은 발급 후 30분 동안만 유효하다. 자정에 발급한 견적을 00시 30분 정각에 사용하면 받아줘야 할까? 이 예제에서는 **만료 시각과 같은 순간부터 거절**한다. 1초 전과 1초 뒤만 확인하면 정각에 생기는
비교 오류를 발견할 수 없다.

## 1. 시간을 읽는 곳을 먼저 찾는다

Java 21과 JUnit Jupiter 5.12.2에서 두 블록을 차례로 `Chapter22Test.java`에 넣는다. 기존 구현은 시작 시각과 만료 검사 시각을 모두 시스템에서 읽는다. 발급 직후 남은 시간을
정확히 1,800초로 검사하려 하면 두 호출 사이에 흐른 시간이 결과를 바꿀 수 있다. [공통 실행 설정](01_객체와%20의존%20관계의%20이해.md#5-47편의-예제를-같은-프로젝트에서-실행한다)

```java
import java.time.Clock;
import java.time.Instant;
import java.time.ZoneOffset;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.*;

class Chapter22Test {
    static class Before {
        final Instant expiresAt = Instant.now().plusSeconds(1800);

        boolean expired() {
            return !Instant.now().isBefore(expiresAt);
        }
    }

    record Quote(Instant issuedAt, Instant expiresAt) {
        static Quote issue(Clock clock) {
            var now = Instant.now(clock);
            return new Quote(now, now.plusSeconds(1800));
        }

        boolean expired(Clock clock) {
            return !Instant.now(clock).isBefore(expiresAt);
        }
    }
```

바꾼 코드에서는 발급할 때 시각을 한 번만 읽어서 `issuedAt`과 `expiresAt`을 계산한다. 견적이 보관하는 값은 두 시점이다. 나중에 사용 여부를 확인할 때는 그때의 시계를 다시 읽어야 한다. 발급용
고정 시계를 만료 확인에 계속 사용하면 아무리 여러 번 호출해도 시간은 흐르지 않는다.

운영 경로에서는 `Clock.systemUTC()`를 전달할 수 있고, 테스트는 `Clock.fixed`를 사용해 발급과 확인을 서로 다른 순간에 수행한다. 이미 생성한 견적의 만료 시각을 검사할 때마다 30분씩
다시 계산하지 않는 것이 핵심이다.

> [!NOTE]
>
**근거** [Java 21 · Clock](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/time/Clock.html) · [Java 21 · Instant](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/time/Instant.html)

## 2. 경계의 양쪽과 정확히 같은 시점을 검증한다

```java
    private static final Instant START = Instant.parse("2026-01-01T00:00:00Z");
    private static final Instant END = Instant.parse("2026-01-01T00:30:00Z");

    static Clock at(Instant time) {
        return Clock.fixed(time, ZoneOffset.UTC);
    }

    @Test
    void fixesTheDeadlineWhenIssued() {
        var quote = Quote.issue(at(START));
        assertEquals(START, quote.issuedAt());
        assertEquals(END, quote.expiresAt());
    }

    @Test
    void acceptsTheLastInstantBeforeExpiry() {
        var quote = Quote.issue(at(START));
        assertFalse(quote.expired(at(END.minusNanos(1))));
    }

    @Test
    void rejectsAtAndAfterExpiry() {
        var quote = Quote.issue(at(START));
        assertTrue(quote.expired(at(END)));
        assertTrue(quote.expired(at(END.plusNanos(1))));
        assertEquals(END, quote.expiresAt());
    }
}
```

첫 테스트의 기대 시각은 실제 계산식과 독립적으로 지정했다. 유효 기간을 실수로 1,801초로 바꾸면 발급 규칙부터 실패한다. 발급 테스트는 통과하고 정각에서만 실패한다면 비교 연산을 확인한다.

| 확인 시점              | `now.isBefore(expiresAt)` | `expired` |
|------------------------|---------------------------|-----------|
| 00:29:59.999999999 UTC | 참                        | 거짓      |
| 00:30:00 UTC           | 거짓                      | 참        |
| 00:30:00.000000001 UTC | 거짓                      | 참        |

비교를 `now.isAfter(expiresAt)`로만 바꾸면 정각에도 거짓이 되어 유효 기간이 달라진다. 위 세 검사에는 실제로 30분을 기다리는 코드가 없어서 같은 경계를 반복해 재현할 수 있다.

![만료 1나노초 전에는 유효하다. 만료 시각과 같아지는 순간부터 expired가 참이다.](image/22_expiry.png)

> [!NOTE]
>
**근거** [Java 21 · Instant](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/time/Instant.html) · [Java 21 · Clock](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/time/Clock.html) · [JUnit 5.12.2 · 단언](https://docs.junit.org/5.12.2/user-guide/#writing-tests-assertions)

## 3. 이 테스트에서 알 수 없는 시간 문제를 구분한다

예제의 규칙은 발급 순간부터 1,800초가 지났는지를 묻는다. “서울 영업일이 바뀌면 만료”로 바뀌면 자정 직전 발급한 견적은 30분을 다 쓰지 못할 수 있다. 그때는 업무 시간대와 날짜 경계가 입력에 추가돼야
한다.

나노초 차이를 쓴 이유는 비교의 경계를 분명히 드러내기 위해서다. 저장소를 거쳐 다시 읽은 만료 시각이 같은 정밀도를 유지한다는 뜻은 아니다. 저장 과정에서 시각이 달라질 여지가 있다면 실제로 기록한 값을 재조회한
뒤 그 경계에서도 승인과 거절을 구분하는지 별도로 확인한다.

> [!NOTE]
>
**근거** [Java 21 · Clock](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/time/Clock.html) · [Java 21 · Instant](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/time/Instant.html)
