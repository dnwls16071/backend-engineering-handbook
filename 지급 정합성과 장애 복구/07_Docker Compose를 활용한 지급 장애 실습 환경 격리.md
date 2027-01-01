# Docker Compose를 활용한 지급 장애 실습 환경 격리

로컬에서 워커를 재시작했더니 DB에는 이전 거래가 남았고 체인에는 거래가 보이지 않는다. 재시도하기 전에 두 저장소가 같은 실습 회차를 가리키는지 확인한다.

## 1. 로컬 서비스의 주소와 실행 경계를 정한다

Compose v2 기본 네트워크에서는 같은 프로젝트의 컨테이너가 서비스 이름으로 서로 연결된다. 예시 API와 Worker는 `db:5432` 및 로컬 `chain` 서비스를 사용한다. 호스트에서 접근할 API
포트만 루프백에 공개하고 DB·Queue·RPC는 내부 주소로 유지한다.

![호스트의 127.0.0.1:8080을 API에 매핑하고, DB·Queue·로컬 체인은 Compose 기본 네트워크에서 서비스 이름으로 연결하는 예시](image/20_compose_lab_network.png)

| 호출 위치                | 예시 주소               | 확인할 내용                          |
|--------------------------|-------------------------|--------------------------------------|
| 호스트의 실습 클라이언트 | `http://127.0.0.1:8080` | API만 호스트에서 접근한다.           |
| API 컨테이너             | `db:5432`               | 요청과 아웃박스를 저장할 DB다.       |
| Worker 컨테이너          | `http://chain:8545`     | 같은 Compose 프로젝트의 개발 노드다. |

워커 안에서 `127.0.0.1:8545`를 지정하면 워커 자신을 찾는다. 별도 터미널에서 노드를 직접 띄우는 실습과 컨테이너끼리 통신하는 실습의 주소를 구분한다.

> [!NOTE]
> **공식
문서** [Docker Compose 네트워크](https://docs.docker.com/compose/how-tos/networking/) · [Docker 포트 공개](https://docs.docker.com/engine/network/port-publishing/#publishing-ports) · [Ethereum 개발 네트워크](https://ethereum.org/developers/docs/development-networks/)

## 2. 준비 상태와 실습 데이터를 관리한다

DB에 `healthcheck`를 두고, 이를 사용하는 서비스는 `depends_on`의 `service_healthy` 조건으로 시작을 기다리게 한다. 런타임의 연결 재시도는 별도로 설계한다. 네트워크 및 계정은
로컬 개발용으로 설정하고, Worker는 시작할 때 RPC의 `eth_chainId`를 예상값과 비교한다.

PostgreSQL 데이터를 이름 있는 실습 볼륨에 두면 컨테이너를 내려도 상태를 재관측할 수 있다. `docker compose down -v`는 Compose에 선언된 이름 있는 볼륨과 컨테이너에 연결된 익명
볼륨을 삭제하므로, 테스트 DB와 로컬 체인을 지워도 되는 초기화 단계에서만 사용한다.

`eth_chainId`가 `0x7a69`이면 십진수 31337이다. 로컬 체인을 다시 만들면 같은 ID를 사용할 수 있다. 따라서 이전 회차의 테스트 토큰 주소, 알려진 블록 해시와 실습 데이터 식별자도 대조한다.
예상 체인과 다르면 워커가 지급을 꺼내기 전에 멈추고 설정을 수정한다.

> [!NOTE]
> **공식
문서** [Docker Compose 시작 순서](https://docs.docker.com/compose/how-tos/startup-order/) · [Ethereum eth_chainId](https://ethereum.org/developers/docs/apis/json-rpc/#eth-chainid) · [Docker Compose down](https://docs.docker.com/reference/cli/docker/compose/down/) · [Ethereum RPC 블록 조회](https://ethereum.org/developers/docs/apis/json-rpc/#eth-getblockbynumber)

## 3. 구성 파일을 준비한 뒤 Worker 장애를 재현한다

별도 실습용 Compose 파일에서 아래 순서로 구성과 실행 상태를 확인한다. Worker를 중지한 상태에서 접수한 요청과 작업 기록이 DB에 남고, Worker를 다시 시작하면 처리할 수 있는지 확인한다.

```sh
docker compose -p stablepay-lab config
docker compose -p stablepay-lab up -d
docker compose -p stablepay-lab ps
docker compose -p stablepay-lab stop worker
docker compose -p stablepay-lab start worker
```

위 명령의 `stop worker`와 `start worker` 사이에서 K1으로 한 번 접수한다. 이때 요청은 한 건, 실행 시도는 0건이어야 한다. Relay가 살아 있다면 아웃박스가 이미 발행 완료일 수도
있다. 워커를 다시 켠 뒤 E1에 연결된 시도가 한 건 생기는지 확인한다. 아웃박스를 미발행 상태로 남기는 시험은 Relay를 따로 멈춰야 한다.

> [!NOTE]
> **공식
문서** [Docker Compose · stop](https://docs.docker.com/reference/cli/docker/compose/stop/) · [AWS Transactional Outbox](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/transactional-outbox.html) · [PostgreSQL 18 트랜잭션](https://www.postgresql.org/docs/18/tutorial-transactions.html)
