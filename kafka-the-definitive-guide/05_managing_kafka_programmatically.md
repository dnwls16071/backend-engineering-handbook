# 프로그램 내에서 코드로 카프카 관리하기

## 1. AdminClient

### 비동기적이고 최종적 일관성을 가지는 API

카프카의 `AdminClient`는 비동기적으로 작동한다. 각 메서드는 요청을 클러스터 컨트롤러로 전송한 뒤 바로 하나 이상의 `Future` 객체를 리턴한다.

`Future` 객체는 비동기 작업의 결과를 가리키며, 결과를 확인하거나 작업을 취소하거나 작업이 완료될 때까지 대기하는 메서드를 가지고 있다. 작업이 완료되었을 때 실행할 함수를 지정하는 메서드도 있다.
카프카의 `AdminClient`는 `Future` 객체를 `Result` 객체 안에 감싸는데, `Result` 객체는 작업이 끝날 때까지 대기하거나 작업 결과에 대해 일반적으로 뒤이어 쓰이는 작업을 수행하는 헬퍼
메서드를 가지고 있다.
예를 들어 카프카의 `AdminClient.createTopics` 메서드는 `CreateTopicsResult` 객체를 리턴하는데, 이 객체는 모든 토픽이 생성될 때까지 기다리거나 각 토픽의 상태를 확인하거나 특정
토픽이 생성된 뒤 해당 토픽의 설정을 바로 가져올 수 있게 해 준다.

카프카 컨트롤러에서 브로커로 메타데이터가 비동기적으로 전파되므로 `AdminClient` API가 리턴하는 `Future` 객체들은 컨트롤러 상태가 완전히 업데이트된 시점에 완료된 것으로 간주된다.
이 시점에는 아직 새 상태를 모르는 브로커가 있을 수 있으므로 `listTopics` 요청을 최신 상태를 전달받지 않은 브로커가 처리할 수 있다.
이런 속성을 최종적 일관성(eventual consistency)이라고 한다. 최종적으로 모든 브로커는 모든 토픽에 대해 알게 될 것이지만, 정확히 그게 언제가 될지에 대해서는 아무런 보장도 할 수 없다.

### 옵션

`AdminClient`의 각 메서드는 메서드별로 특정한 `Options` 객체를 인수로 받는다.
예를 들어 `listTopics` 메서드는 `ListTopicsOptions` 객체를 인수로 받고, `describeCluster`는 `DescribeClusterOptions`를 인수로 받는다.
이 객체들은 브로커가 요청을 어떻게 처리할지에 대해 서로 다른 설정을 담는다. 모든 `AdminClient` 메서드가 가지고 있는 매개변수는 `timeoutMs`다.
이 값은 클라이언트가 `TimeoutException`을 발생시키기 전에 클러스터로부터의 응답을 기다리는 시간을 조정한다.
다른 옵션으로는 `listTopics`가 내부 토픽을 리턴할지, `describeCluster`가 클라이언트에 실행 권한이 있는 작업을 리턴할지 등을 정할 수 있다.

### 수평 구조

모든 어드민 작업은 `KafkaAdminClient`에 구현되어 있는 아파치 카프카 프로토콜을 사용해서 이루어진다.
여기에는 객체 간의 의존 관계나 네임스페이스 같은 게 없다. 인터페이스가 꽤 크기 때문에 다소 논란이 있기는 하지만, 이런 구조에는 장점이 있다.
어드민 작업을 코드로 수행하는 방법을 알아야 할 때 Javadoc에서 필요한 메서드를 찾아 쓰면 되고, IDE의 자동 완성도 활용할 수 있다.
엉뚱한 것을 찾고 있는지 고민할 필요가 전혀 없다.

### 추가 참고 사항

클러스터 상태를 변경하는 모든 작업은 컨트롤러에 의해 수행된다.
클러스터 상태를 읽기만 하는 작업(list, describe)은 아무 브로커에서나 수행될 수 있으며, 클라이언트가 부하가 가장 적다고 판단한 브로커로 전달된다.
API를 사용하는 입장에서는 별 차이가 없어 보이지만 뭔가 예상치 못한 결과가 나왔을 때 이 점을 염두에 두고 있으면 좋다.

## 2. AdminClient 사용법: 생성, 설정, 닫기

Java 17과 `org.apache.kafka:kafka-clients:4.3.2`를 사용하는 토픽 조회 예제다. `bootstrap.servers`에는 실행 환경에서 접속할 수 있는 브로커 주소를 넣는다. 이
예제의 기본값은 `localhost:19092`이며, 다른 주소는 첫 번째 인수로 넘길 수
있다. [Kafka · Admin Configs](https://kafka.apache.org/43/configuration/admin-configs/)

```groovy
dependencies {
    implementation 'org.apache.kafka:kafka-clients:4.3.2'
}
```

```java
import java.util.Properties;
import java.util.Set;
import java.util.concurrent.TimeUnit;

import org.apache.kafka.clients.admin.Admin;
import org.apache.kafka.clients.admin.AdminClientConfig;
import org.apache.kafka.clients.admin.ListTopicsOptions;

public class ListKafkaTopics {
	static void main(String[] args) throws Exception {
		String bootstrapServers = args.length == 0 ? "localhost:19092" : args[0];

		Properties config = new Properties();
		config.put(AdminClientConfig.BOOTSTRAP_SERVERS_CONFIG, bootstrapServers);
		config.put(AdminClientConfig.CLIENT_ID_CONFIG, "list-kafka-topics");

		ListTopicsOptions options = new ListTopicsOptions()
			.listInternal(false)
			.timeoutMs(5_000);

		try (Admin admin = Admin.create(config)) {
			Set<String> topics = admin.listTopics(options).names().get(6, TimeUnit.SECONDS);
			topics.stream().sorted().forEach(System.out::println);
		}
	}
}
```

정적 메서드인 `create` 메서드는 설정값을 담고 있는 `Properties` 객체를 인수로 받는다.
반드시 있어야 하는 설정은 클러스터에 대한 URI 하나뿐이다.
프로덕션 환경에서는 브로커 중 하나에 장애가 발생할 경우를 대비해서 브로커를 3개 이상 지정하는 것이 보통이다.

`AdminClient`를 시작했으면 결국엔 닫아야 한다. `close`를 호출할 때는 아직 진행 중인 작업이 있을 수 있다는 것을 명심해야 한다.
이런 이유 때문에 `close` 메서드 역시 타임아웃 매개변수를 받는다. 일단 `close`를 호출하면 다른 메서드를 호출해서 요청을 보낼 수는 없지만 클라이언트는 타임아웃이 만료될 때까지 응답을 기다릴 것이다.
타임아웃이 발생하면 클라이언트는 진행 중인 작업을 모두 멈추고 모든 자원을 해제한다. 타임아웃 없이 `close`를 호출한다는 것은 얼마가 되었든 진행 중인 모든 작업이 완료될 때까지 대기한다는 의미다.

### client.dns.lookup

이 설정은 아파치 카프카 2.1.0에서 추가되었다.
기본적으로 카프카는 부트스트랩 서버 설정에 포함된 호스트명을 기준으로 연결을 검증하고 해석하고 생성한다(브로커에서 호스트 정보를 받은 뒤에는 `advertised.listeners`에 설정된 호스트명을 기준으로
연결한다).
이 단순한 모델은 대부분의 경우 제대로 작동하지만, DNS 별칭을 사용하거나 하나의 DNS 항목이 IP 주소 2개 이상으로 연결될 경우에는 맹점이 있다.

#### 1. DNS 별칭을 사용하는 경우

`broker1.hostname.com, broker2.hostname.com`과 같은 네이밍 컨벤션을 따르는 브로커들을 가지고 있다고 가정하자.
이 모든 브로커들을 부트스트랩 서버 설정에 일일이 지정하는 것보다 이 모든 브로커 전체를 가리킬 하나의 DNS 별칭을 만들 수 있다.
어떤 브로커가 클라이언트와 처음으로 연결될지는 그리 중요하지 않기 때문에 부트스트래핑을 위해 `all-brokers.hostname.com`을 사용할 수 있다는 것이다.
이것은 매우 편리하지만 SASL을 사용해서 인증을 하려고 할 때에는 문제가 된다. SASL을 사용할 경우 클라이언트는 `all-brokers.hostname.com`에 대해서 인증을 시도하려고 하는데, 서버의 보안
주체는 `broker2.hostname.com`이기 때문이다.
만약 호스트명이 일치하지 않을 경우 악의적인 사용자가 중간자 공격을 시도하고 있을 수도 있기 때문에 SASL은 인증을 거부하고 연결도 실패한다.
이러한 경우 `client.dns.lookup=resolve_canonical_bootstrap_servers_only` 설정을 잡아 주면 된다. 이 설정이 되어 있을 경우 클라이언트는 DNS 별칭을 펼치게 되기
때문에 DNS 별칭에 포함된 모든 브로커 이름을 일일이 부트스트랩 서버 목록에 넣어 준 것과 동일하게 작동하게 된다.

#### 2. 다수의 IP 주소로 연결되는 DNS 이름을 사용하는 경우

최근의 네트워크 아키텍처에서 모든 브로커를 프록시나 로드밸런서 뒤로 숨기는 것은 매우 흔하다.
외부로부터의 연결을 허용하기 위해서 로드밸런서를 두어야 하는 쿠버네티스를 사용할 경우 특히나 그렇다.
이 경우, 로드밸런서가 단일 장애점(SPOF)이 되는 것을 보고 싶지는 않을 것이다. 이와 같은 이유 때문에 `broker1.hostname.com`을 여러 개의 IP 주소로 연결하는 것은 매우 흔하다.
이 IP 주소들은 시간이 지남에 따라 변경될 수 있다. 기본적으로 카프카 클라이언트는 해석된 첫 번째 호스트명으로 연결을 시도할 뿐이다.
뒤집어 말하면 해석된 IP 주소가 사용 불능일 경우 브로커가 멀쩡하게 작동하고 있는데도 클라이언트는 연결에 실패할 수 있다는 얘기다. 이런 이유 때문에 클라이언트가 로드밸런싱 계층의 고가용성을 충분히 활용할 수
있도록 `client.dns.lookup=use_all_dns_ips`를 사용하는 것이 강력히 권장된다.

### request.timeout.ms

이 설정은 애플리케이션이 `AdminClient`의 응답을 기다릴 수 있는 시간의 최댓값을 정의한다. 이 시간에는 클라이언트가 재시도가 가능한 에러를 받고 재시도하는 시간이 포함된다.
기본값은 120초로 꽤 길지만, 몇몇 `AdminClient` 작업 같은 경우 응답에 꽤 시간이 걸릴 수 있다.
각각의 `AdminClient` 메서드는 해당 메서드에만 해당하는 타임아웃 값을 포함하는 `Options` 객체를 받는다.
만약 애플리케이션에서 `AdminClient` 작업이 주요 경로에 있을 경우, 타임아웃 값을 낮게 잡아 준 뒤 제시간에 리턴되지 않는 응답은 조금 다른 방식으로 처리해야 할 수도 있다.

## 3. 필수적인 토픽 관리 기능

`AdminClient`의 가장 흔한 활용 사례는 바로 토픽 관리다. 토픽 목록 조회, 상세 내역 조회, 생성 및 삭제가 들어간다.

```java
ListTopicsResult topics = admin.listTopics();
topics.

names().

get().

forEach(System.out::println);
```

`admin.listTopics()`가 `Future` 객체들을 감싸고 있는 `ListTopicsResult` 객체를 리턴한다는 점을 기억해야 한다.
`topics.names()`는 토픽 이름의 집합에 대한 `Future` 객체를 리턴한다. 이 `Future` 객체에서 `get` 메서드를 호출하면 실행 스레드는 서버가 토픽 이름 집합을 리턴할 때까지 기다리거나
아니면 타임아웃 예외를 발생시킨다.
토픽 이름 집합을 받으면 반복문을 사용해서 모든 토픽 이름을 출력할 수 있다.

특정 토픽이 존재하는지를 확인하는 방법 중 하나는 모든 토픽 목록을 받은 뒤 내가 원하는 토픽이 그 안에 있는지를 확인하는 것이다.
큰 클러스터에서는 이 방법이 비효율적일 수 있다. 뿐만 아니라 때로는 단순한 토픽의 존재 여부 이상의 정보가 필요할 때가 있다.
예를 들어, 카프카 커넥트와 컨플루언트의 스키마 레지스트리는 설정을 저장하기 위해 카프카 토픽을 사용한다. 이들은 처음 시작할 때 아래 조건을 만족하는 설정 토픽이 있는지를 확인한다.

- 하나의 파티션을 갖는다. 이것은 설정 변경에 온전한 순서를 부여하기 위해 필요하다.
- 가용성을 보장하기 위해 3개의 레플리카를 가진다.
- 오래된 설정값도 계속해서 저장하도록 토픽에 압착 설정이 되어 있다.

## 4. 설정 관리

`ConfigResource` 객체로 설정을 관리할 수 있다. 설정 가능한 자원에는 브로커, 브로커 로거, 토픽이 있다.
브로커 설정과 브로커 로깅 설정을 확인하거나 변경할 때는 보통 `kafka-configs.sh` 또는 다른 카프카 관리 도구를 사용한다. 애플리케이션에서 사용하는 토픽의 설정을 확인하거나 수정하는 일도 흔하다.

예를 들어 많은 애플리케이션은 올바른 동작을 위해 압착이 설정된 토픽을 사용한다.
이 경우 애플리케이션에서 해당 토픽의 압착 설정을 주기적으로 확인하고, 설정이 빠져 있으면 바로잡는 것이 좋다.

## 5. 컨슈머 그룹 관리

### 컨슈머 그룹 살펴보기

컨슈머 그룹을 살펴보거나 수정하려면 먼저 그룹 목록을 조회한다.

```java
admin.listConsumerGroups().

valid().

get().

forEach(System.out::println);
```

`valid().get()`은 조회에 성공한 컨슈머 그룹 목록을 반환한다. 조회 중 발생한 오류는 `errors()`로 따로 확인할 수 있다.
[Kafka · ListConsumerGroupsResult](https://kafka.apache.org/43/javadoc/org/apache/kafka/clients/admin/ListConsumerGroupsResult.html)

특정 그룹의 상세 정보는 다음과 같이 조회한다.

```java
ConsumerGroupDescription consumerGroupDescription = admin.describeConsumerGroups(CONSUMER_GROUP_LIST)
	.describedGroups()
	.get(CONSUMER_GROUP)
	.get();
```

`consumerGroupDescription`에는 그룹 멤버의 식별자와 호스트명, 멤버별로 할당된 파티션, 파티션 할당 알고리즘, 그룹 코디네이터의 호스트명이 담겨 있다.
이 정보는 컨슈머 그룹의 문제를 진단하는 데 유용하다. 파티션별 커밋 오프셋과 끝 오프셋까지의 거리인 랙(lag)은 별도로 조회한다.
[Kafka · DescribeConsumerGroupsResult](https://kafka.apache.org/43/javadoc/org/apache/kafka/clients/admin/DescribeConsumerGroupsResult.html#describedGroups())

예전에는 카프카 내부 토픽에서 컨슈머 그룹의 오프셋 커밋 메시지를 읽어 파싱하는 방식으로 커밋 오프셋을 확인했다.
이 방식은 카프카의 내부 메시지 형식에 의존하므로 권장하지 않는다.

`listConsumerGroupOffsets`로 그룹의 커밋 오프셋을 조회하고, `listOffsets`에 `OffsetSpec.latest()`를 넘겨 같은 파티션의 끝 오프셋을 가져온다.
아래 예제는 앞에서 사용한 `admin`과 `CONSUMER_GROUP`을 그대로 사용하며, 커밋 오프셋이 있는 파티션만 출력한다.
[Kafka · Admin API](https://kafka.apache.org/43/javadoc/org/apache/kafka/clients/admin/Admin.html#listConsumerGroupOffsets(java.lang.String)),
[Kafka · ListConsumerGroupOffsetsResult](https://kafka.apache.org/43/javadoc/org/apache/kafka/clients/admin/ListConsumerGroupOffsetsResult.html#partitionsToOffsetAndMetadata()),
[Kafka · OffsetSpec](https://kafka.apache.org/43/javadoc/org/apache/kafka/clients/admin/OffsetSpec.html#latest())

```java
Map<TopicPartition, OffsetAndMetadata> committedOffsets = admin.listConsumerGroupOffsets(CONSUMER_GROUP)
	.partitionsToOffsetAndMetadata()
	.get(6, TimeUnit.SECONDS);

Map<TopicPartition, OffsetSpec> latestOffsets = new HashMap<>();
for(
var entry :committedOffsets.

entrySet()){
	if(entry.

getValue() !=null){
	latestOffsets.

put(entry.getKey(),OffsetSpec.

latest());
	}
	}

	if(latestOffsets.

isEmpty()){
	System.out.

println("No committed offsets for group "+CONSUMER_GROUP);
}else{
var endOffsets = admin.listOffsets(latestOffsets).all().get(6, TimeUnit.SECONDS);
    for(
var entry :endOffsets.

entrySet()){
TopicPartition partition = entry.getKey();
long committedOffset = committedOffsets.get(partition).offset();
long endOffset = entry.getValue().offset();
long lag = endOffset - committedOffset;

        System.out.

printf("%s committed=%d end=%d lag=%d%n",partition, committedOffset, endOffset, lag);
    }
		}
```

커밋 오프셋은 컨슈머가 다음에 읽을 위치다. 예를 들어 커밋 오프셋이 `2`이고 끝 오프셋이 `5`이면 랙은 `3`이다. 랙은 두 오프셋 사이의 거리로 해석한다.
[Kafka · KafkaConsumer](https://kafka.apache.org/43/javadoc/org/apache/kafka/clients/consumer/KafkaConsumer.html),
[Kafka · Basic Kafka Operations](https://kafka.apache.org/43/operations/basic-kafka-operations/#checking-consumer-position)

### 컨슈머 그룹 수정하기

`AdminClient`는 컨슈머 그룹을 수정하는 메서드를 제공한다. SRE는 비상 상황에 대응하는 복구 도구를 만들 때 이 메서드를 자주 사용한다.

이들 중에서도 오프셋 변경 기능이 가장 유용하다. 오프셋을 삭제하면 컨슈머가 다시 시작할 때 `auto.offset.reset` 설정에 따라 읽기 시작할 위치가 결정된다.

변경된 오프셋은 컨슈머가 새로 시작하거나 새 파티션을 할당받아 저장된 오프셋을 읽을 때 반영된다. 카프카에서 그룹의 커밋 오프셋을 변경하려면 해당 그룹의 컨슈머를 모두 중지해야 한다.

상태를 저장하는 컨슈머 애플리케이션에서 오프셋을 토픽의 시작점으로 되돌리면 기존 상태가 잘못될 수 있다.
예를 들어 신발 판매량을 집계하는 스트림 애플리케이션에서 오전 8시에 입력 데이터의 문제를 발견해 오전 3시 이후의 판매량을 다시 계산해야 한다고 하자.
기존 집계 결과를 그대로 둔 채 오프셋을 오전 3시로 되돌리면 이미 반영한 판매 건을 중복 집계하게 된다.
이 경우 오프셋을 되돌릴 때 상태 저장소도 함께 조정해야 한다. 개발 환경에서는 상태 저장소를 삭제한 뒤 오프셋을 입력 토픽의 시작점으로 되돌릴 수 있다.

아래 예제는 앞 절의 `admin`과 `CONSUMER_GROUP`을 사용해 테스트 토픽 `lag-demo`의 모든 파티션에서 그룹의 커밋 오프셋을 현재 남아 있는 데이터의 시작점으로 되돌린다.
실행하기 전에 해당 그룹의 컨슈머를 모두 중지한다. 재시작한 컨슈머는 변경된 오프셋부터 데이터를 다시 읽는다.
[Kafka · OffsetSpec](https://kafka.apache.org/43/javadoc/org/apache/kafka/clients/admin/OffsetSpec.html#earliest()),
[Kafka · Admin API](https://kafka.apache.org/43/javadoc/org/apache/kafka/clients/admin/Admin.html#alterConsumerGroupOffsets(java.lang.String,java.util.Map))

```java
String topic = "lag-demo";

var topicDescription = admin.describeTopics(List.of(topic))
	.topicNameValues()
	.get(topic)
	.get(6, TimeUnit.SECONDS);

Map<TopicPartition, OffsetSpec> earliestOffsets = new HashMap<>();
for(
var partition :topicDescription.

partitions()){
	earliestOffsets.

put(new TopicPartition(topic, partition.partition()),OffsetSpec.

earliest());
	}

var startOffsets = admin.listOffsets(earliestOffsets).all().get(6, TimeUnit.SECONDS);
Map<TopicPartition, OffsetAndMetadata> resetOffsets = new HashMap<>();
for(
var entry :startOffsets.

entrySet()){
	resetOffsets.

put(entry.getKey(), new

OffsetAndMetadata(entry.getValue().

offset()));
	}

	admin.

alterConsumerGroupOffsets(CONSUMER_GROUP, resetOffsets).

all().

get(6,TimeUnit.SECONDS);
resetOffsets.

forEach((partition, offset) ->
	System.out.

printf("%s committed=%d%n",partition, offset.offset()));
```

`alterConsumerGroupOffsets`는 파티션별로 성공 또는 실패할 수 있다. 오류가 발생하면 앞 절의 `listConsumerGroupOffsets`로 커밋 오프셋을 다시 조회해 실제 변경 결과를
확인한다.
[Kafka · Admin API](https://kafka.apache.org/43/javadoc/org/apache/kafka/clients/admin/Admin.html#alterConsumerGroupOffsets(java.lang.String,java.util.Map,org.apache.kafka.clients.admin.AlterConsumerGroupOffsetsOptions))

## 6. 클러스터 메타데이터

애플리케이션이 연결된 클러스터의 메타데이터를 직접 조회해야 하는 경우는 드물다.
카프카 클라이언트가 브로커 수와 컨트롤러 같은 클러스터 정보를 추상화하므로, 애플리케이션은 토픽과 파티션 정보로 메시지를 읽거나 쓸 수 있다.

아래 예제는 `bootstrap.servers`로 연결한 `admin`을 사용해 KRaft 클러스터의 ID, 브로커 수와 접속 주소, 활성 컨트롤러의 노드 ID를 조회한다.
`bootstrap.servers`로 연결하면 `DescribeClusterResult.controller()`는 임의의 브로커를 가리킬 수 있으므로, 활성 컨트롤러는 메타데이터 쿼럼의 `leaderId()`로
확인한다.
[Kafka · DescribeClusterResult](https://kafka.apache.org/43/javadoc/org/apache/kafka/clients/admin/DescribeClusterResult.html),
[Kafka · Admin.describeMetadataQuorum](https://kafka.apache.org/43/javadoc/org/apache/kafka/clients/admin/Admin.html#describeMetadataQuorum()),
[Kafka · KRaft](https://kafka.apache.org/43/operations/kraft/)

```java
var cluster = admin.describeCluster();
String clusterId = cluster.clusterId().get(6, TimeUnit.SECONDS);
var brokers = cluster.nodes().get(6, TimeUnit.SECONDS);

System.out.

printf("Cluster ID: %s%n",clusterId);
System.out.

printf("Broker count: %d%n",brokers.size());
	for(
var broker :brokers){
	System.out.

printf("Broker %d: host=%s port=%d%n",broker.id(),broker.

host(),broker.

port());
	}

var quorum = admin.describeMetadataQuorum().quorumInfo().get(6, TimeUnit.SECONDS);
System.out.

printf("Active controller ID: %d%n",quorum.leaderId());
```

## 7. 고급 어드민 작업

자주 사용하지는 않지만 장애 대응에 유용한 고급 어드민 메서드가 있다.
실행에 따른 영향이 클 수 있으므로 사용 방법을 미리 익혀 두는 것이 좋다.

### 토픽에 파티션 추가하기

토픽의 파티션 수는 보통 토픽을 생성할 때 결정한다.
각 파티션은 많은 양의 데이터를 처리할 수 있으므로, 토픽의 처리량을 높이기 위해 파티션을 추가하는 경우는 드물다.
애플리케이션은 같은 키를 가진 메시지가 같은 파티션에 들어가 한 컨슈머에서 순서대로 처리된다는 전제에 의존할 수 있다.
따라서 파티션을 추가하기 전에 해당 토픽을 읽는 애플리케이션에 미치는 영향을 확인해야 한다.
기존 파티션의 처리량이 한계에 이르면 `createPartitions`로 지정한 토픽에 파티션을 추가할 수 있다.
여러 토픽을 한 번에 확장할 경우 일부 토픽은 성공하고 나머지는 실패할 수도 있다.

### 토픽에서 레코드 삭제하기

데이터를 정해진 기한 안에 삭제해야 한다면 토픽의 보존 정책이 실제로 언제 데이터를 삭제하는지 확인해야 한다.
카프카는 로그 세그먼트 단위로 데이터를 정리한다. 예를 들어 보존 기간을 30일로 설정해도 다른 레코드와 같은 세그먼트에 들어 있는 레코드는 30일이 지난 뒤에도 남아 있을 수 있다.
[Kafka · 토픽 설정](https://kafka.apache.org/43/configuration/topic-configs/#segment.bytes)

`deleteRecords`는 지정한 오프셋보다 작은 오프셋의 레코드를 컨슈머가 읽을 수 없게 한다. 삭제 결과의 `lowWatermark()`로 파티션에서 읽을 수 있는 오프셋의 하한을 확인할 수 있다. 디스크의
세그먼트 파일은 별도로 삭제된다.
[Kafka · Admin.deleteRecords](https://kafka.apache.org/43/javadoc/org/apache/kafka/clients/admin/Admin.html#deleteRecords(java.util.Map)),
[Kafka · DeletedRecords](https://kafka.apache.org/43/javadoc/org/apache/kafka/clients/admin/DeletedRecords.html#lowWatermark()),
[Kafka · 파일 삭제 지연](https://kafka.apache.org/43/configuration/topic-configs/#file.delete.delay.ms)

시각을 기준으로 삭제 범위를 정하려면 `listOffsets`에 `OffsetSpec.forTimestamp()`를 전달해 지정 시각 이상인 레코드 중 가장 이른 오프셋을 조회한다. 이 값을
`deleteRecords`의 경계로 사용하면 해당 오프셋 앞의 레코드가 삭제된다.
[Kafka · OffsetSpec.forTimestamp](https://kafka.apache.org/43/javadoc/org/apache/kafka/clients/admin/OffsetSpec.html#forTimestamp(long))

### 리더 선출

- 선호 리더 선출(preferred leader election)
    - 각 파티션은 선호 리더라 불리는 레플리카를 하나씩 가진다.
    - 여기에 '선호'라는 이름이 붙은 이유는 모든 파티션이 선호 리더 레플리카를 리더로 삼을 경우 각 브로커마다 할당되는 리더의 개수가 균형을 이루기 때문이다.
    - 자동 리더 재균형이 활성화되어 있으면 카프카는 리더 분포를 주기적으로 확인하고, 불균형이 생겼을 때 선호 레플리카로 리더를 되돌릴 수 있다.
    - 수동으로 선호 리더를 선출하려면 `electLeaders()`에 `ElectionType.PREFERRED`를 전달한다. 이때 선호 레플리카가 온라인 상태이며 ISR(동기화된 레플리카 집합)에 속해야
      한다.
- 언클린 리더 선출(unclean leader election)
    - 만약 어느 파티션의 리더 레플리카가 사용 불능 상태가 되었는데 다른 레플리카들은 리더를 맡을 수 없는 상황이라면 해당 파티션은 리더가 없게 되고 따라서 사용 불능 상태가 된다.
    - `electLeaders()`에 `ElectionType.UNCLEAN`을 전달하면 ISR 밖의 레플리카도 리더로 선출될 수 있다. 이 경우 새 리더에 복제되지 않은 데이터가 유실될 수 있다.

`electLeaders()`가 성공해도 새 리더 정보가 브로커에 전파되기까지는 시간이 걸릴 수 있다. 이 동안 `describeTopics()`는 이전 리더를 반환할 수 있다. 여러 파티션을 요청하면 각 파티션의
성공 여부가 다를 수 있다.
[Kafka · 자동 리더 재균형](https://kafka.apache.org/43/configuration/broker-configs/#auto.leader.rebalance.enable),
[Kafka · 언클린 리더 선출](https://kafka.apache.org/43/configuration/topic-configs/#unclean.leader.election.enable),
[Kafka · Admin.electLeaders](https://kafka.apache.org/43/javadoc/org/apache/kafka/clients/admin/Admin.html#electLeaders(org.apache.kafka.common.ElectionType,java.util.Set,org.apache.kafka.clients.admin.ElectLeadersOptions))

아래 예제는 앞에서 사용한 `admin`으로 테스트 토픽 `lag-demo`의 0번과 1번 파티션에 선호 리더 선출을 요청한다. `partitions()`로 파티션별 결과를 받아 선출 성공, 이미 선호 레플리카가
리더인 경우, 선출 실패를 각각 출력한다.
[Kafka · ElectLeadersResult](https://kafka.apache.org/43/javadoc/org/apache/kafka/clients/admin/ElectLeadersResult.html#partitions())

```java
Set<TopicPartition> partitions = Set.of(
	new TopicPartition("lag-demo", 0),
	new TopicPartition("lag-demo", 1)
);

var results = admin.electLeaders(ElectionType.PREFERRED, partitions)
	.partitions()
	.get(6, TimeUnit.SECONDS);

for(
var entry :results.

entrySet()){
TopicPartition partition = entry.getKey();
Throwable error = entry.getValue().orElse(null);

    if(error ==null){
	System.out.

printf("%s: preferred leader elected%n",partition);
    }else if(error instanceof ElectionNotNeededException){
	System.out.

printf("%s: already on its preferred leader%n",partition);
    }else{
		System.err.

printf("%s: election failed (%s)%n",partition, error.getMessage());
	}
	}
```

### 레플리카 재할당

레플리카의 현재 위치가 마음에 안 들 때가 있다. 브로커에 너무 많은 레플리카가 올라가 있어서 몇 개를 다른 데도 옮기고 싶을 수도 있고, 레플리카를 추가하고 싶을 수도 있으며, 아니면 장비를 내리기 위해 모든
레플리카를 다른 장비로 내보내야 할 수도 있다.
몇몇 토픽에 대한 요청이 너무 많아서 따로 분리해 놓고 싶을 수도 있다. 이 모든 경우에 대해서 `alterPartitionReassignments`를 사용하면 파티션에 속한 각각의 레플리카 위치를 정밀하게 제어할
수 있다.
레플리카를 하나의 브로커에서 다른 브로커로 재할당하는 일은 브로커 간에 대량의 데이터 복제를 초래한다는 점을 명심해야 한다.
사용 가능한 네트워크 대역폭에 주의하고 필요할 경우 쿼터를 설정해서 복제 작업을 스로틀링 해주는 게 좋다. 쿼터 역시 브로커 설정이기 때문에 `AdminClient`를 사용해서 조회하거나 수정할 수 있다.

아래 예제는 테스트 토픽 `lag-demo`의 0번 파티션이 브로커 `[1, 2]`에 복제되어 있다고 가정한다. 목표 배치를 `[1, 3]`으로 지정해 브로커 1의 레플리카는 유지하고, 브로커 2의 레플리카를 브로커
3으로 옮긴다. 목표 목록에는 재할당이 끝난 뒤 파티션을 맡을 모든 브로커 ID를 순서대로 넣는다.
[Kafka · 파티션 재할당](https://kafka.apache.org/43/operations/basic-kafka-operations/#custom-partition-assignment-and-migration),
[Kafka · TopicPartitionInfo.replicas](https://kafka.apache.org/43/javadoc/org/apache/kafka/common/TopicPartitionInfo.html#replicas())

`alterPartitionReassignments().all()`로 요청이 접수되었는지 확인한다. 그다음 `listPartitionReassignments()`로 진행 중인 작업을 조회하고, 작업 목록에서 파티션이
사라지면 `describeTopics()`로 실제 배치를 확인한다. 예제가 확인을 중단한 뒤에도 브로커에서 재할당이 계속될 수 있다.
[Kafka · Admin.alterPartitionReassignments](https://kafka.apache.org/43/javadoc/org/apache/kafka/clients/admin/Admin.html#alterPartitionReassignments(java.util.Map,org.apache.kafka.clients.admin.AlterPartitionReassignmentsOptions)),
[Kafka · Admin.listPartitionReassignments](https://kafka.apache.org/43/javadoc/org/apache/kafka/clients/admin/Admin.html#listPartitionReassignments(java.util.Set))

```java
var partition = new TopicPartition("lag-demo", 0);
List<Integer> targetReplicas = List.of(1, 3);
var reassignment = new NewPartitionReassignment(targetReplicas);

admin.

alterPartitionReassignments(Map.of(partition, Optional.of(reassignment)))
	.

all()
    .

get(6,TimeUnit.SECONDS);

boolean completed = false;
for(
int attempt = 0;
attempt< 30;attempt++){
	if(attempt >0){
	Thread.

sleep(1_000);
    }

var active = admin.listPartitionReassignments(Set.of(partition))
	.reassignments()
	.get(6, TimeUnit.SECONDS);
    if(active.

containsKey(partition)){
	continue;
	}

var topic = admin.describeTopics(List.of(partition.topic()))
	.allTopicNames()
	.get(6, TimeUnit.SECONDS)
	.get(partition.topic());
List<Integer> currentReplicas = topic.partitions().stream()
	.filter(info -> info.partition() == partition.partition())
	.findFirst()
	.orElseThrow()
	.replicas().stream()
	.map(Node::id)
	.toList();

    if(targetReplicas.

equals(currentReplicas)){
	System.out.

printf("%s: reassignment complete, replicas=%s%n",partition, currentReplicas);

completed =true;
	break;
	}
	}

	if(!completed){
	throw new

TimeoutException("Reassignment not confirmed for "+partition);
}
```

### 테스트하기

아파치 카프카는 원하는 수만큼의 브로커를 설정해서 초기화할 수 있는 `MockAdminClient` 테스트 클래스를 제공한다.
이 클래스를 사용하면 실제 카프카 클러스터를 돌려서 거기에 실제 어드민 작업을 수행할 필요 없이 애플리케이션이 제대로 작동하는지 확인할 수 있다.

`MockAdminClient`는 카프카의 테스트용 클래스다. 버전에 따라 지원하는 동작이 달라질 수 있으므로 `test` 분류자의 JAR은 일반 `kafka-clients` 의존성과 같은 버전을 사용한다.
[Maven Central · Kafka Clients 4.3.2 배포 파일](https://repo.maven.apache.org/maven2/org/apache/kafka/kafka-clients/4.3.2/)

이 테스트 클래스에서 주목할 만한 점은 자주 사용되는 메서드가 매우 포괄적인 목업 기능을 제공한다는 점이다.
`MockAdminClient`의 토픽 생성 메서드를 호출한 뒤 `listTopics()`을 호출하면 방금 전 생성한 토픽이 리턴된다.

앞에서 설정한 `kafka-clients:4.3.2` 의존성에 테스트용 JAR과 JUnit Jupiter를 추가한다.
[JUnit 5 · Gradle 설정](https://docs.junit.org/5.13.4/user-guide/#running-tests-build-gradle)

```groovy
dependencies {
    testImplementation 'org.apache.kafka:kafka-clients:4.3.2:test'
    testImplementation platform('org.junit:junit-bom:5.13.4')
    testImplementation 'org.junit.jupiter:junit-jupiter'
    testRuntimeOnly 'org.junit.platform:junit-platform-launcher'
}

test {
    useJUnitPlatform()
}
```

`src/test/java/MockAdminClientTest.java`에 다음 테스트를 작성한다. 가상 브로커 두 개를 구성한 뒤, 토픽을 생성하기 전에는 목록이 비어 있고 생성한 뒤에는 `orders`가
조회되는지 확인한다.

```java
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.util.List;
import java.util.Set;
import java.util.concurrent.TimeUnit;

import org.apache.kafka.clients.admin.Admin;
import org.apache.kafka.clients.admin.MockAdminClient;
import org.apache.kafka.clients.admin.NewTopic;
import org.junit.jupiter.api.Test;

class MockAdminClientTest {

	@Test
	void listsCreatedTopic() throws Exception {
		try (Admin admin = MockAdminClient.create().numBrokers(2).build()) {
			assertTrue(admin.listTopics().names().get(5, TimeUnit.SECONDS).isEmpty());

			var topic = new NewTopic("orders", 3, (short)2);
			admin.createTopics(List.of(topic)).all().get(5, TimeUnit.SECONDS);

			Set<String> names = admin.listTopics().names().get(5, TimeUnit.SECONDS);
			assertEquals(Set.of("orders"), names);
		}
	}
}
```

Gradle 래퍼가 있는 프로젝트에서는 `./gradlew test --tests MockAdminClientTest`로 실행한다.
