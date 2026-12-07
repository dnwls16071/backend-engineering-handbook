# 서버 병목 찾기와 성능 측정

## 1. 요청을 받는 스레드가 쉬는데도 늦는 이유

요청 스레드가 즉시 반환해도 계산 실행기의 큐나 DB 연결 획득에서 오래 기다릴 수 있다. Java에서는 어떤 API와 실행기가 실제 작업을 맡았는지 먼저 확인한다. 예컨대 `CompletableFuture.supplyAsync`에 실행기를 생략하면 일반적으로 `ForkJoinPool.commonPool()`을 쓴다. 공용 풀의 병렬성이 2 미만인 경우의 예외도 있다. 다른 기능의 작업까지 같은 풀을 쓰는지 확인한다.

![요청 스레드가 비동기 작업을 넘긴 뒤 실제 실행기의 큐와 하위 연결 대기에서 지연이 생기는 예](image/06_trace_request_latency_through_default_async_pool.png)

**공식 문서** [CompletableFuture](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/CompletableFuture.html) · [ForkJoinPool](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/ForkJoinPool.html)

## 2. 한 요청의 끝을 어디로 볼지 정하기

동기 응답은 클라이언트에서 전송 직전과 본문 소비 완료 시점의 차이를 잰다. 예를 들어 `HttpClient.send`와 `BodyHandlers.ofByteArray()`를 쓰면 반환 시 본문 바이트가 준비된다. 서버에서는 수락·워커 시작·결과 준비 시각에 같은 작업 ID를 붙인다. `System.nanoTime()` 차이는 같은 JVM 안의 경과 시간에 사용한다. `202`를 쓰는 API라면 수락 응답 지연과 결과 사용 가능 시각을 따로 기록한다.

![한 서버의 관측 구간에서 큐 대기 60ms, 처리 81ms, 이후 52ms로 합계 193ms가 된 예다.](image/06_latency_breakdown.png)

**공식 문서** [System](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/lang/System.html) · [HttpClient](https://docs.oracle.com/en/java/javase/21/docs/api/java.net.http/java/net/http/HttpClient.html) · [RFC 9110 §15.3.3 · 202 Accepted](https://www.rfc-editor.org/rfc/rfc9110.html#section-15.3.3)

## 3. 제한된 부하에서 처리량과 꼬리 지연 읽기

같은 JVM 옵션·입력·본문 소비 조건으로 예열한 뒤, 일정 시간 동안 최대 동시 요청을 1, 4, 8처럼 단계적으로 바꾼다. 각 단계에서 성공 건수/초, p50·p95·p99 지연, 실패·시간 초과 건수, 큐 깊이를 같이 남긴다. 처리량은 거의 그대로인데 대기와 p95가 함께 늘면 적체를 의심할 수 있다. 응답이 끝나야 다음 요청을 내는 시험에서는 서버가 느려질수록 요청 발생률 자체도 줄어든다.

![동시 요청 상한을 단계적으로 바꾸되 입력과 본문 소비 조건을 고정해 처리량, 지연, 실패와 큐 깊이를 비교하는 측정 흐름](image/06_measure_concurrency_throughput_and_tail_latency.png)

**공식 문서** [ThreadPoolExecutor](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/ThreadPoolExecutor.html) · [HttpClient](https://docs.oracle.com/en/java/javase/21/docs/api/java.net.http/java/net/http/HttpClient.html) · [JDK 21 · Flight Recorder와 성능 병목](https://docs.oracle.com/en/java/javase/21/troubleshoot/troubleshoot-performance-issues-using-jfr.html)

## 4. 스레드 수를 늘릴지 프로세스를 늘릴지

큐는 긴데 워커가 전부 CPU를 쓰고 CPU 여유가 없다면 같은 한도에서 워커나 JVM 수만 늘려도 계산 용량은 늘지 않는다. 워커들이 DB 연결을 기다리면 먼저 연결 대기·하위 서비스 한도를 본다. JVM을 추가하면 힙과 풀이 분리되므로 인스턴스마다 풀 크기와 하위 시스템에 대한 총 동시 요청 수를 다시 계산한다. 변경 전후를 같은 부하로 비교한다.

![큐가 쌓일 때 워커 CPU와 하위 연결의 대기 시간을 구분하고 같은 부하로 인스턴스 수 조정의 효과를 확인하는 순서](image/06_identify_cpu_or_downstream_capacity_before_scaling.png)

**공식 문서** [JDK 21 · Flight Recorder와 성능 병목](https://docs.oracle.com/en/java/javase/21/troubleshoot/troubleshoot-performance-issues-using-jfr.html) · [JVMS 21 §2.5 · 런타임 데이터 영역](https://docs.oracle.com/javase/specs/jvms/se21/html/jvms-2.html#jvms-2.5) · [ThreadPoolExecutor](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/ThreadPoolExecutor.html)
