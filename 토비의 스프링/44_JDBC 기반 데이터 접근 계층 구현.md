# JDBC 기반 데이터 접근 계층 구현

주문 저장은 롤백됐는데 접수 이력만 남았다. 두 INSERT는 같은 DB를 사용했고 같은 서비스 메서드에서 실행됐다. 그래도 두 번째 쓰기가 첫 번째 쓰기와 다른 연결에서 자동 커밋됐다면 이런 결과가 가능하다. 이번
실습에서는 SQL과 호출 순서를 고정하고 연결을 얻는 방법만 바꾼다.

## 1. 같은 DB에 연결했는데 결과가 갈리는 이유

`DataSourceTransactionManager`는 지정된 데이터 소스의 연결을 현재 실행 스레드에 연결한다. `JdbcTemplate`은 `DataSourceUtils`를 거쳐 트랜잭션에 참여하는 연결을
사용할 수 있다. 아래 실험에서는 별도의 트랜잭션 인식 프록시를 씌우지 않은 H2 데이터 소스를 사용한다.

| 실행 경로 | 주문 쓰기                | 이력 쓰기                  | 마지막에 서비스가 실패하면           |
|-----------|--------------------------|----------------------------|--------------------------------------|
| 변경 전   | 매니저가 관리하는 연결 A | 직접 얻은 자동 커밋 연결 B | 주문은 사라지고 이력만 한 건 남는다. |
| 변경 후   | 연결 A                   | 같은 트랜잭션의 연결 A     | 두 행 모두 사라진다.                 |

실습에서는 두 테이블의 쓰기를 분리해서 관찰하려고 이력에 외래 키를 두지 않는다. 다른 연결에서 미커밋 부모 행을 참조할 경우 제약 검사나 잠금 대기가 개입할 수 있기 때문이다.

![같은 데이터베이스에 쓰고도 이력만 남는 경로. 연결 A에서 주문을 추가한다. 이력까지 쓴 뒤 예외를 던져 A를 롤백한다. 아래 경로에서는 트랜잭션 매니저와 JdbcTemplate에 같은 데이터 소스를 전달한다.](image/44_connection_binding.png)

> [!NOTE]
>
**근거** [Spring 6.2.19 · Using DataSourceUtils](https://github.com/spring-projects/spring-framework/blob/v6.2.19/framework-docs/modules/ROOT/pages/data-access/jdbc/connections.adoc) · [Java 21 · Connection](https://docs.oracle.com/en/java/javase/21/docs/api/java.sql/java/sql/Connection.html)

## 2. 주문 저장과 조회 코드를 어댑터로 모은다

> [!IMPORTANT]
> **실습** [공통 Maven 설정](01_객체와%20의존%20관계의%20이해.md#5-47편의-예제를-같은-프로젝트에서-실행한다)을 사용한다. 이 편의 Java 블록을 `Chapter44Test.java` 한
> 파일에 순서대로 넣고 [JUnit 테스트](https://maven.apache.org/surefire/maven-surefire-plugin/examples/junit-platform.html)를 실행한다.

```java
import java.sql.SQLException;
import java.util.Optional;
import org.junit.jupiter.api.*;
import org.springframework.jdbc.core.*;
import org.springframework.jdbc.datasource.DataSourceTransactionManager;
import org.springframework.jdbc.datasource.embedded.*;
import org.springframework.transaction.support.TransactionTemplate;
import static org.junit.jupiter.api.Assertions.*;

class Chapter44Test {
    record Order(String id, int amount) {}
    interface OrderRepository {
        void add(Order order);
        Optional<Order> find(String id);
    }
    record JdbcOrders(JdbcTemplate sql) implements OrderRepository {
        static final RowMapper<Order> ROW = (rs, row) ->
            new Order(rs.getString("id"), rs.getInt("amount"));

        public void add(Order order) {
            int changed = sql.update("insert into orders(id,amount) values (?,?)",
                order.id(), order.amount());
            if (changed != 1) throw new IllegalStateException("insert count");
        }
        public Optional<Order> find(String id) {
            return sql.query("select id, amount from orders where id=?", ROW, id)
                .stream().findFirst();
        }
    }

    final EmbeddedDatabase db = new EmbeddedDatabaseBuilder()
        .generateUniqueName(true).setType(EmbeddedDatabaseType.H2).build();
    final JdbcTemplate sql = new JdbcTemplate(db);
    final OrderRepository orders = new JdbcOrders(sql);
    final TransactionTemplate tx = new TransactionTemplate(
        new DataSourceTransactionManager(db));

    @BeforeEach void schema() {
        sql.execute("create table orders(id varchar(12) primary key, amount int not null)");
        sql.execute("create table receipts(order_id varchar(12) primary key)");
    }
    @AfterEach void close() { db.shutdown(); }
```

`RowMapper`에는 현재 행을 주문으로 만드는 책임만 둔다. 기본 키로 찾으므로 결과가 최대 한 행이고, 조회 실패는 예외로 남는다. 같은 코드를 유일하지 않은 조건에 복사해서 `findFirst`로 나머지
행을 버리면 여러 건이라는 사실을 놓친다. 이 예제의 포트는 42편의 전체 계약 중 저장과 단건 조회를 연습하도록 단순화했다.

> [!NOTE]
>
**근거** [Spring 6.2.19 · Using JdbcTemplate](https://github.com/spring-projects/spring-framework/blob/v6.2.19/framework-docs/modules/ROOT/pages/data-access/jdbc/core.adoc) · [Martin Fowler · Repository](https://martinfowler.com/eaaCatalog/repository.html) · [Spring 6.2.19 · EmbeddedDatabaseBuilder](https://github.com/spring-projects/spring-framework/blob/v6.2.19/spring-jdbc/src/main/java/org/springframework/jdbc/datasource/embedded/EmbeddedDatabaseBuilder.java)

## 3. 연결을 얻는 한 줄을 바꿔 실패를 재현한다

```java
    void receiptBefore(String id) {
        try (var con = db.getConnection();
             var stmt = con.prepareStatement("insert into receipts values (?)")) {
            assertTrue(con.getAutoCommit());
            stmt.setString(1, id);
            stmt.executeUpdate();
        } catch (SQLException ex) { throw new IllegalStateException(ex); }
    }

    void receiptAfter(String id) {
        sql.update("insert into receipts values (?)", id);
    }

    void failAfterBothWrites(java.util.function.Consumer<String> receipt) {
        tx.executeWithoutResult(status -> {
            orders.add(new Order("O17", 2600));
            receipt.accept("O17");
            throw new IllegalArgumentException("stop after receipt");
        });
    }

    @Test void separateConnectionCommitsTheReceipt() {
        assertThrows(IllegalArgumentException.class,
            () -> failAfterBothWrites(this::receiptBefore));
        assertTrue(orders.find("O17").isEmpty());
        assertEquals(1, sql.queryForObject("select count(*) from receipts", Integer.class));
    }

    @Test void sharedTransactionRollsBackBoth() {
        assertThrows(IllegalArgumentException.class,
            () -> failAfterBothWrites(this::receiptAfter));
        assertTrue(orders.find("O17").isEmpty());
        assertEquals(0, sql.queryForObject("select count(*) from receipts", Integer.class));
    }

    @Test void mapsAnOrderAfterCommit() {
        var expected = new Order("O17", 2600);
        tx.executeWithoutResult(status -> orders.add(expected));
        assertEquals(Optional.of(expected), orders.find("O17"));
    }
}
```

첫 테스트에서 try-with-resources로 연결을 닫아도 이미 자동 커밋된 이력은 취소되지 않는다. 두 번째에서는 이력 INSERT가 같은 트랜잭션에 참여한다. 마지막 테스트는 롤백 경로만 보고 놓칠 수 있는
금액 매핑 오류를 잡는다. 운영 코드에서 연결을 직접 열어야 한다면 연결을 얻고 반환하는 방식까지 매니저와 맞춰야 한다. 다음 편에서는 테스트가 먼저 트랜잭션을 열었을 때 결과가 어떻게 달라지는지 살펴본다.

> [!NOTE]
>
**근거** [Spring 6.2.19 · Using DataSourceUtils](https://github.com/spring-projects/spring-framework/blob/v6.2.19/framework-docs/modules/ROOT/pages/data-access/jdbc/connections.adoc) · [Java 21 · Connection](https://docs.oracle.com/en/java/javase/21/docs/api/java.sql/java/sql/Connection.html) · [JUnit 5.12.2 · Assertions](https://docs.junit.org/5.12.2/user-guide/#writing-tests-assertions)
