# Spring Boot 기반 예매 서버 구축

첫 실행의 목표는 빈 PostgreSQL 18에서 E1의 A01을 조회하고, 두 사람이 같은 좌석을 요청했을 때 한 사람에게만 선점 ID를 발급하는 것이다. Java 21과 Spring Boot 3.5를 쓰고
`spring-boot-starter-web`, `spring-boot-starter-jdbc`, PostgreSQL JDBC 드라이버를 추가한다.

![TicketController가 HTTP 요청을 받고 다른 빈의 트랜잭션 프록시를 거쳐 HoldService를 호출한다. JdbcClient는 PostgreSQL과 통신하며, Docker Compose는 DB가 준비된 뒤 앱을 기동한다.](image/04_spring_boot_request_and_transaction_boundaries.png)

## 1. 요청부터 DB까지 경계를 잡는다

민지의 요청이 `POST /events/E1/holds`로 들어온다. 컨트롤러가 직접 좌석을 읽은 뒤 서비스에서 저장하면 두 작업 사이에 다른 사용자가 선점할 수 있다. 잠금 조회부터 결과 저장까지 같은 트랜잭션에서
실행한다.

| 호출 순서          | 넘겨받은 값              | 수행할 작업                                                                                    |
|--------------------|--------------------------|------------------------------------------------------------------------------------------------|
| `TicketController` | 인증 사용자, E1, A01, K1 | 필수 입력을 검증하고 별도 빈인 `HoldService`를 호출한다.                                       |
| `HoldService`      | 선점 요청                | `@Transactional` 메서드에서 요청 키를 등록한다. 재시도라면 입력을 비교하고 기존 결과를 읽는다. |
| `SeatRepository`   | E1, A01                  | `JdbcClient`로 좌석 행을 잠그고 선점 조건을 검사한다.                                          |
| `HoldService`      | 변경된 행과 만료 시각    | H1을 사용자에게 연결하고 K1의 결과와 함께 저장한다.                                            |
| `TicketController` | 커밋이 끝난 결과         | `201`과 H1, 만료 시각을 반환한다.                                                              |

다음 코드는 저장소의 잠금 조회 부분이다. 좌석이 존재하지 않는 경우와 좌석이 이미 팔린 경우를 구분할 수 있도록 조회 자체는 상태로 필터링하지 않는다.

```java
var seat = jdbcClient.sql("""
        SELECT state, hold_id, expires_at
        FROM event_seat
        WHERE event_id = :event AND seat_id = :seat
        FOR UPDATE
        """)
    .param("event", eventId)
    .param("seat", seatId)
    .query(SeatRow.class)
    .optional();
```

기본 프록시 방식에서는 같은 객체 안에서 `this.hold()`를 호출하면 해당 메서드의 트랜잭션 프록시를 거치지 않는다. 트랜잭션 없이 잠금 조회만 먼저 끝내면 다음 갱신까지 잠금이 이어지지 않는다. 컨트롤러에서
서비스 빈을 통해 호출하는 흐름으로 통합 테스트를 실행한다.

> [!NOTE]
> **공식
문서** [Spring Boot 3.5 · SQL Databases](https://docs.spring.io/spring-boot/3.5/reference/data/sql.html) · [Spring Framework 6.2 · JdbcClient](https://docs.spring.io/spring-framework/docs/6.2.x/javadoc-api/org/springframework/jdbc/core/simple/JdbcClient.html) · [Spring Framework 6.2 · StatementSpec](https://docs.spring.io/spring-framework/docs/6.2.x/javadoc-api/org/springframework/jdbc/core/simple/JdbcClient.StatementSpec.html) · [Spring Framework 6.2 · MappedQuerySpec](https://docs.spring.io/spring-framework/docs/6.2.x/javadoc-api/org/springframework/jdbc/core/simple/JdbcClient.MappedQuerySpec.html) · [Spring Framework · 트랜잭션 프록시](https://docs.spring.io/spring-framework/reference/data-access/transaction/declarative/annotations.html) · [Spring Framework 6.2 · Transactional](https://docs.spring.io/spring-framework/docs/6.2.x/javadoc-api/org/springframework/transaction/annotation/Transactional.html) · [Spring Boot 3.5 · Starters](https://docs.spring.io/spring-boot/3.5/reference/using/build-systems.html)

## 2. Compose 준비 확인과 스키마 변경을 관리한다

Compose에서 PostgreSQL 서비스 이름을 `db`로 두고 앱은 `db:5432`에 연결한다. 아래는 실행 순서에 필요한 설정만 발췌한 예시다. 이미지, 인증 정보와 데이터 볼륨은 별도로 설정한다.
`pg_isready`는 서버가 연결을 받는지 검사한다. 애플리케이션 계정으로 실제 조회 권한까지 확인하려면 아래의 API 호출도 실행한다.

```yaml
services:
  db:
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U ticket -d ticket"]
      interval: 5s
      timeout: 3s
      retries: 10
  api:
    depends_on:
      db:
        condition: service_healthy
```

DB가 연결을 받기 시작해도 좌석 테이블과 공연 데이터가 아직 없을 수 있다. 예를 들어 Flyway의 `V1__create_booking.sql`에서 테이블과 제약을 만들고, 로컬 전용 데이터로 E1의
A01·A02를 넣는다. 마이그레이션 실패와 테스트 데이터 누락을 구분하기 위해 빈 볼륨에서 한 번, 기존 볼륨을 유지한 재기동에서 한 번 확인한다.

> [!NOTE]
> **공식
문서** [Docker Compose · Startup Order](https://docs.docker.com/compose/how-tos/startup-order/) · [Spring Boot 3.5 · DB 초기화](https://docs.spring.io/spring-boot/3.5/how-to/data-initialization.html) · [PostgreSQL 18 · pg_isready](https://www.postgresql.org/docs/18/app-pg-isready.html) · [PostgreSQL 18 · Constraints](https://www.postgresql.org/docs/18/ddl-constraints.html)

## 3. 기능을 붙이는 순서를 작게 유지한다

1. `GET /events/E1/seats`에서 두 좌석이 보이는지 확인한다. 목록이 비었다면 우선 앱이 연결한 DB와 초기 데이터를 대조한다.
2. K1로 A01을 선점하고 같은 요청을 반복한다. 응답의 H1과 기한이 그대로여야 한다. 다른 구매자가 요청하면 `409`를 반환한다.
3. 테스트 전용으로 A02 갱신 직후, 응답 기록을 저장하기 전에 `RuntimeException`을 발생시킨다. 예외가 트랜잭션 경계 밖으로 전달되도록 한다.
4. 새 연결에서 A02가 `AVAILABLE`이고 실패한 요청의 성공 기록도 없는지 검사한다. A02만 `HELD`로 남았다면 좌석 변경과 응답 기록이 같은 트랜잭션에 있었는지 확인한다.

이 네 단계를 통과한 뒤에 결제 워커를 연결한다. 처음부터 외부 호출까지 넣으면 좌석 저장 실패와 결제 응답 지연을 구별하기 어렵다.

> [!NOTE]
> **공식
문서** [Spring Boot 3.5 · Testcontainers](https://docs.spring.io/spring-boot/3.5/reference/testing/testcontainers.html) · [PostgreSQL 18 · Transactions](https://www.postgresql.org/docs/18/tutorial-transactions.html) · [Spring Framework 6.2 · Transactional](https://docs.spring.io/spring-framework/docs/6.2.x/javadoc-api/org/springframework/transaction/annotation/Transactional.html)
