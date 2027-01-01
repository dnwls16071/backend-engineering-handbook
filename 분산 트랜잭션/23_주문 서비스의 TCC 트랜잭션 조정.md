# 주문 서비스의 TCC 트랜잭션 조정

O17의 재고와 포인트가 모두 예약됐다. 예약 담당 워커는 주문을 확정하려 하고, 같은 시각에 시간 제한을 감시하던 워커는 주문을 취소하려 한다. 각자 먼저 외부 요청을 보낸다면 재고는 확정되고 포인트는 해제될 수
있다. 이 설계에서 두 워커가 경쟁해야 하는 장소는 **주문 DB의 결정 한 행**이다.

## 1. 결정과 완료가 갈리는 이유

주문 서비스는 주문과 함께 참가자의 분기 키, 최초 요청, 진행 단계를 저장한다. 주문 하나에 재고 한 건과 포인트 한 건만 있는 예제라 두 분기 상태를 주문 행에 나란히 둔다. `stock_phase`와
`points_phase`는 조정자가 마지막으로 확인한 상태다. 실제 참가자가 커밋한 직후 응답이 유실되면 한동안 서로 다를 수 있다.

![PREPARING에서 두 Try가 성공하면 조정자는 COMMIT_DECIDED를 저장한 뒤 Confirm을 보낸다. 거절이나 정책상 중단이면 CANCEL_DECIDED를 기록한 뒤 Cancel을 보낸다. 확정 결정 후 일시 실패에는 같은 Confirm을 재개하고, 취소에는 Try 결과가 불명확한 참가자도 포함한다.](image/23_tcc_durable_decision.png)

| 주문 단계      | 이 단계에 도달한 근거                           | 워커가 보낼 수 있는 명령           |
|----------------|-------------------------------------------------|------------------------------------|
| PREPARING      | 주문과 두 분기 키를 저장했다.                   | 미확인 Try 또는 분기 조회          |
| COMMIT_DECIDED | 두 분기의 예약을 확인하고 확정을 저장했다.      | 미확인 분기의 Confirm              |
| CANCEL_DECIDED | 업무 거절이나 중단 정책에 따라 취소를 저장했다. | 결과 미상인 분기까지 포함한 Cancel |
| COMPLETED      | 두 분기의 확정을 모두 확인했다.                 | 없음                               |
| CANCELED       | 두 분기의 취소를 모두 확인했다.                 | 없음                               |

이 단계명은 주문 서비스의 예시 계약이다. 확정 결정을 저장한 뒤 참가자 한쪽이 거절하면 취소로 되돌아가는 경로는 없다. 이미 다른 참가자가 확정을 수행했을 수 있기 때문이다. 일시 오류는 같은 결정으로 재시도하고,
상충하는 결과는 별도 조사 대상으로 둔다.

> [!NOTE]
> **근거** [Apache Seata 2.4 · TCC](https://seata.apache.org/docs/v2.4/user/mode/tcc/)

## 2. 한 번의 조건부 갱신으로 결정을 고정한다

아래는 두 Try 결과를 기록한 시점부터 시작하는 MySQL 8.4 실습이다. 입력과 키는 24편의 접수 기록에 있다고 가정한다. `revision`은 주문 행을 변경할 때마다 증가시킨다. 외부 응답을 반영할 때도
같은 버전 규칙을 사용해야 한다.

```sql
CREATE TABLE tcc_progress (
    order_id BIGINT PRIMARY KEY,
    stage ENUM('PREPARING','COMMIT_DECIDED','CANCEL_DECIDED',
               'COMPLETED','CANCELED') NOT NULL,
    stock_phase VARCHAR(16) NOT NULL,
    points_phase VARCHAR(16) NOT NULL,
    revision BIGINT NOT NULL
) ENGINE=InnoDB;
INSERT INTO tcc_progress VALUES (17, 'PREPARING', 'TRIED', 'TRIED', 7);

UPDATE tcc_progress SET stage = 'COMMIT_DECIDED', revision = revision + 1
WHERE order_id = 17 AND stage = 'PREPARING' AND revision = 7
  AND stock_phase = 'TRIED' AND points_phase = 'TRIED';
SELECT ROW_COUNT() AS commit_won;

UPDATE tcc_progress SET stage = 'CANCEL_DECIDED', revision = revision + 1
WHERE order_id = 17 AND stage = 'PREPARING' AND revision = 7;
SELECT ROW_COUNT() AS cancel_won;
SELECT * FROM tcc_progress WHERE order_id = 17;
```

자동 커밋이 켜진 별도 세션에서 순서대로 실행하면 확정 작업은 한 행을 바꾸고 취소 작업은 0행을 바꾼다. 주문은 버전 8의 `COMMIT_DECIDED`다. 두 번째 갱신은 중단 정책이 발동한 워커가 과거에 읽은
버전으로 시도한 경우다. 두 갱신을 반대 순서로 실행할 때는 새 데이터에서 취소가 이긴다.

영향 행이 0이면 작업자가 읽은 정보가 더 이상 유효하지 않을 수 있다. 같은 업데이트를 무조건 반복하거나 자신이 의도했던 명령을 전송하지 않는다. 행을 다시 읽고 이미 결정된 경로를 따른다. DB 커밋 응답이
유실된 경우에도 저장된 결정을 읽기 전에는 외부 명령을 보내지 않는다.

> [!NOTE]
>
**근거** [MySQL 8.4 · Locks Set by Different SQL Statements in InnoDB](https://dev.mysql.com/doc/refman/8.4/en/innodb-locks-set.html) · [MySQL 8.4 · ROW_COUNT()](https://dev.mysql.com/doc/refman/8.4/en/information-functions.html) · [MySQL 8.4 · START TRANSACTION, COMMIT, and ROLLBACK](https://dev.mysql.com/doc/refman/8.4/en/commit.html)

## 3. 결정 저장과 명령 전송 사이의 장애를 복구한다

O17에 확정 결정을 기록한 직후 프로세스가 종료됐다. 네트워크에 아무 요청도 나가지 않았더라도 재시작한 워커는 종료되지 않은 결정 행을 검색해 작업을 발견할 수 있다. 이 설계에서는 주문 진행 행 자체가 아직
수행할 일이 있다는 기록이다. 메모리 큐는 검색을 앞당기는 용도로만 쓴다.

1. 워커가 버전 8에서 `O17:stock`을 확정한다. 결과를 현재 단계와 버전 조건으로 반영해 재고만 `CONFIRMED`인 버전 9를 저장한다.
2. `O17:points`의 Confirm이 포인트 DB에 커밋됐지만 응답이 사라진다. 주문 행에는 여전히 포인트가 `TRIED`로 보인다.
3. 복구 워커가 같은 포인트 키로 조회하거나 다시 확정한다. 사용 원장은 한 건이어야 한다. 저장된 응답을 확인해 버전 10에 포인트 확정을 기록한다.
4. 두 분기 모두 `CONFIRMED`인 경우에만 주문을 `COMPLETED`로 바꾼다. 완료 기록 전에 워커가 다시 멈춰도 다음 스캔에서 이 조건을 검사할 수 있다.

워커 둘이 같은 버전을 읽고 이미 외부로 요청을 보낸 경우 주문 행의 버전 검사만으로 전송을 취소할 수 없다. 참가자도 같은 분기 키의 중복을 처리해야 한다. 반대로 참가자의 멱등 처리만 믿으면 두 워커가 서로
반대되는 명령을 보낼 수 있다. 두 방어책은 서로 다른 실패를 다룬다.

> [!NOTE]
>
**근거** [Apache Seata · 재시도와 빈 취소](https://seata.apache.org/blog/seata-tcc-fence/) · [AWS · 멱등 API](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/)
