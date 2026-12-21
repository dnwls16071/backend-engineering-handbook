# Designing a Real-Time Event-Driven Architecture

주문 접수는 주문과 이벤트 발행 의도를 같은 MySQL 트랜잭션에 저장한다. Debezium이 커밋 이후 Kafka로 전달하고, Spring Boot 소비자가 Temporal에 후속 처리를
맡긴다.

## 1. 접수와 완료를 서로 다른 응답으로 다룬다

접수 경로는 주문을 저장하고 주문 ID를 반환한다. 처리 완료는 독립적인 상태 조회에서 확인한다. 이벤트 경로의 지연은 MySQL 커밋→Kafka 도착, Kafka→워크플로우 시작, 워크플로우 시작→완료로 나눠
관측한다.

```mermaid
flowchart LR
  API["주문 접수"] --> DB["MySQL 주문 + 아웃박스"]
  DB --> D["Debezium이 binlog 읽기"]
  D --> K["Kafka 주문 이벤트"]
  K --> L["Spring Kafka 리스너"]
  L --> T["Temporal에서 Workflow 시작"]
  T --> A["Worker가 Activity 실행"]
  A --> R["업무 완료 기록"]
```

## 2. 부하와 장애가 생기는 위치를 구별한다

큐는 피크에 생긴 작업을 대기시킨다. 지속 유입이 처리량을 넘으면 대기 시간은 계속 늘어난다. Kafka 적체, Temporal Task Queue 대기, DB 연결 한도를 각각 측정하고 처리 병목 쪽에서 동시성을
조정한다.

## 3. 권장 학습 순서

Docker 환경, Kafka 핵심, CDC, Temporal Workflow와 Activity, Spring Boot 구성, 통합 실습
순서로 경계를
확인한다.

> **공식
> 문서** [AWS · Transactional Outbox](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/transactional-outbox.html) · [Debezium 3.6 · MySQL Connector](https://debezium.io/documentation/reference/3.6/connectors/mysql.html) · [Temporal Java · Workflow Basics](https://docs.temporal.io/develop/java/workflows/basics) · [Apache Kafka 4.3 · Design](https://kafka.apache.org/43/design/design/) · [Temporal · Workflows](https://docs.temporal.io/workflows) · [AWS · Avoiding Insurmountable Queue Backlogs](https://aws.amazon.com/builders-library/avoiding-insurmountable-queue-backlogs/) · [Temporal · Task Queues](https://docs.temporal.io/task-queue) · [Apache Kafka 4.3 · Introduction](https://kafka.apache.org/43/getting-started/introduction/)
