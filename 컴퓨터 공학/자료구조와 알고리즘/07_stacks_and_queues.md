# 스택과 큐의 구현과 빈 상태 처리

## 1. 스택은 한쪽 끝에서 넣고 빼기

A, B 순서로 넣고 B부터 꺼내면 후입선출(LIFO)이다. 단일 연결 리스트로 만들 때 top은 head다. `push(x)`는 `new.next = top` 후 `top = new`, `pop()`은 옛 top의
값을 보관하고 `top = top.next`로 갱신한다. 둘 다 O(1)이다. Java에서는 `Deque`의 `push/pop/peek`, Python에서는 `list`의 `append/pop`과 `s[-1]`로
같은 역할을
표현한다. [Open Data Structures §3.1 · SLList](https://opendatastructures.org/ods-java/3_1_SLList_Singly_Linked_Li.html) · [Deque](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/Deque.html) · [Python · 자료구조](https://docs.python.org/3.15/tutorial/datastructures.html)

## 2. 큐는 뒤에서 넣고 앞에서 빼기

A, B 순서로 넣고 A부터 꺼내면 선입선출(FIFO)이다. 연결 큐는 front와 rear를 둔다. 빈 큐의 첫 노드는 양 끝이 함께 가리킨다. 이후 enqueue는 rear 뒤에 연결하고 rear를 옮기며,
dequeue는 front를 다음 노드로 옮긴다. 마지막 노드를 뺀 뒤에는 rear도 비운다. 양 끝 참조 덕분에 두 연산 모두 O(1)
이다. [Open Data Structures §3.1 · SLList](https://opendatastructures.org/ods-java/3_1_SLList_Singly_Linked_Li.html) · [Deque](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/Deque.html) · [Python · deque](https://docs.python.org/3.15/library/collections.html#collections.deque)

![A 다음 B를 넣으면 스택에서는 B부터, 큐에서는 A부터 나온다.](image/07_stack_queue_order.png)

## 3. 빈 상태까지 포함한 사용 계약

Java `ArrayDeque`는 null 원소를 허용하지 않는다. 빈 덱의 `pollFirst`는 null, `removeFirst`나 `pop`은 예외다. Python은 빈 `deque.popleft()`와
`list.pop()`에서 `IndexError`가 난다. Python에서 `None`을 정상 데이터로 허용한다면 빈 상태 신호와 구별한다. 다음 예에서는 두 구조에 같은 두 값을 넣고 결과의 순서와 최종 빈 상태를
확인한다. [Deque](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/Deque.html) · [ArrayDeque](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/ArrayDeque.html) · [Python · deque](https://docs.python.org/3.15/library/collections.html#collections.deque) · [Python · 자료구조](https://docs.python.org/3.15/tutorial/datastructures.html)

### Java 21

```java
var stack = new ArrayDeque<String>();
var queue = new ArrayDeque<String>();
for (String value : List.of("A", "B")) {
    stack.push(value);
    queue.addLast(value);
}
System.out.println(stack.pop() + stack.pop());                // BA
System.out.println(queue.removeFirst() + queue.removeFirst()); // AB
System.out.println(stack.isEmpty() && queue.isEmpty());       // true
```

### Python 3

```python
from collections import deque

stack, queue = [], deque()
for value in ("A", "B"):
    stack.append(value)
    queue.append(value)
assert [stack.pop(), stack.pop()] == ["B", "A"]
assert [queue.popleft(), queue.popleft()] == ["A", "B"]
assert not stack and not queue
```
