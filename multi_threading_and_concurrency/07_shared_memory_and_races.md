# 공유 메모리와 경쟁 상태 이해하기

## 1. 두 참조가 같은 저장 공간을 가리킬 때

Java에서는 같은 JVM의 두 스레드가 같은 `byte[]`를 인자로 받으면 처음부터 같은 힙 데이터를 본다. 큰 이미지에서 읽기 전용 원본은 공유하고 변경 결과는 워커별 버퍼에 쓰는 구조를 만들 수 있다. 다른 스레드에 게시하기 전 초기화를 마치고, 게시 후에도 쓰는 영역에는 동기화나 명시적인 단일 소유자 규칙을 둔다.

![완전히 초기화한 배열을 큐에 게시해 두 워커가 같은 원본을 읽고 수정 결과는 자신의 버퍼에 쓰는 설계](image/07_share_read_only_input_and_keep_private_output.png)

**공식 문서** [JLS 21 §17 · 스레드와 락](https://docs.oracle.com/javase/specs/jls/se21/html/jls-17.html) · [BlockingQueue](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/BlockingQueue.html) · [JVMS 21 §2.5 · 런타임 데이터 영역](https://docs.oracle.com/javase/specs/jvms/se21/html/jvms-2.html#jvms-2.5)

## 2. 바이트를 숫자로 읽는 뷰와 소유권

`ByteBuffer.wrap(bytes)`는 기존 배열을 감싼다. `duplicate()`는 바이트를 공유하고 위치와 한계는 독립적으로 관리한다. `getInt`가 어떤 정수를 읽는지는 바이트 순서에도 달려 있다. 아래 예제는 원본의 첫 바이트를 바꾸면 뷰에서도 같은 변경이 보인다는 점과 읽는 순서의 차이를 보여준다. 독립적인 위치 값은 데이터 쓰기를 보호하는 락이 아니다.

```java
import java.nio.*;
byte[] bytes = {0, 0, 0, 1};
var original = ByteBuffer.wrap(bytes);
var view = original.duplicate().order(ByteOrder.LITTLE_ENDIAN);
System.out.println(original.getInt(0)); // 1
System.out.println(view.getInt(0));     // 16777216
original.put(0, (byte) 2);
System.out.println(view.get(0));        // 2
```

![원본 배열을 감싼 버퍼를 복제하고 한쪽의 바이트 변경이 다른 뷰에도 보이지만 읽기 위치는 독립적인 흐름](image/07_duplicate_byte_buffer_and_observe_shared_bytes.png)

**공식 문서** [ByteBuffer](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/nio/ByteBuffer.html)

## 3. 동시에 더한 값이 사라지는 순서

공유 카운터가 7일 때 `count++`는 현재 값 읽기, 1 더하기, 쓰기로 나뉜다. A와 B가 둘 다 7을 읽고 각각 8을 쓰면 두 번 증가시켰는데 결과는 8이다. `volatile`은 값의 가시성을 보장해도 이 세 동작을 하나로 묶지 않는다. 단일 카운터에는 `AtomicInteger.incrementAndGet()`을, 여러 값이 함께 맞아야 하는 변경에는 같은 락으로 보호한 임계 구역을 고려한다.

![두 실행 흐름이 같은 카운터를 먼저 읽고 각각 같은 증가 값을 쓰면 한 번의 증가가 사라진다.](../operating-system/image/03_lost_update_in_shared_counter.png)

**공식 문서** [JLS 21 §17 · 스레드와 락](https://docs.oracle.com/javase/specs/jls/se21/html/jls-17.html) · [AtomicInteger](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/atomic/AtomicInteger.html) · [ReentrantLock](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/locks/ReentrantLock.html)
