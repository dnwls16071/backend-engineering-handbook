# 스프링 AOP와 @Transactional을 활용한 트랜잭션 관리

주문 `O17`을 저장한 직후 영수증 번호를 발급하지 못했다. 호출자는 예외를 받았는데 주문 조회 화면에는 한 건이 보인다. 46편에서 확인한 프록시를 실제로 통과했더라도 이런 일이 생긴다. **예외를 호출자에게
전파할지와 첫 INSERT를 취소할지는 별개의 결정**이기 때문이다.

## 1. 변경 전에는 체크 예외가 나와도 주문이 남는다

주문과 이력을 같은 DB에 저장하고 두 행을 한 단위로 다룬다고 가정한다. `ReceiptFailure`는 `Exception`을 직접 상속한 체크 예외다. 첫 INSERT 뒤 실패하는 경우를 재현하기 위해 예외를
던질 지점을 `write`에 고정한다. 외부 결제나 메일 발송 같은 작업은 이 실험에 포함하지 않는다.

> [!IMPORTANT]
> **실습** [공통 Maven 설정](01_객체와%20의존%20관계의%20이해.md#5-47편의-예제를-같은-프로젝트에서-실행한다)을 사용한다. 이 편의 Java 블록을 `Chapter47Test.java` 한
> 파일에 순서대로 넣고 [JUnit 테스트](https://maven.apache.org/surefire/maven-surefire-plugin/examples/junit-platform.html)를 실행한다.

```java
import javax.sql.DataSource;
import org.junit.jupiter.api.*;
import org.springframework.context.annotation.*;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.jdbc.datasource.DataSourceTransactionManager;
import org.springframework.jdbc.datasource.embedded.*;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.annotation.*;
import static org.junit.jupiter.api.Assertions.*;

class Chapter47Test {
    static class ReceiptFailure extends Exception {}
    enum Result { OK, REJECTED, BROKEN }

    static class Checkout {
        private final JdbcTemplate sql;
        Checkout(JdbcTemplate sql) { this.sql = sql; }

        @Transactional
        public void before(Result result) throws ReceiptFailure {
            write(result);
        }

        private void write(Result result) throws ReceiptFailure {
            sql.update("insert into orders values (?)", "O17");
            if (result == Result.REJECTED) throw new ReceiptFailure();
            if (result == Result.BROKEN) throw new IllegalStateException("broken");
            sql.update("insert into receipts values (?)", "O17");
        }
```

전역 규칙을 바꾸지 않은 Spring 6.2의 기본 설정은 `RuntimeException`과 `Error`를 롤백 대상으로 취급한다. 이 예제의 `ReceiptFailure`는 기본 롤백 대상에서 빠진다. 다른
실패나 롤백 표시가 없다면 프록시는 커밋하고 원래 예외를 호출자에게 전달한다. 예외 타입만 검사하면 주문이 저장됐는지 알 수 없다.

> [!NOTE]
>
**근거** [Spring 6.2.19 · Rolling Back a Declarative Transaction](https://github.com/spring-projects/spring-framework/blob/v6.2.19/framework-docs/modules/ROOT/pages/data-access/transaction/declarative/rolling-back.adoc) · [Spring 6.2.19 · Using @Transactional](https://github.com/spring-projects/spring-framework/blob/v6.2.19/framework-docs/modules/ROOT/pages/data-access/transaction/declarative/annotations.adoc) · [Spring 6.2.19 · Using JdbcTemplate](https://github.com/spring-projects/spring-framework/blob/v6.2.19/framework-docs/modules/ROOT/pages/data-access/jdbc/core.adoc)

## 2. 변경 후에는 주문 접수 경계에 취소 조건을 선언한다

`rollbackFor`에 업무 예외 타입을 지정한다. `write`는 여전히 일반 내부 호출이다. 진입 메서드 `place`에 적용된 트랜잭션이 두 쓰기를 감싸므로 `write`에 별도 조언을 적용할 필요가 없다.
트랜잭션 매니저와 `JdbcTemplate`에는 같은 데이터 소스를 넘긴다.

```java
        @Transactional(rollbackFor = ReceiptFailure.class)
        public void place(Result result) throws ReceiptFailure {
            write(result);
        }
    }

    @Configuration(proxyBeanMethods = false)
    @EnableTransactionManagement
    static class Config {
        @Bean(destroyMethod = "shutdown")
        EmbeddedDatabase db() {
            return new EmbeddedDatabaseBuilder().generateUniqueName(true)
                .setType(EmbeddedDatabaseType.H2).build();
        }
        @Bean PlatformTransactionManager txManager(DataSource db) {
            return new DataSourceTransactionManager(db);
        }
        @Bean JdbcTemplate sql(DataSource db) { return new JdbcTemplate(db); }
        @Bean Checkout checkout(JdbcTemplate sql) { return new Checkout(sql); }
    }
    final AnnotationConfigApplicationContext ctx =
        new AnnotationConfigApplicationContext(Config.class);
    final Checkout checkout = ctx.getBean(Checkout.class);
    final JdbcTemplate sql = ctx.getBean(JdbcTemplate.class);
    @BeforeEach void createTables() {
        sql.execute("create table orders(id varchar(12) primary key)");
        sql.execute("create table receipts(id varchar(12) primary key)");
    }
    @AfterEach void close() { ctx.close(); }
```

실행 순서는 프록시 진입, 트랜잭션 시작, 대상 호출, 정상 반환 또는 예외에 따른 종료 처리, 호출자 복귀 순이다. 이 순서는 바깥 트랜잭션이 없는 이번 설정을 전제로 한다. 이미 열린 트랜잭션에
`REQUIRED`로 참여하면 물리적인 커밋은 바깥 경계까지 미뤄진다.

> [!NOTE]
>
**근거** [Spring 6.2.19 · Using @Transactional](https://github.com/spring-projects/spring-framework/blob/v6.2.19/framework-docs/modules/ROOT/pages/data-access/transaction/declarative/annotations.adoc) · [Spring 6.2.19 · Rolling Back a Declarative Transaction](https://github.com/spring-projects/spring-framework/blob/v6.2.19/framework-docs/modules/ROOT/pages/data-access/transaction/declarative/rolling-back.adoc) · [Spring 6.2.19 · Using DataSourceUtils](https://github.com/spring-projects/spring-framework/blob/v6.2.19/framework-docs/modules/ROOT/pages/data-access/jdbc/connections.adoc) · [Spring 6.2.19 · Understanding PROPAGATION_REQUIRED](https://github.com/spring-projects/spring-framework/blob/v6.2.19/framework-docs/modules/ROOT/pages/data-access/transaction/declarative/tx-propagation.adoc) · [Spring 6.2.19 · Understanding AOP Proxies](https://github.com/spring-projects/spring-framework/blob/v6.2.19/framework-docs/modules/ROOT/pages/core/aop/proxying.adoc)

## 3. 예외와 DB 행 수를 한 쌍으로 검증한다

```java
    void assertRows(int orders, int receipts) {
        assertEquals(orders, sql.queryForObject("select count(*) from orders",
                                               Integer.class));
        assertEquals(receipts, sql.queryForObject("select count(*) from receipts",
                                                 Integer.class));
    }

    @Test void checkedExceptionAloneDoesNotCancel() {
        assertThrows(ReceiptFailure.class, () -> checkout.before(Result.REJECTED));
        assertRows(1, 0);
    }
    @Test void businessFailureCancelsOrder() {
        assertThrows(ReceiptFailure.class, () -> checkout.place(Result.REJECTED));
        assertRows(0, 0);
    }
    @Test void runtimeFailureStillCancelsOrder() {
        assertThrows(IllegalStateException.class, () -> checkout.place(Result.BROKEN));
        assertRows(0, 0);
    }
    @Test void successCommitsBoth() throws ReceiptFailure {
        checkout.place(Result.OK);
        assertRows(1, 1);
    }
}
```

| 진입점과 입력      | 호출자가 본 결과        | 주문 / 이력 | 확인한 규칙                      |
|--------------------|-------------------------|-------------|----------------------------------|
| `before(REJECTED)` | `ReceiptFailure`        | 1 / 0       | 기본값은 체크 예외에도 커밋 시도 |
| `place(REJECTED)`  | `ReceiptFailure`        | 0 / 0       | 명시한 업무 예외에 롤백          |
| `place(BROKEN)`    | `IllegalStateException` | 0 / 0       | 런타임 예외의 기본 롤백 유지     |
| `place(OK)`        | 정상 반환               | 1 / 1       | 주문과 이력 함께 커밋            |

`rollbackFor`를 지워 보면 두 번째 테스트만 실패한다. 반대로 `place`가 예외를 내부에서 잡고 정상 반환하면 프록시는 그 예외를 기준으로 롤백을 결정할 기회를 잃는다. 이때는 예외를 밖으로 보내거나
트랜잭션을 명시적으로 롤백 전용으로 표시할지 결정해야 한다.

Spring 6.2부터는 `@EnableTransactionManagement(rollbackOn = RollbackOn.ALL_EXCEPTIONS)`로 체크 예외까지 포함하도록 기본값을 바꿀 수도 있다. 이 설정을
켜면 첫 테스트의 전제가 달라진다. 기존 서비스가 체크 예외를 던지면서도 일부 내역을 의도적으로 확정했다면 전역 설정을 바꾸기 전에 그 동작을 별도 테스트로 남긴다.

![주문 저장 후 프록시가 트랜잭션을 끝내는 경로. 바깥 트랜잭션과 전역 롤백 설정이 없는 경우다. 그림의 두 실패 경로는 ReceiptFailure를 던진다. 같은 예외를 받아도 데이터는 달라진다. 호출이 끝난 뒤 두 테이블의 행 수를 각각 검사한다.](image/47_rollback_rules.png)

> [!NOTE]
>
**근거** [Spring 6.2.19 · Rolling Back a Declarative Transaction](https://github.com/spring-projects/spring-framework/blob/v6.2.19/framework-docs/modules/ROOT/pages/data-access/transaction/declarative/rolling-back.adoc) · [Spring 6.2.19 · Using @Transactional](https://github.com/spring-projects/spring-framework/blob/v6.2.19/framework-docs/modules/ROOT/pages/data-access/transaction/declarative/annotations.adoc) · [Spring 6.2.19 · Test-managed Transactions](https://github.com/spring-projects/spring-framework/blob/v6.2.19/framework-docs/modules/ROOT/pages/testing/testcontext-framework/tx.adoc) · [JUnit 5.12.2 · Assertions](https://docs.junit.org/5.12.2/user-guide/#writing-tests-assertions)
