# 자료구조 선택의 기준

## 1. AI가 작성한 코드에서 무엇을 검토할까

접수 순서대로 주문을 처리하는 코드라면 두 가지를 먼저 묻는다. 가장 오래된 주문이 먼저 나오는가? 맨 앞을 한 번 지울 때 뒤의 주문을 모두 옮기는가? Java `ArrayList.remove(0)`와 Python `list.pop(0)`는 순서는 지키지만 뒤 원소를 당긴다. 양 끝 연산이 잦으면 Java `ArrayDeque`, Python `collections.deque`로 같은 계약을 표현할 수 있다. [ArrayList](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/ArrayList.html) · [Python · 자료구조](https://docs.python.org/3.15/tutorial/datastructures.html) · [Python · deque](https://docs.python.org/3.15/library/collections.html#collections.deque)

## 2. 선형과 비선형을 가르는 관계

배열과 리스트에서는 각 원소의 앞뒤 순서가 정해진다. 스택과 큐는 그 순서의 어느 끝에서 넣고 뺄지 제한한다. 반면 조직도의 한 팀은 여러 하위 팀을 가질 수 있고 노선도의 한 역은 여러 역과 연결될 수 있다. 트리·그래프에서는 다음 항목을 한 칸 뒤 인덱스로 정할 수 없다. 분류 기준은 메모리에 그린 모양보다 데이터 사이에 표현할 관계다. [Open Data Structures §1.2 · 인터페이스](https://opendatastructures.org/ods-java/1_2_Interfaces.html) · [Open Data Structures · Graphs](https://opendatastructures.org/ods-java/12_Graphs.html)

## 3. 같은 입력으로 확인하는 FIFO

아래 두 예제에서 A, B를 차례로 넣으면 A가 먼저 나온다. 제거 후에는 B 하나가 남아야 한다. 요구사항이 최근 주문부터 취소하는 것으로 바뀐다면 꺼내는 끝도 바뀐다. Java 조각은 JShell의 기본 `java.util` 임포트를 사용한다. [Deque](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/Deque.html) · [Python · deque](https://docs.python.org/3.15/library/collections.html#collections.deque)

![주문 A와 B를 순서대로 넣고 앞에서 A를 꺼내면 B만 남는다.](image/01_fifo_orders.png)

### Java 21

```java
var orders = new ArrayDeque<String>();
orders.addLast("A");
orders.addLast("B");
System.out.println(orders.removeFirst()); // A
System.out.println(orders.getFirst());    // B
```

### Python 3

```python
from collections import deque

orders = deque(["A", "B"])
assert orders.popleft() == "A"
assert list(orders) == ["B"]
```
