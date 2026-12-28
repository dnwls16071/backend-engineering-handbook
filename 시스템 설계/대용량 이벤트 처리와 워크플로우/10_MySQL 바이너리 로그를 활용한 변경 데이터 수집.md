# MySQL 바이너리 로그를 활용한 변경 데이터 수집

MySQL이 주문을 커밋해도 커넥터가 그 시점의 변경을 읽지 못하면 업무 토픽에는 이벤트가 나타나지 않는다. 읽기 전에 기록 형식을 확인하고, 중단됐다면 어느 로그 파일의 어디까지 처리했는지부터 확인한다.

## 1. 행 기반 로깅과 이미지 범위를 확인한다

### SQL 한 문장이 여러 행 변경이 되는 과정

주문 20건의 상태가 `ACCEPTED`이고 만료 조건에 해당하는 주문은 3건이라고 하자. 애플리케이션이 만료 조건에 맞는 주문을 한 번의 UPDATE로 취소한다. 문장 기반 로깅은 어떤 SQL을 실행했는지를
기록한다. 소비자가 취소된 세 주문의 ID를 알아내려면 그 SQL이 실행될 때의 데이터와 조건 평가 결과까지 알아야 한다.

행 기반 로깅은 실제로 어떤 행이 바뀌었는지 기록한다. 한 로그 이벤트에 여러 행의 변경이 묶일 수도 있다. 커넥터는 이 기록을 해석해서 같은 UPDATE에서 바뀐 세 주문을 각각의 행 변경으로 내보낼 수 있다.
이때 **SQL 문장 수, 바이너리 로그의 이벤트 수, 소비자가 받을 레코드 수는 서로 다른 단위**다.

트랜잭션의 범위도 중요하다. 예제에서는 주문 한 행과 아웃박스 한 행을 같은 InnoDB 트랜잭션에 넣는다. 커밋되어 로그에 반영된 변경 중 캡처 목록에 든 아웃박스 행만 업무 토픽으로 보낸다. 두 행을 함께
커밋했다는 사실이 두 테이블의 변경을 Kafka에 모두 발행하겠다는 뜻은 아니다.

### ROW와 FULL이 각각 정하는 범위

21번 실습의 MySQL 8.4에 접속해 다음 값을 확인한다. 세션의 설정과 서버 기본값을 구분하기 위해 전역 변수로 조회한다.

```sql
SELECT @@GLOBAL.log_bin AS logging_enabled,
       @@GLOBAL.binlog_format AS log_format,
       @@GLOBAL.binlog_row_image AS row_image,
       @@GLOBAL.binlog_row_value_options AS row_value_options,
       @@GLOBAL.server_id AS source_id,
       @@GLOBAL.binlog_expire_logs_seconds AS retention_seconds;
```

| 항목                | 실습에서 확인할 값                  | 이유                                                                                           |
|---------------------|-------------------------------------|------------------------------------------------------------------------------------------------|
| `logging_enabled`   | 1                                   | 커넥터가 이어 읽을 바이너리 로그를 기록한다.                                                   |
| `log_format`        | `ROW`                               | 변경된 행을 기준으로 읽는다.                                                                   |
| `row_image`         | `FULL`                              | 수정할 때 변경 전후의 전체 열을 기록한다.                                                      |
| `row_value_options` | `PARTIAL_JSON`이 설정되지 않은 상태 | JSON 일부만 기록하는 갱신 형식은 Debezium MySQL 커넥터에서 제약이 있다.                        |
| `source_id`         | 101                                 | 실습 커넥터의 `database.server.id=184054`와 구별한다. 다른 복제 참여자와도 겹치지 않아야 한다. |

`orders`의 `status`만 바꾼다고 하자. `FULL`이면 변경 전후에 ID와 상태를 함께 읽을 수 있다. 삽입에는 이전 행이 없고 삭제에는 이후 행이 없다. 이 경우 한쪽 값이 비어 있는 것은 로그 설정이
잘못된 결과가 아니다.

> [!NOTE]
> **공식
문서** [MySQL 8.4 · 바이너리 로그 옵션](https://dev.mysql.com/doc/refman/8.4/en/replication-options-binary-log.html) · [Debezium 3.6 · MySQL 커넥터](https://debezium.io/documentation/reference/3.6/connectors/mysql.html) · [MySQL 8.4 · 복제 서버 ID](https://dev.mysql.com/doc/refman/8.4/en/replication-options.html) · [MySQL 8.4 · 복제 형식](https://dev.mysql.com/doc/refman/8.4/en/replication-formats.html)

## 2. 소스 지연과 로그 보존을 함께 운영한다

![mysql-bin.000041은 삭제됐고 000042와 000043은 남아 있다. 커넥터가 저장한 파일과 위치를 보존 목록에 대조한다.](image/10_binlog_resume.png)

### 파일 이름과 위치를 함께 보관하는 이유

바이너리 로그는 시간에 따라 여러 파일로 나뉜다. 파일 안의 위치는 바이트 기준이므로 크기가 다른 두 변경이 같은 길이를 차지하지 않는다. 가령 한 이벤트가 위치 1,200에서 시작하고 다음 이벤트가 1,480에서
시작한다면 280이라는 차이는 이 파일에서 건너간 바이트 수다. 변경된 주문이 280건이라는 의미로 읽을 수 없다.

새 파일이 열리면 파일 안의 위치는 다시 작은 값에서 시작한다. `mysql-bin.000043`의 위치 400이 `mysql-bin.000042`의 위치 85,000보다 나중일 수 있다. 다른 서버로 전환할 때는
같은 이름의 파일이 같은 트랜잭션을 담고 있다는 보장도 없다. 예제의 파일과 위치 비교는 같은 원본 서버의 연속된 로그를 대상으로 한다.

관리 권한이 있는 계정으로 현재 로그 목록과 서버가 쓰는 위치를 조회한다. 아래 예시는 GTID 대신 파일 이름과 위치로 비교하는 경우다.

```sql
SHOW BINARY LOGS;
SHOW BINARY LOG STATUS;
```

첫 번째 결과는 **서버가 보유한 파일 목록**이고, 두 번째 결과는 **서버가 현재 기록 중인 파일과 위치**다. 어느 쪽도 커넥터가 저장한 처리 위치를 뜻하지 않는다. Connect에 기록한 소스 오프셋을 따로
확인해야 한다.

- 저장 위치가 `mysql-bin.000042`에 있다면 해당 파일과 이후 로그가 남았는지, 그 위치에서 사용한 테이블 구조를 복원할 수 있는지 확인한다.
- `mysql-bin.000041`부터 읽어야 하는데 파일이 삭제됐다면 최신 파일로 건너뛸 때 빠지는 이벤트를 먼저 파악한다. 현재 행의 스냅샷은 이미 삭제된 아웃박스 이벤트를 되살릴 수 없다.

### 읽는 동안에도 원본에는 새 로그가 쌓인다

중단된 5시간 동안 매시간 6GiB의 로그가 쌓였다면 재시작할 때 30GiB가 밀려 있다. 재시작 후 커넥터가 시간당 12GiB를 읽는 동안 원본도 시간당 6GiB를 계속 기록한다면, 실제로 줄어드는 차이는 시간당
6GiB다. 최신 위치에 도달하려면 5시간이 더 걸린다. 읽기 속도가 시간당 6GiB 이하라면 보존 기간을 늘리는 것만으로는 현재 위치를 따라잡을 수 없다.

수집이 재개된 뒤 이미 읽은 파일은 차례로 복구 대상에서 빠진다. 그러므로 전체 복구 시간을 합한 값은 장애를 견디기 위한 보수적인 예산이다. 운영 중에는 아직 읽지 못한 가장 오래된 위치가 만료될 때까지 남은
시간이 실제로 늘어나는지도 확인한다.

장애 발견까지 2시간, 수리 3시간, 재개 후 밀린 구간을 읽는 데 5시간이 걸린다면 보수적으로 10시간을 확보하고 여유를 둔다. `retention_seconds`와 실제 가장 오래된 파일을 함께 확인한다. 자동
만료 설정 외에 수동 정리와 디스크 용량도 보존 가능 범위에 영향을 준다.

> [!NOTE]
> **공식
문서** [MySQL 8.4 · SHOW BINARY LOGS](https://dev.mysql.com/doc/refman/8.4/en/show-binary-logs.html) · [MySQL 8.4 · SHOW BINARY LOG STATUS](https://dev.mysql.com/doc/refman/8.4/en/show-binary-log-status.html) · [MySQL 8.4 · 바이너리 로그 옵션](https://dev.mysql.com/doc/refman/8.4/en/replication-options-binary-log.html) · [Debezium 3.6 · MySQL 커넥터](https://debezium.io/documentation/reference/3.6/connectors/mysql.html) · [MySQL 8.4 · 로그 위치](https://dev.mysql.com/doc/refman/8.4/en/mysqlbinlog.html)
