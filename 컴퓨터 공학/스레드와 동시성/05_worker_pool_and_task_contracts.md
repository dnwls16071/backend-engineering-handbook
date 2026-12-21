# 워커 풀과 작업 처리 구조 설계하기

## 1. 워커 재사용과 큐의 용량 정하기

이미지 작업을 처리하는 워커가 둘이고 대기 자리가 넷이라고 하자. `ThreadPoolExecutor`에서 코어·최대 스레드를 모두 2로, 큐를 `ArrayBlockingQueue<>(4)`로 두면 여섯 작업이 실행
또는 대기 중인 순간의 일곱 번째 제출은 `AbortPolicy`에서 거부된다. 워커가 하나라도 먼저 끝나면 결과는 달라진다. `newFixedThreadPool`은 공유 무제한 큐를 사용하므로 워커 수만 정해서는
적체를 제한할 수 없다.

![서버가 용량이 정해진 워커 풀에 작업을 넘기며 포화되면 거부 경로로 처리한다.](../../JVM/자바%20내부%20동작/image/19_bounded_echo_workers_and_rejection.png)

```java
import java.util.concurrent.*;
var gate = new CountDownLatch(1);
try (var pool = new ThreadPoolExecutor(1, 1, 0, TimeUnit.SECONDS,
        new ArrayBlockingQueue<Runnable>(1))) {
    try {
        pool.submit(() -> { gate.await(); return 1; }); // 워커 하나 점유
        var queued = pool.submit(() -> 2);              // 대기 자리 하나 점유
        try { pool.execute(() -> {}); }
        catch (RejectedExecutionException full) { System.out.println("포화"); }
        gate.countDown();
        System.out.println(queued.get());               // 2
    } finally { gate.countDown(); }
}
```

**공식
문서** [ThreadPoolExecutor](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/ThreadPoolExecutor.html) · [Executors](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/Executors.html) · [ArrayBlockingQueue](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/ArrayBlockingQueue.html)

## 2. 작업 실패, 취소, 풀 종료를 구분하기

`submit`한 작업이 예외를 던지면 호출자는 `Future.get()`의 `ExecutionException`에서 원인을 얻는다. `cancel(true)`와 `shutdownNow()`는 실행 중인 코드에
인터럽트를 시도한다. `shutdown()`은 새 제출을 닫고 접수된 작업을 마치게 한다. 강제 종료 시 반환된 미시작 작업도 호출자가 쥔 Future나 작업 상태에 취소로 반영해야 무기한 대기를 피할 수 있다.
종료를 관리하는 쪽에서 `awaitTermination`으로 실제 종료를 확인한다.

![작업 예외를 Future에서 확인하고 취소는 인터럽트를 시도하며 풀 종료는 별도로 기다리는 흐름](image/05_distinguish_future_failure_cancellation_and_pool_shutdown.png)

**공식
문서** [ExecutorService](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/ExecutorService.html) · [Future](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/Future.html)

## 3. 계산보다 전달이 비쌀 때 묶는 단위

주문 1만 건을 한 건씩 제출하면 작업 객체·큐 접근·완료 통지 역시 1만 번 생긴다. 연속 구간 100건을 한 `Callable`로 묶어 부분합 하나를 돌려주는 경우와 같은 정답을 내는지 비교한다. 묶음이 커지면
제출 횟수는 줄지만 느린 한 묶음이 풀의 마지막 작업을 오래 잡거나 취소 반응이 늦어질 수 있다.

![주문 1만 건을 각각 제출하는 경우와 100건씩 묶어 같은 전체 합계를 내는 경우를 비교](image/05_batch_orders_and_merge_partial_totals.png)

**공식
문서** [Callable](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/Callable.html) · [ExecutorService](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/ExecutorService.html)

## 4. 생산자가 소비자보다 빠를 때

초당 100개를 받아 80개를 처리하는 상태가 지속되면 거부나 제한이 없는 큐에는 초당 약 20개가 남는다. 입력 바이트까지 작업이 참조한다면 큐가 그 메모리도 붙잡는다. 큐가 찼을 때는 상류에 제출 지연이나 거부가
전달되어야 한다. HTTP 요청을 읽는 단일 이벤트 루프에서 `CallerRunsPolicy`를 쓰면 무거운 작업이 바로 그 루프에서 실행될 수 있다.

![생산률이 처리율을 앞지를 때 유한 큐가 차고 지연 또는 거부로 과부하가 제출자에게 전달되는 예](image/05_propagate_queue_saturation_to_producer.png)

**공식
문서** [ThreadPoolExecutor](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/ThreadPoolExecutor.html) · [Reactive Streams · bounded queues](https://www.reactive-streams.org/)

## 5. 같은 풀에 다른 종류의 작업을 넣는 계약

썸네일 생성은 바이트 배열을, 금액 합산은 숫자를 반환한다. 둘을 문자열 명령과 형변환으로 섞는 대신 각 작업을 `Callable<byte[]>`와 `Callable<Long>`으로 표현하면 `submit`의 반환
타입도 따라간다. 외부 작업 ID는 성공·실패·취소 상태와 연결한다. 한 종류의 긴 작업이 나머지의 대기 시간을 지배하는지는 작업 종류별 대기열 지표로 확인한다.

![썸네일 생성 작업과 금액 합산 작업을 같은 실행기에 맡기되 각각의 Future에서 맞는 타입으로 결과를 받는 흐름](image/05_submit_typed_tasks_and_collect_matching_results.png)

**공식
문서** [ExecutorService](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/ExecutorService.html) · [Callable](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/Callable.html) · [ThreadPoolExecutor](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/ThreadPoolExecutor.html)
