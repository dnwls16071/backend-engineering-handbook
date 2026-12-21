# 단일 연결 리스트의 구현과 경곗값

## 1. 클래스, 인스턴스, 참조

노드 클래스 하나로 값이 같은 노드 두 개를 만들어도 두 객체는 별개다. 반대로 Java `b = a`와 Python `b = a`는 같은 노드를 가리키게 한다. 한 참조를 통해 `next`를 바꾸면 다른 참조에서도
보인다. 리스트에서 끊어 낸 노드도 외부 참조가 남아 있으면 여전히 접근할 수 있다. 참조를 끊는 시점과 가비지 컬렉터가 메모리를 회수하는 시점은
다르다.

Java 배열과 Python `list`는 인덱스로 원소에 접근한다. 단일 연결 리스트는 `head`에서 `next`를 따라가므로 i번 노드를 찾는 데 i번 이동한다. 대신 삽입할 직전 노드를 알고 있으면 배열처럼
뒤 원소를 모두 밀지 않고 링크만 바꾼다. Java 표준 `LinkedList`는 이중 연결 구조이므로 이 절에서는 단일 연결 노드를 직접
표현한다. [Open Data Structures §3.1 · SLList](https://opendatastructures.org/ods-java/3_1_SLList_Singly_Linked_Li.html) · [Open Data Structures §2.1 · ArrayStack](https://opendatastructures.org/ods-java/2_1_ArrayStack_Fast_Stack_O.html)

## 2. 양 끝을 갱신할 때 지킬 조건

빈 리스트는 `head = tail = null`(Python은 `None`), 크기는 0이다. 한 개면 두 참조가 같은 노드를 가리키고 항상 `tail.next`는 비어 있다. 뒤 추가(push)는 새 노드를 기존
tail 뒤에 연결하고 tail을 옮긴다. 앞 추가(unshift)는 새 노드의 next에 기존 head를 넣고 head를 바꾼다. 빈 상태에서 추가할 때는 양 끝을 함께 설정한다. 둘 다 O(1)
이다. [Open Data Structures §3.1 · SLList](https://opendatastructures.org/ods-java/3_1_SLList_Singly_Linked_Li.html)

앞 제거(shift)는 head를 다음 노드로 옮긴다. 마지막 하나였다면 tail도 비운다. 뒤 제거(pop)는 tail을 알아도 그 앞 노드를 모르므로 head부터 찾아야 한다. 빈 리스트의 실패 규칙을 먼저
정하고, 한 개면 양 끝을 동시에 비운다. 여기서 push/pop은 강의의 뒤 추가·뒤 제거 명칭이다. Java `Deque.push/pop`은 둘 다 앞쪽을
사용한다. [Open Data Structures §3.1 · SLList](https://opendatastructures.org/ods-java/3_1_SLList_Singly_Linked_Li.html)

![A → B → C에서 C를 제거하려면 head부터 B를 찾고 B.next를 비운 다음 tail을 B로 옮긴다.](image/03_singly_linked_tail.png)

## 3. 인덱스 연산과 디버깅

`get(i)`는 `0 ≤ i < size`를 확인한 뒤 head부터 i칸 간다. `set`은 그 노드의 값만 바꾼다. `insert`는 `i == size`까지 허용한다. 중간에서는
`new.next = prev.next`를 먼저 하고 `prev.next = new`를 수행한다. `remove`는 `prev.next = target.next`로 건너뛴다. 양 끝은 전용 연산으로 처리하고
size는 성공 시 정확히 한 번만 바꾼다. 테스트에서는 도달한 노드 수가 size인지, 끝에 tail이 있는지도
확인한다. [Open Data Structures §3.1 · SLList](https://opendatastructures.org/ods-java/3_1_SLList_Singly_Linked_Li.html) · [Open Data Structures §1.2 · 인터페이스](https://opendatastructures.org/ods-java/1_2_Interfaces.html)

## 4. 세 참조로 뒤집기

`previous`, `current`, `following`을 쓴다. 다음 위치를 저장하기 전에 `current.next`를 바꾸면 아직 방문하지 않은 나머지 구간을 잃는다. 뒤집은 뒤 옛 head가 새 tail,
마지막으로 처리한 노드가 새 head다. 빈 리스트와 한 노드에서도 같은 루프가 동작한다. 시간 O(n), 추가 공간 O(1)
이다. [Open Data Structures §3.1 · SLList](https://opendatastructures.org/ods-java/3_1_SLList_Singly_Linked_Li.html)

### Java 21

```java
class Node {
    int value;
    Node next;
    Node(int value, Node next) { this.value = value; this.next = next; }
}
Node head = new Node(1, new Node(2, new Node(3, null)));
Node tail = head;
Node previous = null;
while (head != null) {
    Node following = head.next;
    head.next = previous;
    previous = head;
    head = following;
}
head = previous;
System.out.println(List.of(head.value, head.next.value, tail.value)); // [3, 2, 1]
```

### Python 3

```python
from dataclasses import dataclass

@dataclass(eq=False)
class Node:
    value: int
    next: "Node | None" = None

head = Node(1, Node(2, Node(3)))
tail = head
previous = None
while head is not None:
    following = head.next
    head.next = previous
    previous, head = head, following
head = previous
assert [head.value, head.next.value, tail.value] == [3, 2, 1]
assert tail.next is None
```

> **공식
> 문서** [JLS 21 §4 · 타입과 참조](https://docs.oracle.com/javase/specs/jls/se21/html/jls-4.html) · [Python · 데이터 모델](https://docs.python.org/3.15/reference/datamodel.html) · [LinkedList](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/LinkedList.html) · [Deque](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/Deque.html)
