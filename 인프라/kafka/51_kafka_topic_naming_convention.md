# Kafka Topic Naming Convention

토픽 이름은 권한, 모니터링, 스키마 subject, 복제 토픽 이름의 기준이 된다. 생성한 뒤에는 이름을 직접 바꿀 수 없으므로 첫 토픽을 만들기 전에 규칙을 정한다. Kafka가 강제하는 제약은 Apache
Kafka 4.3 공식 문서와 소스로 확인했고, 구조를 고르는 기준은 카프카 토픽 이름 짓는 법을 함께 참고했다.

## 1. Kafka가 강제하는 이름 제약

| 제약           | 내용                                                                                                                                                  |
|----------------|-------------------------------------------------------------------------------------------------------------------------------------------------------|
| 허용 문자      | ASCII 영문자, 숫자, `.`, `_`, `-`만 사용할 수 있다. 한글, 공백, `/`, `:`는 쓸 수 없다.                                                                |
| 길이           | 최대 249자다. 파티션 로그 디렉터리 이름이 `<토픽>-<파티션 번호>`이고 폴더 이름이 보통 255자를 넘을 수 없기 때문이다.                                  |
| 예약된 이름    | 빈 문자열, `.`, `..`는 토픽 이름으로 쓸 수 없다.                                                                                                      |
| `.`과 `_` 혼용 | 메트릭 이름의 제약 때문에 `.`과 `_`를 포함한 토픽 이름은 충돌할 수 있다. `orders.created`와 `orders_created`는 메트릭에서 같은 이름으로 보일 수 있다. |

`kafka-topics.sh --create`로 두 문자 중 하나를 포함한 토픽을 만들면 "To avoid issues it is best to use either, but not both." 경고가 출력된다.
구분자는 `.`과 `_` 중 하나로 정하고 다른 하나는 이름에 쓰지 않는다. 블로그도 둘 중 하나만 쓰는 것을 권하며, 단어 구분에는 snake case 대신 kebab case를 제안한다.

![Kafka가 강제하는 이름 제약 · 허용 문자와 길이 규칙 검증. 승인된 이름과 지표 매핑 점검.](image/51_validate_kafka_topic_name.png)

**참고 자료** [카프카 토픽 이름 짓는 법](https://data-engineer-tech.tistory.com/36)

**공식
문서** [Apache Kafka · Multi-Tenancy](https://kafka.apache.org/43/operations/multi-tenancy/) · [Apache Kafka · Basic Operations](https://kafka.apache.org/43/operations/basic-kafka-operations/) · [Apache Kafka 소스 · Topic.java](https://github.com/apache/kafka/blob/trunk/clients/src/main/java/org/apache/kafka/common/internals/Topic.java) · [Apache Kafka 소스 · TopicCommand.java](https://github.com/apache/kafka/blob/trunk/tools/src/main/java/org/apache/kafka/tools/TopicCommand.java)

## 2. 바뀌지 않는 요소로 이름을 만든다

토픽은 삭제할 수 있지만 이름을 직접 바꿀 수는 없다. 이름을 바꾸려면 새 토픽을 만들고 메시지를 옮긴 뒤 원래 토픽을 삭제해야 한다. 생산자와 소비자의 설정, 컨슈머 그룹의 오프셋, ACL, 대시보드도 함께 옮겨야
하므로 이름에는 오래 유지될 요소만 넣는다.

블로그는 팀 이름, 제품 이름처럼 조직 개편으로 바뀔 수 있는 이름과 특정 생산자·소비자 애플리케이션 이름을 넣지 말라고 권한다. 하나의 토픽을 읽는 소비자는 늘어나고 생산 서비스도 교체될 수 있기 때문이다. 어떤
서비스가 쓰고 읽는지는 이름 대신 토픽 목록과 ACL에 기록한다.

공식 문서의 멀티 테넌시 예시는 반대로 조직과 팀을 접두사에 둔다. 팀별로 prefixed ACL을 부여할 수 있어 권한 관리가 단순해지기 때문이다. 팀이 토픽 공간을 소유하는 공유 클러스터라면 조직도의 팀 이름보다
오래 유지되는 업무 영역이나 테넌트 식별자를 접두사로 정한다.

![바뀌지 않는 요소로 이름을 만든다 · 안정적인 데이터·이벤트 이름 결정. 서비스 교체가 이름 변경 요구로 이어지는지 점검.](image/51_stable_topic_and_ownership_metadata.png)

**참고 자료** [카프카 토픽 이름 짓는 법](https://data-engineer-tech.tistory.com/36)

**공식 문서** [Apache Kafka · Multi-Tenancy](https://kafka.apache.org/43/operations/multi-tenancy/)

## 3. 이름 구조 고르기

| 구조                                           | 예시                              | 출처와 기준                                                                                                                                                                                   |
|------------------------------------------------|-----------------------------------|-----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| `<organization>.<team>.<dataset>.<event-name>` | `acme.infosec.telemetry.logins`   | 공식 문서. 팀이 토픽 공간을 소유하는 조직에 맞다.                                                                                                                                             |
| `<project>.<product>.<event-name>`             | `mobility.payments.suspicious`    | 공식 문서. 한 팀이 여러 프로젝트를 관리하고 권한을 프로젝트 단위로 나눌 때 맞다.                                                                                                              |
| `<message type>.<dataset name>.<data name>`    | 블로그 본문에 완성된 예시는 없다. | 블로그가 선택한 구조다. message type은 `logging`, `queuing`, `tracking`, `etl/db`, `streaming`, `push`, `user` 등이고, dataset name과 data name은 RDBMS의 데이터베이스와 테이블에 대응시킨다. |

블로그의 message type 예시 중 `etl/db`는 `/`를 포함하므로 실제 토픽 이름에는 그대로 쓸 수 없다. `etl`이나 `db`처럼 허용 문자만으로 다시 정한다.

이 위키의 예제는 업무 영역, 데이터 이름, 호환성 버전을 `.`으로 이은 `orders.lifecycle.v1`, `orders.cdc.v1` 같은 이름을 사용한다. 이를 팀 규칙으로 정리하면 다음과 같다.

```text
<domain>.<dataset>[.<qualifier>].v<major>

orders.lifecycle.v1          주문 상태 변경 이벤트
orders.cdc.v1                주문 테이블의 변경 데이터
payments.card-approval.v2    호환되지 않는 변경으로 분리한 카드 승인 이벤트
orders.lifecycle.dlq.v1      처리하지 못한 주문 이벤트
```

- 모두 소문자로 쓰고 계층은 `.`, 단어 구분은 `-`로 한다. `_`는 사용하지 않는다.
- `domain`은 서비스나 팀 대신 업무 영역으로 정한다. `qualifier`에는 `cdc`, `dlq`, `retry`처럼 처리 방식이 다른 토픽을 구분하는 값만 넣는다.
- 버전은 기존 소비자가 읽을 수 없는 변경으로 새 토픽이 필요할 때만 올린다. 호환되는 스키마 변경은 같은 토픽에서 Schema Registry의 호환성 정책으로
  관리한다. [Avro 스키마 진화](14_evolving_kafka_event_schemas_with_avro.md)

Schema Registry의 기본 `TopicNameStrategy`는 토픽 이름에 `-key` 또는 `-value`를 붙여 subject를 만든다. 토픽을 새 이름으로 옮기면 subject와 스키마 버전 이력도
새로 시작하므로 이전 호환성 기준을 확인한 뒤 등록한다.

![이름 구조 고르기 · 공유 클러스터에서 토픽 소유 단위 확인. 접두사 기반 권한과 실제 운영 구조를 대조.](image/51_choose_topic_hierarchy_for_ownership.png)

**참고 자료** [카프카 토픽 이름 짓는 법](https://data-engineer-tech.tistory.com/36)

**공식
문서** [Apache Kafka · Multi-Tenancy](https://kafka.apache.org/43/operations/multi-tenancy/) · [Apache Kafka 소스 · Topic.java](https://github.com/apache/kafka/blob/trunk/clients/src/main/java/org/apache/kafka/common/internals/Topic.java) · [Confluent · Schema Registry Subject Name Strategy](https://docs.confluent.io/platform/current/schema-registry/fundamentals/serdes-develop/index.html#subject-name-strategy)

## 4. 플랫폼이 만드는 이름도 확인한다

MirrorMaker 2의 기본 `DefaultReplicationPolicy`는 대상 클러스터에 `{source}.{source_topic_name}` 형식으로 복제 토픽을 만든다. `us-west` 클러스터의
`foo-topic`은 `us-west.foo-topic`이 된다. 구분자는 `replication.policy.separator`로 바꿀 수 있다. 클러스터 별칭에도 토픽과 같은 문자 규칙을 적용하고, 팀 규칙의
구분자가 `.`이 아니면 이 설정을 함께 맞춘다.

Kafka Connect 분산 워커의 내부 토픽처럼 설정으로 이름을 정하는 토픽도 같은 규칙으로
짓는다. [Kafka Connect 파이프라인](08_building_and_operating_kafka_connect_pipelines.md#2-단일-모드와-분산-모드)

![플랫폼이 만드는 이름도 확인한다 · 복제·스트림 앱·스키마 전략에 쓰는 이름 확인. 파생 이름의 길이와 충돌 여부도 점검.](image/51_account_for_generated_names.png)

**공식
문서** [Apache Kafka · Geo-Replication](https://kafka.apache.org/43/operations/geo-replication-cross-cluster-data-mirroring/)

## 5. 규칙을 강제하는 방법

| 방법                              | 동작                                                                                                                                               |
|-----------------------------------|----------------------------------------------------------------------------------------------------------------------------------------------------|
| `auto.create.topics.enable=false` | 브로커 설정의 기본값은 `true`다. 끄면 존재하지 않는 토픽에 접근할 때 생성되는 이름 없는 규칙의 토픽을 막을 수 있지만, 이 설정에만 의존하지 않는다. |
| Prefixed ACL                      | 특정 접두사로 시작하는 토픽에만 권한을 준다. 예를 들어 `payments.teamA.`로 시작하는 토픽만 만들 수 있게 한다.                                      |
| `CreateTopicPolicy`               | `create.topic.policy.class.name`에 구현 클래스를 지정해 생성 요청의 이름을 검증한다. Kafka 4.3에서 이 정책은 브로커가 아닌 컨트롤러에서 실행된다.  |
| 외부 생성 절차                    | 일반 사용자의 토픽 생성을 ACL로 막고 스크립트나 자동화 도구가 대신 토픽을 만든다.                                                                  |

블로그도 `auto.create.topics.enable=false`로 자동 생성을 끄고 토픽을 관리하면 규칙을 지키는 데 도움이 된다고 설명한다. 다음은 공식 문서의 prefixed ACL 예시로,
`acme.infosec.`으로 시작하는 토픽에 생산자 권한을 준다.

```bash
bin/kafka-acls.sh \
  --bootstrap-server localhost:9092 \
  --add --allow-principal User:Alice \
  --producer \
  --resource-pattern-type prefixed --topic acme.infosec.
```

![규칙을 강제하는 방법 · 이름과 권한을 생성 전에 검증. 자동 생성 설정과 접두사 기반 ACL을 확인.](image/51_enforce_topic_naming_rules.png)

**참고 자료** [카프카 토픽 이름 짓는 법](https://data-engineer-tech.tistory.com/36)

**공식
문서** [Apache Kafka · Multi-Tenancy](https://kafka.apache.org/43/operations/multi-tenancy/) · [Apache Kafka · Broker Configs](https://kafka.apache.org/43/configuration/broker-configs/)

## 6. 토픽을 만들기 전 점검 목록

- 이름이 허용 문자와 249자 제한을 지키고, `.`과 `_`를 함께 쓰지 않는가?
- 팀, 제품, 생산자·소비자 애플리케이션처럼 바뀔 수 있는 이름이 들어가지 않았는가?
- prefixed ACL로 권한을 나눌 단위가 이름의 앞부분에 있는가?
- 버전 접미사를 올리는 기준과 Schema Registry subject를 함께 정했는가?
- MirrorMaker 2 등 플랫폼이 만드는 토픽 이름도 같은 규칙과 구분자를 따르는가?
- 토픽 생성 경로를 자동화 절차나 정책 클래스로 제한했는가?

![토픽을 만들기 전 점검 목록 · 이름·키·스키마·보관·권한을 리뷰. 실제 속성과 소비자 접근을 확인.](image/51_topic_creation_preflight.png)

**참고 자료** [카프카 토픽 이름 짓는 법](https://data-engineer-tech.tistory.com/36)

**공식 문서** [Apache Kafka · Multi-Tenancy](https://kafka.apache.org/43/operations/multi-tenancy/)
