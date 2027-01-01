# TCC 동시 요청에 따른 재고 초과 예약 방지

재고 S7이 한 개 남았다. 주문 O17과 O18은 각자 다른 주문이므로 두 요청 모두 고유한 분기 키를 갖는다. 두 워커가 잠금 없는 조회로 가용량 1을 읽고, 각자 예약을 만들고, 처음 읽은 값에서 1을 뺀 0을
저장했다고 하자. 화면에 음수 재고는 없지만 한 개를 두 명에게 약속했다. 분기 키 중복 검사만으로는 서로 다른 주문의 경쟁을 막지 못한다.

## 1. 어느 행에서 경쟁해야 하는가

| 들어온 두 요청         | 충돌하는 대상 | 최초 실행을 구별할 근거                                |
|------------------------|---------------|--------------------------------------------------------|
| O17 한 개와 O17 재전송 | 같은 분기 행  | 키와 입력이 같고 이미 처리했으면 현재 상태를 반환한다. |
| O17 한 개와 O18 한 개  | 같은 상품 행  | 가용량이 충분한 순간에만 수량을 이동한다.              |
| O17 한 개와 O17 두 개  | 같은 분기 행  | 저장된 수량이 다르면 재실행하지 않고 충돌을 알린다.    |

16편의 상품 갱신문은 `WHERE product_id = 7 AND available >= 1`과 수량 변경을 하나로 묶는다. 상품 행에 배타 잠금을 가진 트랜잭션이 있으면 늦게 도착한 갱신은 기다려야 한다. 먼저
실행한 쪽이 커밋해 가용량이 0이 되면 뒤쪽은 한 개를 더 예약할 수 없다.

![가용 수량 1인 상품에 분기 A와 B가 동시에 1개씩 예약을 시도한다. MySQL에서 상품 행의 가용량 조건을 갱신과 함께 검사한다. 먼저 반영된 분기만 TRIED가 되며 나머지는 REJECTED가 된다. 최종 카운터는 가용 0과 예약 1이다.](image/17_tcc_last_unit_contention.png)

> [!NOTE]
>
**근거** [MySQL 8.4 · Locks Set by Different SQL Statements in InnoDB](https://dev.mysql.com/doc/refman/8.4/en/innodb-locks-set.html)

## 2. 두 세션에서 경쟁 시점을 고정한다

빈 MySQL 8.4 실습 DB에 16편의 테이블과 `product_try`만 설치한다. 16편의 예제 데이터는 넣지 않는다. 첫 번째 호출은 프로시저 내부 SQL을 일부 풀어서 실행한다. 이렇게 하면 자동으로
커밋되기 전 원하는 위치에서 멈출 수 있다.

**세션 A**에서 한 개를 예약하고 커밋 직전에 기다린다. 이 예의 분기 ID는 아직 없는 새 키다.

```sql
INSERT INTO product_stock VALUES (7, 1, 0);
START TRANSACTION;
INSERT INTO product_branch VALUES ('O17:stock', 7, 1, 'NEW');
UPDATE product_stock SET available = available - 1, reserved = reserved + 1
WHERE product_id = 7 AND available >= 1;
SELECT ROW_COUNT() AS changed_rows;
UPDATE product_branch SET phase = 'TRIED' WHERE branch_id = 'O17:stock';
```

`changed_rows`가 1인지 확인한다. 이 값이 다르면 실습 초기 상태가 잘못됐으므로 세션 A를 롤백하고 데이터를 확인한다. 같은 DB에 접속한 **세션 B**에서 다른 주문의 프로시저를 실행한다.

```sql
CALL product_try('O18:stock', 7, 1);
```

B가 대기하는 동안 잠금 대기 시간이 끝나기 전에 **세션 A**로 돌아가 아래 문장을 실행한다.

```sql
COMMIT;
```

B에서 `REJECTED`를 받은 뒤 다음 두 결과를 확인한다.

```sql
SELECT available, reserved FROM product_stock WHERE product_id = 7;
SELECT branch_id, phase FROM product_branch ORDER BY branch_id;
```

가용 0개와 예약 1개, O17은 `TRIED`이고 O18은 `REJECTED`여야 한다. 12편의 수량 대조도 통과해야 한다. 새로운 빈 환경에서 A의 마지막 문장만 `ROLLBACK`으로 바꾸면 B가
`TRIED`를 받는다. 최종 수량은 똑같지만 이번에는 O17 분기 자체가 없고 O18이 유일한 예약자다.

> [!NOTE]
>
**근거** [MySQL 8.4 · Locking Reads](https://dev.mysql.com/doc/refman/8.4/en/innodb-locking-reads.html) · [MySQL 8.4 · Locks Set by Different SQL Statements in InnoDB](https://dev.mysql.com/doc/refman/8.4/en/innodb-locks-set.html)

## 3. 잠금 실패를 재고 부족과 구분한다

B가 오래 기다리다 잠금 대기 시간 초과를 받으면 B는 아직 가용량을 근거로 승인 또는 거절을 판단하지 못했다. MySQL 8.4 InnoDB는 기본 설정에서 잠금 대기 시간 초과가 난 문장만 롤백할 수 있다. 반면
교착 상태로 희생된 트랜잭션은 전체가 롤백된다.

16편의 예외 처리기는 오류 시 트랜잭션 전체를 명시적으로 롤백하고 오류를 다시 전달한다. 따라서 실패한 B가 삽입한 `NEW`만 남아 다음 실행을 막는 상황을 피한다. 세션 A를 정상 종료하고 동일한 O18 키로
처음부터 재시도한다. A가 이미 커밋했다면 이 시점의 정상 처리 결과는 재고 부족이다.

여러 상품으로 확장할 때는 잠금을 잡는 순서도 재검토한다. O17은 상품 7 다음에 8을, O18은 8 다음에 7을 잠그면 상대방이 잡은 행을 기다리는 순환이 생길 수 있다. 한 로컬 트랜잭션에서 여러 상품을
다룬다면 양쪽 모두 상품 ID 순으로 접근하도록 맞추고, 충돌 시 전체 작업을 다시 시작할 수 있도록 요청 키를 유지한다.

> [!NOTE]
>
**근거** [MySQL 8.4 · InnoDB Error Handling](https://dev.mysql.com/doc/refman/8.4/en/innodb-error-handling.html) · [MySQL 8.4 · DECLARE ... HANDLER](https://dev.mysql.com/doc/refman/8.4/en/declare-handler.html)
