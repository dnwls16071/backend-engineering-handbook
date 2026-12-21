# 스레드의 기초와 첫 번째 Java 워커

## 1. 같은 프로세스 안에서 일을 나누는 이유

Java 21에서 메인 스레드가 주문을 접수하는 동안 다른 스레드는 이미 받은 주문을 계산할 수 있다. 각 스레드에는 자기 호출 스택이 있고 같은 JVM의 힙 객체에는 함께 접근할 수 있다. 작업을 넘길 때는 실행
주체와 함께, 누가 입력을 수정할 수 있는지도 정한다.

![메인 스레드가 주문을 워커에게 넘기고 별개의 호출 스택에서 접수와 계산을 진행하는 예](image/01_accept_orders_while_worker_computes.png)

**공식
문서** [JVMS 21 §2.5 · 런타임 데이터 영역](https://docs.oracle.com/javase/specs/jvms/se21/html/jvms-2.html#jvms-2.5) · [Thread](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/lang/Thread.html)

## 2. 스레드 수와 동시에 계산할 수 있는 수

논리 CPU 하나에 실행 가능한 플랫폼 스레드 두 개가 있으면 둘은 실행 시간을 나눠 쓴다. CPU 두 개를 쓸 수 있으면 두 스레드의 계산 시간이 겹칠 수 있다. CPU를 계속 쓰는 계산에서 스레드를 늘릴수록 실행
시간이 줄어든다는 보장은 없다. 가상 스레드도 계산에 쓸 CPU 수를 늘리지는 않는다.

![플랫폼 스레드 두 개가 논리 CPU 하나에서는 번갈아 실행되고, CPU 두 개에서는 동시에 진행할 수 있다.](../../JVM/자바%20내부%20동작/image/08_platform_threads_and_cpu_scheduling.png)

**공식 문서** [JEP 444 · Virtual Threads](https://openjdk.org/jeps/444)

## 3. 이름을 붙여 워커 찾기

`Thread.ofPlatform().name("sum-worker").start(task)`로 이름을 정하면 워커 안에서 `Thread.currentThread()`로 같은 이름을 확인할 수 있다. 장시간 실행되는
JVM은 `jcmd -l`로 PID를 찾고 `jcmd <PID> Thread.print`에서 플랫폼 스레드의 이름·상태·스택을 함께 읽는다. 짧은 작업은 덤프를 뜨기 전에 끝날 수 있다.

![Java 21 플랫폼 워커에 이름을 붙이고 JVM이 실행 중일 때 jcmd로 이름과 스택을 확인하는 순서](image/01_name_platform_worker_and_find_in_thread_dump.png)

**공식
문서** [JDK 21 jcmd](https://docs.oracle.com/en/java/javase/21/docs/specs/man/jcmd.html) · [Thread](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/lang/Thread.html)

## 4. CPU 10%인데 한 작업이 느릴 때

먼저 지표의 분모와 관측 구간을 확인한다. 예를 들어 논리 CPU 열 개의 전체 용량을 100%로 표시하면, 한 스레드가 한 코어를 계속 쓰는 동안 평균은 약 10%다. 반대로 큐나 락에서 오래 기다리면 경과 시간은
길어도 해당 스레드의 CPU 시간은 적다. 같은 구간의 경과 시간과 플랫폼 스레드 CPU 시간(지원·활성화된 경우)을 비교해 두 상황을 가른다.

![같은 관측 구간에서 경과 시간과 플랫폼 스레드 CPU 시간을 비교해 계산과 대기를 구분하는 흐름](image/01_compare_wall_clock_and_platform_thread_cpu_time.png)

**공식
문서** [ThreadMXBean](https://docs.oracle.com/en/java/javase/21/docs/api/java.management/java/lang/management/ThreadMXBean.html) · [System](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/lang/System.html)

## 5. 결과 도착과 워커 종료 구분하기

JShell에서 아래 예제를 실행하면 결과 `42`는 워커를 멈추기 전에 도착한다. `Future.get()`은 작업 하나의 완료를 기다리고, `Thread.join()`은 해당 스레드가 종료될 때까지 기다린다.
재사용하는 풀에서는 결과를 돌려준 워커가 다음 작업을 받을 수도 있다.

```java
import java.util.concurrent.*;
var result = new CompletableFuture<Integer>();
var stop = new CountDownLatch(1);
var worker = Thread.ofPlatform().name("sum-worker").start(() -> {
    result.complete(40 + 2);
    try { stop.await(); }
    catch (InterruptedException e) { Thread.currentThread().interrupt(); }
});
try { System.out.println(result.get() + ", alive=" + worker.isAlive()); }
finally { stop.countDown(); worker.join(); }
```

![결과 42가 준비된 시점에도 래치에서 기다리는 워커가 살아 있고 래치를 연 뒤 join이 종료를 확인하는 실습](image/01_observe_future_result_before_thread_join.png)

**공식
문서** [Thread](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/lang/Thread.html) · [Future](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/Future.html) · [ThreadPoolExecutor](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/ThreadPoolExecutor.html) · [CountDownLatch](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/CountDownLatch.html)
