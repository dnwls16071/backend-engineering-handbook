# JPA를 활용한 주문 저장

주문 O17을 2,600원에 저장한 뒤 금액을 2,800원으로 고쳤다. 화면에 담긴 객체에는 2,800원이 찍히는데 새로 주문을 읽으면 2,600원이다. 어느 객체에 쓴 변경이 DB에 반영되는지 확인하려면 주문
번호와 자바 객체의 동일성을 따로 살펴봐야 한다.

## 1. 저장 메서드에서 돌아온 객체를 버린 경우

결제 준비 단계에서 미화 2달러에 1,300원을 곱해 얻은 금액을 주문에 저장한다. 예제에서는 환율 정정 후 금액을 2,800원으로 수정할 수 있다고 가정한다. 주문 번호는 애플리케이션이 직접 부여한다. 자동 생성
키에 따라 달라지는 INSERT 시점을 실험에서 분리하기 위해서다.

새 엔티티를 `persist`하면 그 인스턴스가 영속성 컨텍스트에서 관리된다. `clear`로 컨텍스트를 비운 뒤에는 기존 객체가 분리 상태다. 이때 `merge`는 상태를 관리 객체로 복사하고 그 객체를 반환한다.
분리된 원본에 계속 값을 쓰면 이미 복사한 값에 영향을 주지 않는다.

| 순서                     | 호출자가 들고 있던 객체 | 관리 중인 객체 |
|--------------------------|-------------------------|----------------|
| `persist(order)` 직후    | 2,600원                 | 같은 인스턴스  |
| `flush` 후 `clear`       | 2,600원, 분리됨         | 없음           |
| `managed = merge(order)` | 2,600원, 분리됨         | 2,600원        |
| `order.amount = 2800`    | 2,800원                 | 2,600원 유지   |

> [!NOTE]
>
**근거** [Jakarta Persistence 3.1 · 엔티티 생명주기](https://jakarta.ee/specifications/persistence/3.1/jakarta-persistence-spec-3.1.html)

## 2. 수정할 객체와 검증할 객체를 분리한다

Java 21, Jakarta Persistence 3.1, Hibernate ORM 6.6과 H2를 사용한다. 첫 메서드는 분리된 인스턴스를 계속 사용하고, 두 번째 메서드는 관리 객체를 수정한다. 실습용 팩토리는
테스트마다 이름이 다른 메모리 DB에 테이블을 만든다.

> [!IMPORTANT]
> **실습** [공통 Maven 설정](01_객체와%20의존%20관계의%20이해.md#5-47편의-예제를-같은-프로젝트에서-실행한다)을 사용한다. 이 편의 Java 블록을 `Chapter36Test.java` 한
> 파일에 순서대로 넣고 [JUnit 테스트](https://maven.apache.org/surefire/maven-surefire-plugin/examples/junit-platform.html)를 실행한다.

```java
import jakarta.persistence.*;
import org.hibernate.cfg.Configuration;
import org.junit.jupiter.api.Test;
import java.util.UUID;
import static org.junit.jupiter.api.Assertions.*;

@Entity
@Table(name = "purchase36")
class Purchase36 {
    @Id String id;
    int amount;

    protected Purchase36() {}
    Purchase36(String id, int amount) {
        this.id = id;
        this.amount = amount;
    }
}

class Chapter36Test {
    EntityManagerFactory open() {
        return new Configuration().addAnnotatedClass(Purchase36.class)
            .setProperty("hibernate.connection.url", "jdbc:h2:mem:" + UUID.randomUUID())
            .setProperty("hibernate.hbm2ddl.auto", "create-drop")
            .buildSessionFactory();
    }

    void before(EntityManager em, Purchase36 detached) {
        em.merge(detached);
        detached.amount = 2800;
    }

    void after(EntityManager em, Purchase36 detached) {
        Purchase36 managed = em.merge(detached);
        managed.amount = 2800;
    }
```

이미 같은 트랜잭션 안에서 엔티티를 조회해 관리 중이라면 그 객체를 바로 수정하면 된다. 여기서는 두 코드의 차이를 드러내려고 일부러 분리했다. 실제 수정 API에서는 요청에 없는 필드까지 오래된 상태로 덮어쓰지
않도록 변경 가능한 값만 받아 현재 주문에 적용하는 방법도 있다.

![merge 이후 어느 객체에 2,800원을 기록했는가. 먼저 O17을 2,600원으로 저장하고 첫 영속성 컨텍스트를 닫는다. 검증은 두 번째 트랜잭션을 커밋한 다음 새 영속성 컨텍스트에서 주문을 다시 읽어 수행한다.](image/36_merge_identity.png)

> [!NOTE]
>
**근거** [Jakarta Persistence 3.1 · 엔티티 생명주기](https://jakarta.ee/specifications/persistence/3.1/jakarta-persistence-spec-3.1.html) · [Hibernate ORM 6.6 · Configuration](https://docs.hibernate.org/orm/6.6/javadocs/org/hibernate/cfg/Configuration.html) · [H2 · 메모리 DB](https://h2database.com/html/features.html)

## 3. 커밋 뒤 새 컨텍스트에서 읽는다

첫 번째 테스트에서 두 경로의 입력은 같다. 두 번째 테스트에서는 INSERT를 동기화한 직후 전체 트랜잭션을 취소한다. 읽기에는 항상 별도 `EntityManager`를 쓴다.

```java
    int savedAmount(boolean fixed) {
        try (var factory = open(); var em = factory.createEntityManager()) {
            var tx = em.getTransaction();
            tx.begin();
            var order = new Purchase36("O17", 2600);
            em.persist(order);
            em.flush();
            em.clear();
            assertFalse(em.contains(order));
            if (fixed) after(em, order);
            else before(em, order);
            tx.commit();
            try (var reader = factory.createEntityManager()) {
                return reader.find(Purchase36.class, "O17").amount;
            }
        }
    }

    @Test void onlyChangesOnManagedObjectReachTheDatabase() {
        assertEquals(2600, savedAmount(false));
        assertEquals(2800, savedAmount(true));
    }

    @Test void flushStillAllowsRollback() {
        try (var factory = open(); var em = factory.createEntityManager()) {
            var tx = em.getTransaction();
            tx.begin();
            em.persist(new Purchase36("O17", 2600));
            em.flush();
            tx.rollback();
            try (var reader = factory.createEntityManager()) {
                assertNull(reader.find(Purchase36.class, "O17"));
            }
        }
    }
}
```

`flush`는 영속성 컨텍스트의 변경을 DB와 동기화한다. 제공자는 조건에 따라 그 전에도 SQL을 보낼 수 있다. 따라서 SQL 로그에서 INSERT를 봤다는 사실과 다른 요청이 읽을 수 있도록 커밋됐다는 사실은
따로 확인한다. 첫 테스트에서 `order.amount`만 검사했다면 오히려 변경 전 코드가 성공한 것처럼 보였을 것이다.

> [!NOTE]
>
**근거** [Jakarta Persistence 3.1 · 엔티티 생명주기](https://jakarta.ee/specifications/persistence/3.1/jakarta-persistence-spec-3.1.html) · [Spring 6.2.19 · Test-managed Transactions](https://github.com/spring-projects/spring-framework/blob/v6.2.19/framework-docs/modules/ROOT/pages/testing/testcontext-framework/tx.adoc) · [JUnit 5.12.2 · Assertions](https://docs.junit.org/5.12.2/user-guide/#writing-tests-assertions)
