# AspectJ Annotations in Spring AOP

`@Aspect`와 어드바이스 애노테이션은 적용 조건과 실행할 로직을 함께 선언하는 방법이다. Spring은 등록된 애스펙트를 읽고 적합한 빈을 프록시로 감싼다. Java 설정에서는 `@EnableAspectJAutoProxy`를 사용할 수 있으며, 실행 클래스패스에 AspectJ Weaver 라이브러리가 필요하다.

## 1. 조회에 측정 어드바이스 연결

```java
@Aspect
public class QuoteTimingAspect {
    @Around("execution(* example.pricing..*.quote(..))")
    public Object measure(ProceedingJoinPoint joinPoint) throws Throwable {
        long started = System.nanoTime();
        try {
            return joinPoint.proceed();
        } finally {
            System.getLogger("pricing").log(System.Logger.Level.DEBUG,
                "{0} took {1} ns", joinPoint.getSignature().toShortString(),
                System.nanoTime() - started);
        }
    }
}
```

```java
@Configuration(proxyBeanMethods = false)
@EnableAspectJAutoProxy
public class PricingAspectConfig {
    @Bean
    PriceLookup priceLookup() {
        return new FixedPriceLookup();
    }

    @Bean
    QuoteTimingAspect quoteTimingAspect() {
        return new QuoteTimingAspect();
    }
}
```

`PriceLookup`과 구현은 `example.pricing` 패키지에 둔다. `@Aspect`는 애스펙트를 표시하므로, 예제처럼 `@Bean`으로 등록하거나 스캔 대상이 되도록 `@Component`를 함께 붙인다. `@Around`가 `proceed()`의 반환값을 돌려주어 원래 조회 계약을 유지한다.

![등록한 애스펙트의 Around가 일치하는 가격 조회를 실행하고 성공과 실패 양쪽에서 시간을 기록하는 흐름](image/07_aspectj_around_quote_timing.png)

**공식 문서** [Spring Framework 6.2 · @AspectJ 지원 활성화](https://docs.spring.io/spring-framework/reference/6.2/core/aop/ataspectj/aspectj-support.html) · [Spring Framework 6.2 · 애스펙트 선언](https://docs.spring.io/spring-framework/reference/6.2/core/aop/ataspectj/at-aspectj.html) · [Spring Framework 6.2 · Around Advice](https://docs.spring.io/spring-framework/reference/6.2/core/aop/ataspectj/advice.html) · [Java 17 언어 명세 · finally 실행](https://docs.oracle.com/javase/specs/jls/se17/html/jls-14.html#jls-14.20.2)

## 2. 빈 조회부터 실제 호출까지

컨테이너에서 `PriceLookup`을 받은 호출자가 `quote()`를 호출하면, 프록시가 적용할 어드바이스를 실행한다. 애스펙트 선언을 읽는 작업과 프록시에서 메서드를 가로채는 작업은 실행 과정의 서로 다른 단계다. 테스트는 `new FixedPriceLookup()`의 호출과 컨테이너에서 받은 빈의 호출을 각각 확인할 수 있다.

![@EnableAspectJAutoProxy 구성에서 Spring은 등록된 QuoteTimingAspect 타입의 @Around 메서드를 Advisor로 만들고, FixedPriceLookup에 적용할 Advisor를 골라 프록시를 준비한다. 실행 시 PriceLookup 프록시가 measure()를 호출하고 proceed()가 대상 조회로 진행한다.](image/07_aspect_advisor_registration_and_invocation.png)

**공식 문서** [Spring Framework 6.2 · Spring AOP 프록시 호출 구조](https://docs.spring.io/spring-framework/reference/6.2/core/aop/proxying.html) · [애스펙트 검색](https://github.com/spring-projects/spring-framework/blob/v6.2.19/spring-aop/src/main/java/org/springframework/aop/aspectj/annotation/BeanFactoryAspectJAdvisorsBuilder.java#L81-L114) · [애스펙트 어드바이저 생성](https://github.com/spring-projects/spring-framework/blob/v6.2.19/spring-aop/src/main/java/org/springframework/aop/aspectj/annotation/ReflectiveAspectJAdvisorFactory.java#L114-L138) · [자동 프록시 생성기의 후보 검색](https://github.com/spring-projects/spring-framework/blob/v6.2.19/spring-aop/src/main/java/org/springframework/aop/aspectj/annotation/AnnotationAwareAspectJAutoProxyCreator.java#L71-L89) · [빈별 어드바이저 선택](https://github.com/spring-projects/spring-framework/blob/v6.2.19/spring-aop/src/main/java/org/springframework/aop/framework/autoproxy/AbstractAdvisorAutoProxyCreator.java#L69-L103)
