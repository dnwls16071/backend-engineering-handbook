# 같은 트리를 BFS와 DFS로 읽기

## 1. 너비 우선은 다음 층을 큐에 모은다

8을 먼저 큐에 넣는다. 앞에서 하나를 꺼내 기록하고 왼쪽, 오른쪽 자식을 뒤에 넣는다. 그림에서 3을 처리한 직후 큐에는 10, 1, 6이 남는다. 다음에 10을 꺼내므로 같은 층을 먼저 끝낸다. 노드 n개를 한 번씩 처리하며 큐 공간은 최대 층 너비에 비례한다. [Open Data Structures §6.1](https://opendatastructures.org/ods-java/6_1_BinaryTree_Basic_Binary.html)

## 2. 깊이 우선은 현재 값을 기록할 위치로 나뉜다

전위는 현재 노드를 먼저 기록해 서브트리의 시작을 보여 준다. 중위는 왼쪽과 오른쪽 호출 사이에 기록한다. 탐색 트리 규칙을 지킨 그림에서는 키가 오름차순이 된다. 후위는 두 자식을 모두 마친 뒤 기록하므로 자식의 결과를 합칠 때 어울린다. 재귀 호출 공간은 트리 높이에 비례한다. [Runestone · 트리 순회](https://runestone.academy/ns/books/published/pythonds3/Trees/TreeTraversals.html) · [Open Data Structures §6.1](https://opendatastructures.org/ods-java/6_1_BinaryTree_Basic_Binary.html)

![8, 3, 10, 1, 6으로 이루어진 같은 트리에서 BFS·전위·중위·후위의 방문 순서를 비교한다.](image/16_traversal_orders.png)

## 3. 방문 시점 검증하기

예제에서는 각 키가 유일해 키로 자식 목록을 찾을 수 있다. DFS 호출 하나에서 세 방문 시점을 따로 기록하면 어떤 순회가 바뀌었는지 확인하기 쉽다. BFS에서 가장 최근에 넣은 노드를 먼저 꺼내거나, DFS에서 자식의 호출 순서를 뒤집어 위 네 줄과 대조해 본다. [Runestone · 트리 순회](https://runestone.academy/ns/books/published/pythonds3/Trees/TreeTraversals.html) · [Open Data Structures §6.1](https://opendatastructures.org/ods-java/6_1_BinaryTree_Basic_Binary.html)

### Java 21

```java
import java.util.*;

class Demo {
    static final Map<Integer, List<Integer>> children = Map.of(
        8, List.of(3, 10), 3, List.of(1, 6), 1, List.of(), 6, List.of(), 10, List.of());
    static void dfs(int key, List<Integer> pre, List<Integer> mid, List<Integer> post) {
        var pair = children.get(key);
        pre.add(key);
        if (!pair.isEmpty()) dfs(pair.get(0), pre, mid, post);
        mid.add(key);
        if (pair.size() == 2) dfs(pair.get(1), pre, mid, post);
        post.add(key);
    }
    public static void main(String[] args) {
        var queue = new ArrayDeque<>(List.of(8));
        var bfs = new ArrayList<Integer>();
        while (!queue.isEmpty()) {
            int key = queue.removeFirst();
            bfs.add(key);
            queue.addAll(children.get(key));
        }
        List<Integer> pre = new ArrayList<>(), mid = new ArrayList<>(), post = new ArrayList<>();
        dfs(8, pre, mid, post);
        for (var order : List.of(bfs, pre, mid, post)) System.out.println(order);
    }
}
```

### Python 3

```python
from collections import deque

children = {8: (3, 10), 3: (1, 6), 1: (), 6: (), 10: ()}
queue, bfs = deque([8]), []
while queue:
    key = queue.popleft()
    bfs.append(key)
    queue.extend(children[key])

pre, mid, post = [], [], []
def dfs(key):
    pair = children[key]
    pre.append(key)
    if pair:
        dfs(pair[0])
    mid.append(key)
    if len(pair) == 2:
        dfs(pair[1])
    post.append(key)

dfs(8)
assert bfs == [8, 3, 10, 1, 6] and pre == [8, 3, 1, 6, 10]
assert mid == [1, 3, 6, 8, 10] and post == [1, 6, 3, 10, 8]
```
