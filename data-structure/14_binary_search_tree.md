# 이진 탐색 트리의 삽입과 탐색

## 1. 한 번 비교하면 어느 가지를 건너뛸 수 있을까

루트는 부모가 없는 노드이며 자식이 없는 노드를 잎이라고 부른다. 이진 탐색 트리에서는 한 노드를 기준으로 왼쪽 서브트리의 모든 키가 작고 오른쪽의 모든 키가 크다. 여기서는 중복 키를 무시한다. 그림에서 6을 찾을 때 8에서 왼쪽, 3에서 오른쪽으로 가면 된다. [Open Data Structures §6.2](https://opendatastructures.org/ods-java/6_2_BinarySearchTree_Unbala.html) · [Open Data Structures §6.1](https://opendatastructures.org/ods-java/6_1_BinaryTree_Basic_Binary.html)

![키 6을 찾는 경로는 8에서 왼쪽 3으로, 3에서 오른쪽 6으로 이어진다.](image/14_bst_search_path.png)

## 2. 빈 트리에서 시작해 첫 빈 자리에 붙이기

루트가 비어 있으면 새 노드가 루트가 된다. 그 뒤에는 현재 노드와 키를 비교해서 왼쪽 또는 오른쪽으로 진행한다. 삽입은 그 방향의 첫 빈 자리에 노드를 붙이고, 조회는 같은 자리에 도달하면 실패를 반환한다. 중복 삽입 뒤에도 노드 수가 그대로인지 확인한다. [Open Data Structures §6.2](https://opendatastructures.org/ods-java/6_2_BinarySearchTree_Unbala.html)

## 3. 항상 절반씩 줄어들까

탐색과 삽입의 비용은 지나온 경로의 길이로 결정된다. 높이 h를 간선 수로 세면 최대 h+1개의 노드를 비교한다. 높이가 로그 규모일 때는 O(log n)이지만 1, 2, 3, 4 순으로 넣으면 오른쪽으로만 이어져 마지막 키 탐색에 네 번 비교한다. 아래 코드는 반복문으로 경로만 따라간다. [Open Data Structures §6.2](https://opendatastructures.org/ods-java/6_2_BinarySearchTree_Unbala.html)

### Java 21

```java
class Demo {
    static class Node {
        int key;
        Node left, right;
        Node(int key) { this.key = key; }
    }
    static Node insert(Node root, int key) {
        if (root == null) return new Node(key);
        Node cur = root;
        while (cur.key != key) {
            if (key < cur.key) {
                if (cur.left == null) { cur.left = new Node(key); break; }
                cur = cur.left;
            } else {
                if (cur.right == null) { cur.right = new Node(key); break; }
                cur = cur.right;
            }
        }
        return root;
    }
    static boolean contains(Node cur, int key) {
        while (cur != null && cur.key != key)
            cur = key < cur.key ? cur.left : cur.right;
        return cur != null;
    }
    public static void main(String[] args) {
        Node root = null;
        for (int k : new int[]{8, 3, 10, 1, 6, 6}) root = insert(root, k);
        System.out.println(contains(root, 6) + " " + contains(root, 7)); // true false
    }
}
```

### Python 3

```python
class Node:
    def __init__(self, key):
        self.key, self.left, self.right = key, None, None

def insert(root, key):
    if root is None:
        return Node(key)
    cur = root
    while cur.key != key:
        if key < cur.key:
            if cur.left is None:
                cur.left = Node(key)
                break
            cur = cur.left
        else:
            if cur.right is None:
                cur.right = Node(key)
                break
            cur = cur.right
    return root

def contains(cur, key):
    while cur is not None and cur.key != key:
        cur = cur.left if key < cur.key else cur.right
    return cur is not None

root = None
for key in (8, 3, 10, 1, 6, 6):
    root = insert(root, key)
assert contains(root, 6) and not contains(root, 7)
```
