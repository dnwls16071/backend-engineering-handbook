# DB로 분산 잠금 구현하기

## 1. 잠금 정보 저장 테이블

[MySQL 8.4](https://dev.mysql.com/doc/refman/8.4/en/create-table.html)에서 분산 잠금 정보를 저장할 테이블은 다음과 같이 생성한다.

```sql
CREATE TABLE dist_lock
(
    name   VARCHAR(100) NOT NULL COMMENT '잠금 이름',
    owner  VARCHAR(100) NULL     COMMENT '잠금 소유자 식별자',
    expiry DATETIME(6)  NULL     COMMENT '잠금 만료 시각',
    PRIMARY KEY (name)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_0900_bin;
```

- name: 개별 잠금을 구분하기 위한 값으로, 기본 키(Primary Key)이다.
- owner: 잠금 소유자를 구분하기 위한 값으로, 여러 쓰레드가 같은 이름의 잠금을 시도할 때 충돌을 처리한다.
- expiry: 잠금 소유 만료 시간으로, 한 소유자가 오랜 시간 잠금을 소유하지 못하도록 한다.

## 2. 분산 잠금 동작

분산 잠금이 필요한 쓰레드는 다음 절차에 따라 잠금을 획득한다.

1. 트랜잭션을 시작한다.
2. 선점 잠금 쿼리(for update)을 이용해 해당 행을 점유한다.
3. 행이 없으면 잠금 테이블에 새로운 데이터를 추가한다.
4. owner가 다른데 아직 expiry가 지나지 않았으면 잠금 획득에 실패한다.
5. owner가 다른데 expiry가 지났다면, owner와 expiry 값을 변경한 후 잠금을 획득한다.
6. owner가 같다면 expiry만 갱신한 후 잠금을 획득한다.
7. 트랜잭션을 커밋하고 소유 결과를 리턴한다.
8. 트랜잭션 커밋에 실패하면 잠금 획득도 실패한다.

이 절차에 따라 잠금 소유에 성공했다면 원하는 기능을 실행하고, 실패했다면 기능을 실행하지 않도록 구현한다.

## 3. DB 잠금 구현

다음은 자바 17과 JDBC로 MySQL 8.4의 `dist_lock` 테이블을 사용하는 예제다.
모든 서버는 같은 DB를 사용하고, 각 작업은 실행할 때마다 새로운 `UUID`를 소유자 식별자로 발급한다.

[`SELECT ... FOR UPDATE`](https://dev.mysql.com/doc/refman/8.4/en/innodb-locking-reads.html)로 같은 이름의 행을 잠근 뒤, 잠금이 풀렸거나
만료됐거나 소유자가 같을 때만 정보를 갱신한다.
만료 시각은 서버마다 시계가 다를 수
있으므로 [DB의 UTC 시각](https://dev.mysql.com/doc/refman/8.4/en/date-and-time-functions.html#function_utc-timestamp)을 기준으로
계산한다.

```java
import javax.sql.DataSource;

import java.sql.Connection;
import java.sql.SQLException;
import java.util.UUID;

public final class DbLock {
	private final DataSource dataSource;

	public DbLock(DataSource dataSource) {
		this.dataSource = dataSource;
	}

	public boolean tryLock(String name, UUID owner, int ttlSeconds) throws SQLException {
		if (ttlSeconds <= 0) {
			throw new IllegalArgumentException("잠금 유지 시간은 양수여야 한다.");
		}
		String ownerId = owner.toString();

		try (Connection conn = dataSource.getConnection()) {
			conn.setTransactionIsolation(Connection.TRANSACTION_READ_COMMITTED);
			conn.setAutoCommit(false);
			try {
				boolean acquired = lockRow(conn, name)
					? claimOrRenew(conn, name, ownerId, ttlSeconds)
					: insert(conn, name, ownerId, ttlSeconds);
				conn.commit();
				return acquired;
			} catch (SQLException | RuntimeException e) {
				try {
					conn.rollback();
				} catch (SQLException rollbackError) {
					e.addSuppressed(rollbackError);
				}
				throw e;
			}
		}
	}

	private boolean lockRow(Connection conn, String name) throws SQLException {
		String sql = "SELECT 1 FROM dist_lock WHERE name = ? FOR UPDATE";
		try (var stmt = conn.prepareStatement(sql)) {
			stmt.setString(1, name);
			try (var rs = stmt.executeQuery()) {
				return rs.next();
			}
		}
	}

	private boolean insert(Connection conn, String name, String ownerId, int ttlSeconds)
		throws SQLException {
		String sql = """
			INSERT INTO dist_lock (name, owner, expiry)
			VALUES (?, ?, TIMESTAMPADD(SECOND, ?, UTC_TIMESTAMP(6)))
			""";
		try (var stmt = conn.prepareStatement(sql)) {
			stmt.setString(1, name);
			stmt.setString(2, ownerId);
			stmt.setInt(3, ttlSeconds);
			return stmt.executeUpdate() == 1;
		} catch (SQLException e) {
			if (e.getErrorCode() == 1062) {
				return false; // 다른 요청이 같은 이름의 행을 먼저 추가했다.
			}
			throw e;
		}
	}

	private boolean claimOrRenew(Connection conn, String name, String ownerId, int ttlSeconds)
		throws SQLException {
		String sql = """
			UPDATE dist_lock
			   SET owner = ?, expiry = TIMESTAMPADD(SECOND, ?, UTC_TIMESTAMP(6))
			 WHERE name = ?
			   AND (owner IS NULL OR owner = ? OR expiry <= UTC_TIMESTAMP(6))
			""";
		try (var stmt = conn.prepareStatement(sql)) {
			stmt.setString(1, ownerId);
			stmt.setInt(2, ttlSeconds);
			stmt.setString(3, name);
			stmt.setString(4, ownerId);
			return stmt.executeUpdate() == 1;
		}
	}

	public boolean unlock(String name, UUID owner) throws SQLException {
		String sql = """
			UPDATE dist_lock SET owner = NULL, expiry = NULL
			 WHERE name = ? AND owner = ?
			""";
		try (Connection conn = dataSource.getConnection()) {
			conn.setAutoCommit(true);
			try (var stmt = conn.prepareStatement(sql)) {
				stmt.setString(1, name);
				stmt.setString(2, owner.toString());
				return stmt.executeUpdate() == 1;
			}
		}
	}
}
```

[`READ COMMITTED`](https://dev.mysql.com/doc/refman/8.4/en/innodb-transaction-isolation-levels.html)에서는 아직 행이 없는 잠금을 두
요청이 동시에 조회할 수 있다.
이때 먼저 행을 추가한 트랜잭션이 커밋하면 다른 요청은 기본 키 중복으로 실패한다.
예제에서는 이
경우에만 [MySQL 오류 1062](https://dev.mysql.com/doc/mysql-errors/8.4/en/server-error-reference.html#error_er_dup_entry)를
`false`로 처리한다.
[커밋이나 롤백](https://docs.oracle.com/en/java/javase/17/docs/api/java.sql/java/sql/Connection.html) 과정에서 오류가 발생하면 예외를 호출자에게
전달하고 작업을 시작하지 않는다.

### 분산 잠금 사용 예시

여러 서버가 동시에 일일 정산을 시도하더라도 `daily-settlement` 잠금을 획득한 서버만 정산 작업을 시작한다.
잠금 정보는 작업을 시작하기 전에 커밋하므로 작업 내내 DB 커넥션을 점유할 필요가 없다.

```java
public static boolean runWithLock(DataSource dataSource, Runnable job) throws SQLException {
	DbLock lock = new DbLock(dataSource);
	String name = "daily-settlement";
	UUID owner = UUID.randomUUID();

	if (!lock.tryLock(name, owner, 60)) {
		return false;
	}

	try {
		job.run();
		return true;
	} finally {
		lock.unlock(name, owner);
	}
}
```

`finally`에서 잠금을 해제할 때는 이름과 소유자가 모두 일치하는 행만 갱신한다.
따라서 잠금이 만료된 뒤 다른 서버가 잠금을 획득해도 이전 작업이 새 소유자의 잠금을 해제할 수 없다.

> [!WARNING]
> **잠금이 만료돼도 실행 중인 작업은 중단되지 않는다.**
> 정산이 60초를 넘기면 다른 서버가 잠금을 획득해 두 작업이 겹칠 수 있다.
> 같은 작업을 한 번만 처리해야 한다면 정산 일자에 유일성 제약을 두는 등 중복 처리 방지 대책도 필요하다.
