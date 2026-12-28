# MySQL 기반 TCC 자원 예약 설계

상품 S7에 재고가 5개 있다. 주문 O17의 고객이 한 개를 선택한 뒤 포인트 서비스가 3초 동안 응답하지 않는다. 그 3초 동안 다른 고객에게 몇 개를 팔 수 있을까? 예약을 받아들였다면 답은 4개다. 재고
서비스는 주문이 끝날 때까지 다른 고객의 접근을 모두 막지 않고, O17의 한 개만 판매 대상에서 빼야 한다.

## 1. 상품 수량과 예약의 주인을 별도로 기록한다

Try가 자원을 검사하고 예약하면 Confirm과 Cancel은 이미 확보한 자원의 처리를 마친다. 이 예제에서는 단계마다 재고 DB의 짧은 트랜잭션을 커밋한다. 포인트 서비스를 기다리는 동안 다른 주문이 읽는 값은
커밋된 예약을 포함한다.

상품 행 `product_stock`에는 지금 팔 수 있는 `available`과 예약 합계 `reserved`가 있다. 분기 행 `product_branch`는 한 주문 안에서 재고 서비스가 맡은 작업 하나다.
분기 키, 상품, 수량, 현재 상태를 기록한다. 주문마다 상품 한 종류를 한 번만 예약하는 실습이라 `O17:stock`을 쓴다. 한 주문에 같은 상품의 독립적인 예약이 둘이라면 주문 항목 ID도 필요하다.

| 처리 직후      | 가용 | 예약 | O17의 분기 | O18의 분기 |
|----------------|-----:|-----:|------------|------------|
| 입고           |    5 |    0 | 없음       | 없음       |
| O17이 1개 예약 |    4 |    1 | TRIED, 1개 | 없음       |
| O18이 2개 예약 |    2 |    3 | TRIED, 1개 | TRIED, 2개 |
| O17 취소       |    3 |    2 | CANCELED   | TRIED, 2개 |
| O18 확정       |    3 |    0 | CANCELED   | CONFIRMED  |

O17 취소 시 상품 행의 예약 3개를 전부 풀면 O18이 확보한 두 개까지 다시 팔게 된다. 분기 행을 잠가 `TRIED`인지 확인하고, 그 행에 기록된 한 개만 되돌린다. 잠금을 잡은 채로 외부 서비스에 취소
가능 여부를 묻지 않도록 조정자가 먼저 결정을 저장한다.

> [!NOTE]
>
**근거** [Apache Seata 2.4 · TCC](https://seata.apache.org/docs/v2.4/user/mode/tcc/) · [Apache Seata · 재시도와 빈 취소](https://seata.apache.org/blog/seata-tcc-fence/) · [MySQL 8.4 · Locking Reads](https://dev.mysql.com/doc/refman/8.4/en/innodb-locking-reads.html)

## 2. 취소가 먼저 와도 이후의 예약을 차단한다

오후 2시에 보낸 재고 Try가 지연되고, 포인트 부족으로 조정자가 취소를 결정했다. 재고 서비스가 먼저 받은 Cancel에 “취소할 예약이 없습니다”라고 응답하고 아무 기록도 남기지 않으면 어떻게 될까? 2시
1분에 도착한 Try는 첫 요청과 구별되지 않는다. 이미 취소된 주문 때문에 재고 한 개가 묶인다.

![취소가 먼저 도착하면 참가자가 자원을 돌려주지 않은 채 같은 branchId에 취소 상태를 저장한다. 이후 같은 분기 키로 도착한 Try는 취소 상태를 확인하고 가용량을 바꾸지 않은 채 요청을 거절한다.](image/12_tcc_cancel_before_try.png)

이 설계에서는 취소 시에도 상품과 수량을 보내고, 해당 분기가 없으면 `CANCELED`를 기록한다. 재고에는 손대지 않는다. Try와 Cancel이 동시에 도착해도 두 경로가 같은 분기 기본 키에 행을 만들도록
한다. 먼저 커밋한 쪽이 Try면 Cancel은 실제 예약량을 반환한다. 먼저 커밋한 쪽이 Cancel이면 Try는 새 예약을 만들 수 없다. 동일 키로 수량이 달라진 요청은 어느 순서에서도 충돌로 분류한다.

> [!NOTE]
>
**근거** [Apache Seata · 재시도와 빈 취소](https://seata.apache.org/blog/seata-tcc-fence/) · [MySQL 8.4 · INSERT ... ON DUPLICATE KEY UPDATE](https://dev.mysql.com/doc/refman/8.4/en/insert-on-duplicate.html)

## 3. 복구 전에 두 기록이 일치하는지 검사한다

16편의 MySQL 8.4 테이블을 사용한다. 이 실습에서는 모든 예약이 분기 행을 거친다. 그래서 **상품의 예약 합계와 아직 확정·취소되지 않은 분기의 수량 합계가 일치해야 한다.** 아래 조회는 이 조건을 어긴
상품만 반환한다.

```sql
SELECT s.product_id, s.reserved, COALESCE(SUM(b.quantity), 0) AS by_branch
FROM product_stock AS s
LEFT JOIN product_branch AS b
  ON b.product_id = s.product_id AND b.phase = 'TRIED'
GROUP BY s.product_id, s.reserved
HAVING s.reserved <> COALESCE(SUM(b.quantity), 0);
```

앞 표에서 O17을 취소한 직후라면 두 값 모두 2다. O18 확정 뒤에는 두 값 모두 0이다. 두 시점 모두 조회 결과는 비어야 한다. 반대로 취소 시 카운터만 되돌리고 분기 변경을 빼먹으면 합계가 어긋난다. 한
트랜잭션에 두 변경을 묶고, 중간 오류를 주입해 둘 다 이전 값으로 돌아오는지 확인한다.

합계가 맞아도 O17의 예약이 누락되고 같은 수량을 O19에 잘못 붙였을 수 있다. 불일치가 발견되면 합계만 보고 수량을 덮어쓰지 않는다. 분기 키별 원래 요청과 주문 결정을 대조하고, 양쪽 기록이 일치한 뒤에만
누락된 명령을 재개한다.

> [!NOTE]
>
**근거** [MySQL 8.4 · START TRANSACTION, COMMIT, and ROLLBACK](https://dev.mysql.com/doc/refman/8.4/en/commit.html) · [MySQL 8.4 · Locking Reads](https://dev.mysql.com/doc/refman/8.4/en/innodb-locking-reads.html)
