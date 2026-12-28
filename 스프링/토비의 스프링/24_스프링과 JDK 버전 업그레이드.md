# 스프링과 JDK 버전 업그레이드

개발 PC에서 테스트가 통과했는데 배포한 서버에서 애플리케이션이 시작하지 않는다. 코드에 적힌 자바 버전, 컴파일러가 만든 클래스가 요구하는 버전, 실제로 클래스를 읽은 JVM은 서로 다른 정보다. 결제 계산이
그대로인 상태에서 어떤 조합을 시험했는지부터 남겨야 한다.

## 1. 버전을 한 축씩 바꿔 실패 구간을 좁힌다

실습 목표는 Java 21, Spring Framework 6.2.19, JUnit Jupiter 5.12.2다. Spring Framework 6 계열의 Java 기준선은 17이다. 이 프로젝트가 Java 21을
택한 것은 실습의 결정이다. 기존 프로젝트가 Spring 5와 더 오래된 JDK라면 현재 의존성이 허용하는 중간 조합부터 따로 확인해야
한다. [공통 실행 설정](01_객체와%20의존%20관계의%20이해.md#5-47편의-예제를-같은-프로젝트에서-실행한다)

다음은 Maven Compiler Plugin 3.14.1을 사용하고 Spring 모듈의 버전이 `spring.version` 속성을 참조하는 실습 프로젝트의 변경 예다. 먼저 같은 Spring 버전을 유지하고
컴파일러 및 테스트 JVM을 21로 맞춘다. 그다음 컴파일 대상을 21로 바꾸고 마지막에 Spring 모듈을 함께 올린다.

```diff
 <properties>
-    <maven.compiler.release>17</maven.compiler.release>
-    <spring.version>6.2.11</spring.version>
+    <maven.compiler.release>21</maven.compiler.release>
+    <spring.version>6.2.19</spring.version>
 </properties>
```

`javac --release`는 지정한 릴리스의 언어 규칙과 컴파일 대상, 사용할 수 있는 플랫폼 API 범위를 정한다. 빌드에 쓰이는 JDK나 서버의 JVM을 설치하고 교체하는 설정은 아니다. 예를 들어 JDK
21로 컴파일하더라도 대상을 17로 유지한 단계와 대상을 21로 바꾼 단계는 서로 다르게 기록한다.

![실패한 변경을 좁히는 업그레이드 순서. 아래는 검증 계획이다. 실습 테스트는 마지막 조합의 버전과 동작을 확인한다. 각 단계에서 같은 환산 테스트를 반복한다. 버전을 고정한 단언은 해당 단계의 목표값에 맞춘다.](image/24_upgrade_axes.png)

> [!NOTE]
>
**근거** [Spring 6.2.19 · 실행 환경](https://github.com/spring-projects/spring-framework/blob/v6.2.19/framework-docs/modules/ROOT/pages/overview.adoc) · [JDK 21 · javac](https://docs.oracle.com/en/java/javase/21/docs/specs/man/javac.html) · [Maven Compiler Plugin · release](https://maven.apache.org/plugins/maven-compiler-plugin/examples/set-compiler-release.html)

## 2. 버전 확인과 동작 확인을 별도 테스트로 둔다

기존 테스트가 `new PaymentService(...)`로 계산만 검증했다면 프레임워크를 올린 뒤에도 설정 클래스가 로드되지 않는 문제를 놓친다. 아래 `Chapter24Test.java`는 직접 조립 경로를
남겨 두고 실제 컨테이너 조립 경로를 같은 기대값으로 검사한다. 이 예제의 테스트 JVM과 `spring-core` JAR 버전 검사값은 최종 조합에 고정했다.

```java
import java.math.BigDecimal;
import org.junit.jupiter.api.Test;
import org.springframework.context.annotation.*;
import org.springframework.core.SpringVersion;
import static org.junit.jupiter.api.Assertions.*;

class Chapter24Test {
    interface ExRateProvider { BigDecimal usdToKrw(); }

    record PaymentService(ExRateProvider rates) {
        BigDecimal prepare(BigDecimal usd) {
            return usd.multiply(rates.usdToKrw());
        }
    }

    @Configuration(proxyBeanMethods = false)
    static class Config {
        @Bean
        ExRateProvider rates() { return () -> new BigDecimal("1300"); }

        @Bean
        PaymentService paymentService(ExRateProvider provider) {
            return new PaymentService(provider);
        }
    }

    @Test
    void verifiesTheTargetTestRuntime() {
        assertEquals(21, Runtime.version().feature());
        assertEquals("6.2.19", SpringVersion.getVersion());
    }

    @Test
    void keepsTheContractWithDirectConstruction() {
        var service = new PaymentService(() -> new BigDecimal("1300"));
        assertEquals(new BigDecimal("2600"), service.prepare(new BigDecimal("2")));
    }

    @Test
    void keepsTheContractWithContainerWiring() {
        try (var context = new AnnotationConfigApplicationContext(Config.class)) {
            var service = context.getBean(PaymentService.class);
            assertEquals(new BigDecimal("2600"),
                    service.prepare(new BigDecimal("2")));
        }
    }
}
```

처음 두 중간 조합에서는 버전 검사값만 해당 단계의 목표로 바꾼다. 금액 기대값은 전 단계에서 2,600원으로 고정한다. `Runtime.version().feature()`는 테스트를 실행한 JVM의 주 버전을
알려준다. `SpringVersion.getVersion()`은 버전 정보를 구하지 못하면 `null`일 수 있다. 이 검사는 버전 식별이 가능한 배포 JAR을 전제로 하므로 그런 경우 실제로 로드한 파일과 패키징을
먼저 확인한다.

이 버전 검사는 실습 환경을 재현하는 용도다. 여러 JDK나 Spring 패치 버전을 지원하는 프로젝트라면 테스트가 목표로 삼는 버전을 실행 조합마다 따로 전달한다. `spring-core` 한 모듈의 값은
`spring-web`이나 `spring-jdbc` 버전까지 증명하지 않으므로 빌드가 실제로 선택한 의존성도 함께 보관한다.

> [!NOTE]
>
**근거** [Spring 6.2.19 · AnnotationConfigApplicationContext](https://docs.spring.io/spring-framework/docs/6.2.19/javadoc-api/org/springframework/context/annotation/AnnotationConfigApplicationContext.html) · [Spring 6.2.19 · SpringVersion](https://docs.spring.io/spring-framework/docs/6.2.19/javadoc-api/org/springframework/core/SpringVersion.html) · [Java 21 · Runtime.Version](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/lang/Runtime.Version.html) · [JUnit 5.12.2 · 단언](https://docs.junit.org/5.12.2/user-guide/#writing-tests-assertions)

## 3. 실패 유형마다 다음 검사를 다르게 고른다

| 처음 실패한 지점 | 먼저 비교할 항목                        | 후속 검사                                         |
|------------------|-----------------------------------------|---------------------------------------------------|
| 컴파일           | 컴파일러 버전, `--release`, 클래스 경로 | 사용한 API와 대상 릴리스 확인                     |
| 테스트 시작      | 테스트 JVM과 빌드 JVM, 런타임 의존성    | 클래스 로딩 오류의 첫 원인 확인                   |
| 컨텍스트 초기화  | 빈 후보와 설정, 선택된 Spring 모듈      | 20편처럼 작은 구성으로 재현                       |
| 실제 기능        | 동일 입력의 결과와 실패 응답            | 21편의 HTTP 상태 처리, 45편의 커밋·롤백 결과 비교 |

Spring 5에서 6으로 넘어오는 프로젝트에서는 Jakarta EE 패키지 전환도 별도 작업이다. 예를 들어 JPA 엔터티 애너테이션은 `javax.persistence.Entity`에서
`jakarta.persistence.Entity`로 이동하지만, Java SE의 `javax.sql.DataSource`는 Java 21에서도 유지된다. 모든 `javax`를 일괄 치환하면 관련 없는 코드까지
깨진다. 위 6.2 패치 간 변경에서는 이 전환을 다시 할 필요가 없다.

배포 전에는 동일 산출물로 서버의 실제 실행 버전과 시작 로그를 확인한다. 직접 생성과 빈 조립이 모두 성공해도 이 예제는 웹 서버나 DB를 열지 않았다. 마지막으로 검증한 조합을 남겨 둬야 새 버전에서만 실패한
요청을 재현하고 이전 버전으로 되돌린 뒤 같은 검사를 다시 수행할 수 있다.

> [!NOTE]
>
**근거** [Spring 6.2.19 · 실행 환경](https://github.com/spring-projects/spring-framework/blob/v6.2.19/framework-docs/modules/ROOT/pages/overview.adoc) · [JDK 21 · javac](https://docs.oracle.com/en/java/javase/21/docs/specs/man/javac.html) · [Java 21 · DataSource](https://docs.oracle.com/en/java/javase/21/docs/api/java.sql/javax/sql/DataSource.html)
