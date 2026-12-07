# 이벤트 루프와 비동기 실행 순서

## 1. 콜백을 등록하면 누가 실행할까?

Java 서버에 공통으로 하나의 이벤트 루프가 있는 것은 아니다. `Selector` 기반 서버에서는 루프를 소유한 스레드가 준비된 채널을 처리하고, `CompletableFuture`에서는 완료 방식과 지정한 실행기가 후속 동작의 실행 위치를 결정한다. 두 모델을 함께 쓰면 어느 실행기에 일을 넘기는지 코드에 드러내는 편이 결과를 해석하기 쉽다.

![채널 준비 이벤트를 처리하는 루프와 완료 방식 및 실행기 설정으로 결정되는 후속 콜백 실행 위치를 비교](image/09_compare_selector_event_thread_and_completion_callback.png)

**공식 문서** [CompletableFuture](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/CompletableFuture.html) · [Selector](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/nio/channels/Selector.html)

## 2. Selector의 한 회전을 관찰하기

논블로킹 채널을 등록하고 `select()`가 반환하면 선택 키 집합을 순회한다. 처리한 키는 반복자에서 제거하고 준비된 읽기·쓰기만 진행한다. 읽기 준비는 요청 전체의 도착을 보장하지 않고, 쓰기도 한 번에 끝나지 않을 수 있다. 연결별 버퍼에 남은 바이트를 보존한다. 등록 변경이나 완료 큐를 확인시켜야 하는 다른 스레드는 `wakeup()`으로 선택 대기를 깨울 수 있다.

![이벤트 루프가 계산을 제출하고 워커가 결과를 완료 큐에 게시한 뒤 루프를 깨운다. 루프는 해당 연결이 쓸 수 있을 때 응답한다.](image/09_selector_and_executor.png)

**공식 문서** [Selector](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/nio/channels/Selector.html) · [SelectionKey](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/nio/channels/SelectionKey.html) · [ByteBuffer](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/nio/ByteBuffer.html)

## 3. Promise와 nextTick의 질문을 Java로 옮기기

Java 21에서는 Promise와 `nextTick`의 큐 우선순위를 그대로 옮길 수 없다. 대신 어떤 단계가 선행 단계에 의존하는지, 어느 실행기가 그 단계를 실행할지 따진다. `thenApply`는 완료시킨 스레드 등에서 실행될 수 있고 이미 완료된 단계에 붙이면 등록한 스레드에서 실행될 수도 있다. `thenApplyAsync(fn, executor)`는 지정 실행기에 맡긴다. 서로 독립된 후속 단계의 등록 순서를 실행 순서로 가정하지 않는다.

```java
import java.util.concurrent.*;
try (var executor = Executors.newSingleThreadExecutor(
        Thread.ofPlatform().name("callback-worker").factory())) {
    var result = CompletableFuture.completedFuture(20)
        .thenApply(n -> n + 1)
        .thenApplyAsync(n -> Thread.currentThread().getName() + "=" + (n * 2), executor);
    System.out.println(result.join()); // callback-worker=42
}
```

![이미 완료된 값 20을 다음 단계에서 21로 변환하고 지정한 콜백 워커가 이를 두 배로 계산하는 실습](image/09_chain_callbacks_and_select_executor_explicitly.png)

**공식 문서** [CompletableFuture](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/CompletableFuture.html)

## 4. 작업을 나눠도 다음 요청이 밀리는 이유

CPU 계산을 짧은 콜백 열 개로 나눠도 모두 같은 루프에서 연속 실행하면 다른 연결은 그만큼 기다린다. 루프에서 워커의 `Future.get()`을 기다리는 경우도 같다. 루프는 읽기와 제출을 마치고 다음 연결로 돌아가게 하고, 워커는 결과를 완료 큐에 넣은 뒤 루프를 깨운다. 처리량을 넘긴 입력은 유한 큐와 거부 정책으로 조절하며 한 회전에서 처리할 일의 양도 제한한다.

![이벤트 루프가 첫 계산을 실행기에 넘기고 다음 연결을 처리한 뒤 워커의 완료 알림을 받아 쓰기를 진행하는 흐름](image/09_keep_event_loop_responsive_while_worker_computes.png)

**공식 문서** [Selector](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/nio/channels/Selector.html) · [Future](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/Future.html) · [ThreadPoolExecutor](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/ThreadPoolExecutor.html)
