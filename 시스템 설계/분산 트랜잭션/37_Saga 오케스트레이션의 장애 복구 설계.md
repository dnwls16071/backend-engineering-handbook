# Saga 오케스트레이션의 장애 복구 설계

워커 A가 포인트 차감 요청을 보낸 직후 종료됐다. 살아 있는 워커 B는 A의 메모리를 읽을 수 없다. 포인트 서비스도 응답하지 않는다. B가 다음 행동을 결정하려면 조정자가 요청을 보내기 전에 저장한 정보와 포인트
서비스가 처리한 결과를 구분해야 한다.

## 1. 기록과 전송 사이에 생기는 장애

O17의 재고 한 개를 차감한 사실이 확인되면 조정자는 진행표를 `POINTS`로 바꾸고 `O17:points`, 계정 M9, 금액 1,000점을 전송 대기열에 기록한다. 이 둘을 한 로컬 트랜잭션에서 커밋한다.
전송은 그다음 워커가 맡는다. 전송 성공만으로 명령을 삭제하지 않고 업무 결과와 다음 단계의 기록까지 확인한다.

![조정자가 현재 단계와 다음 명령 의도를 함께 커밋한다. 워커 A가 명령을 전송하고 종료되면 워커 B가 저장된 의도를 읽어 같은 operationId로 재전송한다. 참가자는 이미 적용한 작업을 키로 식별해 중복 업무 효과를 막는다.](image/37_saga_command_resume_after_crash.png)

| 중단 시각                       | 조정자가 재시작 후 읽는 값 | 복구 작업                                       |
|---------------------------------|----------------------------|-------------------------------------------------|
| 단계 전이 커밋 전               | 이전 단계와 기존 작업 키   | 기존 재고 처리 결과를 다시 확인하고 전이 재실행 |
| 커밋 뒤 요청 전                 | 포인트 명령과 원본 입력    | 기록한 같은 키로 요청                           |
| 요청 뒤 응답 저장 전            | 위와 같은 포인트 명령      | 참가자에 결과를 조회하거나 같은 키로 재전송     |
| 포인트 성공과 다음 명령 커밋 뒤 | `O17:create` 대기          | 주문 생성 단계부터 재개                         |

가운데 두 행은 조정자의 기록만으로 구분되지 않는다. 발송 시각을 따로 기록해도 네트워크 요청과 그 기록을 하나의 로컬 커밋으로 묶을 수 없다. 포인트 참가자가 같은 키와 입력에 이미 반영한 결과를 반환해야 두
경우를 같은 복구 절차로 다룰 수 있다.

> [!NOTE]
> **공식
문서** [AWS · 트랜잭셔널 아웃박스](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/transactional-outbox.html) · [AWS · 요청 키와 멱등성](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/) · [AWS · Saga 조정자의 책임](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/saga-orchestration.html)

## 2. 워커 두 명이 버전 7을 읽었다면

이번에는 잔액 600점으로 포인트가 거절된다. 워커 A가 명령을 맡았지만 응답이 늦어져 30초의 작업 임대 기간이 끝났다. B가 이어받아 조회하자 참가자에는 거절이 기록돼 있다. 그 직후 A도 뒤늦게 같은 거절
응답을 받았다. 임대 시간은 새 작업자가 언제 인계받을지 정하는 예시 값이다. 이미 보낸 요청의 실행까지 취소해 주지는 않는다.

아래는 MySQL 8.4 InnoDB에서 진행표가 `order_id`로 식별된다고 가정한 전이 SQL이다. 이 예에서 업무 버전은 단계가 바뀔 때만 증가한다. 임대와 시도 정보는 명령 쪽에서 별도로 관리한다.

```sql
UPDATE workflow
SET status = 'COMPENSATING', step = 'RESTORE_STOCK', version = version + 1
WHERE order_id = 'O17' AND version = 7
  AND status = 'PENDING' AND step = 'POINTS';
```

1. B가 먼저 한 행을 바꾸면 같은 트랜잭션에서 포인트 거절과 기존 명령의 종료를 기록하고 `O17:restore`를 추가한다. 명령 추가가 실패하면 진행표 변경도 롤백한다.
2. B가 커밋한 뒤 A가 같은 조건으로 갱신하면 버전이 8이라 변경 행 수는 0이다. A는 다른 쓰기를 진행하지 않고 트랜잭션을 종료한 뒤 최신 진행표를 다시 읽는다.
3. B가 재고 복원 요청을 보낸 직후 중단되면 다음 워커가 이미 존재하는 `O17:restore`로 재시도한다. 재고 참가자는 원본 `O17:stock`의 복원 이력을 검사한다.

버전 조건은 복원 명령을 한 번만 만들도록 돕는다. 그 명령을 여러 번 전송했을 때 재고가 두 번 늘어나는 문제는 참가자가 막는다. 임대 중인 작업자만 쓰기를 허용하는 별도 정책이 있다면 임대 소유권과 세대까지
검사해야 한다.

> [!NOTE]
> **공식
문서** [MySQL 8.4 · 조건부 갱신](https://dev.mysql.com/doc/refman/8.4/en/update.html) · [AWS · 트랜잭셔널 아웃박스](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/transactional-outbox.html) · [AWS · 요청 키와 멱등성](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/) · [AWS · Saga 조정자의 책임](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/saga-orchestration.html)

### 임대 만료를 직접 재현한다

실습 워커 A가 포인트 응답을 받은 뒤 갱신 직전에 대기하도록 한다. 임대 만료 시각을 지나 B가 같은 단계에 진입하면 B부터 커밋하고 A를 깨운다. 갱신 행 수가 B는 1, A는 0이어야 한다. 다음에는 B가 복원
명령 삽입 직전에 롤백하도록 바꾼다. 이때 A가 보는 업무 버전은 7이고, 이 예의 버전 조건만 사용했다면 A가 전이를 완료한다. 어느 순서든 최종 확인 대상은 버전 8의 진행표와 복원 명령 한 건이다.

> [!NOTE]
> **공식
문서** [AWS · Saga 조정자의 책임](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/saga-orchestration.html) · [AWS · 트랜잭셔널 아웃박스](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/transactional-outbox.html)

## 3. 장기 미결 주문을 증거별로 처리한다

같은 `COMPENSATING`이라도 마지막으로 남은 기록에 따라 처리할 곳이 달라진다. 예를 들어 재고 서비스가 O17을 이미 복원했다면 관리자가 수량을 한 개 더 올려서는 안 된다. 해당 복원 결과를 조정자에
반영하는 쪽을 살핀다.

| 관찰한 증거                                        | 조사와 재개 순서                                                     |
|----------------------------------------------------|----------------------------------------------------------------------|
| 포인트 거절 기록과 복원 명령이 있고 전송 이력 없음 | 워커 가동 상태, 실행 예정 시각과 임대 상태를 확인하고 기존 명령 재개 |
| 복원 응답이 없고 원본 차감은 확인됨                | 복원 이력을 조회한 뒤 원래 키로 재요청                               |
| 동일한 복원 이력이 이미 한 건 존재                 | 상품과 수량을 대조하고 조정자 종료 전이를 재시도                     |
| 원본 차감이 없거나 계정·수량이 불일치              | 자동 실행 정지, 최초 접수·전송 기록과 참가자 원본 대사               |

단계별 최고 대기 시간과 건수, 미복원 수량, 미반환 포인트를 나눠 본다. 예를 들어 100건 중 99건이 재고 한 개를 기다리고 나머지 한 건이 5만 점 반환을 기다린다면 건수 기준 정렬만으로는 큰 금액의 지연을
놓치기 쉽다.

수동 복구에서도 담당자와 판단 근거, 적용 전 버전, 재사용한 작업 키를 기록한다. 복원 완료를 반영한 뒤 이전 워커의 응답을 다시 전달해 `CANCELED`가 유지되는지 확인한다. 미결 목록에서 사라진 것과 별개로
실제 차감과 복원이 각각 한 건인지 대조해야 복구가 끝난다.

> [!NOTE]
> **공식
문서** [Microsoft · 보상 트랜잭션](https://learn.microsoft.com/en-us/azure/architecture/patterns/compensating-transaction) · [AWS · Saga 조정자의 책임](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/saga-orchestration.html)
