# OrderRepository에 의존 관계 역전 원칙 적용

주문 O17의 버전 0을 두 담당자가 동시에 읽었다. 첫 담당자가 2,600원을 2,800원으로 바꾼 직후 두 번째 담당자가 예전 화면에서 2,700원을 저장한다. 메모리 저장소와 JDBC 저장소가 이 요청에 서로
다르게 답한다면 같은 이름의 인터페이스를 구현해도 교체하기 어렵다.

## 1. 호출자가 알고 싶은 실패를 먼저 정한다

저장소를 단순한 `save` 메서드로 감싸면 갱신한 행 수가 0인 경우를 놓치기 쉽다. 변경 전에는 서비스가 버전을 확인하지 않고 마지막 입력으로 값을 덮어쓴다. 이 문제는 메모리 구현에서도 재현할 수 있다.

> [!IMPORTANT]
> **실습** [공통 Maven 설정](01_객체와%20의존%20관계의%20이해.md#5-47편의-예제를-같은-프로젝트에서-실행한다)을 사용한다. 이 편의 Java 블록을 `Chapter42Test.java` 한
> 파일에 순서대로 넣고 [JUnit 테스트](https://maven.apache.org/surefire/maven-surefire-plugin/examples/junit-platform.html)를 실행한다.

```java
import java.util.*;
import org.junit.jupiter.api.Test;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.jdbc.datasource.embedded.*;
import static org.junit.jupiter.api.Assertions.*;

class Chapter42Test {
    record Order(String id, int amount, int version) {}

    @Test void beforeLastWriterWins() {
        var store = new HashMap<String, Order>();
        store.put("O17", new Order("O17", 2600, 0));
        var a = store.get("O17");
        var b = store.get("O17");
        store.put(a.id(), new Order(a.id(), 2800, a.version() + 1));
        store.put(b.id(), new Order(b.id(), 2700, b.version() + 1));
        assertEquals(new Order("O17", 2700, 1), store.get("O17"));
    }
```

새 계약은 조회가 없으면 빈 값을, 요청 시점의 버전으로 금액을 바꾸지 못하면 `false`를 반환한다. 삭제된 주문과 버전 충돌을 한 결과로 묶은 이유는 이 화면에서 두 경우 모두 다시 읽어야 하기 때문이다.
저장소 장애까지 거절로 변환하지는 않는다.

> [!NOTE]
>
**근거** [Martin Fowler · Repository](https://martinfowler.com/eaaCatalog/repository.html) · [Alistair Cockburn · Hexagonal Architecture](https://alistair.cockburn.us/hexagonal-architecture/)

## 2. 저장 기술을 모르는 포트와 두 어댑터

![주문 애플리케이션 서비스가 OrderRepository 포트의 저장과 조회 계약을 사용한다. JPA와 JDBC 어댑터가 이 계약을 구현하며 Spring 구성은 서비스에 주입할 구현을 선택한다.](image/42_order_repository_port_and_adapters.png)

애플리케이션이 `OrderRepository`를 정의하고 어댑터가 이 계약을 구현한다. 실행할 때 서비스는 어댑터를 호출하지만 소스 코드에서는 어댑터가 애플리케이션의 인터페이스를 참조한다. 실제 빈 구성은 생성자에
어느 어댑터를 전달할지 정한다. 그림의 JPA 구현 대신 아래 비교 실험에서는 빠르게 실행할 수 있는 메모리 대역과 JDBC를 사용한다.

```java
    interface OrderRepository {
        Optional<Order> find(String id);
        boolean changeAmount(String id, int expectedVersion, int amount);
    }

    static class Memory implements OrderRepository {
        private Order value = new Order("O17", 2600, 0);
        public Optional<Order> find(String id) {
            return Optional.of(value).filter(o -> o.id().equals(id));
        }
        public boolean changeAmount(String id, int expected, int amount) {
            if (find(id).isEmpty() || value.version() != expected) return false;
            value = new Order(id, amount, expected + 1);
            return true;
        }
    }

    record Jdbc(JdbcTemplate db) implements OrderRepository {
        public Optional<Order> find(String id) {
            return db.query("select id, amount, rev from orders where id=?",
                (rs, row) -> new Order(rs.getString(1), rs.getInt(2), rs.getInt(3)),
                id).stream().findFirst();
        }
        public boolean changeAmount(String id, int expected, int amount) {
            return db.update("update orders set amount=?, rev=rev+1 where id=? and rev=?",
                amount, id, expected) == 1;
        }
    }
```

JDBC 구현의 핵심은 이전 버전 검사와 값 변경을 한 UPDATE에 넣는 것이다. 직전에 SELECT로 비교하고 나중에 주문 번호만으로 UPDATE하면 그 두 문장 사이에 다른 요청이 들어올 수 있다. `id`의
기본 키가 최대 한 행을 보장하고, 갱신에 성공하면 금액이 같더라도 버전이 올라간다.

> [!NOTE]
>
**근거** [Spring 6.2.19 · Using JdbcTemplate](https://github.com/spring-projects/spring-framework/blob/v6.2.19/framework-docs/modules/ROOT/pages/data-access/jdbc/core.adoc) · [Spring 6.2.19 · Constructor-based Dependency Injection](https://github.com/spring-projects/spring-framework/blob/v6.2.19/framework-docs/modules/ROOT/pages/core/beans/dependencies/factory-collaborators.adoc) · [Martin Fowler · Repository](https://martinfowler.com/eaaCatalog/repository.html)

## 3. 구현을 바꿔 같은 계약을 실행한다

```java
    void contract(OrderRepository repo) {
        assertTrue(repo.find("missing").isEmpty());
        assertFalse(repo.changeAmount("missing", 0, 2700));
        var a = repo.find("O17").orElseThrow();
        var b = repo.find("O17").orElseThrow();
        assertTrue(repo.changeAmount("O17", a.version(), 2800));
        assertFalse(repo.changeAmount("O17", b.version(), 2700));
        assertEquals(new Order("O17", 2800, 1), repo.find("O17").orElseThrow());
    }

    @Test void memoryContract() { contract(new Memory()); }

    @Test void jdbcContract() {
        var db = new EmbeddedDatabaseBuilder().generateUniqueName(true)
            .setType(EmbeddedDatabaseType.H2).build();
        try {
            var sql = new JdbcTemplate(db);
            sql.execute("create table orders(id varchar(12) primary key, amount int, rev int)");
            sql.update("insert into orders values ('O17',2600,0)");
            contract(new Jdbc(sql));
        } finally { db.shutdown(); }
    }
}
```

이 테스트는 같은 버전을 읽은 두 요청의 **저장 순서**를 고정한다. 두 번째 요청이 실패했다는 것과 첫 번째 금액이 보존됐다는 것을 함께 확인한다. 메모리 구현은 한 주문만 가진 단일 스레드 대역이다. 실제 동시
트랜잭션의 대기나 격리 수준에 따른 예외는 대상 DB와 별도 연결로 검증해야 한다.

> [!NOTE]
>
**근거** [JUnit 5.12.2 · Assertions](https://docs.junit.org/5.12.2/user-guide/#writing-tests-assertions) · [Spring 6.2.19 · EmbeddedDatabaseBuilder](https://github.com/spring-projects/spring-framework/blob/v6.2.19/spring-jdbc/src/main/java/org/springframework/jdbc/datasource/embedded/EmbeddedDatabaseBuilder.java) · [Spring 6.2.19 · Using JdbcTemplate](https://github.com/spring-projects/spring-framework/blob/v6.2.19/framework-docs/modules/ROOT/pages/data-access/jdbc/core.adoc)
