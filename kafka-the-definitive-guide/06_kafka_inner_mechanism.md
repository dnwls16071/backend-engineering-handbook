# 카프카 내부 메커니즘

## 1. 클러스터 멤버십

ZooKeeper 모드에서 카프카는 주키퍼로 클러스터의 브로커 목록을 관리한다.
각 브로커에는 설정 파일에서 지정하거나 자동으로 생성한 고유 ID가 있다.
브로커는 시작할 때 주키퍼의 `/brokers/ids` 아래에 자신의 ID를 이름으로 하는 임시 노드(ephemeral znode)를 생성한다.
컨트롤러와 일부 도구는 이 경로에 감시(watch)를 등록해 브로커의 추가와 제거를 알 수 있다.
같은 ID의 임시 노드가 이미 있으면 새 브로커의 등록이 실패한다.
[Kafka 3.9 · 브로커 등록](https://kafka.apache.org/39/implementation/distribution/#broker-node-registry)

브로커의 주키퍼 세션이 종료되거나 만료되면 주키퍼는 해당 임시 노드를 삭제한다.
브로커 목록을 감시하던 컨트롤러는 노드가 삭제되었다는 알림을 받고 해당 브로커를 오프라인으로 처리한다.
[Kafka 3.9 · 복제](https://kafka.apache.org/39/design/design/#replication), [ZooKeeper · 임시 노드](https://zookeeper.apache.org/doc/r3.9.3/zookeeperProgrammers.html#Ephemeral+Nodes)

브로커의 임시 노드가 삭제된 뒤에도 파티션의 레플리카 배치 정보에는 해당 브로커의 ID가 남는다.
같은 ID를 사용해 새 브로커를 등록하면 기존 브로커에 할당되어 있던 레플리카 배치를 이어받을 수 있다.

## 2. 컨트롤러

컨트롤러는 브로커의 등록과 상태, 파티션의 리더 같은 클러스터 메타데이터를 관리한다. 아래 그림은 Kafka 4.x의 KRaft에서 브로커 1이 중단된 뒤 활성 컨트롤러가 `orders-0`의 리더를 브로커 2로
교체하는 예시다.
[Kafka · KRaft 컨트롤러](https://kafka.apache.org/43/operations/kraft/#controllers), [Kafka · 레플리카 관리](https://kafka.apache.org/43/design/design/#replica-management)

![Kafka KRaft에서 브로커 장애를 감지한 활성 컨트롤러가 새 파티션 리더를 선출하고, 클라이언트가 새 리더로 읽기와 쓰기를 재시도하는 흐름](image/06_kafka_controller_leader_failover.png)

ZooKeeper 모드에서는 브로커 중 하나가 일반적인 브로커 기능에 더해 컨트롤러 역할을 맡는다.
주키퍼에 `/controller` 임시 노드를 먼저 생성한 브로커가 컨트롤러가 된다. 다른 브로커는 같은 경로에 중복으로 노드를 생성할 수 없으므로 한 번에 하나의 브로커만 컨트롤러로 등록된다.
브로커들은 `/controller` 노드의 변경을 알아차리기 위해 감시를 등록한다.

컨트롤러의 주키퍼 세션이 종료되거나 만료되면 `/controller` 노드가 삭제된다. 예를 들어 `zookeeper.session.timeout.ms`로 설정한 시간 동안 주키퍼가 하트비트를 받지 못하면 세션이
만료될 수 있다.
다른 브로커들은 감시를 통해 삭제 알림을 받고 `/controller` 노드 생성을 시도한다. 새 컨트롤러가 등록될 때 주키퍼의 `/controller_epoch` 값이 함께 증가한다.
[Kafka 3.9.2 · 컨트롤러 등록과 에포크 갱신](https://github.com/apache/kafka/blob/3.9.2/core/src/main/scala/kafka/zk/KafkaZkClient.scala#L114)

가비지 컬렉션으로 컨트롤러 브로커가 오래 멈춘 사이 세션이 만료되고 새 컨트롤러가 선출될 수 있다. 이전 컨트롤러가 깨어나 자신이 여전히 컨트롤러라고 판단해 요청을 보내는 경우를 좀비 컨트롤러라고 한다.
브로커는 요청에 담긴 컨트롤러 에포크가 자신이 알고 있는 에포크보다 낮으면 요청을 무시한다.
[Kafka 3.9.2 · 이전 컨트롤러 에포크 처리](https://github.com/apache/kafka/blob/3.9.2/core/src/main/scala/kafka/server/ReplicaManager.scala#L458)

브로커가 클러스터를 떠나면 컨트롤러는 해당 브로커가 리더였던 파티션을 찾아 새 리더를 선출한다. 새 상태를 주키퍼에 기록한 뒤 해당 파티션의 레플리카를 가진 브로커에 `LeaderAndIsr` 요청을 보낸다.
이 요청에는 파티션의 새 리더와 ISR(동기화된 레플리카 집합) 정보가 담긴다. 컨트롤러는 같은 브로커에 전달할 여러 파티션의 변경을 한 요청에 묶어 보낼 수 있다.
[Kafka 3.9 · 레플리카 관리](https://kafka.apache.org/39/design/design/#replica-management), [Kafka 3.9 · LeaderAndIsr 프로토콜](https://kafka.apache.org/39/design/protocol/#The_Messages_LeaderAndIsr)

새로 리더가 된 브로커 각각은 클라이언트로부터의 쓰기 혹은 읽기 요청을 처리하기 시작한다.
반면, 팔로워들은 새 리더로부터 메시지를 복제하기 시작한다. 클러스터 안의 모든 브로커는 클러스터 내 전체 브로커와 레플리카 맵을 포함하는 `MetadataCache`를 가지고 있기 때문에 컨트롤러는 모든 브로커에
리더십 변경 정보를 포함하는 `UpdateMetadata` 요청을 보내서 각각의 캐시를 업데이트하도록 한다.
브로커가 백업을 시작할 때도 비슷한 과정이 반복된다. 다만, 차이점이라면 브로커에 속한 모든 레플리카들은 팔로워로 시작하며, 리더로 선출될 자격을 얻기 위해서는 그 전에 리더에 쓰여진 메시지를 따라잡아야 한다는
것이다.

카프카는 컨트롤러를 선출하고 브로커가 클러스터에 들어오거나 나갈 때 컨트롤러에 알려주기 위해 주키퍼의 Ephemeral 노드 기능을 사용한다.
컨트롤러는 브로커가 클러스터에 들어오거나 나갈 때 파티션과 레플리카 중에서 리더를 선출할 책임을 진다.
컨트롤러는 서로 다른 2개의 브로커가 자신이 현재 컨트롤러라 생각하는 "스플릿 브레인" 현상을 방지하기 위해 에포크 번호를 사용한다.
