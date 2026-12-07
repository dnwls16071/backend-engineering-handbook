# 워커 사이의 데이터 전달과 병렬 계산

## 1. 사진을 건네면 원본도 바뀔까?

Java 스레드 사이에서 `byte[]`를 큐에 넣으면 수신자가 같은 배열을 가리킨다. 큐에 넣기 전의 쓰기는 꺼낸 쪽에 보이지만, 전달 뒤 양쪽이 배열을 고치는 일까지 큐가 직렬화해 주지는 않는다. 사진을 메인과 워커에서 각각 편집한다면 제출 전에 `pixels.clone()`으로 복사한다. 복사 비용을 피하려면 전달한 쪽이 이후에 수정하지 않는 소유권 규칙을 둔다.

![원본 배열 참조를 큐에 넣으면 워커가 같은 배열을 수정한다. 복사본을 큐에 넣으면 원본은 독립적으로 남는다.](image/02_array_handoff.png)

**공식 문서** [BlockingQueue](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/BlockingQueue.html) · [Arrays](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/Arrays.html) · [JLS 21 §17 · 스레드와 락](https://docs.oracle.com/javase/specs/jls/se21/html/jls-17.html)

## 2. 두 워커가 직접 주고받는 통로

변환 워커와 저장 워커 사이에 `ArrayBlockingQueue<Chunk>` 하나를 두면 변환 측은 `put`, 저장 측은 `take`를 맡는다. 응답이 필요하면 반대 방향 큐나 작업별 `CompletableFuture`를 추가한다. 보내는 쪽이 끝났다는 신호도 정해야 한다. 소비자 한 개인 예에서는 마지막 데이터 뒤에 종료 메시지 하나를 넣는다. `BlockingQueue` 자체에는 닫기 연산이 없다.

![변환 워커가 유한 큐에 데이터와 마지막 종료 메시지를 넣고 저장 워커가 순서대로 소비하는 예](image/02_handoff_chunks_between_two_workers.png)

**공식 문서** [BlockingQueue](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/BlockingQueue.html) · [ArrayBlockingQueue](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/ArrayBlockingQueue.html)

## 3. 먼저 순차 실행의 정답 정하기

1부터 10까지 더하는 문제는 입력 범위를 `[1, 11)`로, 결과를 `long`으로 정하면 기준값이 55다. 빈 범위, 원소 하나, 홀수 개로 나뉘는 범위도 같은 규칙으로 계산한다. 병렬판에서 경계의 숫자를 두 번 넣거나 빠뜨리면 속도를 비교하기 전부터 서로 다른 문제를 측정하게 된다.

![같은 반열린 범위 규칙으로 빈 범위와 한 원소 범위를 점검하고 1부터 10까지의 기준값 55를 얻는 순서](image/02_set_sequential_reference_for_half_open_ranges.png)

**공식 문서** [Callable](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/Callable.html) · [LongStream · range](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/stream/LongStream.html#range(long,long))

## 4. 같은 정답을 유지하며 작업량 비교하기

아래 예에서 두 `Callable`은 각자 부분합만 돌려준다. `invokeAll` 뒤 결과를 합쳐 55인지 확인한다. 동일한 입력으로 순차판과 병렬판의 결과부터 비교하고 워커 수·청크 크기를 바꾼다. 원소마다 비용이 다르면 같은 개수로 나눠도 마지막 워커에서 전체 작업이 지연된다. JVM 예열과 실행 반복까지 통제한 비교에는 JMH를 쓸 수 있다.

```java
import java.util.concurrent.*;
import java.util.stream.LongStream;
try (var pool = Executors.newFixedThreadPool(2)) {
    var parts = pool.invokeAll(java.util.List.<Callable<Long>>of(
        () -> LongStream.range(1, 6).sum(),
        () -> LongStream.range(6, 11).sum()));
    long total = parts.get(0).get() + parts.get(1).get();
    System.out.println(total == LongStream.range(1, 11).sum()); // true
}
```

![같은 범위를 중복 없이 두 부분으로 나눠 부분합을 얻고 병렬 결과와 순차 기준값 55를 비교하는 예](image/02_combine_two_partial_sums_and_check_baseline.png)

**공식 문서** [ExecutorService](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/ExecutorService.html) · [OpenJDK JMH](https://openjdk.org/projects/code-tools/jmh/)
