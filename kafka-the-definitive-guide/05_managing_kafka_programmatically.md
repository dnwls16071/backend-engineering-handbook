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

`ConfigResource` 객체로 설정을 관리할 수 있다. 설정 가능한 자원에는 브로커, 브로커 로거, 토픽이
있다. [Kafka · ConfigResource.Type](https://kafka.apache.org/43/javadoc/org/apache/kafka/common/config/ConfigResource.Type.html)
브로커 설정과 브로커 로깅 설정을 확인하거나 변경할 때는 보통 `kafka-configs.sh` 또는 다른 카프카 관리 도구를 사용한다. 애플리케이션에서 사용하는 토픽의 설정을 확인하거나 수정하는 일도 흔하다.

예를 들어 많은 애플리케이션은 올바른 동작을 위해 압착이 설정된 토픽을 사용한다.
이 경우 애플리케이션에서 해당 토픽의 압착 설정을 주기적으로 확인하고, 설정이 빠져 있으면 바로잡는 것이 좋다.
