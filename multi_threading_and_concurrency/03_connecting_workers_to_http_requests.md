# 웹 요청과 계산 워커 연결하기

## 1. 가장 작은 계산 요청의 실행 경로

`POST /jobs`로 정수 범위를 받아 합계를 구하는 서버를 생각해 보자. JDK `HttpServer`는 등록한 컨텍스트의 핸들러에 요청을 전달하고, `setExecutor`로 지정한 실행기가 핸들러를 실행한다. 핸들러가 긴 계산까지 맡으면 그 실행 스레드는 계산이 끝날 때까지 다른 요청을 처리할 수 없다.

![HttpServer가 POST 요청을 등록된 핸들러에 전달하고 해당 핸들러의 스레드가 계산과 응답까지 맡는 예](image/03_dispatch_job_request_to_http_handler.png)

**공식 문서** [HttpServer](https://docs.oracle.com/en/java/javase/21/docs/api/jdk.httpserver/com/sun/net/httpserver/HttpServer.html)

## 2. 계산 중에도 다음 요청 받기

상태 조회형 API에서는 핸들러가 입력을 검사하고 작업을 수락한 뒤 작업 ID와 조회 경로를 `202 Accepted`로 보낸다. 계산은 별도 실행기에 제출한다. 제출이 거부되면 성공 응답을 보내기 전에 대기 상태를 정리한다. 클라이언트는 `GET /jobs/{id}`로 `queued`, `running`, `succeeded`, `failed` 중 현재 상태를 읽을 수 있다. 202만으로 계산 성공을 확정할 수는 없다.

![요청 스레드가 사용자와 작업 ID를 기록하고 워커가 결과를 저장한다. 이후 상태 요청에서 소유자를 확인해 결과를 보낸다.](image/03_http_job_lifecycle.png)

**공식 문서** [RFC 9110 §15.3.3 · 202 Accepted](https://www.rfc-editor.org/rfc/rfc9110.html#section-15.3.3) · [ThreadPoolExecutor](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/ThreadPoolExecutor.html)

## 3. 로그인한 사용자와 결과 연결하기

이 예에서는 인증된 사용자 ID와 작업 ID를 `record JobKey(String ownerId, UUID jobId)`로 묶는다. 수락할 때 서버가 소유자를 기록하고, 조회할 때는 현재 로그인한 사용자의 ID로 같은 키를 구성한다. JVM 하나의 실습에서는 `ConcurrentHashMap`에 불변 상태를 넣고 `replace`로 갱신할 수 있다. 풀의 작업 스레드는 요청 스레드와 다를 수 있으므로 로그인 정보를 요청 스레드의 `ThreadLocal`에서 다시 꺼낼 것으로 가정하지 않는다.

```java
import java.util.UUID;
import java.util.concurrent.*;
record JobKey(String ownerId, UUID jobId) {}
var jobs = new ConcurrentHashMap<JobKey, CompletableFuture<Long>>();
var key = new JobKey("user-A", UUID.randomUUID());
try (var workers = Executors.newFixedThreadPool(2)) {
    jobs.put(key, CompletableFuture.supplyAsync(() -> 40L + 2, workers));
    System.out.println(jobs.get(new JobKey("user-B", key.jobId())) == null); // true
    System.out.println(jobs.get(key).join()); // 실습에서 완료 확인: 42
}
```

![요청에서 인증된 사용자와 작업 ID로 키를 만들고 같은 사용자 키에 해당하는 상태와 결과를 조회하는 흐름](image/03_store_and_read_job_by_owner_and_id.png)

**공식 문서** [ThreadLocal](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/lang/ThreadLocal.html) · [ConcurrentHashMap](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/ConcurrentHashMap.html)

## 4. 한 파일에 있어도 요청 처리와 계산을 분리하기

Java에서는 요청 처리기와 워커가 같은 클래스에 있어도 진입점으로 역할을 구분할 수 있다. `handle`은 입력과 응답, `Callable.call`은 계산, `main`은 서버와 실행기 조립을 담당한다. `isMainThread`처럼 현재 스레드 이름으로 기능을 분기할 필요가 없다. 테스트는 HTTP 서버 없이 계산 작업을 직접 호출해 같은 입력의 결과를 확인할 수 있다.

![main에서 서버를 조립하고 HTTP 핸들러가 계산 작업에 위임하는 흐름과 계산을 직접 테스트하는 경로를 비교](image/03_separate_http_handler_calculation_and_direct_test.png)

**공식 문서** [Callable](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/Callable.html) · [HttpServer](https://docs.oracle.com/en/java/javase/21/docs/api/jdk.httpserver/com/sun/net/httpserver/HttpServer.html) · [ExecutorService](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/ExecutorService.html)
