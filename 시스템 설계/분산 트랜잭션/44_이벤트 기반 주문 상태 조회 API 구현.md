# 이벤트 기반 주문 상태 조회 API 구현

고객이 주문을 누르고 3초 뒤 화면을 새로 고쳤다. 재고는 복원됐지만 주문 서비스에는 아직 그 사실이 도착하지 않았다. 조회 API는 무엇을 보여줘야 할까? 이 예에서는 **주문 서비스가 마지막으로 확인하고 저장한
상태**를 반환한다. 조회할 때마다 다른 서비스의 잔액을 모아 주문 결과를 추측하지 않는다.

## 1. 주문 번호를 잃어버려도 같은 접수로 돌아온다

RFC 9110의 `202 Accepted`는 요청을 받아들였고 처리가 아직 끝나지 않았음을 나타낸다. 아래는 이 의미를 적용한 쇼핑몰의 응답 계약 예다. 응답 필드와 폴링 주기는 서비스가 정한다.

```http
HTTP/1.1 202 Accepted
Content-Type: application/json
Location: /orders/O17

{"orderId":"O17","status":"PENDING","statusUrl":"/orders/O17","version":1}
```

[40편](40_트랜잭셔널%20아웃박스를%20활용한%20주문%20이벤트%20발행.md)처럼 계정 M9의 요청 키 R17, 주문 O17, 발행할 E1이 함께 커밋된 뒤 이 응답을 보낸다. 전송 중 연결이 끊기면 고객은
조회할 ID조차 모를 수 있다. 같은 계정과 R17로 같은 내용을 제출하면 원래 O17을 찾아 현재 상태와 조회 경로를 돌려준다. 수량이 달라졌다면 기존 주문을 덮지 않고 충돌로 처리한다.

계정과 주문 번호의 연결은 서버가 확인한다. 클라이언트가 전송한 계정 번호만으로 조회 대상을 선택하지 않는다. 이 실습의 조회 본문에는 고객에게 필요한 상태와 시각만 포함하고 내부 이벤트 본문은 운영 조사에 남긴다.

> [!NOTE]
>
**근거** [RFC 9110 · 202 Accepted](https://www.rfc-editor.org/rfc/rfc9110.html#name-202-accepted) · [AWS · 재시도와 멱등 키](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/)

## 2. 조회 성공과 주문 성공을 구분한다

잔액 600점으로 주문한 고객이 `GET /orders/O17`을 호출했다. 정상적으로 주문을 찾았으므로 HTTP 응답은 성공이지만 본문의 주문은 보상 중일 수 있다.

```http
HTTP/1.1 200 OK
Content-Type: application/json
Cache-Control: no-store

{
  "orderId": "O17",
  "status": "COMPENSATING",
  "reason": "INSUFFICIENT_POINTS",
  "version": 2,
  "updatedAt": "2026-12-23T10:00:02+09:00"
}
```

| 확인한 근거                      | API 상태       | 화면에서 허용하는 안내       |
|----------------------------------|----------------|------------------------------|
| 주문과 접수 이벤트 저장          | `PENDING`      | 접수 완료, 처리 중           |
| 포인트 거절 확인, 복원 미확인    | `COMPENSATING` | 포인트 부족으로 재고 복원 중 |
| 포인트 성공 확인, 주문 확정 저장 | `CONFIRMED`    | 주문 확정                    |
| 재고 거절 또는 필요한 복원 확인  | `CANCELED`     | 주문 취소 완료와 확인한 사유 |

응답의 `version`은 주문 서비스가 상태를 바꿀 때 올리는 주문별 번호다. Kafka 오프셋이나 참가자의 테이블 버전과 비교하지 않는다. 주문 번호가 같을 때 버전 3 응답 뒤에 도착한 버전 2는 화면에
적용하지 않는다. E4가 먼저 도착해 바로 취소됐다면 버전 2가 종착 상태일 수도 있다. 버전 숫자만으로 단계 이름을 계산하지 않는 이유다.

> [!NOTE]
>
**근거** [AWS · Saga 코레오그래피](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/saga-choreography.html) · [Microsoft · 보상 트랜잭션](https://learn.microsoft.com/en-us/azure/architecture/patterns/compensating-transaction)

## 3. 상태 저장과 조회를 구현한다

다음은 [43편](43_포인트%20처리%20결과에%20따른%20주문%20완료와%20보상.md)의 전이 조건을 주문 DB에 적용하는 의사 코드다. 주문 상태와 버전, 사유, 처리 시각은 한 행에서 함께 읽는다. 이
예에서는 사용자에게 보이는 내용이 바뀔 때만 버전과 갱신 시각이 바뀐다.

```text
결과 반영(event):
    트랜잭션 안에서 해당 주문 행을 잠근다
    기존 eventId라면 저장한 내용과 대조한 뒤 중복을 종료한다
    현재 상태와 원본 작업을 대조해 적용, 보류, 충돌을 구분한다
    적용할 변화가 있으면 상태, 사유, version + 1, updatedAt을 함께 저장한다
    처리 결과 또는 다시 판정할 보류 기록을 남기고 커밋한다

주문 조회(principal, orderId):
    principal의 계정과 orderId로 주문 행을 읽는다
    접근할 수 있는 주문이 없으면 서비스의 미조회 응답을 반환한다
    저장된 상태, 사유, 버전과 갱신 시각을 반환한다
```

중복이 올 때마다 `updatedAt`을 갱신하면 몇 시간째 멈춘 주문도 방금 진행된 것처럼 보인다. 마지막 수신 시각과 마지막 상태 변경 시각은 따로 기록한다. 복제본에서 조회한다면 접수 직후 행이 보이지 않는
경우도 고려한다. 이 예제에서는 접수 직후 조회는 쓰기를 반영한 원본으로 보낸다.

> [!NOTE]
>
**근거** [MySQL 8.4 · Locking Reads](https://dev.mysql.com/doc/refman/8.4/en/innodb-locking-reads.html) · [AWS · 재시도와 멱등 키](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/)

## 4. 시간 초과 뒤에 보여 줄 상태

실습에서 화면은 접수 후 1초, 3초, 7초에 조회하고 계속 처리 중이면 자동 조회를 멈춘다고 하자. 7초는 화면의 대기 한도다. 고객이 화면을 닫았더라도 워커는 E4를 적용할 수 있다. 다시 열 때는 같은 O17을
조회한다.

운영 검증에서는 E3 처리 직후 주문의 복원 이벤트 소비만 멈춘다. 재고가 이미 5개여도 조회는 `COMPENSATING`을 유지해야 한다. 소비를 재개한 뒤 `CANCELED`로 바뀌고, 같은 E4를 다시 보내도
버전과 갱신 시각이 유지되는지 확인한다. 기한을 넘긴 주문은 마지막 이벤트와 미처리 기록을 조사한다. 조회 코드에서 임의로 취소하면 이후에 도착한 성공 결과와 충돌할 수 있다.

> [!NOTE]
>
**근거** [RFC 9110 · 202 Accepted](https://www.rfc-editor.org/rfc/rfc9110.html#name-202-accepted) · [AWS · Saga 코레오그래피](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/saga-choreography.html) · [Microsoft · 보상 트랜잭션](https://learn.microsoft.com/en-us/azure/architecture/patterns/compensating-transaction)
