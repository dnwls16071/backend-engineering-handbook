# Kafka 기반 Saga 코레오그래피 테스트

주문 상태가 `CONFIRMED`여도 재고가 두 번 빠졌다면 실패다. 반대로 브로커에 같은 이벤트가 두 번 있더라도 재고와 원장에 한 번만 반영됐다면 중복 처리 방어가 작동한 것이다. 먼저 브로커에서 다시 읽는
현상과 DB에서 중복을 막는 동작을 따로 재현한 뒤, 실제 서비스 사이의 중단 지점을 정한다.

## 1. 오프셋을 저장하지 않고 같은 이벤트를 다시 읽는다

실습은 격리된 단일 브로커와 빈 토픽을 쓴다. [39편](39_Saga%20이벤트%20처리를%20위한%20Kafka%20기초.md)의 전달 원리는 Kafka 4.2 문서를 기준으로 했고, 아래 콘솔 명령은
`apache/kafka:4.3.2` 이미지에서 확인했다. Bash와 Docker가 필요하다. 브로커의 포트를 호스트에 공개하지 않고 컨테이너 안에서 명령을 실행한다. 같은 이름의 컨테이너가 있으면 새 이름을
사용한다.

```bash
K="saga-lab-$$"
docker run --rm -d --network none --hostname localhost --name "$K" apache/kafka:4.3.2
kafka_lab() {
  docker exec -i "$K" "/opt/kafka/bin/kafka-$1.sh" --bootstrap-server localhost:9092 "${@:2}"
}
```

같은 셸에서 `docker logs "$K"`로 서버 시작 완료를 확인한 뒤 다음 명령을 실행한다. 콘솔에 넣는 값은 E1의 ID, 주문, 상품, 수량, 계정, 사용 포인트만 남긴 실습용 문자열이다. 콜론 앞의
O17은 키다.

```bash
kafka_lab topics --create --topic orders-replay --partitions 1 --replication-factor 1
printf '%s\n' 'O17:E1,O17,S7,1,M9,1000' |
  kafka_lab console-producer --topic orders-replay \
    --reader-property parse.key=true --reader-property key.separator=:

for attempt in 1 2; do
  kafka_lab console-consumer --topic orders-replay --group stock-lab --from-beginning \
    --command-property enable.auto.commit=false --max-messages 1 --timeout-ms 15000 \
    --formatter-property print.offset=true --formatter-property print.key=true
done
```

Kafka 4.3.2의 두 프로세스에서 확인한 레코드는 다음과 같다. 출력 중 안내 문구와 열 간격은 생략했다.

```text
Offset:0  O17  E1,O17,S7,1,M9,1000
Offset:0  O17  E1,O17,S7,1,M9,1000
```

한 번 발행한 기록을 같은 그룹에서 두 번 읽었다. 자동 커밋을 껐고 수동 커밋도 하지 않아 두 번째 실행에도 저장한 시작 위치가 없다. `--from-beginning`은 이 조건에서 처음부터 읽도록 한다. 이미
커밋된 그룹 위치를 강제로 되감는 실험과는 구별한다. 실습이 끝나면 같은 셸에서 `docker stop "$K"`로 이 브로커만 종료한다.

> [!NOTE]
>
**근거** [Kafka 4.3 · 콘솔 실습](https://kafka.apache.org/43/getting-started/quickstart/) · [Kafka 4.3 · 소비자 설정](https://kafka.apache.org/43/configuration/consumer-configs/) · [Docker · 컨테이너 실행](https://docs.docker.com/reference/cli/docker/container/run/)

## 2. 같은 입력을 두 번 처리해 수량과 결과 건수를 검사한다

[41편](41_재고%20서비스의%20주문%20이벤트%20처리.md) 2절의 MySQL 8.4 테이블과 프로시저를 새 스키마에 준비한다. 아직 3절의 호출은 실행하지 않는다. 위 콘솔 출력에서 키를 제외한 여섯 값을
인자로 사용한다. 다음은 자동 연동 없이 두 번의 소비를 직접 재현하는 SQL이다.

```sql
CALL apply_order('E1','O17','S7',1,'M9',1000);
CALL apply_order('E1','O17','S7',1,'M9',1000);
SELECT (SELECT available FROM stock_item WHERE sku='S7') AS remaining,
       (SELECT COUNT(*) FROM stock_inbox WHERE event_id='E1') AS inputs,
       (SELECT COUNT(*) FROM stock_work WHERE order_id='O17'
          AND result='DEDUCTED') AS deductions,
       (SELECT COUNT(*) FROM stock_outbox WHERE order_id='O17'
          AND event_type='StockDeducted') AS results;
```

MySQL 8.4.10에서 확인한 결과는 `4 / 1 / 1 / 1`이다. 두 호출 모두 성공을 반환했더라도 남은 수량이 3이면 두 번 차감한 것이다. 입력 이력이 한 건이어도 발행 결과가 0건이면 포인트 서비스가
시작할 수 없다. 수량, 처리한 입력, 실제 작업과 다음 이벤트를 한 번에 대조한다.

이번에는 새 ID E1B로 같은 주문을 보낸다. 전체 입력 이력은 두 건이 되지만 차감과 발행 결과는 각각 한 건이어야 한다. 같은 E1에 수량만 2로 바꾼 호출은 충돌로 거절돼야 한다. 이 변형을 함께 시험하면
단순히 모든 중복을 무시하는 구현도 구별할 수 있다.

> [!NOTE]
>
**근거** [AWS · 재시도와 멱등 키](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/) · [AWS · 트랜잭셔널 아웃박스](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/transactional-outbox.html) · [MySQL 8.4 · INSERT ... ON DUPLICATE KEY UPDATE](https://dev.mysql.com/doc/refman/8.4/en/insert-on-duplicate.html)

## 3. 실제 서비스에서 커밋 직후의 종료를 재현한다

앞선 두 실습은 소비자 애플리케이션과 DB를 자동으로 연결하지 않는다. 다음 통합 시험에는 별도 주문·재고·포인트 DB, 릴레이, 실제 소비자와 테스트 전용 중단 지점이 필요하다. 매 시험마다 데이터와 그룹을
분리하고, 한 번에 한 지점만 멈춘다. 일정 시간 기다린 뒤 무작위로 종료하면 어느 커밋까지 끝났는지 증명하기 어렵다.

1. 재고 소비자를 한 인스턴스로 제한한다. 자동 커밋을 끄고 E1을 처리하는 DB 호출이 성공한 직후, 오프셋을 저장하기 직전에 워커를 멈춘다.
2. 별도 연결에서 재고 4개, 차감 한 건, 발행 기록 한 건을 읽는다. 그룹의 저장 위치가 E1을 지나지 않았는지 확인한다. 재시작 때 읽을 수 있도록 로그를 보존한다.
3. 중단한 인스턴스를 종료하고 같은 그룹으로 다시 시작한다. 중단 지점은 해제한다. E1이 다시 처리된 로그와 다음 위치 커밋을 확인한다.
4. 다른 서비스의 처리가 끝난 뒤 주문 확정, 재고 4개, 잔액 2,000점, 사용 원장 한 건을 확인한다. 재고 처리 횟수와 재고 차감 횟수를 따로 기록한다.

같은 방식으로 릴레이의 전송 확인 직후, 발행 표시 직전에 중단하면 이번에는 같은 ID가 서로 다른 오프셋에 나타날 수 있다. 첫 실험은 하나의 로그 레코드를 다시 읽고, 둘째는 발행을 다시 시도한다. 두 실험을
분리해야 중복이 생긴 위치를 좁힐 수 있다.

> [!NOTE]
>
**근거** [Kafka 4.2 · 전달 보장](https://kafka.apache.org/42/design/design/) · [AWS · 트랜잭셔널 아웃박스](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/transactional-outbox.html) · [Kafka 4.2 · 소비 위치와 그룹](https://kafka.apache.org/42/javadoc/org/apache/kafka/clients/consumer/KafkaConsumer.html)

## 4. 성공, 거절, 순서 역전의 종료 조건

아래는 다른 주문이 없는 독립 실행의 기대값이다. 정상 경로는 재고 5개, 잔액 3,000점으로 시작한다. 각 행에 명시한 조건만 바꾼다.

| 조건                                   | 주문 종착 상태                           | 남은 재고와 잔액 | 추가 검증                             |
|----------------------------------------|------------------------------------------|------------------|---------------------------------------|
| 정상 주문 또는 E1 재전달               | `CONFIRMED`                              | 4개, 2,000점     | 차감과 사용 원장 각 한 건             |
| 시작 재고 0개                          | `CANCELED`                               | 0개, 3,000점     | 포인트 작업과 복원 모두 없음          |
| 시작 잔액 600점                        | `CANCELED`                               | 5개, 600점       | 포인트 사용 원장 0건, 재고 복원 한 건 |
| 잔액 600점, E4 발행 지연               | E4 전 `COMPENSATING`, 반영 후 `CANCELED` | 5개, 600점       | E3 재전달 후에도 복원 한 건           |
| 잔액 600점, 주문 쪽에서 E4를 먼저 반영 | `CANCELED` 유지                          | 5개, 600점       | 늦은 E3이 상태나 버전을 되돌리지 않음 |

마지막 행은 주문 서비스의 `order-points` 그룹만 멈추고 재고의 `stock-restore` 그룹은 계속 실행해 재현한다. E4로 주문이 닫힌 뒤 중지한 그룹을
재개한다. [43편](43_포인트%20처리%20결과에%20따른%20주문%20완료와%20보상.md)의 복원 근거를 직접 인정하는 계약을 따른 시험이다.

시험에서는 예를 들어 30초 안에 200ms 간격으로 상태를 조회하되, 기한을 넘기면 마지막 주문 버전, 원본 작업 ID, 발행 표시, 파티션과 그룹 위치를 함께 출력한다. 이 시간은 실습의 실패 판정 기준이다.
기한 초과가 주문 취소를 유발해서는 안 된다. 늦은 이벤트를 주입했다면 해당 이벤트의 처리까지 확인한 뒤 최종 상태를 다시 검사한다.

> [!NOTE]
>
**근거** [AWS · Saga 코레오그래피](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/saga-choreography.html) · [Microsoft · 보상 트랜잭션](https://learn.microsoft.com/en-us/azure/architecture/patterns/compensating-transaction) · [Kafka 4.2 · 전달 보장](https://kafka.apache.org/42/design/design/)
