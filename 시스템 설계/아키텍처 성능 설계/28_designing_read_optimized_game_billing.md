# 게임 빌링의 잔액 조회는 어떻게 빠르게 만들까

가상의 게임에서는 결제·미션·이벤트로 받은 게임 캐시를 아이템이나 유료 콘텐츠에 쓴다. 충전·사용보다 잔액 조회가 빈번한 상황을 가정한다. 거래 내역을 원장에 보존하고, 사용자별 잔액을 같은 DB의 요약 테이블에
미리 반영해 조회가 한 행으로 끝나게
한다. [Microsoft · 구체화 뷰](https://learn.microsoft.com/en-us/azure/architecture/patterns/materialized-view) · [Microsoft · 명령과 조회 모델 분리](https://learn.microsoft.com/en-us/azure/architecture/patterns/cqrs)

## 1. 거래 원장과 조회용 잔액에 다른 역할을 준다

매번 완료 거래의 amount를 합산하면 인덱스로 사용자를 찾아도 이력 전체를 합산해야 한다. 정렬 인덱스로 마지막 거래의 balance_after를 읽는 방법도 검토할 수 있다. 이 사례는 접속 화면과 구매창에서
잔액을 자주 읽으므로 user_id가 기본 키인 요약 테이블을 따로 두고, 조회 요청을 그 테이블로
보낸다. [Microsoft · 구체화 뷰](https://learn.microsoft.com/en-us/azure/architecture/patterns/materialized-view) · [Microsoft · 추가 전용 기록과 재생](https://learn.microsoft.com/en-us/azure/architecture/patterns/event-sourcing)

| 데이터                        | 저장할 값                                                                      | 쓰는 곳                                                                                                                                         |
|-------------------------------|--------------------------------------------------------------------------------|-------------------------------------------------------------------------------------------------------------------------------------------------|
| 거래 원장 · cash_transaction  | 거래 ID, 사용자 ID, 거래 유형·출처, 증감액, 거래 직후 잔액, 업무 키, 기록 시각 | 거래 내역, 감사와 요약 재생성 [Microsoft · 추가 전용 기록과 재생](https://learn.microsoft.com/en-us/azure/architecture/patterns/event-sourcing) |
| 잔액 요약 · user_cash_summary | 사용자 ID, 현재 잔액, 누적 충전·사용액, 마지막 반영 거래 ID, 갱신 시각         | 로그인 화면·구매창의 잔액 조회 [Microsoft · 구체화 뷰](https://learn.microsoft.com/en-us/azure/architecture/patterns/materialized-view)         |

완료된 원장 항목의 금액을 보존하고 환불·취소의 금액 변화는 원거래를 참조하는 반대 방향 거래로 추가한다. 외부 요청의 대기·실패 같은 진행 상태는 별도로 관리할 수 있다. balance_after는 거래 시점의
감사용 스냅샷이고, 현재 잔액은 요약 테이블을
조회한다. [Microsoft · 추가 전용 기록과 재생](https://learn.microsoft.com/en-us/azure/architecture/patterns/event-sourcing) · [Microsoft · 보상 트랜잭션](https://learn.microsoft.com/en-us/azure/architecture/patterns/compensating-transaction)

PostgreSQL 18을 쓰는 예에서 잔액 조회는 user_cash_summary의 user_id 기본 키 인덱스로 요약 행을 찾는다. 거래 내역은 cash_transaction에 (user_id,
created_at DESC, id DESC) B-tree 인덱스를 두고, 같은 사용자의 키를 기록 시각 내림차순으로 읽는다. 기록 시각이 같으면 거래 ID가 큰 항목이 먼저 온다. 실행 계획이 조회 조건과 정렬
순서에 맞는 이 인덱스를 선택하면 별도 정렬 없이 최근 3건을 가져올 수
있다. [PostgreSQL 18 · 기본 키](https://www.postgresql.org/docs/18/ddl-constraints.html#DDL-CONSTRAINTS-PRIMARY-KEYS) · [PostgreSQL 18 · B-tree 구조](https://www.postgresql.org/docs/18/btree.html#BTREE-STRUCTURE) · [PostgreSQL 18 · 복합 인덱스](https://www.postgresql.org/docs/18/indexes-multicolumn.html) · [PostgreSQL 18 · 인덱스 정렬](https://www.postgresql.org/docs/18/indexes-ordering.html)

![잔액 조회는 기본 키 B-tree의 루트와 리프를 거쳐 요약 행의 balance를 읽는다. 거래 내역 조회는 복합 B-tree에서 사용자 102의 첫 키를 찾고 같은 사용자의 최근 거래 3건을 리프 순서대로 읽는다.](image/28_balance_primary_key_and_ledger_index.png)

## 2. 차감과 원장 추가를 같은 DB 트랜잭션에 넣는다

사용 요청은 사용자 행에서 balance ≥ 차감액 조건을 만족할 때만 잔액을 차감한다. 갱신된 행이 없으면 거래를 완료 처리하지 않는다. PostgreSQL 18의 Read Committed에서는 같은 행을 다른
거래가 먼저 갱신하면 변경된 행에 조건을 다시 평가한다. 갱신된 잔액을 받아 원장의 balance_after로 기록하고, 충전·환불도 같은 쓰기 경로에서 원장과 요약을 함께 커밋한다. 원장 기록이 실패하면 요약
변경도
롤백한다. [PostgreSQL 18 · 트랜잭션](https://www.postgresql.org/docs/18/tutorial-transactions.html) · [PostgreSQL 18 · UPDATE와 RETURNING](https://www.postgresql.org/docs/18/sql-update.html) · [PostgreSQL 18 · 격리 수준](https://www.postgresql.org/docs/18/transaction-iso.html)

![잔액 조회는 사용자 ID로 요약 테이블 한 행을 읽는다. 빌링 처리는 해당 잔액을 갱신하고 거래 직후 잔액을 원장에 기록한다. 두 쓰기는 같은 DB 트랜잭션에 속해 실패 시 함께 롤백된다.](image/28_balance_summary_and_ledger_write_path.png)

## 3. 외부 결제와 내부 적립을 대사한다

외부 결제가 성공한 뒤 내부 거래가 실패할 수 있다. 외부 상태를 조회하거나 검증된 웹훅으로 성공을 확인하고, 동일한 외부 결제 ID에 연결한 업무 키로 내부 적립을 재처리한다. 고유 제약으로 처리 키를 확보하는
일과 원장·요약 갱신을 같은 로컬 트랜잭션에 넣는다. 이미 커밋된 키라면 기존 결과를 반환하고, 같은 키에 금액이나 대상이 다르면 입력을
확인한다. [Stripe · 결제 상태 확인](https://docs.stripe.com/payments/payment-intents/verifying-status) · [Stripe · 중복 웹훅 처리](https://docs.stripe.com/webhooks#handle-duplicate-events) · [PostgreSQL 18 · 고유 제약 충돌 처리](https://www.postgresql.org/docs/18/sql-insert.html#SQL-ON-CONFLICT) · [Microsoft · 보상 트랜잭션](https://learn.microsoft.com/en-us/azure/architecture/patterns/compensating-transaction)

![외부 결제가 성공했지만 내부 잔액과 원장 쓰기는 롤백된 경우다. 대사에서 동일한 결제 ID의 성공 상태를 확인해 내부 적립만 재처리하고, 고유 업무 키로 중복 적립을 막는다.](image/28_reconciling_external_payment_after_local_rollback.png)

결제 API로 같은 요청을 다시 보낼 때 쓰는 멱등 키와 빌링 DB가 적립 중복을 막기 위해 유지하는 업무 키는 적용 범위가 다르다. 응답이 끊겨 성공 여부가 불확실하면 외부 결제 상태와 내부 처리 기록을 확인한 뒤
재시도한다. [Stripe · API 멱등 요청](https://docs.stripe.com/api/idempotent_requests) · [Stripe · 중복 웹훅 처리](https://docs.stripe.com/webhooks#handle-duplicate-events)

## 4. 요약은 같은 기준으로 검증하고 원장에서 재생성한다

원장에 커밋된 거래의 합과 요약 잔액을 같은 기준 시점에서 비교한다. 불일치가 나오면 누락 거래인지, 중복 처리인지, 대사 시점 차이인지 확인해 정정한다. 완료 원장이 온전히 보존돼 있으면 요약을 재생성할 수 있다.
운영 중 재빌드할 때는 그사이에 커밋된 거래도 반영한 뒤 요약을
교체한다. [Microsoft · 추가 전용 기록과 재생](https://learn.microsoft.com/en-us/azure/architecture/patterns/event-sourcing) · [PostgreSQL 18 · 격리 수준](https://www.postgresql.org/docs/18/transaction-iso.html)

같은 부하에서 잔액 조회 p95와 DB 읽기량, 충전·사용 커밋 지연과 사용자별 행 경합을 본다. 동시 차감, 결제 알림 중복, 결제 성공 뒤 로컬 롤백, 쓰기가 계속되는 중의 요약 재생성도 각각
확인한다. [Google SRE · 지연 집계와 측정 범위](https://sre.google/sre-book/service-level-objectives/#aggregation) · [PostgreSQL 18 · 트랜잭션](https://www.postgresql.org/docs/18/tutorial-transactions.html) · [Stripe · 중복 웹훅 처리](https://docs.stripe.com/webhooks#handle-duplicate-events)

## 5. 다른 읽기 최적화에서도 갱신 비용을 따져 본다

캐시 어사이드는 미스 때 채우고 쓰기 뒤 무효화하며, 읽기 복제본은 변경을 복제해 조회를 분산한다. 조회용 비정규화와 CQRS의 구체화 뷰는 미리 배치한 데이터로 조인과 집계를 줄이는 대신 갱신 경로를 운영해야
한다. 피드의 쓰기 시 배포는 작성 시 수신자별 타임라인을 갱신해 읽기 비용을
줄인다. [Microsoft · 캐시 어사이드](https://learn.microsoft.com/en-us/azure/architecture/patterns/cache-aside) · [MySQL 8.4 · 읽기 복제본 분산](https://dev.mysql.com/doc/refman/8.4/en/replication-solutions-scaleout.html) · [Microsoft · 명령과 조회 모델 분리](https://learn.microsoft.com/en-us/azure/architecture/patterns/cqrs) · [Microsoft · 구체화 뷰](https://learn.microsoft.com/en-us/azure/architecture/patterns/materialized-view) · [Twitter 엔지니어 발표 · 타임라인 쓰기 경로](https://www.infoq.com/presentations/Real-Time-Delivery-Twitter/)
