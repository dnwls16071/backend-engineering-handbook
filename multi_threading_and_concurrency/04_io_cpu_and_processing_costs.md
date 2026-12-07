# 작업의 성격과 처리 비용 이해하기

## 1. 기다리는 일과 계산하는 일에 맞는 실행기

주문 서버가 결제 응답을 기다리는 동안에는 주로 외부 시스템의 처리 시간을 기다린다. Java 21의 가상 스레드로 이런 블로킹 작업을 표현하면 대기 중인 요청마다 플랫폼 스레드를 하나씩 계속 점유하는 비용을 줄일 수 있다. DB 연결 수처럼 실제로 제한된 자원은 별도로 제한한다. 반면 이미지 변환처럼 계산만 계속하는 작업은 CPU 용량을 기준으로 제한된 실행기에서 비교한다.

![외부 응답 대기에서는 동시 접근과 대기 시간을, 인코딩·압축에서는 바이트 수와 계산 시간을 관찰한다.](image/04_wait_and_compute.png)

**공식 문서** [JEP 444 · Virtual Threads](https://openjdk.org/jeps/444)

## 2. 예측하기 어려운 표식 하나를 만드는 비용

외부에 노출될 주문 표식이 필요하다면 `SecureRandom.nextBytes`로 난수 16바이트를 얻고 `HexFormat.of().formatHex(bytes)`로 32자리 문자열로 표현할 수 있다. 16바이트와 32글자는 같은 값을 서로 다르게 표현한 것이다. 생성기 초기화·시드 확보, 난수 생성, 문자열 변환을 나누어 측정한다. 공급자에 따라 시드 확보에서 블로킹될 수 있으며 짧은 호출을 워커로 넘길 때는 제출·회수 비용도 포함한다.

![난수 생성기의 초기화와 16바이트 생성, 32자리 16진수 표현의 비용을 나눠 관찰하는 순서](image/04_produce_random_bytes_then_hex_encode_order_id.png)

**공식 문서** [SecureRandom](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/security/SecureRandom.html) · [HexFormat](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/HexFormat.html) · [ExecutorService](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/ExecutorService.html)

## 3. 한글 주문을 압축하고 원래 바이트 확인하기

`String.length()`는 전송 크기를 알려주지 않는다. 예를 들어 UTF-8에서 `한글`은 6바이트다. 원본을 UTF-8로 인코딩하고 gzip 스트림을 닫아 끝부분까지 기록한 뒤 압축 크기를 잰다. 복원 후에는 원본 바이트와 직접 비교한다. 짧은 주문 한 건과 반복 문자열 묶음을 각각 시험하면 헤더 비용과 반복 데이터 압축의 차이를 볼 수 있다.

```java
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.util.zip.*;
byte[] original = "주문=사과;수량=2".getBytes(StandardCharsets.UTF_8);
var output = new ByteArrayOutputStream();
try (var gzip = new GZIPOutputStream(output)) { gzip.write(original); }
byte[] compressed = output.toByteArray();
try (var gzip = new GZIPInputStream(new ByteArrayInputStream(compressed))) {
    System.out.println(java.util.Arrays.equals(original, gzip.readAllBytes())); // true
    System.out.println(original.length + " → " + compressed.length + " bytes");
}
```

![문자열을 바이트로 인코딩한 뒤 압축 스트림을 닫아 크기를 재고 복원 바이트를 입력과 비교하는 흐름](image/04_compress_utf8_order_and_compare_restored_bytes.png)

**공식 문서** [GZIPOutputStream](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/zip/GZIPOutputStream.html) · [StandardCharsets](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/nio/charset/StandardCharsets.html) · [GZIPInputStream](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/zip/GZIPInputStream.html) · [Arrays](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/Arrays.html)
