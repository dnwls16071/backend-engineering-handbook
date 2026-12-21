# 이중 연결 리스트 문제 풀이

## 1. 양 끝 비교로 팰린드롬 판별하기

왼쪽은 head부터 next로, 오른쪽은 tail부터 prev로 움직인다. 크기가 n이면 n//2쌍만 비교하면 된다. `[1,2,2,1]`은 두 쌍이 모두 같고, `[1,2,3]`은 첫 쌍에서 실패한다. 빈 리스트와
한 노드는 비교할 쌍이 없으므로 참으로 정할 수 있다. O(n) 시간과 O(1)개의 순회 참조로
충분하다. [Palindrome Linked List](https://leetcode.com/problems/palindrome-linked-list/) · [Open Data Structures §3.2 · DLList](https://opendatastructures.org/ods-java/3_2_DLList_Doubly_Linked_Li.html)

![1·2·2·1의 양 끝에서 안쪽으로 이동해 1과 1, 2와 2를 비교한다.](image/06_palindrome_pairs.png)

## 2. 전체 반전과 안정 분할

전체를 뒤집으려면 각 노드의 옛 next를 저장하고 prev와 next를 맞바꾼 뒤 옛 next로 전진한다. 끝까지 처리한 다음 head와 tail을 교환한다. 분할할 때는 `< pivot`과 `≥ pivot` 두
체인의 꼬리에 차례로 붙인다. 매번 새 꼬리의 prev와 이전 꼬리의 next를 모두 갱신하고 마지막 접합부도 양쪽을 잇는다. 전체 반전과 안정 분할은 각 노드를 한 번씩
방문한다. [Open Data Structures §3.2 · DLList](https://opendatastructures.org/ods-java/3_2_DLList_Doubly_Linked_Li.html) · [Partition List](https://leetcode.com/problems/partition-list/)

## 3. 부분 반전과 두 노드씩 교환

`A ↔ B ↔ C ↔ D ↔ E`에서 B부터 D까지 뒤집으면 `A ↔ D ↔ C ↔ B ↔ E`다. 구간 내부의 prev·next를 바꾼 뒤 바깥 경계 A–D와 B–E도 각각 두 방향으로 잇는다. 인접 쌍만 바꿀
때도 `L ↔ A ↔ B ↔ R`에서 `L ↔ B ↔ A ↔ R`로 바꾼다. L이나 R이 없으면 각각 head나 tail을 갱신한다. 한 노드 구간과 홀수 길이의 마지막 노드는 그대로
둔다. [Reverse Linked List II](https://leetcode.com/problems/reverse-linked-list-ii/) · [Open Data Structures §3.2 · DLList](https://opendatastructures.org/ods-java/3_2_DLList_Doubly_Linked_Li.html) · [Swap Nodes in Pairs](https://leetcode.com/problems/swap-nodes-in-pairs/)

## 4. 양방향 순회 예제

Java는 `LinkedList`의 정방향·역방향 반복자를, Python은 `deque`의 `iter`와 `reversed`를 사용해 양 끝 비교를 표현할 수 있다. 아래 코드는 컨테이너의 데이터와 순서를 유지하며
절반의 쌍만
확인한다.

### Java 21

```java
var values = new LinkedList<>(List.of(1, 2, 2, 1));
var left = values.iterator();
var right = values.descendingIterator();
boolean palindrome = true;
for (int i = 0; i < values.size() / 2; i++) {
    if (!Objects.equals(left.next(), right.next())) {
        palindrome = false;
        break;
    }
}
System.out.println(palindrome); // true
```

### Python 3

```python
from collections import deque

def palindrome(values):
    left, right = iter(values), reversed(values)
    return all(next(left) == next(right) for _ in range(len(values) // 2))

assert palindrome(deque([1, 2, 2, 1]))
assert not palindrome(deque([1, 2, 3]))
```

> **공식
> 문서** [LinkedList](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/LinkedList.html) · [Python · deque](https://docs.python.org/3.15/library/collections.html#collections.deque)
