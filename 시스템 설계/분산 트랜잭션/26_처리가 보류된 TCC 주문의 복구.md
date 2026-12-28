# 처리가 보류된 TCC 주문의 복구

오후 3시, 주문 O17이 10분째 처리 중이다. 재고는 이미 차감됐고 포인트는 보류 중이다. 같은 시간 동안 대기한 O18은 포인트가 부족해 취소하기로 했지만 재고가 아직 예약돼 있다. 두 주문 모두 고객에게는
`PENDING`으로 보인다. 운영자가 미결 예약을 모두 풀면 O17은 이미 판매한 상품의 대금을 받을 수 없게 된다.

## 1. 고객에게 보이는 상태에서 내부 기록으로 내려간다

조정자가 저장한 결정은 앞으로 허용할 명령을 정한다. 참가자의 기록은 그 명령이 이미 반영됐는지 알려 준다. 둘을 비교할 때는 주문 번호뿐 아니라 최초 요청의 분기 키·계정·상품·수량까지 확인한다. 응답 유실 때문에
주문 DB의 마지막 관측이 실제 참가자보다 뒤처질 수 있다.

| 주문 DB        | 재고 분기 | 포인트 분기 | 복구 워커의 판단                                                 |
|----------------|-----------|-------------|------------------------------------------------------------------|
| PREPARING      | TRIED     | 응답 미상   | 원래 키로 포인트를 확인한다. 결정 전 중단 정책을 적용할 수 있다. |
| COMMIT_DECIDED | CONFIRMED | TRIED       | 포인트 Confirm만 재개한다.                                       |
| COMMIT_DECIDED | CONFIRMED | CONFIRMED   | 두 결과를 대조하고 주문 완료 기록만 보완한다.                    |
| CANCEL_DECIDED | TRIED     | REJECTED    | 재고를 해제하고 포인트도 같은 키로 취소 상태를 기록한다.         |
| CANCEL_DECIDED | 분기 없음 | CANCELED    | 지연 Try를 막도록 재고에 빈 취소를 기록한다.                     |
| COMMIT_DECIDED | CANCELED  | CONFIRMED   | 상충하는 결과다. 자동 명령을 멈추고 기록을 보존한다.             |

조회 요청 자체가 실패한 경우를 분기 없음으로 분류하지 않는다. 특히 주문 결정 저장소에 접근할 수 없으면 미결 주문을 닫을 근거가 없다. 복구 작업을 재예약하고 접근 장애를 알린다.

![O17은 확정 결정 뒤 포인트 Confirm을 재개하고, O18은 취소 결정에 따라 예약을 해제하고 포인트 분기를 닫는다.](image/26_recover_decided_order.png)

> [!NOTE]
> **근거** [Apache Seata · 재시도와 빈 취소](https://seata.apache.org/blog/seata-tcc-fence/)

## 2. O17에서 실제로 달라질 값만 추적한다

계정 42의 최초 잔액은 3,000점이고 S7 재고는 5개다. 다른 주문은 없다고 가정한다. 다음은 확정 명령 전달 중 중단된 상황이다.

| 시각  | 확인한 사건                         | 재고 가용 / 예약 | 포인트 가용 / 보류 | 포인트 사용 원장 |
|-------|-------------------------------------|-----------------:|-------------------:|-----------------:|
| 14:50 | 두 Try 성공                         |            4 / 1 |      2,000 / 1,000 |              0건 |
| 14:51 | 확정 결정 후 재고 Confirm만 전달    |            4 / 0 |      2,000 / 1,000 |              0건 |
| 15:00 | 복구 워커가 결정과 포인트 분기 확인 |            4 / 0 |      2,000 / 1,000 |              0건 |
| 15:01 | 포인트 Confirm 커밋 뒤 응답 유실    |            4 / 0 |          2,000 / 0 |              1건 |
| 15:02 | 같은 분기를 재조회하고 주문 완료    |            4 / 0 |          2,000 / 0 |              1건 |

15시에는 보류 1,000점이 아직 결제에 필요하다. 15시 1분에는 이미 사용 기록이 남았으므로 15시 2분에 새 원장을 넣으면 안 된다. 두 시점 모두 고객은 기다리고 있지만 **처음에는 참가자의 변경이,
나중에는 조정자의 확인이 누락돼 있다.**

O18은 별개의 취소 사례다. 재고 두 개를 예약한 뒤 포인트가 거절됐다면 재고 서비스는 O18이 예약한 두 개만 돌려준다. 포인트에는 실질적으로 반환할 금액이 없다. 취소 응답을 잃더라도 같은 키로 다시 확인한 뒤
두 분기가 모두 닫혔을 때만 주문을 `CANCELED`로 바꾼다.

> [!NOTE]
>
**근거** [Apache Seata 2.4 · TCC](https://seata.apache.org/docs/v2.4/user/mode/tcc/) · [Apache Seata · 재시도와 빈 취소](https://seata.apache.org/blog/seata-tcc-fence/)

## 3. 동시에 재개해도 늦은 응답이 결과를 덮지 않게 한다

23편 실습 종료 시점의 `tcc_progress`에는 O17의 확정 결정과 버전 8이 남아 있다. 아래 실습은 각 참가자에 같은 키로 결과를 확인한 후 **주문 서비스에 관측 결과를 저장하는 부분만** 보여준다.
운영에서는 응답의 주문·분기 키와 본문이 일치하는 경우에만 해당 갱신을 수행한다.

```sql
UPDATE tcc_progress SET stock_phase = 'CONFIRMED', revision = revision + 1
WHERE order_id = 17 AND stage = 'COMMIT_DECIDED' AND revision = 8;
UPDATE tcc_progress SET points_phase = 'CONFIRMED', revision = revision + 1
WHERE order_id = 17 AND stage = 'COMMIT_DECIDED' AND revision = 9;
UPDATE tcc_progress SET stage = 'COMPLETED', revision = revision + 1
WHERE order_id = 17 AND stage = 'COMMIT_DECIDED' AND revision = 10
  AND stock_phase = 'CONFIRMED' AND points_phase = 'CONFIRMED';
SELECT order_id, stage, revision FROM tcc_progress WHERE order_id = 17;
```

예상 결과는 `17, COMPLETED, 11`이다. 같은 블록을 다시 실행해도 버전 11을 유지한다. 버전 8을 읽은 다른 워커가 뒤늦게 결과를 기록하면 갱신 건수가 0이다. 이때 현재 주문을 다시 읽고 이미
완료했다면 결과 저장만 종료한다. 버전 검사는 이미 전송한 외부 요청의 중복 효과까지 막지 않으므로 참가자의 분기 키도 유지한다.

> [!NOTE]
>
**근거** [MySQL 8.4 · Locks Set by Different SQL Statements in InnoDB](https://dev.mysql.com/doc/refman/8.4/en/innodb-locks-set.html) · [MySQL 8.4 · ROW_COUNT()](https://dev.mysql.com/doc/refman/8.4/en/information-functions.html) · [Apache Seata · 재시도와 빈 취소](https://seata.apache.org/blog/seata-tcc-fence/)

## 4. 만료와 수동 복구의 경계를 정한다

예약 만료를 15시로 정한 참가자가 독자적으로 포인트를 풀어 버렸다고 가정하자. 15시 직후 고객이 다른 주문에 전액을 사용하면 O17의 확정 명령이 도착해도 남은 포인트가 없다. 이 예제는 15시를 복구 작업이
조사할 시각으로 사용한다. 조정자 장애가 지속되면 가용 자원이 줄어드는 비용을 감수한다.

자동 복구가 멈춘 건에는 주문 ID, 분기 키, 원본 수량과 금액, 결정과 버전, 참가자의 최종 상태, 마지막 명령과 시각을 남긴다. 담당자는 결정 기록이 없어진 것인지 조회 경로만 실패한 것인지 구분하고, 이미
반영된 사용 원장과 재고 분기를 대조한다. 복구가 끝나면 미결 목록에서 빠졌는지뿐 아니라 같은 작업을 다시 조회해도 수량과 사용 건수가 바뀌지 않는지 확인한다.

> [!NOTE]
>
**근거** [Apache Seata · 재시도와 빈 취소](https://seata.apache.org/blog/seata-tcc-fence/) · [AWS · 멱등 API](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/)
