# PostgreSQL 트랜잭션의 보장 범위

요청을 저장하는 함수와 작업을 등록하는 함수가 모두 같은 DB를 사용한다. 그런데 첫 함수에서 롤백해도 두 번째 함수가 등록한 작업은 남았다. 두 함수가 빌린 연결부터 확인한다.

## 1. 같은 데이터베이스 작업을 한 연결에 묶는다

PostgreSQL 트랜잭션 블록은 같은 세션의 `BEGIN`에서 `COMMIT` 또는 `ROLLBACK`까지 수행한 SQL 작업을 다룬다. 풀을 사용한다면 트랜잭션을 연 연결에서 요청·이력·Outbox를 저장하고
같은 연결로 종료한다.

![트랜잭션 경계 안에서 함께 반영되는 DB 쓰기와 경계 밖의 외부 RPC](image/04_postgresql_boundary.png)

예를 들어 연결 C1에서 요청을 삽입하고, 라이브러리가 별도 연결 C2로 이력을 넣으면 C2는 아직 커밋되지 않은 요청을 읽지 못한다. 저장 함수마다 풀에서 연결을 빌리는 대신 호출자가 연 트랜잭션 객체를 세 함수에
전달한다.

```text
C1  BEGIN → 요청 저장 → 첫 이력 저장 → E1 저장 → COMMIT → 연결 반환
C2  커밋 전 조회 0건                         커밋 후 조회 1건
```

> [!NOTE]
> **공식
문서** [PostgreSQL 18 트랜잭션](https://www.postgresql.org/docs/18/tutorial-transactions.html) · [AWS Transactional Outbox](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/transactional-outbox.html)

## 2. 외부 호출의 결과는 별도 경계에 둔다

애플리케이션이 `BEGIN`과 `COMMIT` 사이에 RPC를 호출해도 외부 제출은 PostgreSQL의 변경에 포함되지 않는다. 외부 호출을 기다리는 동안 이미 얻은 DB 행 잠금이 트랜잭션 종료까지 남아 다른
갱신이 지연될 수도 있다.

워커 A가 10:00:00에 요청 행을 잠그고 RPC 응답을 5초 기다린다고 하자. 10:00:01에 같은 행을 갱신하려는 워커 B는 A가 10:00:05에 커밋할 때까지 약 4초를 기다릴 수 있다. 시도와 제출
예정 정보를 먼저 커밋하고 연결을 반환하면 네트워크 지연 동안 이 잠금을 잡아 둘 필요가 없다.

> [!NOTE]
> **공식
문서** [PostgreSQL 18 잠금](https://www.postgresql.org/docs/18/explicit-locking.html#LOCKING-ROWS) · [Ethereum eth_sendRawTransaction](https://ethereum.org/developers/docs/apis/json-rpc/#eth-sendrawtransaction)

## 3. 같은 ROLLBACK에서 결과가 다르게 남는지 본다

첫 번째 실습에서는 요청과 Outbox를 넣은 뒤 롤백하고 두 테이블에 새 행이 없는지 확인한다. 두 번째는 로컬 RPC에 제출하고 영수증이 확인된 시점에 DB만 롤백한다. 요청 행이 사라져도 로컬 체인 영수증은
조회할 수 있다.

두 실험 모두 롤백 후 새 연결에서 요청 건수를 센다. 두 번째 실험에 한해 테스트 도구가 보관한 H1으로 영수증과 전송 로그도 읽는다. DB가 0건이고 전송 로그가 1건이면 실험이 의도한 불일치가 드러난다.
실험마다 체인과 DB를 같은 초기 상태로 돌려 앞선 거래가 섞이지 않게 한다.

> [!NOTE]
> **공식
문서** [PostgreSQL 18 트랜잭션](https://www.postgresql.org/docs/18/tutorial-transactions.html) · [Ethereum eth_getTransactionReceipt](https://ethereum.org/developers/docs/apis/json-rpc/#eth-gettransactionreceipt) · [Ethereum 개발 네트워크](https://ethereum.org/developers/docs/development-networks/)
