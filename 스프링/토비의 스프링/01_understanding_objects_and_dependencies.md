# Understanding Objects and Dependencies

PaymentService가 환율을 얻어 결제 금액을 준비하는 작은 예로 시작한다. 이 객체는 환율 조회 기능을 호출하는 협력자에게 의존한다. 의존관계는 소스 코드가 참조하는 타입과 실행 중 사용하는 실제 객체를
나눠 볼 수
있다. [Martin Fowler · Dependency Injection](https://martinfowler.com/articles/injection.html)

## 1. 호출하는 책임과 구현이 바뀌는 위치를 찾는다

서비스가 내부에서 웹 환율 객체를 생성하면 네트워크 구현과 객체 생성 시점도 서비스에 들어온다. 환율만 필요한 코드에는 필요한 협력자를 전달하고, HTTP 호출을 바꿀 때나 테스트할 때 객체 조합을 교체할 수 있게
한다. [Martin Fowler · Dependency Injection](https://martinfowler.com/articles/injection.html)

## 2. 주제별 핵심 개념

| 주제      | 핵심 개념                                         | 근거                                                                                                                                                                                                                                                                                                                                                                  |
|-----------|---------------------------------------------------|-----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| 객체 설계 | 의존관계 주입, 싱글톤 레지스트리, DIP             | [Spring 6.2 IoC](https://docs.spring.io/spring-framework/reference/6.2/core/beans/introduction.html) · [Spring 6.2 Bean Scopes](https://docs.spring.io/spring-framework/reference/6.2/core/beans/factory-scopes.html) · [Cockburn · Ports and Adapters](https://alistair.cockburn.us/hexagonal-architecture?trk=public_post_comment-text)                             |
| 테스트    | 자동화 테스트, Clock으로 시간 테스트              | [JUnit 5.12.2 User Guide](https://docs.junit.org/5.12.2/user-guide/) · [Java 21 Clock](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/time/Clock.html)                                                                                                                                                                                             |
| 리팩터링  | 환율 조회 리팩터링, 템플릿 추출                   | [Martin Fowler · Extract Function](https://refactoring.com/catalog/extractFunction.html) · [Spring 6.2 REST Clients](https://docs.spring.io/spring-framework/reference/6.2/integration/rest-clients.html)                                                                                                                                                             |
| 예외 처리 | 예외 처리, 데이터 접근 예외 추상화                | [Java 21 JLS Exceptions](https://docs.oracle.com/javase/specs/jls/se21/html/jls-11.html) · [Spring 6.2 DAO Support](https://docs.spring.io/spring-framework/reference/6.2/data-access/dao.html)                                                                                                                                                                       |
| 트랜잭션  | 서비스 계층, 트랜잭션 추상화, 선언적 트랜잭션 AOP | [Martin Fowler · Service Layer](https://martinfowler.com/eaaCatalog/serviceLayer.html) · [Spring 6.2 Transaction Strategies](https://docs.spring.io/spring-framework/reference/6.2/data-access/transaction/strategies.html) · [Spring 6.2 @Transactional](https://docs.spring.io/spring-framework/reference/6.2/data-access/transaction/declarative/annotations.html) |

> **공식
> 문서** [Spring 6.2 IoC](https://docs.spring.io/spring-framework/reference/6.2/core/beans/introduction.html) · [Spring 6.2 DI](https://docs.spring.io/spring-framework/reference/6.2/core/beans/dependencies/factory-collaborators.html) · [Spring 6.2 Bean Scopes](https://docs.spring.io/spring-framework/reference/6.2/core/beans/factory-scopes.html) · [JUnit 5.12.2 User Guide](https://docs.junit.org/5.12.2/user-guide/) · [Java 21 Clock](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/time/Clock.html) · [Spring 6.2 REST Clients](https://docs.spring.io/spring-framework/reference/6.2/integration/rest-clients.html) · [Java 21 JLS Exceptions](https://docs.oracle.com/javase/specs/jls/se21/html/jls-11.html) · [Spring 6.2 DAO Support](https://docs.spring.io/spring-framework/reference/6.2/data-access/dao.html) · [Spring 6.2 Transaction Strategies](https://docs.spring.io/spring-framework/reference/6.2/data-access/transaction/strategies.html) · [Spring 6.2 @Transactional](https://docs.spring.io/spring-framework/reference/6.2/data-access/transaction/declarative/annotations.html)
