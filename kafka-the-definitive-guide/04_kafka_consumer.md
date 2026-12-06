# 카프카 컨슈머: 카프카에서 데이터 읽기

## 1. 카프카 컨슈머

카프카에서 데이터를 읽는 애플리케이션은 토픽을 구독하고 구독한 토픽들로부터 메시지를 받기 위해 `KafkaConsumer`를 사용한다.
카프카에서 데이터를 읽는 것은 다른 메시지 전달 시스템에서 데이터를 읽는 것과는 조금 다르고 카프카 특유의 개념과 발상이 관련되어 있다.
이런 개념들을 먼저 이해하지 않는다면 컨슈머 API 사용법을 이해하는 것이 어려울 수 있다.

### 컨슈머와 컨슈머 그룹

![컨슈머와 컨슈머 그룹](image/consumer-groups-and-partitions.png)

카프카 토픽으로부터 메시지를 읽어서 몇 가지 검사를 한 후, 다른 데이터 저장소에 저장하는 애플리케이션을 개발해야 한다고 가정하자.
이 경우 애플리케이션은 컨슈머 객체(KafkaConsumer 인스턴스)를 생성하고, 해당 토픽을 구독하고, 메시지를 받기 시작한 뒤 받은 메시지를 검사하고 결과를 써야 한다.
만약 프로듀서가 애플리케이션이 검사할 수 있는 속도보다 더 빠른 속도로 토픽에 메시지를 쓰게 된다면 데이터를 읽고 처리하는 컨슈머가 하나뿐일 경우 애플리케이션은 새로 추가되는 메시지 속도를 따라잡을 수 없다.
토픽으로부터 데이터를 읽어 오는 작업을 확장할 수 있어야 한다. 여러 개의 프로듀서가 동일한 토픽에 메시지를 쓰듯이, 여러 개의 컨슈머가 같은 토픽으로부터 데이터를 분할해서 읽어올 수 있게 해야하는 것이다.

카프카 컨슈머는 보통 컨슈머 그룹의 일부로서 작동한다. 동일한 컨슈머 그룹에 속한 여러 개의 컨슈머들이 동일한 토픽을 구독할 경우, 각각의 컨슈머는 해당 토픽에서 서로 다른 파티션의 메시지를 받는 것이다.

예를 들어, 4개의 파티션을 가지는 토픽이 있다고 가정해보자.

![4개의 파티션과 1개의 컨슈머](image/consumer-group-4-partitions-1-members.png)

4개의 파티션을 갖는 `orders` 토픽이 있고 주문 처리 그룹에 속한 컨슈머가 `orders` 토픽을 구독했다고 가정해보자.
컨슈머 C1은 `orders` 토픽의 4개 파티션 모두에서 모든 메시지를 받게 될 것이다.

![4개의 파티션과 같은 컨슈머 그룹의 두 컨슈머](image/consumer-group-4-partitions-2-members.png)

이제 주문 처리 그룹에 새로운 컨슈머 C2를 추가한다. 각각의 컨슈머는 2개의 파티션에서 메시지를 받으면 된다.

![각각 하나의 파티션을 할당받은 같은 컨슈머 그룹의 네 컨슈머](image/consumer-group-4-partitions-4-members.png)

만약 주문 처리 그룹에 컨슈머가 4개 있다면 각각의 컨슈머가 하나의 파티션에서 메시지를 읽어 오게 된다.

![파티션 개수보다 컨슈머 그룹에 속한 컨슈머가 더 많을 때](image/consumer-group-4-partitions-5-members.png)

만약 하나의 토픽을 구독하는 하나의 컨슈머 그룹에 파티션 수보다 더 많은 컨슈머를 추가한다면 컨슈머 중 몇몇은 유휴 상태가 되어 메시지를 전혀 받지 못한다.

이처럼 컨슈머 그룹에 컨슈머를 추가하는 것은 카프카 토픽에서 읽어오는 데이터 양을 확장하는 주된 방법이다. 
카프카 컨슈머가 지연 시간이 긴 작업(DB에 쓴다든가, 데이터에 대해 시간이 오래 걸리는 연산을 수행한다든가)을 수행하는 경우는 흔하다.
이런 경우 하나의 컨슈머로 토픽에 들어오는 데이터의 속도를 감당할 수 없을 수도 있기 때문에 컨슈머를 추가함으로써 단위 컨슈머가 처리하는 파티션과 메시지의 수를 분산시키는 것이 일반적인 규모 확장 방식이다.
이것은 토픽을 생성할 때 파티션 수를 크게 잡아주는 게 좋은 이유이기도 한데, 부하가 증가함에 따라서 더 많은 컨슈머를 추가할 수 있게 해주기 때문이다.
토픽에 설정된 파티션 수를 초과해 컨슈머를 투입하는 것이 아무 의미 없다는 점을 명심한다.

하나의 애플리케이션에서 규모를 확장하기 위해 컨슈머 수를 늘리는 경우 이외에도 여러 애플리케이션이 동일한 토픽에서 데이터를 읽어와야 하는 경우가 매우 흔하다.
카프카 토픽에 쓰인 데이터를 전체 조직 안에서 여러 용도로 사용할 수 있도록 만드는 것이 중요하다.
이러한 경우 각각의 애플리케이션이 각자의 컨슈머 그룹을 갖도록 해야 한다. 다른 전통적인 메시지 전달 시스템과는 다르게 카프카는 성능 저하 없이 많은 수의 컨슈머와 컨슈머 그룹으로 확장이 가능하다.

![새로운 컨슈머 그룹을 추가하면 두 그룹 모두 모든 메시지를 받게 된다](image/two-consumer-groups-read-all-orders.png)

1개 이상의 토픽에 대해 모든 메시지를 받아야 하는 애플리케이션 별로 새로운 컨슈머 그룹을 생성한다.
토픽에서 메시지를 읽거나 처리하는 규모를 확장하기 위해서는 이미 존재하는 컨슈머 그룹에 새로운 컨슈머를 추가함으로써 해당 그룹 내의 컨슈머 각각이 메시지의 일부만을 받아서 처리하도록 한다.

### 컨슈머 그룹과 파티션 리밸런스

컨슈머 그룹에 속한 컨슈머들은 자신들이 구독하는 토픽의 파티션들에 대한 소유권을 공유한다.
새로운 컨슈머를 컨슈머 그룹에 추가하면 이전에 다른 컨슈머가 읽고 있던 파티션으로부터 메시지를 읽기 시작한다.
컨슈머가 종료되거나 크래시가 났을 경우에도 마찬가지다.
해당 컨슈머가 컨슈머 그룹에서 나가면 원래 이 컨슈머가 읽던 파티션들은 그룹에 잔류한 나머지 컨슈머 중 하나가 대신 받아서 읽기 시작하는 것이다.
컨슈머에 파티션을 재할당하는 작업은 컨슈머 그룹이 읽고 있는 토픽이 변경되었을 때도 발생한다.
컨슈머에 할당된 파티션을 다른 컨슈머에게 할당해주는 작업을 리밸런스(rebalance)라고 한다.
리밸런스는 컨슈머 그룹에 높은 가용성(high availability)과 규모 가변성(scalability)을 제공하는 기능이기 때문에 매우 중요하지만 문제없이 작업이 수행되고 있는 와중이라면 그리 달갑지 않은 기능이다.

### 조급한 리밸런스

![조급한 리밸런스](image/eager-rebalance.png)

조급한 리밸런스(eager rebalance)가 실행되는 와중에 모든 컨슈머는 읽기 작업을 멈추고 자신에게 할당된 모든 파티션에 대한 소유권을 포기한 뒤, 컨슈머 그룹에 다시 참여하여 완전히 새로운 파티션 할당을 전달받는다.
이런 방식은 근본적으로 전체 컨슈머 그룹에 대해 짧은 시간 동안 작업을 멈추게 한다.
작업이 중단되는 시간의 길이는 컨슈머 그룹의 크기는 물론 여러 설정 매개 변수에 영향을 받는다.
즉, 우선 모든 컨슈머가 자신에게 할당된 파티션을 포기하고 파티션을 포기한 컨슈머 모두가 다시 그룹에 참여한 뒤에야 새로운 파티션을 할당받고 읽기 작업을 재개할 수 있다.

### 협력적 리밸런스

![협력적 리밸런스](image/cooperative-rebalance.png)

협력적 리밸런스의 경우, 한 컨슈머에게 할당되어 있던 파티션만을 다른 컨슈머에 재할당한다.
재할당되지 않은 파티션에서 레코드를 읽어서 처리하던 컨슈머들은 작업에 방해받지 않고 하던 일을 계속할 수 있는 것이다.
이 경우 리밸런싱은 2개 이상의 단계에 걸쳐서 수행된다. 즉, 우선 컨슈머 그룹 리더가 다른 컨슈머들에게 각자에게 할당된 파티션 중 일부가 재할당될 것이라고 통보하면 컨슈머들은 해당 파티션에서 데이터를 읽어오는 작업을 멈추고 해당 파티션에 대한 소유권을 포기한다.
두 번째 단계에서는 컨슈머 그룹 리더가 이 포기된 파티션들을 새로 할당한다. 이 점진적인 방식은 안정적으로 파티션이 할당될 때까지 몇 번 반복될 순 있지만 조급한 리밸런스 방식에서 발생하는 전체 작업이 중단되는 사태가 발생하지 않는다.
이 특징은 리밸런싱 작업에 상당한 시간이 걸릴 위험이 있는 컨슈머 그룹에 속한 컨슈머 수가 많은 경우에 특히 중요하다.

컨슈머는 해당 컨슈머 그룹의 그룹 코디네이터(group coordinator) 역할을 지정받은 카프카 브로커에 하트비트(heartbeat)를 전송함으로써 멤버십과 할당된 파티션에 대한 소유권을 유지한다.
하트비트는 컨슈머의 백그라운드 스레드에 의해 전송되는데 일정한 간격을 두고 전송되는 한 연결이 유지되고 있는 것으로 간주된다.

만약 컨슈머가 일정 시간 이상 하트비트를 전송하지 않는다면 세션 타임아웃이 발생하면서 그룹 코디네이터는 해당 컨슈머가 죽었다고 간주해서 리밸런스를 실행한다.
만약 컨슈머가 크래시 나서 메시지 처리를 중단했을 경우, 그룹 코디네이터는 몇 초 이상 하트비트가 들어오지 않는 것을 보고 컨슈머가 죽었다고 판단한 뒤 리밸런스를 실행시킨다.
이 몇 초 동안 죽은 컨슈머에 할당되어 있던 파티션에서는 아무 메시지도 처리되지 않는다.
컨슈머를 깔끔하게 닫아줄 경우 컨슈머는 그룹 코디네이터에게 그룹을 나간다고 통지하는데 그러면 그룹 코디네이터는 즉시 리밸런스를 실행함으로써 처리가 정지되는 시간을 줄인다.

### 정적 그룹 멤버십

기본적으로 컨슈머가 갖는 컨슈머 그룹의 멤버로서의 자격은 일시적이다.
컨슈머가 컨슈머 그룹을 떠나는 순간 해당 컨슈머에 할당되어 있던 파티션들은 해제되고 다시 참여하면 새로운 멤버 ID가 발급되면서 리밸런스 프로토콜에 의해 새로운 파티션들이 할당되는 것이다.

이 설명은 컨슈머에 고유한 `group.instance.id`값을 잡아주지 않는 한 유효하다.
컨슈머가 정적 멤버로서 컨슈머 그룹에 처음 참여하면 평소와 같이 해당 그룹이 사용하고 있는 파티션 할당 전략에 따라 파티션이 할당된다.
하지만 이 컨슈머가 꺼질 경우, 자동으로 그룹을 떠나지는 않는다.
그리고 컨슈머가 다시 그룹에 조인하면 멤버십이 그대로 유지되기 때문에 리밸런스가 발생할 필요 없이 예전에 할당받았던 파티션들을 그대로 재할당받는다.
그룹 코디네이터는 그룹 내 각 멤버에 대한 파티션 할당을 캐시해 두고 있기 때문에 정적 멤버가 다시 조인해 들어온다고 해서 리밸런스를 발생시키지는 않는다.

만약 같은 `group.instance.id`값을 갖는 두 개의 컨슈머가 같은 그룹에 조인할 경우, 두 번째 컨슈머에는 동일한 ID를 갖는 컨슈머가 이미 존재한다는 에러가 발생하게 될 것이다.

정적 그룹 멤버십(static group membership)은 애플리케이션이 각 컨슈머에 할당된 파티션의 내용물을 사용해서 로컬 상태나 캐시를 유지해야 할 때 편리하다.
캐시를 재생성하는 데 시간이 오래 걸릴 때, 컨슈머가 재시작할 때마다 이 작업을 반복하고 싶지는 않을 것이다.
반대로 생각하면, 각 컨슈머에 할당된 파티션들이 해당 컨슈머가 재시작한다고 해서 다른 컨슈머로 재할당되지는 않는다는 점을 기억할 필요가 있다.
일정한 기간 동안 어떤 컨슈머도 이렇게 컨슈머를 잃어버린 파티션들로부터 메시지를 읽어오지 않을 것이기 때문에 정지되었던 컨슈머가 다시 돌아오면 이 파티션에 저장된 최신 메시지에서 한참 뒤에 있는 밀린 메시지부터 처리하게 된다.
따라서 이 파티션들을 할당받은 컨슈머가 재시작했을 때 밀린 메시지들을 따라잡을 수 있는지 확인할 필요가 있다.

컨슈머 그룹의 정적 멤버는 종료할 때 미리 컨슈머 그룹을 떠나지 않는다는 점을 염두에 두어야 한다.
정적 멤버가 종료되었음을 알아차리는 것은 `session.timeout.ms` 설정에 달려 있다.
이 값은 단순한 애플리케이션 재시작이 리밸런스를 작동시키지 않을 만큼 충분히 크면서 일정 시간 동안 작동이 멈출 경우 자동으로 파티션 재할당이 이루어져서 오랫동안 파티션 처리가 멈추는 상황을 막을 수 있을 만큼 충분히 작은 값으로 설정할 필요가 있다.

## 2. 카프카 컨슈머 생성

카프카 레코드를 읽어오기 위한 첫 번째 단계는 `KafkaConsumer` 인스턴스를 생성하는 것이다.
`KafkaConsumer` 인스턴스를 생성하는 것은 `KafkaProducer` 인스턴스를 생성하는 것과 매우 비슷한데, 컨슈머에게 넘겨주고자 하는 설정을 담은 Java Properties 객체를 생성하면 되는 것이다.

첫 번째 속성인 `bootstrap.servers`는 카프카 클러스터로의 연결 문자열이다.

```java
Properties props = new Properties();
props.put(ConsumerConfig.BOOTSTRAP_SERVERS_CONFIG, "localhost:9092");
props.put(ConsumerConfig.GROUP_ID_CONFIG, "group-1");
props.put(ConsumerConfig.KEY_DESERIALIZER_CLASS_CONFIG, StringDeserializer.class);
props.put(ConsumerConfig.VALUE_DESERIALIZER_CLASS_CONFIG, StringDeserializer.class);
props.put(ConsumerConfig.AUTO_OFFSET_RESET_CONFIG, "earliest");
```

## 3. 토픽 구독하기

컨슈머를 생성하고 나서 다음으로 할 일은 1개 이상의 토픽을 구독하는 것이다.

```java
consumer.subscribe(Collections.singletonList("topic-1"));
```

정규식을 매개변수로 사용해서 `subscribe`를 호출하는 것 역시 가능하다.
정규식은 다수의 토픽 이름에 매치될 수도 있으며, 만약 누군가가 정규식과 매치되는 이름을 가진 새로운 토픽을 생성할 경우 거의 즉시 리밸런스가 발생하면서 컨슈머들은 새로운 토픽으로부터의 읽기 작업을 시작하게 된다.
이것은 다수의 토픽에서 레코드를 읽어와서 토픽이 포함하는 서로 다른 유형의 데이터를 처리해야 하는 애플리케이션의 경우 편리하다.

예를 들어 모든 테스트 토픽을 구독하고 싶다면 다음과 같이 하면 된다.

```java
consumer.subscribe(Pattern.compile("test.*"));
```

## 4. 폴링 루프

컨슈머 API의 핵심은 서버에 추가 데이터가 들어왔는지 폴링하는 단순한 루프다.

```java
try (var consumer = new KafkaConsumer<String, String>(props)) {
    consumer.subscribe(List.of("topic-1"));

    var timeout = Duration.ofMillis(500);
    var deadline = Instant.now().plusSeconds(30);

    while (Instant.now().isBefore(deadline)) {
        var records = consumer.poll(timeout);

        for (var record : records) {
            System.out.printf(
                "topic=%s partition=%d offset=%d key=%s value=%s%n",
                record.topic(), record.partition(), record.offset(),
                record.key(), record.value()
            );
        }
    }
}
```

폴링 루프는 단순히 데이터를 가져오는 것보다 훨씬 더 많은 일을 한다.
새로운 컨슈머에서 처음으로 `poll()`을 호출하면 컨슈머는 `GroupCoordinator`를 찾아서 컨슈머 그룹에 참가하고 파티션을 할당받는다.
리밸런스 역시 연관된 콜백들과 함께 여기서 처리된다. 즉, 컨슈머 혹은 콜백에서 뭔가 잘못될 수 있는 거의 모든 것들은 `poll()`에서 예외의 형태로 발생되는 것이다.

`poll()`이 `max.poll.interval.ms`에 지정된 시간 이상으로 호출되지 않을 경우 컨슈머는 죽은 것으로 판정되어 컨슈머 그룹에서 퇴출된다는 점을 명심하자.
따라서 폴링 루프 안에서 예측 불가능한 시간 동안 블록되는 작업을 수행하는 것은 피해야 한다.

### 스레드 안전성

하나의 스레드에서 동일한 그룹 내에 여러 개의 컨슈머를 생성할 수 없으며 같은 컨슈머를 다수의 스레드가 안전하게 사용할 수도 없다.
하나의 스레드당 하나의 컨슈머, 이것이 원칙이다. 하나의 애플리케이션에서 동일한 그룹에 속하는 여러 컨슈머를 운용하고 싶다면 스레드를 여러 개 띄워서 각각의 컨슈머를 하나씩 돌리는 수밖에 없다.
컨슈머 로직을 자체적인 객체로 감싼 다음 Java의 `ExecutorService`를 사용해서 각자의 컨슈머를 가지는 다수의 스레드를 시작시키면 좋다.

또 다른 방법으로는 이벤트를 받아서 큐에 넣는 컨슈머 하나와 이 큐에서 이벤트를 꺼내서 처리하는 여러 개의 워커 스레드를 사용하는 것이다.

## 5. 컨슈머 설정

몇몇 매개변수는 컨슈머의 성능과 가용성에 영향을 준다.

### fetch.min.bytes

이 속성은 컨슈머가 브로커로부터 레코드를 얻어올 때 받는 데이터의 최소량(바이트)을 지정할 수 있게 해준다.
만약 브로커가 컨슈머로부터 레코드 요청을 받았는데 새로 보낼 레코드의 양이 `fetch.min.bytes`보다 작을 경우, 브로커는 충분한 메시지를 보낼 수 있을 때까지 기다린 뒤 컨슈머에게 레코드를 보내준다.
이것은 토픽에 새로운 메시지가 많이 들어오지 않거나 하루 중 쓰기 요청이 적은 시간대일 때와 같은 상황에서 오가는 메시지 수를 줄임으로써 컨슈머와 브로커 양쪽에 대해 부하를 줄여주는 효과가 있다.
만약 읽어올 데이터가 그리 많지 않을 때 컨슈머가 CPU 자원을 너무 많이 사용하고 있거나 컨슈머 수가 많을 때 브로커의 부하를 줄여야 할 경우 이 값을 기본값보다 더 올려잡아 주는 게 좋다.
단, 이 값을 증가시킬 경우 처리량이 적은 상황에서 지연 또한 증가할 수 있음을 명심한다.

### fetch.max.wait.ms

`fetch.min.bytes`를 설정함으로써 카프카가 컨슈머에 응답하기 전 충분한 데이터가 모일 때까지 기다리도록 할 수 있다.
`fetch.max.wait.ms`는 얼마나 오래 기다릴 것인가를 결정한다. 기본적으로 카프카는 500밀리초를 기다리도록 되어 있다.
결과적으로 카프카는 토픽에 컨슈머에게 리턴할 데이터가 부족할 경우 데이터 최소량 조건을 맞추기 위해 500밀리초까지 기다리게 되는 것이다.
잠재적인 지연을 제한하고 싶을 경우 `fetch.max.wait.ms`를 더 작게 잡아주면 된다.
만약 `fetch.max.wait.ms`를 100밀리초로, `fetch.min.bytes`를 1MB로 잡아줄 경우, 카프카는 컨슈머로부터 읽기 요청을 받았을 때 리턴할 데이터가 1MB 이상 모이거나 100밀리초가 지나거나, 두 조건 중 하나가 만족되는 대로 리턴하게 된다.

### fetch.max.bytes

이 속성은 컨슈머가 브로커를 폴링할 때 카프카가 리턴하는 최대 바이트 수를 지정한다.
이것은 컨슈머가 서버로부터 받은 데이터를 저장하기 위해 사용하는 메모리의 양을 제한하기 위해 사용된다.
브로커가 컨슈머에 레코드를 보낼 때는 배치 단위로 보내며, 만약 브로커가 보내야 하는 첫 번째 레코드 배치의 크기가 이 설정값을 넘길 경우, 제한값을 무시하고 해당 배치를 그대로 전송한다.
이것은 컨슈머가 읽기 작업을 계속해서 진행할 수 있도록 보장해 준다.
브로커 설정에도 최대 읽기 크기를 제한할 수 있게 해주는 설정이 있다는 점을 짚고 넘어갈 필요가 있다. 대량의 데이터에 대한 요청은 대량의 디스크 읽기와 오랜 네트워크 전송 시간을 초래하여 브로커 부하를 증가시킬 수 있기 때문에 이러한 사태를 막기 위해 브로커 설정을 사용할 수 있다.

### max.poll.records

이 속성은 `poll()`을 호출할 때마다 리턴되는 최대 레코드 수를 지정한다. 애플리케이션이 폴링 루프를 반복할 때마다 처리해야 하는 레코드의 개수를 제어하려면 이 설정을 사용하면 된다.

### max.partition.fetch.bytes

이 속성은 서버가 파티션별로 리턴하는 최대 바이트 수를 결정한다. `KafkaConsumer.poll()`이 `ConsumerRecords`를 리턴할 때, 메모리 상에 저장된 레코드 객체의 크기는 컨슈머에 할당된 파티션별로 최대 `max.partition.fetch.bytes`까지 차지할 수 있다.
브로커가 보내온 응답에 얼마나 많은 파티션이 포함되어 있는지를 결정할 수 있는 방법은 없기 때문에 이 설정을 사용해서 메모리 사용량을 조절한다는 것은 꽤 복잡하다.
따라서, 우리는 각 파티션에서 비슷한 양의 데이터를 받아서 처리해야 하는 것과 같은 특별한 이유가 아닌 한 `fetch.max.bytes` 설정을 대신 사용할 것을 강력히 권장한다.

### session.timeout.ms 그리고 heartbeat.interval.ms

컨슈머가 브로커와 신호를 주고받지 않고도 살아 있는 것으로 판정되는 최대 시간의 기본값은 10초다.
만약 컨슈머가 그룹 코디네이터에게 하트비트를 보내지 않은 채로 `session.timeout.ms`가 지나가면 그룹 코디네이터는 해당 컨슈머를 죽은 것으로 간주하고 죽은 컨슈머에게 할당되어 있던 파티션들을 다른 컨슈머에게 할당해주기 위해 리밸런스를 실행시킨다.
이 속성은 카프카 컨슈머가 얼마나 자주 그룹 코디네이터에게 하트비트를 보내는지를 결정하는 `heartbeat.interval.ms` 속성과 밀접하게 연관되어 있는데, `session.timeout.ms`가 컨슈머가 하트비트를 보내지 않을 수 있는 최대 시간을 결정하기 때문이다.
따라서, 이 두 속성들은 함께 변경된다.(`heartbeat.interval.ms`는 `session.timeout.ms`보다 더 낮은 값이어야 하며 대체로 1/3으로 결정하는 것이 보통이다.)
그래서 만약 `session.timeout.ms`를 기본값보다 낮춰 잡을 경우 컨슈머 그룹이 죽은 컨슈머를 좀 더 빨리 찾아내고 회복할 수 있도록 해주지만 그만큼 원치않는 리밸런싱을 초래할 수도 있다.
`session.timeout.ms`를 높여 잡을 경우 사고로 인한 리밸런스 가능성은 줄일 수 있지만, 실제로 죽은 컨슈머를 찾아내는 데에는 시간이 더 걸린다.

### max.poll.interval.ms

이 속성은 컨슈머가 폴링을 하지 않고도 죽은 것으로 판정되지 않을 수 있는 최대 시간을 지정할 수 있게 해준다.
하트비트와 세션 타임아웃은 카프카가 죽은 컨슈머를 찾아내고 할당된 파티션을 해제할 수 있게 해주는 주된 메커니즘이라고 할 수 있다.
하지만 하트비트는 백그라운드 스레드에 의해 전송된다. 카프카에서 레코드를 읽어오는 메인 스레드는 데드락이 걸렸는데 백그라운드 스레드는 멀쩡히 하트비트를 전송하고 있을 수도 있다.
이는 이 컨슈머에 할당된 파티션의 레코드들이 처리되고 있지 않음을 의미한다. 컨슈머가 여전히 레코드를 처리하고 있는지의 여부를 확인하는 가장 쉬운 방법은 컨슈머가 추가로 메시지를 요청하는지를 확인하는 것이다.
하지만 요청 사이 간격이나 추가 레코드 요청은 예측하기 힘들 뿐 아니라 현재 사용 가능한 데이터의 양, 컨슈머가 처리하고 있는 작업의 유형, 때로는 함께 사용되는 서비스 지연에도 영향을 받는다.

리턴된 레코드 각각에 대해 시간이 오래 걸리는 처리를 해야 하는 애플리케이션의 경우 리턴되는 데이터의 양을 제한하기 위해 `max.poll.records`를 사용할 수 있으며, 자연히 `poll()`을 다시 호출할 수 있을 때까지 걸리는 시간 역시 제한할 수 있다.
하지만 `max.poll.records`를 정의했다 할지라도 `poll()`을 호출하는 시간 간격은 예측하기 어려우며 따라서 안전장치 내지 예방 조치로 `max.poll.interval.ms`가 사용된다.
이 값은 정상 작동 중인 컨슈머가 매우 드물게 도달할 수 있도록 충분히 크게, 하지만 정지한 컨슈머로 인한 영향이 뚜렷이 보이지 않을 만큼 충분히 작게 설정되어야 하며 기본값은 5분이다.
타임아웃이 발생하면 백그라운드 스레드는 브로커로 하여금 컨슈머가 죽어서 리밸런스가 수행되어야 한다는 것을 알 수 있도록 `leave group` 요청을 보낸 뒤 하트비트 전송을 중단한다.

### default.api.timeout.ms

이것은 API를 호출할 때 명시적인 타임아웃을 지정하지 않는 한, 거의 모든 컨슈머 API 호출에 적용되는 타임아웃 값이라고 할 수 있다.
기본값은 1분인데, 이 값이 요청 타임아웃 기본값보다 큰 탓에 필요할 경우 이 시간 안에 재시도를 할 수 있다.
이 값이 적용되지 않는 중요한 예외로는 `poll()` 메서드가 있다. 즉, 이 메서드를 호출할 때는 언제나 명시적으로 타임아웃을 지정해 줘야 한다는 것이다.

### request.timeout.ms

이것은 컨슈머가 브로커로부터의 응답을 기다릴 수 있는 최대 시간이다.
만약 브로커가 이 설정에 지정된 시간 사이에 응답하지 않을 경우, 클라이언트는 브로커가 완전히 응답하지 않을 것이라고 간주하고 연결을 닫은 뒤 재연결을 시도한다.
이 설정의 기본값은 30초인데, 더 내리지 않는 걸 권장한다.
연결을 끊기 전 브로커에 요청을 처리할 시간을 충분히 주는 게 중요하다.
즉, 이미 과부하가 걸려 있는 브로커에 요청을 다시 보낸다고 얻을 게 거의 없을 뿐더러, 연결을 끊고 다시 맺는 것은 더 큰 오버헤드만 추가할 뿐이다.

### auto.offset.reset

이 속성은 컨슈머가 예전에 오프셋을 커밋한 적이 없거나, 커밋된 오프셋이 유효하지 않을 때, 파티션을 읽기 시작할 때의 작동을 정의한다.
기본값은 `latest`인데, 만약 유효한 오프셋이 없을 경우 컨슈머는 가장 최신 레코드부터 읽기 시작한다.
다른 값은 `earliest`인데, 유효한 오프셋이 없을 경우 파티션의 맨 처음부터 모든 데이터를 읽는 방식이다.
`auto.offset.reset`을 `none`으로 설정한 상태에서 유효하지 않은 오프셋부터 읽으려 할 경우 예외가 발생한다.

### enable.auto.commit

이 속성은 컨슈머가 자동으로 오프셋을 커밋할지의 여부를 결정한다(기본값 : `true`). 언제 오프셋을 커밋할지를 직접 결정하고 싶다면 이 값을 `false`로 놓으면 된다.
만약 이 값을 `true`로 놓을 경우, `auto.commit.interval.ms`를 사용해서 얼마나 자주 오프셋이 커밋될지를 제어할 수 있다.

### partition.assignment.strategy

1. Range

![Range 할당 예시. 두 토픽 각각에서 컨슈머 A는 P0·P1을, 컨슈머 B는 P2를 맡는다.](image/range-partition-assignment.png)

2. RoundRobin

![RoundRobin 할당 예시. orders의 P0·P1·P2는 A·B·A에, payments의 P0·P1·P2는 B·A·B에 배정된다.](image/round-robin-partition-assignment.png)

3. Sticky

![Sticky 할당 예시. C가 합류하면 orders와 payments의 P2가 C로 옮겨가고, 나머지 네 파티션은 기존 컨슈머에 다시 할당된다.](image/sticky-partition-assignment.png)

4. Cooperative Sticky

![CooperativeSticky 할당 예시. A와 B가 1차 리밸런스에서 각각 orders-P2와 payments-P2를 반납하고, 2차 리밸런스에서 C가 두 파티션을 할당받는다. 나머지 네 파티션은 기존 담당자가 유지한다.](image/cooperative-sticky-partition-assignment.png)

`partition.assignment.strategy`를 사용하면 파티션 할당 전략을 선택할 수 있다.
기본값은 Range 전략을 구현하는 `org.apache.kafka.clients.consumer.RangeAssignor`이다.
`org.apache.kafka.clients.consumer.RoundRobinAssignor`, `org.apache.kafka.clients.consumer.StickyAssignor`, `org.apache.kafka.clients.consumer.CooperativeStickyAssignor`로 바꿔줄 수 있다.

### client.id

이 값은 어떠한 문자열도 될 수 있으며, 브로커가 요청을 보낸 클라이언트를 식별하는 데 쓰인다.
로깅, 모니터링 지표, 쿼터에서도 사용된다.

### client.rack

컨슈머는 각 파티션의 리더 레플리카로부터 메시지를 읽어 온다. 
하지만 클러스터가 다수의 데이터센터 혹은 다수의 클라우드 가용 영역에 걸쳐 설치되어 있는 경우 컨슈머와 같은 영역에 있는 레플리카로부터 메시지를 읽어 오는 것이 성능 면에서나 비용 면에서나 유리하다.
가장 가까운 레플리카로부터 읽어올 수 있게 하려면 `client.rack` 설정을 잡아 줌으로써 클라이언트가 위치한 영역을 식별할 수 있게 해줘야 한다.
그러고 나서 브로커의 `replica.selector.class` 설정 기본값을 `org.apache.kafka.common.replica.RackAwareReplicaSelector`로 바꿔줘야 한다.

클라이언트 메타데이터와 파티션 메타데이터를 활용해서 읽기 작업에 사용할 최적의 레플리카를 선택하는 커스텀 로직을 직접 구현해 넣을 수도 있다.

### group.instance.id

컨슈머에 정적 그룹 멤버십 기능을 적용하기 위해 사용되는 설정으로 어떤 고유한 문자열도 사용이 가능하다.

### receive.buffer.bytes, send.buffer.bytes

데이터를 읽거나 쓸 때 소켓이 사용하는 TCP 수신 및 송신 버퍼의 크기를 가리킨다.
`-1`로 잡아 주면 운영체제 기본값이 사용된다. 다른 데이터센터에 있는 브로커와 통신하는 프로듀서나 컨슈머의 경우 이 값을 올려 잡아 주는 게 좋다.
대체로 이런 네트워크 회선은 지연이 크고 대역폭은 낮기 때문이다.

### offsets.retention.minutes

브로커 설정이지만, 컨슈머 작동에 큰 영향을 미치기 때문에 주의를 기울일 필요가 있다.
컨슈머 그룹에 현재 돌아가고 있는 컨슈머(즉, 하트비트를 보냄으로써 멤버십을 능동적으로 유지하고 있는 멤버)들이 있는 한, 컨슈머 그룹이 각 파티션에 대해 커밋한 마지막 오프셋 값은 카프카에 의해 보존되기 때문에 재할당이 발생하거나 재시작을 한 경우에도 가져다 쓸 수 있다.
하지만 그룹이 비게 된다면 카프카는 커밋된 오프셋을 이 설정값에 지정된 기간 동안만 보관한다.
커밋된 오프셋이 삭제된 상태에서 그룹이 다시 활동을 시작하면 과거에 수행했던 읽기 작업에 대한 기록이 전혀 없는 완전히 새로운 컨슈머 그룹인 것처럼 작동한다.
이 옵션의 작동 방식은 여러 번 바뀌었으므로 2.1.0 이전 버전을 사용하고 있다면 해당 버전의 공식 문서에 나와 있는 정확한 작동을 확인한다.

## 6. 오프셋과 커밋

`poll()`을 호출할 때마다 카프카에 쓰인 메시지 중에서 컨슈머 그룹에 속한 컨슈머들이 아직 읽지 않은 레코드가 리턴된다.
뒤집어 말하면, 이를 이용해서 그룹 내의 컨슈머가 어떤 레코드를 읽었는지를 판단할 수 있다는 얘기다. 카프카의 고유한 특성 중 하나는 많은 JMS 큐들이 하는 것처럼 컨슈머로부터의 응답을 받는 방식이 아니라는 점이다.
대신, 컨슈머는 파티션에서 성공적으로 처리해 낸 마지막 메시지를 커밋함으로써 그 앞의 모든 메시지들 역시 성공적으로 처리되었음을 암묵적으로 나타낸다.

카프카의 특수 토픽인 `__consumer_offsets`에 각 파티션별로 커밋된 오프셋을 업데이트하도록 하는 메시지를 보냄으로써 이루어진다.
모든 컨슈머들이 정상적으로 실행 중일 때는 이것이 아무런 영향을 주지 않는다. 하지만, 컨슈머가 크래시되거나 새로운 컨슈머가 그룹에 추가될 경우 리밸런스가 발생한다.
리밸런스 이후 각각의 컨슈머는 리밸런스 이전에 처리하고 있던 것과는 다른 파티션들을 할당받을 수 있다.
어디서부터 작업을 재개해야 하는지를 알아내기 위해 컨슈머는 각 파티션의 마지막으로 커밋된 메시지를 읽어 온 뒤 거기서부터 처리를 재개한다.

만약 커밋된 오프셋이 클라이언트가 처리한 마지막 메시지의 오프셋보다 작을 경우, 마지막으로 처리된 오프셋과 커밋된 오프셋 사이의 메시지들은 두 번 처리되게 된다.

![재처리된 메시지](image/reprocessed-messages.png)

만약 커밋된 오프셋이 클라이언트가 실제로 처리한 마지막 메시지의 오프셋보다 클 경우, 마지막으로 처리된 오프셋과 커밋된 오프셋 사이의 모든 메시지들은 컨슈머 그룹에서 누락되게 된다.

![오프셋 사이에서 누락된 메시지](image/skipped-messages.png)

당연히 오프셋 관리는 클라이언트 애플리케이션에 큰 영향을 미친다. KafkaConsumer API는 오프셋을 커밋하는 다양한 방법을 지원한다.

### 자동 커밋

오프셋을 커밋하는 가장 쉬운 방법은 컨슈머가 대신하도록 하는 것이다. `enable.auto.commit` 설정을 `true`로 잡아 주면 컨슈머는 5초에 한 번, `poll()`을 통해 받은 메시지 중 마지막 메시지의 오프셋을 커밋한다.
5초 간격은 기본값으로, `auto.commit.interval.ms` 설정을 잡아 줌으로써 바꿀 수 있다.
컨슈머의 모든 다른 것들과 마찬가지로, 자동 커밋은 폴링 루프에 의해서 실행된다.
`poll()` 메서드를 실행할 때마다 컨슈머는 커밋해야 하는지를 확인한 뒤 그러할 경우에는 마지막 `poll()` 호출에서 리턴된 오프셋을 커밋한다.

하지만 이 편리한 옵션을 사용하기 전에 이 옵션을 사용할 때 발생하는 결과를 이해할 필요가 있다.
기본적으로 자동 커밋은 5초에 한 번 발생한다. 마지막으로 커밋한 지 3초 뒤에 컨슈머가 크래시되었다고 가정하자.
리밸런싱이 완료된 뒤부터 남은 컨슈머들은 마지막으로 커밋된 오프셋부터 작업을 시작한다.
이 경우 커밋된 오프셋은 3초 전의 것이기 때문에 크래시되기 3초 전까지 읽혔던 이벤트들은 두 번 처리되게 된다.
오프셋을 더 자주 커밋하여 레코드가 중복될 수 있는 윈도우를 줄이도록 커밋 간격을 줄여서 설정할 수도 있지만 중복을 완전히 없애는 것은 불가능하다.

자동 커밋 기능이 켜진 상태에서 오프셋을 커밋할 때가 되면, 다음번에 호출된 `poll()`이 이전 호출에서 리턴된 마지막 오프셋을 커밋한다.
이 작동은 어느 이벤트가 실제로 처리되었는지 알지 못하기 때문에 `poll()`을 다시 호출하기 전에 이전 호출에서 리턴된 모든 이벤트들을 처리하는 것이 중요하다.
보통 문제가 되지 않지만 폴링 루프에서 예외를 처리하거나 루프를 일찍 벗어날 때는 주의한다. 자동 커밋은 편리하나 개발자가 중복 메시지를 방지하기엔 충분하지 않다.

### 현재 오프셋 커밋하기

대부분의 개발자들은 오프셋이 커밋되는 시각을 제어하고자 한다. 메시지 유실의 가능성을 제거함과 동시에 리밸런스 발생 시 중복되는 메시지의 수를 줄이기 위해서다.
컨슈머 API는 타이머 시간이 아닌, 애플리케이션 개발자가 원하는 시간에 현재 오프셋을 커밋하는 옵션을 제공한다.

`enable.auto.commit = false`로 설정하면 애플리케이션이 명시적으로 커밋하려 할 때만 오프셋이 커밋되게 할 수 있다.
가장 간단하고 또 신뢰성 있는 커밋 API는 `commitSync()`이다. 이 API는 `poll()`이 리턴한 마지막 오프셋을 커밋한 뒤 커밋이 성공적으로 완료되면 리턴하고, 실패하면 예외를 발생시킨다.

`commitSync()`는 `poll()`에 의해 리턴된 마지막 오프셋을 커밋한다는 점에 유의한다. 따라서 만약 `poll()`에서 리턴된 모든 레코드의 처리가 완료되기 전에 `commitSync()`를 호출하게 될 경우 애플리케이션이 크래시되었을 때 커밋은 되었지만 아직 처리되지 않은 메시지들이 누락될 위험을 감수해야 할 것이다.
만약 애플리케이션이 아직 레코드들을 처리하는 와중에 크래시가 날 경우, 마지막 메시지 배치의 맨 앞 레코드에서부터 리밸런스 시작 시점까지의 모든 레코드들은 두 번 처리될 것이다.

```java
public class BatchCommitConsumer {
	public static void main(String[] args) {
		Properties props = new Properties();
		props.setProperty("bootstrap.servers", "localhost:9092");
		props.setProperty("group.id", "batch-commit-example");
		props.setProperty("enable.auto.commit", "false");
		props.setProperty("auto.offset.reset", "earliest");

		try (var consumer = new KafkaConsumer<>(
			props, new StringDeserializer(), new StringDeserializer())) {
			consumer.subscribe(List.of("orders"));

			while (true) {
				ConsumerRecords<String, String> records = consumer.poll(Duration.ofSeconds(1));
				if (records.isEmpty()) {
					continue;
				}

				for (ConsumerRecord<String, String> record : records) {
					// 실제 애플리케이션에서는 이 자리에서 주문 처리를 완료한다.
					System.out.printf("partition=%d offset=%d order=%s%n",
						record.partition(), record.offset(), record.value());
				}

				consumer.commitSync();
			}
		}
	}
}
```

### 비동기적 커밋

수동 커밋의 단점 중 하나는 브로커가 커밋 요청에 응답할 때까지 애플리케이션이 블록된다는 점이다.
이것은 애플리케이션의 처리량을 제한하게 된다. 덜 자주 커밋한다면 처리량이야 올라가겠지만 리밸런스에 의해 발생하는 잠재적인 중복 메시지의 수는 늘어난다.
또 다른 방법은 비동기적 커밋 API를 사용하는 것이다. 브로커가 커밋에 응답할 때까지 기다리는 대신 요청만 보내고 처리를 계속한다.

이 방식의 단점은 `commitSync()`가 성공하거나 재시도 불가능한 실패가 발생할 때까지 재시도하는 반면, `commitAsync()`는 재시도를 하지 않는다는 점이다.
왜냐하면 `commitAsync()`가 서버로부터 응답을 받은 시점에는 이미 다른 커밋 시도가 성공했을 수도 있기 때문이다.
오프셋 2000을 커밋하는 요청을 보냈는데, 일시적인 통신 장애로 브로커가 해당 요청을 못 받아서 응답도 하지 않은 경우를 가정하면 그 사이 우리는 다른 배치를 처리한 뒤 성공적으로 오프셋 3000을 커밋한다.
이 시점에서 `commitAsync()`가 실패한 앞의 커밋 요청을 재시도해서 성공한다면, 오프셋 3000까지 처리돼서 커밋까지 완료된 다음에 오프셋 2000이 커밋되는 사태가 발생할 수 있다.

오프셋을 올바른 순서로 커밋하는 문제의 복잡성과 중요성에 대해 언급하는 이유는 `commitAsync()`에는 브로커가 보낸 응답을 받았을 때 호출되는 콜백을 지정할 수 있는 옵션 역시 있기 때문이다.
이 콜백은 커밋 에러를 로깅하거나 커밋 에러 수를 지표 형태로 집계하기 위해 사용되는 것이 보통이지만 재시도를 하기 위해 콜백을 사용하고자 할 경우 커밋 순서와 관련된 문제에 주의를 기울이는 것이 좋다.

### 동기적 커밋과 비동기적 커밋을 함께 사용하기

대체로 재시도 없는 커밋이 이따금 실패한다고 해서 큰 문제가 되진 않는다.
일시적인 문제일 경우 뒤이은 커밋이 성공할 것이기 때문이다. 하지만 이것이 컨슈머를 닫기 전 혹은 리밸런스 전 마지막 커밋이라면 성공 여부를 추가로 확인할 필요가 있을 것이다.

각 배치의 처리를 마치면 `commitAsync()`로 커밋을 요청하고, 정상 종료 직전에는 `commitSync()`로 마지막 커밋의 결과를 확인한다. [Apache Kafka · KafkaConsumer](https://kafka.apache.org/43/javadoc/org/apache/kafka/clients/consumer/KafkaConsumer.html)

```java
import java.time.Duration;
import java.util.List;
import java.util.Properties;

import org.apache.kafka.clients.consumer.KafkaConsumer;
import org.apache.kafka.common.serialization.StringDeserializer;

public class MixedCommitConsumer {
    public static void main(String[] args) {
        var props = new Properties();
        props.setProperty("bootstrap.servers", "localhost:9092");
        props.setProperty("group.id", "mixed-commit-example");
        props.setProperty("enable.auto.commit", "false");
        props.setProperty("auto.offset.reset", "earliest");

        try (var consumer = new KafkaConsumer<>(
                props, new StringDeserializer(), new StringDeserializer())) {
            consumer.subscribe(List.of("orders"));

            // 예제는 메시지가 있는 배치 세 개를 처리한 뒤 정상 종료한다.
            int processedBatches = 0;
            while (processedBatches < 3) {
                var records = consumer.poll(Duration.ofSeconds(1));
                if (records.isEmpty()) {
                    continue;
                }

                for (var record : records) {
                    System.out.printf("partition=%d offset=%d order=%s%n",
                            record.partition(), record.offset(), record.value());
                }

                consumer.commitAsync((offsets, error) -> {
                    if (error != null) {
                        System.err.printf("비동기 커밋 실패 %s (%s)%n", offsets, error);
                    }
                });
                processedBatches++;
            }

            // 배치 처리 중 예외가 발생하면 이 줄에 도달하지 않는다.
            consumer.commitSync();
        }
    }
}
```

### 특정 오프셋 커밋

가장 최근 오프셋을 커밋하는 것은 메시지 배치의 처리가 끝날 때만 수행이 가능하다.
하지만 `poll()`이 큰 배치를 리턴하면 리밸런스 때 전체 배치를 재처리하는 상황을 피하려고 처리 도중에 오프셋을 커밋하고 싶을 수 있다. 이때는 인자 없이 `commitSync()`나 `commitAsync()`를 호출할 수 없다.
왜냐하면 이 메서드들은 아직 처리하지 않은 리턴된 마지막 오프셋을 커밋하기 때문이다.

다행히도, 컨슈머 API에서 `commitSync()`나 `commitAsync()`를 호출할 때 커밋하고자 하는 파티션과 오프셋의 맵을 전달할 수 있다.

배치 중간에는 해당 파티션에서 다음에 처리할 레코드의 오프셋을 커밋한다. 그 파티션의 레코드를 모두 처리하면 `records.nextOffsets()`에서 다음 위치를 가져온다. [Apache Kafka · Manual Offset Control](https://kafka.apache.org/43/javadoc/org/apache/kafka/clients/consumer/KafkaConsumer.html)

```java
import java.time.Duration;
import java.util.Map;

import org.apache.kafka.clients.consumer.Consumer;
import org.apache.kafka.clients.consumer.OffsetAndMetadata;

public class SpecificOffsetConsumer {
    // 자동 커밋을 끄고 orders를 구독한 컨슈머의 폴링 루프에서 호출한다.
    static void processNextBatch(Consumer<String, String> consumer) {
        var records = consumer.poll(Duration.ofSeconds(1));

        for (var partition : records.partitions()) {
            int processed = 0;
            for (var record : records.records(partition)) {
                // 앞의 100건을 처리했다. 이 레코드는 재시작 후 읽을 첫 위치다.
                if (processed == 100) {
                    var next = new OffsetAndMetadata(record.offset(), record.leaderEpoch(), "");
                    consumer.commitSync(Map.of(partition, next));
                    processed = 0;
                }

                System.out.printf("partition=%d offset=%d order=%s%n",
                        record.partition(), record.offset(), record.value());
                processed++;
            }

            consumer.commitSync(Map.of(partition, records.nextOffsets().get(partition)));
        }
    }
}
```

## 7. 리밸런스 리스너

컨슈머에 할당된 파티션이 해제될 것이라는 것을 알게 된다면 해당 파티션에서 마지막으로 처리한 이벤트 오프셋을 커밋해야 한다.
파일 핸들이나 데이터베이스 연결 등도 닫아 주어야 한다.

컨슈머 API는 컨슈머에 파티션이 할당되거나 해제될 때 사용자 코드가 실행되도록 하는 메커니즘을 제공한다.
`subscribe()`를 호출할 때 `ConsumerRebalanceListener`를 전달하면 된다.

```java
// 컨슈머 그룹이 파티션을 자동 할당할 때 소유권 변화를 알리는 리스너다.
// consumer.subscribe(List.of("orders"), listener)로 등록한다.
// 리밸런스 콜백은 poll()을 호출한 스레드에서 실행된다.
// 콜백이 던진 예외는 poll() 호출자에게 전파된다. 할당 변경은 적용되며 콜백은 자동 재시도되지 않는다.
public interface ConsumerRebalanceListener {

    // 파티션을 정상적으로 반납하기 직전에 호출된다.
    // 수동 커밋을 사용하면 반납할 파티션에서 연속으로 처리한 구간의 다음 오프셋을 커밋하고 자원을 정리한다.
    // classic/eager는 할당 전체를 반납한다. classic/cooperative와 consumer는 반납 대상이 있을 때 그 대상만 전달한다.
    void onPartitionsRevoked(Collection<TopicPartition> partitions);

    // 리밸런스가 끝나면 새 레코드를 가져오기 전에 한 번 호출된다. 새 파티션이 없어도 빈 컬렉션으로 호출된다.
    // 새 파티션의 상태를 초기화하거나 외부에 저장한 오프셋으로 seek()한다.
    // classic/cooperative와 consumer에서는 계속 보유하는 파티션이 인자에서 제외된다.
    void onPartitionsAssigned(Collection<TopicPartition> partitions);

    // 세션 타임아웃 등으로 소유권을 잃은 뒤 호출된다. 다른 컨슈머가 이미 파티션을 맡았을 수 있다.
    // 기본 구현은 반납 콜백을 호출한다. 반납 시 커밋하는 리스너라면 이 메서드를 재정의해
    // 소유권을 잃은 파티션의 작업을 중단하고 로컬 자원만 정리한다.
    default void onPartitionsLost(Collection<TopicPartition> partitions) {
        onPartitionsRevoked(partitions);
    }
}
```

## 8. 특정 오프셋의 레코드를 읽어 오기

파티션의 맨 앞에서부터 모든 메시지를 읽고자 하거나, 앞의 메시지는 전부 건너뛰고 파티션에 새로 들어온 메시지부터 읽기를 시작하고자 한다면 `seekToBeginning(Collection<TopicPartition> tp)`와 `seekToEnd(Collection<TopicPartition> tp)`를 사용하면 된다.

카프카 API를 사용하면 특정한 오프셋으로 탐색(seek)해 갈 수도 있다. 이 기능은 다양한 방법으로 사용될 수 있다.
예를 들어, 시간에 민감한 애플리케이션에서 처리가 늦어져서 몇 초간 메시지를 건너뛰어야 하는 경우나 컨슈머가 데이터를 쓰던 파일이 유실되어 데이터를 복구하기 위해 특정한 과거 시점으로 되돌아가야 할 때 사용할 수 있다.

```java
import java.time.Duration;
import java.util.List;
import java.util.Optional;
import java.util.Properties;
import java.util.concurrent.TimeoutException;

import org.apache.kafka.clients.consumer.Consumer;
import org.apache.kafka.clients.consumer.ConsumerRecord;
import org.apache.kafka.clients.consumer.KafkaConsumer;
import org.apache.kafka.common.TopicPartition;
import org.apache.kafka.common.serialization.StringDeserializer;

// API 문서: https://kafka.apache.org/43/javadoc/org/apache/kafka/clients/consumer/KafkaConsumer.html
public class ReadAtOffset {
    public static void main(String[] args) throws TimeoutException {
        var props = new Properties();
        props.setProperty("bootstrap.servers", "localhost:9092");
        props.setProperty("enable.auto.commit", "false");
        // 보관 범위를 벗어나면 다른 위치로 이동하지 않고 오류를 받는다.
        props.setProperty("auto.offset.reset", "none");

        var partition = new TopicPartition("orders", 0);
        long offset = 42L;
        try (var consumer = new KafkaConsumer<>(
                props, new StringDeserializer(), new StringDeserializer())) {
            var result = readAt(consumer, partition, offset, Duration.ofSeconds(5));
            result.ifPresentOrElse(
                    record -> System.out.printf("%s offset=%d value=%s%n",
                            partition, record.offset(), record.value()),
                    () -> System.out.printf("%s의 오프셋 %d에 레코드가 없습니다.%n", partition, offset));
        }
    }

    static Optional<ConsumerRecord<String, String>> readAt(Consumer<String, String> consumer, TopicPartition partition, long offset, Duration timeout) throws TimeoutException {
        consumer.assign(List.of(partition));
        // seek()는 다음 읽기 위치를 정한다. 해당 오프셋이 비어 있으면 poll()은 더 큰 오프셋을 반환할 수 있다.
        consumer.seek(partition, offset);

        long deadline = System.nanoTime() + timeout.toNanos();
        long remaining;
        while ((remaining = deadline - System.nanoTime()) > 0) {
            var batch = consumer.poll(Duration.ofNanos(remaining));
            var records = batch.records(partition);
            if (!records.isEmpty()) {
                var first = records.get(0);
                return first.offset() == offset ? Optional.of(first) : Optional.empty();
            }
        }

        // 빈 poll()만으로는 해당 레코드가 없다고 단정할 수 없다.
        throw new TimeoutException(partition + "의 오프셋 " + offset + " 조회 시간 초과");
    }
}
```

## 9. 폴링 루프를 벗어나는 방법

컨슈머를 종료하고자 할 때, 컨슈머가 `poll()`을 오랫동안 기다리고 있더라도 즉시 루프를 탈출하고 싶다면 다른 스레드에서 `consumer.wakeup()`을 호출해야 한다.
만약 메인 스레드에서 컨슈머 루프를 돌고 있다면 `ShutdownHook`을 사용할 수 있다. `consumer.wakeup()`은 다른 스레드에서도 안전하게 호출할 수 있는 유일한 컨슈머 메서드라는 점을 명심해야 한다.
`wakeup()`을 호출하면 `poll()`이 `WakeupException`을 발생시키며 중단되거나 대기 중이 아닐 경우에는 다음번에 `poll()`이 호출될 때 예외가 발생한다.
`WakeupException`을 딱히 처리해 줄 필요는 없지만 스레드를 종료하기 전에 `consumer.close()`는 호출해야 한다.
자동 커밋이 켜져 있으면 `close()`는 제한 시간 안에 현재 오프셋 커밋을 시도한다. 기본 종료 동작에서 동적 멤버는 그룹 탈퇴를 시도하므로, 탈퇴 요청이 전달되면 그룹은 세션 타임아웃 전에 파티션을 재할당할 수 있다. [Apache Kafka · KafkaConsumer.close()](https://kafka.apache.org/43/javadoc/org/apache/kafka/clients/consumer/KafkaConsumer.html#close())

```java
import java.time.Duration;
import java.util.List;
import java.util.Properties;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.atomic.AtomicBoolean;

import org.apache.kafka.clients.consumer.KafkaConsumer;
import org.apache.kafka.common.errors.WakeupException;
import org.apache.kafka.common.serialization.StringDeserializer;

public class PollLoopShutdown {
    public static void main(String[] args) {
        var props = new Properties();
        props.setProperty("bootstrap.servers", args.length == 0 ? "localhost:9092" : args[0]);
        props.setProperty("group.id", "poll-loop-shutdown-example");
        props.setProperty("enable.auto.commit", "true");

        var stopping = new AtomicBoolean();
        var closed = new CountDownLatch(1);
        try (var consumer = new KafkaConsumer<>(
                props, new StringDeserializer(), new StringDeserializer())) {
            Runtime.getRuntime().addShutdownHook(new Thread(() -> {
                if (closed.getCount() == 0) {
                    return;
                }
                // Ctrl+C로 종료를 요청하면 플래그를 먼저 설정한 뒤 대기 중인 poll()을 깨운다.
                stopping.set(true);
                consumer.wakeup();
                try {
                    // 메인 스레드가 컨슈머를 닫을 때까지 JVM 종료를 기다린다.
                    closed.await();
                } catch (InterruptedException e) {
                    Thread.currentThread().interrupt();
                }
            }, "consumer-shutdown"));

            try {
                consumer.subscribe(List.of("orders"));
                while (!stopping.get()) {
                    var records = consumer.poll(Duration.ofSeconds(30));
                    for (var record : records) {
                        System.out.printf("partition=%d offset=%d value=%s%n",
                                record.partition(), record.offset(), record.value());
                    }
                }
            } catch (WakeupException e) {
                // 종료 요청으로 깨어난 경우에만 정상적으로 루프를 끝낸다.
                if (!stopping.get()) {
                    throw e;
                }
            }
        } finally {
            // try-with-resources의 close()가 끝나면 종료 훅의 대기를 해제한다.
            closed.countDown();
        }
    }
}
```

## 10. 디시리얼라이저

카프카 프로듀서는 카프카에 데이터를 쓰기 전 커스텀 객체를 바이트 배열로 변환하기 위해 시리얼라이저가 필요하다.
마찬가지로, 카프카 컨슈머는 카프카로부터 받은 바이트 배열을 자바 객체로 변환하기 위해 디시리얼라이저가 필요하다.

> Serdes
>
> - `Serde<T>`는 같은 타입 `T`의 직렬화기와 역직렬화기를 한 쌍으로 묶는 인터페이스다. [Apache Kafka · Serde](https://kafka.apache.org/43/javadoc/org/apache/kafka/common/serialization/Serde.html)
> - `Serdes`는 타입별 `Serde`를 제공하는 클래스다. 예를 들어 `Serdes.String()`은 문자열용 `Serde<String>`을, `Serdes.Long()`은 정수형 `Long`용 `Serde<Long>`을 반환한다. [Apache Kafka · Serdes](https://kafka.apache.org/43/javadoc/org/apache/kafka/common/serialization/Serdes.html)
>
```java
try (Serde<String> serde = Serdes.String()) {
    String topic = "orders";
    // 프로듀서가 값을 쓸 때처럼 문자열을 바이트 배열로 변환한다.
    byte[] bytes = serde.serializer().serialize(topic, "주문-42");

    // 컨슈머가 값을 읽을 때처럼 같은 바이트 배열에서 문자열을 복원한다.
    String order = serde.deserializer().deserialize(topic, bytes);
    System.out.println(order); // 주문-42
}
```

### 커스텀 디시리얼라이저

`Deserializer<Order>`를 구현하면 컨슈머가 받은 바이트 배열을 `Order`로 복원할 수 있다. 컨슈머의 `value.deserializer`에 구현 클래스를 등록한다. [Apache Kafka · Deserializer](https://kafka.apache.org/43/javadoc/org/apache/kafka/common/serialization/Deserializer.html) · [컨슈머 설정](https://kafka.apache.org/43/configuration/consumer-configs/#value.deserializer)

```java
import java.nio.ByteBuffer;
import java.nio.ByteOrder;

import org.apache.kafka.common.errors.SerializationException;
import org.apache.kafka.common.serialization.Deserializer;

record Order(long orderId, int quantity) {}

public class OrderDeserializer implements Deserializer<Order> {
    @Override
    public Order deserialize(String topic, byte[] data) {
        if (data == null) {
            return null;
        }

        // 프로듀서와 약속한 형식: 주문 번호 8바이트 + 수량 4바이트, 모두 빅 엔디언.
        if (data.length != Long.BYTES + Integer.BYTES) {
            throw new SerializationException(
                    "주문 값은 12바이트여야 합니다. topic=" + topic + ", length=" + data.length);
        }

        ByteBuffer buffer = ByteBuffer.wrap(data).order(ByteOrder.BIG_ENDIAN);
        return new Order(buffer.getLong(), buffer.getInt());
    }
}
```

```java
// 브로커 주소와 group.id를 설정한 기존 컨슈머 설정에 추가한다.
props.put("key.deserializer", StringDeserializer.class);
props.put("value.deserializer", OrderDeserializer.class);

try (var consumer = new KafkaConsumer<String, Order>(props)) {
    consumer.subscribe(List.of("orders"));
    while (true) {
        for (var record : consumer.poll(Duration.ofSeconds(1))) {
            Order order = record.value();
            if (order != null) {
                System.out.printf("주문 번호=%d, 수량=%d%n", order.orderId(), order.quantity());
            }
        }
    }
}
```

### Avro 디시리얼라이저

```java
import java.io.IOException;

import org.apache.avro.AvroRuntimeException;
import org.apache.avro.Schema;
import org.apache.avro.generic.GenericDatumReader;
import org.apache.avro.generic.GenericRecord;
import org.apache.avro.io.DecoderFactory;
import org.apache.kafka.common.errors.SerializationException;
import org.apache.kafka.common.serialization.Deserializer;

public class AvroOrderDeserializer implements Deserializer<GenericRecord> {
    // 프로듀서와 같은 필드 이름, 타입, 순서로 주문 한 건을 읽는다.
    private static final Schema ORDER_SCHEMA = new Schema.Parser().parse("""
            {"type":"record","name":"Order","fields":[
                {"name":"orderId","type":"long"},
                {"name":"item","type":"string"}
            ]}
            """);
    private final GenericDatumReader<GenericRecord> reader = new GenericDatumReader<>(ORDER_SCHEMA);

    @Override
    public GenericRecord deserialize(String topic, byte[] data) {
        if (data == null) {
            return null;
        }
        var decoder = DecoderFactory.get().binaryDecoder(data, null);
        try {
            var order = reader.read(null, decoder);
            if (!decoder.isEnd()) {
                throw new SerializationException("주문 한 건 뒤에 추가 바이트가 있습니다. topic=" + topic);
            }
            return order;
        } catch (IOException | AvroRuntimeException e) {
            throw new SerializationException("Avro 주문을 읽을 수 없습니다. topic=" + topic, e);
        }
    }
}
```

```java
// 앞 절의 문자열 키 설정은 그대로 사용한다.
props.put("value.deserializer", AvroOrderDeserializer.class);
try (var consumer = new KafkaConsumer<String, GenericRecord>(props)) {
    consumer.subscribe(List.of("orders"));
    while (true) {
        for (var record : consumer.poll(Duration.ofSeconds(1))) {
            var order = record.value();
            if (order != null) {
                System.out.printf("주문 번호=%s, 상품=%s%n", order.get("orderId"), order.get("item"));
            }
        }
    }
}
```

프로듀서가 Confluent의 `KafkaAvroSerializer`로 기록한 토픽에서는 `KafkaAvroDeserializer`에 같은 Schema Registry의 URL을 설정한다. 기본 설정에서 Avro 레코드는 `GenericRecord`로 복원된다. [Confluent · Avro Deserializer](https://docs.confluent.io/platform/current/schema-registry/fundamentals/serdes-develop/serdes-avro.html)

```java
// Confluent 형식의 토픽은 위 컨슈머를 생성하기 전에 다음 두 속성을 설정한다.
// KafkaAvroDeserializer는 io.confluent:kafka-avro-serializer 의존성에 포함된다.
props.put("value.deserializer", io.confluent.kafka.serializers.KafkaAvroDeserializer.class);
props.put("schema.registry.url", "http://localhost:8081");
```

## 11. 독립 실행 컨슈머(standalone consumer), 컨슈머 그룹 없이 컨슈머를 사용해야 하는 이유와 방법

장애 조사 중에 `orders` 토픽의 0번 파티션만 다시 읽거나, 파티션별 로컬 인덱스를 복구할 때는 애플리케이션이 읽을 파티션을 직접 지정할 수 있다. `assign()`으로 직접 할당하면 다른 컨슈머가 시작되거나 종료되어도 담당 파티션이 바뀌지 않는다. 장애가 난 인스턴스의 파티션을 다른 인스턴스에 넘기는 일도 애플리케이션이 맡는다. [Apache Kafka · Manual Partition Assignment](https://kafka.apache.org/43/javadoc/org/apache/kafka/clients/consumer/KafkaConsumer.html#manualassignment)

운영 그룹의 읽기 위치를 건드리지 않는 일회성 조회라면 `group.id`를 생략하고 `enable.auto.commit=false`로 설정한다. 파티션은 `subscribe()` 대신 `assign()`으로 지정한다. 직접 할당하면서 Kafka에 오프셋을 커밋하려면 `group.id`가 필요하다. [Apache Kafka · Consumer Configs · group.id](https://kafka.apache.org/43/configuration/consumer-configs/#group.id)

```java
import java.time.Duration;
import java.util.List;
import java.util.Properties;
import java.util.concurrent.TimeoutException;

import org.apache.kafka.clients.consumer.Consumer;
import org.apache.kafka.clients.consumer.KafkaConsumer;
import org.apache.kafka.common.TopicPartition;
import org.apache.kafka.common.serialization.StringDeserializer;

public class StandaloneConsumer {
    public static void main(String[] args) throws TimeoutException {
        var props = new Properties();
        props.setProperty("bootstrap.servers", "localhost:9092");
        props.setProperty("enable.auto.commit", "false"); // group.id 없이 조회한다.
        props.setProperty("auto.offset.reset", "none");

        try (var consumer = new KafkaConsumer<>(
                props, new StringDeserializer(), new StringDeserializer())) {
            readPartition(consumer, new TopicPartition("orders", 0));
        }
    }

    static void readPartition(Consumer<String, String> consumer, TopicPartition partition)
            throws TimeoutException {
        var partitions = List.of(partition);
        consumer.assign(partitions);
        consumer.seekToBeginning(partitions); // 재실행해도 현재 보관 중인 첫 위치에서 시작한다.

        // 조회 시작 시점의 끝 오프셋은 범위에 포함하지 않는다.
        long end = consumer.endOffsets(partitions).get(partition);
        long deadline = System.nanoTime() + Duration.ofSeconds(30).toNanos();
        while (consumer.position(partition) < end) {
            if (System.nanoTime() - deadline >= 0) {
                throw new TimeoutException(partition + " 조회를 완료하지 못했습니다.");
            }
            var records = consumer.poll(Duration.ofMillis(500));
            for (var record : records.records(partition)) {
                if (record.offset() >= end) {
                    break;
                }
                System.out.printf("%s offset=%d value=%s%n",
                        partition, record.offset(), record.value());
            }
        }
    }
}
```

매번 처음부터 조사하려면 `seekToBeginning()`을 사용한다. 중단 지점부터 이어 읽으려면 처리를 마친 뒤 파티션별로 **다음에 읽을 오프셋**을 외부에 저장하고, 재시작할 때 `assign()` 후 `seek(partition, savedOffset)`으로 복원한다. [Apache Kafka · Storing Offsets Outside Kafka](https://kafka.apache.org/43/javadoc/org/apache/kafka/clients/consumer/KafkaConsumer.html#storeoffsetsoutsidekafka)

토픽의 모든 파티션을 한 컨슈머가 맡아야 한다면 `partitionsFor(topic)`으로 현재 목록을 조회해 `assign()`에 한 번에 전달한다. 이후 추가된 파티션도 읽으려면 목록을 다시 조회하고 전체 할당 목록을 갱신한다. [Apache Kafka · KafkaConsumer.assign](https://kafka.apache.org/43/javadoc/org/apache/kafka/clients/consumer/KafkaConsumer.html#assign(java.util.Collection))

```java
var partitions = consumer.partitionsFor("orders").stream()
        .map(info -> new TopicPartition(info.topic(), info.partition()))
        .toList();
consumer.assign(partitions);
consumer.seekToBeginning(partitions);
```
