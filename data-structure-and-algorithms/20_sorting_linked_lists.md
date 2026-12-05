# 연결 리스트에서 버블·선택·삽입 정렬하기

## 1. 인덱스 대신 이웃과 이전 노드 기억하기

단일 연결 리스트의 버블 정렬은 현재 노드와 next를 비교하며 끝까지 걷는다. 교육용으로 값 교환이 허용되면 큰 값을 뒤로 보내기 쉽다. 선택 정렬도 뒤쪽을 한 번 훑어 최솟값 노드를 기억하고 현재 노드와 값을 교환할 수 있다. 매 비교마다 머리부터 인덱스를 다시 찾으면 배열에서의 비용 분석이 깨진다. [Runestone · 버블 정렬](https://runestone.academy/ns/books/published/pythonds3/SortSearch/TheBubbleSort.html) · [Runestone · 선택 정렬](https://runestone.academy/ns/books/published/pythonds3/SortSearch/TheSelectionSort.html) · [Insertion Sort List](https://leetcode.com/problems/insertion-sort-list/)

## 2. 노드 자체를 옮기는 삽입 정렬

값과 노드의 대응을 유지해야 한다면 다음 미처리 노드를 먼저 보관한 뒤 현재 노드를 정렬된 체인에 끼운다. 더미 머리에서 시작하면 맨 앞에 넣을 때도 같은 두 연결만 바꾼다. 같은 값의 기존 노드를 지나서 삽입하면 도착 순서를 보존한다. 최악 O(n²) 시간이고 새 출력 배열은 필요 없다. [Insertion Sort List](https://leetcode.com/problems/insertion-sort-list/) · [Runestone · 삽입 정렬](https://runestone.academy/ns/books/published/pythonds3/SortSearch/TheInsertionSort.html)

![2의 다음 노드 4를 먼저 보관하고 2를 정렬된 1과 3 사이에 끼운다.](image/20_linked_insertion.png)

## 3. 결과값과 노드 정체성 함께 검사하기

2A → 1 → 2B를 정렬하면 1 → 2A → 2B가 되어야 한다. 아래 예제는 값 출력 외에 같은 두 노드가 원래 순서대로 남았는지와 꼬리에서 연결이 끝나는지 검사한다. 다음 노드를 기억하지 않고 연결부터 바꾸는 실수도 이 검사에서 드러난다. [Insertion Sort List](https://leetcode.com/problems/insertion-sort-list/)

### Java 21

```java
class Demo {
    static class Node {
        int key;
        Node next;
        Node(int key) { this.key = key; }
    }
    static Node sort(Node head) {
        Node dummy = new Node(0);
        while (head != null) {
            Node current = head;
            head = head.next;
            Node prev = dummy;
            while (prev.next != null && prev.next.key <= current.key) prev = prev.next;
            current.next = prev.next;
            prev.next = current;
        }
        return dummy.next;
    }
    public static void main(String[] args) {
        Node a = new Node(2), one = new Node(1), b = new Node(2);
        a.next = one; one.next = b;
        Node head = sort(a);
        System.out.println(head == one && one.next == a && a.next == b && b.next == null);
    }
}
```

### Python 3

```python
class Node:
    def __init__(self, key):
        self.key, self.next = key, None

def sort(head):
    dummy = Node(0)
    while head is not None:
        current, head = head, head.next
        prev = dummy
        while prev.next is not None and prev.next.key <= current.key:
            prev = prev.next
        current.next = prev.next
        prev.next = current
    return dummy.next

a, one, b = Node(2), Node(1), Node(2)
a.next, one.next = one, b
head = sort(a)
assert head is one and one.next is a and a.next is b and b.next is None
```
