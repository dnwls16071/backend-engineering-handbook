# 이중 연결 리스트의 구현과 양방향 검증

## 1. next와 prev를 함께 유지하기

더미 노드 없는 설계에서 빈 리스트는 head와 tail이 모두 비어 있다. 비어 있지 않으면 `head.prev`와 `tail.next`가 비어 있고, `A.next == B`이면 `B.prev == A`여야
한다. 노드마다 참조 하나가 더 들지만 직전 노드를 바로 알 수 있다. Java `LinkedList`는 이중 연결 리스트다. Python `deque`가 제공하는 API로는 내부 노드의 prev·next를 직접
수정할 수
없다. [Open Data Structures §3.2 · DLList](https://opendatastructures.org/ods-java/3_2_DLList_Doubly_Linked_Li.html) · [LinkedList](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/LinkedList.html) · [Python · deque](https://docs.python.org/3.15/library/collections.html#collections.deque)

## 2. 양 끝 추가와 제거

뒤 추가(push)는 `new.prev = tail`과 `tail.next = new`를 설정한 뒤 tail을 옮긴다. 앞 추가(unshift)는 반대 방향이다. 뒤 제거(pop)는 `old.prev`를 새
tail로 정하고 `tail.next`를 비운다. 앞 제거(shift)는 새 head의 prev를 비운다. 빈 상태에서 첫 노드를 넣거나 마지막 하나를 뺄 때는 head와 tail을 함께 바꾼다. 네 연산 모두 O
(1)이다. [Open Data Structures §3.2 · DLList](https://opendatastructures.org/ods-java/3_2_DLList_Doubly_Linked_Li.html)

## 3. 가까운 끝에서 탐색하고 이웃을 연결하기

`get(i)`는 범위를 검사하고 head와 tail 중 가까운 쪽에서 출발한다. 이동 횟수는 `min(i, n−1−i)`이고 가운데 접근은 여전히 O(n)이다. `set(i,x)`는 찾은 노드 값만 바꾼다.
`insert`는 왼쪽 L과 오른쪽 R 사이에 새 노드 N의 prev·next를 설정하고 `L.next`, `R.prev`를 N으로 바꾼다. 반대로 `remove`는 L과 R을 직접 잇는다. 위치를 찾는 비용과 링크
수정 비용을 따로
센다. [Open Data Structures §3.2 · DLList](https://opendatastructures.org/ods-java/3_2_DLList_Doubly_Linked_Li.html) · [LinkedList](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/LinkedList.html)

![A와 C 사이의 B를 제거하면 A.next는 C이고 C.prev는 A여야 한다. B의 링크도 비워 분리한다.](image/05_doubly_linked_removal.png)

## 4. 정방향 출력만 맞는 오류 잡기

세 노드에서 가운데를 뺀 뒤 A에서 출발하면 C에, C에서 거꾸로 가면 A에 도달해야 한다. 리스트 전체를 시험할 때는 정방향 값의 역순이 역방향 순회 결과인지, 양쪽 방문 수가 모두 size인지 확인한다. 빈
상태 → 하나 → 둘 → 하나 → 빈 상태의 왕복도 양 끝 갱신 오류를 잘
드러낸다. [Open Data Structures §3.2 · DLList](https://opendatastructures.org/ods-java/3_2_DLList_Doubly_Linked_Li.html)

### Java 21

```java
class Node {
    final int value;
    Node prev, next;
    Node(int value) { this.value = value; }
}
var a = new Node(1); var b = new Node(2); var c = new Node(3);
a.next = b; b.prev = a; b.next = c; c.prev = b;
b.prev.next = b.next;
b.next.prev = b.prev;
b.prev = b.next = null;
System.out.println(a.next == c && c.prev == a); // true
```

### Python 3

```python
class Node:
    def __init__(self, value):
        self.value = value
        self.prev = self.next = None

a, b, c = Node(1), Node(2), Node(3)
a.next, b.prev, b.next, c.prev = b, a, c, b
b.prev.next = b.next
b.next.prev = b.prev
b.prev = b.next = None
assert a.next is c and c.prev is a
```
