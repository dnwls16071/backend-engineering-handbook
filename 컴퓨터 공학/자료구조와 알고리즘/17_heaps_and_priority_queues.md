# 최대 힙과 우선순위 큐

## 1. 배열에서 부모와 자식 찾기

최대 힙은 부모의 값이 각 자식 이상인 완전 이진 트리다. 마지막 층을 왼쪽부터 채우므로 배열의 0번이 루트, i번의 자식은 2i+1과 2i+2, 루트가 아닌 노드의 부모는 ⌊(i−1)/2⌋다. 형제끼리는 어느 쪽이
더 커도 된다. 배열 전체를 순회한 순서와 우선순위대로 꺼낸 순서는 다를 수
있다. [Open Data Structures §10.1](https://opendatastructures.org/ods-java/10_1_BinaryHeap_Implicit_Bi.html)

## 2. 삽입은 위로, 삭제는 아래로

빈 칸을 만들지 않도록 새 값은 맨 끝에 붙이고 부모보다 큰 동안 올린다. 최댓값을 꺼낼 때는 마지막 값을 루트로 옮긴 뒤 더 큰 자식과 비교해 내린다. 작은 자식을 선택하면 다른 자식이 부모보다 커질 수 있다.
원소 하나를 꺼냈다면 복구할 루트가
없다. [Open Data Structures §10.1](https://opendatastructures.org/ods-java/10_1_BinaryHeap_Implicit_Bi.html)

![7을 삽입하면 부모 4와 교환하고 9를 꺼내면 루트로 옮긴 4가 큰 자식 7과 교환한다.](image/17_heap_repair.png)

## 3. 두 언어에서 큰 값부터 꺼내기

힙의 루트 조회는 O(1), 위나 아래로 순서를 복구할 때 비교 횟수는 O(log n)이다. Java PriorityQueue는 비교자 순서의 첫 원소를 꺼내므로 역순 비교자를 준다. Python 3.14부터
제공하는 heapq의 최대 힙 함수는 큰 값을 그대로 넣고 꺼낼 수 있다. 아래 코드는 9, 7 순으로
꺼낸다. [Open Data Structures §10.1](https://opendatastructures.org/ods-java/10_1_BinaryHeap_Implicit_Bi.html)

### Java 21

```java
import java.util.*;

class Demo {
    static void main(String[] args) {
        var queue = new PriorityQueue<Integer>(Comparator.reverseOrder());
        for (int key : new int[]{9, 4, 6, 2, 7}) queue.offer(key);
        System.out.println(queue.remove() + " " + queue.remove()); // 9 7
    }
}
```

### Python 3

```python
from heapq import heappush_max, heappop_max

heap = []
for key in (9, 4, 6, 2, 7):
    heappush_max(heap, key)
assert (heappop_max(heap), heappop_max(heap)) == (9, 7)
```

> **공식
> 문서** [Java 21 · PriorityQueue](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/PriorityQueue.html) · [Python 3.15 · heapq](https://docs.python.org/3.15/library/heapq.html)
