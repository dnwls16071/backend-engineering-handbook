# 단일 연결 리스트 문제 풀이

## 1. 가운데, 순환, 끝에서 k번째

가운데를 찾을 때 `slow`는 한 칸, `fast`는 두 칸씩 움직인다. 둘 다 head에서 시작해 fast가 두 칸 진행할 수 있는 동안 전진하면 `[A,B,C,D]`의 결과는 두 가운데 중 뒤쪽 C다. 순환
검사는 같은 속도 차이를 쓰되 이동한 뒤 두 참조가 같은 노드인지 본다. 값이 같은 서로 다른 노드와 구분하려면 Java는 `==`, Python은 `is`를
쓴다. [Middle of the Linked List](https://leetcode.com/problems/middle-of-the-linked-list/) · [Linked List Cycle](https://leetcode.com/problems/linked-list-cycle/)

![네 노드에서 slow는 한 칸씩, fast는 두 칸씩 움직여 slow가 두 번째 가운데 C에 멈춘다.](image/04_middle_pointers.png)

끝에서 k번째를 1부터 셀 때는 선행 포인터를 k칸 먼저 보낸다. 그 전에 리스트가 끝나면 k가 너무 크다. 이후 두 포인터를 한 칸씩 움직이면 선행 포인터가 끝난 순간 후행 포인터가 답이다. `[A,B,C,D]`
에서 k=1이면 D, k=4이면 A다. 이 문제는 순환 없는 리스트와 양의 k를 전제로
한다. [Remove Nth Node From End of List](https://leetcode.com/problems/remove-nth-node-from-end-of-list/)

## 2. 첫 등장 보존과 비트 누적

`[3,1,3,2,1]`에서 첫 등장만 남기려면 `seen`과 직전 보존 노드를 유지한다. 이미 본 값이면 이전 노드의 next를 현재의 다음으로 잇고, 새 값이면 보존 노드를 전진시킨다. 결과는 `[3,1,2]`
다. 해시가 고르게 분산되면 기대 O(n) 시간, 서로 다른 값 수만큼 공간이 든다. 리스트 객체에 tail·size가 있으면 최종 보존 노드와 개수도
반영한다. [Open Data Structures §3.1 · SLList](https://opendatastructures.org/ods-java/3_1_SLList_Singly_Linked_Li.html)

노드가 비트 1 → 0 → 1을 담고 있으면 왼쪽부터 `result = 2 * result + bit`로 누적한다. 값은 차례로 1, 2, 5가 된다. Java `int`·`long`은 범위가 정해져 있어 긴
입력이면 `BigInteger`를 고려한다. Python `int`는 자릿수가 늘어나므로 매우 큰 수의 산술 비용까지 분석할 때는 비트 길이도 입력에
포함한다. [Convert Binary Number in a Linked List](https://leetcode.com/problems/convert-binary-number-in-a-linked-list-to-integer/)

## 3. 순서를 보존하는 분할과 부분 뒤집기

기준 3으로 `[3,1,4,2,3]`을 나누면 `[1,2 | 3,4,3]`이 되어야 한다. 현재 노드의 다음을 먼저 보관하고 노드를 떼어 `< 3` 또는 `≥ 3` 체인의 꼬리에 붙인다. 마지막에 두 체인을 잇는다.
두 그룹 내부의 기존 순서를 지키며 한쪽 그룹이 비어 있는 경우도 처리한다. [Partition List](https://leetcode.com/problems/partition-list/)

구간 `[left,right]`를 1부터 양 끝 포함으로 정하자. `[1,2,3,4,5]`의 `[2,4]`는 `[1,4,3,2,5]`다. 구간 직전 노드와 다음 구간의 첫 노드를 기억하고 내부만 뒤집은 뒤 새 양
끝을 연결한다. 인접 교환에서는 `prev → A → B → rest`를 `prev → B → A → rest`로 바꾸고 prev를 A로 옮긴다. 머리 앞 더미 노드를 두면 첫 쌍과 내부 쌍의 코드가 같아지며 마지막
홀수 노드는 그대로
남는다. [Reverse Linked List II](https://leetcode.com/problems/reverse-linked-list-ii/) · [Swap Nodes in Pairs](https://leetcode.com/problems/swap-nodes-in-pairs/)

## 4. 같은 값과 같은 노드를 구별하는 예

서로 다른 두 노드에 같은 값이 있어도 순환은 없다. 아래 예제는 처음에는 선형인 두 노드를 잇고, 꼬리의 next를 머리로 돌린 뒤에만 순환으로 판정하는지 검사한다. 저장 공간은 포인터 두 개로 O(1)
이다. [Linked List Cycle](https://leetcode.com/problems/linked-list-cycle/)

### Java 21

```java
class Node { int value = 7; Node next; }
class Check {
    boolean hasCycle(Node head) {
        Node slow = head, fast = head;
        while (fast != null && fast.next != null) {
            slow = slow.next;
            fast = fast.next.next;
            if (slow == fast) return true;
        }
        return false;
    }
}
var a = new Node(); var b = new Node(); a.next = b;
var check = new Check();
System.out.println(check.hasCycle(a)); // false
b.next = a;
System.out.println(check.hasCycle(a)); // true
```

### Python 3

```python
class Node:
    def __init__(self):
        self.value = 7
        self.next = None

def has_cycle(head):
    slow = fast = head
    while fast is not None and fast.next is not None:
        slow, fast = slow.next, fast.next.next
        if slow is fast:
            return True
    return False

a, b = Node(), Node()
a.next = b
assert not has_cycle(a)
b.next = a
assert has_cycle(a)
```

> **공식
> 문서** [HashSet](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/HashSet.html) · [Python · set and frozenset](https://docs.python.org/3.15/library/stdtypes.html#set-types-set-frozenset) · [Java 21 · BigInteger](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/math/BigInteger.html) · [Python · 내장 자료형](https://docs.python.org/3.15/library/stdtypes.html)
