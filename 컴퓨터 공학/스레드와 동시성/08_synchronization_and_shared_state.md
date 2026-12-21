# 동기화와 안전한 공유 메모리 설계

## 1. 더하기 한 번을 원자적 연산으로 표현하기

좌석 한 칸의 상태를 `0=비어 있음`, `1=예약됨`으로 정하면 `compareAndSet(0, 1)`에 성공한 호출만 예약을 확정할 수 있다. 카운터의 단순 합산은 `addAndGet`으로 처리한다. 잔여 좌석과
예약 목록을 함께 갱신해야 한다면 정수 하나만 원자적으로 바꿔서는 두 자료의 일관성이 보장되지 않는다.

```java
import java.util.concurrent.*;
import java.util.concurrent.atomic.AtomicInteger;
var seat = new AtomicInteger(0);
Callable<Boolean> reserve = () -> seat.compareAndSet(0, 1);
try (var pool = Executors.newFixedThreadPool(2)) {
    var attempts = pool.invokeAll(java.util.List.of(reserve, reserve));
    int successes = 0;
    for (var attempt : attempts) {
        if (attempt.get()) successes++;
    }
    System.out.println(successes); // 어느 쪽이 먼저 실행되든 1
}
```

![좌석 값이 0일 때 한 워커만 compareAndSet으로 1로 바꾸고 다음 호출은 실패하는 예](image/08_reserve_single_seat_with_atomic_compare_and_set.png)

**공식
문서** [AtomicInteger](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/atomic/AtomicInteger.html) · [ReentrantLock](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/locks/ReentrantLock.html)

## 2. 조건을 검사한 뒤 잠들고 다시 확인하기

빈 큐의 소비자는 락을 잡고 `while (queue.isEmpty()) notEmpty.await()`로 기다린다. `await`는 기다리는 동안 락을 풀고, 반환 전에 다시 획득한다. 생산자는 같은 락 안에서
데이터를 먼저 넣고 `notEmpty.signal()`을 호출한다. 신호를 받은 뒤 다른 소비자가 먼저 가져가거나 이유 없이 깨어날 수 있으므로 반환 뒤에도 조건을 확인한다.

![빈 큐의 소비자가 락을 놓고 기다리고 생산자가 데이터를 넣은 뒤 신호를 보내면 소비자가 락을 다시 얻어 조건을 확인하는 흐름](image/08_await_queue_condition_and_recheck_after_signal.png)

**공식
문서** [Condition](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/locks/Condition.html)

## 3. 한 번에 한 명만 들어가는 임계 구역

`synchronized`나 `ReentrantLock`으로 출금 가능 여부 확인과 잔액 변경을 같은 임계 구역에 둔다. 모든 변경 경로가 같은 락을 사용해야 한다. `ReentrantLock`을 직접 얻으면 획득
후 `try`에 들어가 `finally`에서 해제한다. 외부 HTTP 호출까지 잠근 채로 기다리면 잔액 조회처럼 짧은 작업도 함께 밀린다.

![같은 락을 사용하는 두 요청이 출금 가능 여부와 잔액 갱신을 한 요청씩 처리하는 예](image/08_guard_balance_check_and_update_with_one_lock.png)

**공식
문서** [ReentrantLock](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/locks/ReentrantLock.html) · [JLS 21 §17 · 스레드와 락](https://docs.oracle.com/javase/specs/jls/se21/html/jls-17.html)

## 4. 자리가 여러 개면 세마포어로 제한하기

동시에 실행할 압축 작업을 셋으로 제한하려면 `new Semaphore(3)`에서 작업 시작 전에 `acquire()`하고, 획득한 경우에만 `finally`에서 `release()`한다. 워커가 계속
`tryAcquire()`를 반복하면 대기 자체가 CPU를 쓴다. 기다릴 수 있는 작업은 블로킹 획득이나 제한 시간이 있는 획득을 선택하고, 기다릴 수 없는 요청은 거부 경로를 정한다.

![허가가 세 개 모두 사용 중이면 네 번째 작업이 대기하고, 앞선 작업이 허가를 돌려주면 실행하는 흐름](image/08_limit_compression_tasks_with_three_permits.png)

**공식 문서** [Semaphore](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/Semaphore.html)

## 5. 서로 양보를 기다리는 교착 상태

한 이체가 계좌 A를 잠그고 B를 기다리는데 반대편은 B를 잠그고 A를 기다리면 둘 다 진행하지 못한다. 모든 이체가 고유한 계좌 ID 순서로 락을 얻도록 정하면 이 두 락의 순환 대기를 끊을 수 있다. Java
21에서 플랫폼 스레드의 모니터·소유 가능한 동기화 객체 교착은 `ThreadMXBean.findDeadlockedThreads()`로 조사할 수 있다.

![두 스레드가 반대 순서로 락을 잡는 순환 대기와, 같은 순서로 잡아 순환을 방지하는 방법을 비교한다.](../../JVM/자바%20내부%20동작/image/11_deadlock_cycle_lock_order_and_diagnostics.png)

**공식
문서** [ThreadMXBean](https://docs.oracle.com/en/java/javase/21/docs/api/java.management/java/lang/management/ThreadMXBean.html) · [JLS 21 §17 · 스레드와 락](https://docs.oracle.com/javase/specs/jls/se21/html/jls-17.html) · [ReentrantLock](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/locks/ReentrantLock.html)

## 6. 공유가 복사보다 이득인 조건

워커마다 부분합을 따로 계산한 뒤 한 번씩 합치면 매 원소마다 공유 카운터를 갱신할 때보다 경합 횟수가 줄어든다. 반면 크고 거의 변하지 않는 표는 한 번 안전하게 게시해 여러 워커가 읽을 수 있다. 같은 입력과
같은 정답을 기준으로 복사 바이트, 락 대기, 처리량을 측정한 뒤 선택한다.

![매 원소를 공유 카운터에 더하는 대신 워커별로 계산해 마지막에 합치고 동일 입력으로 경합과 처리량을 비교하는 흐름](image/08_merge_thread_local_sums_and_measure_contention.png)

**공식
문서** [JLS 21 §17 · 스레드와 락](https://docs.oracle.com/javase/specs/jls/se21/html/jls-17.html) · [OpenJDK JMH](https://openjdk.org/projects/code-tools/jmh/) · [JDK 21 · Flight Recorder와 성능 병목](https://docs.oracle.com/en/java/javase/21/troubleshoot/troubleshoot-performance-issues-using-jfr.html)
