# 재귀로 이진 탐색 트리의 가지 다시 잇기

## 1. 호출이 반환하는 것은 서브트리의 새 루트

재귀 탐색은 빈 노드에서 실패, 키가 같으면 성공, 나머지는 한쪽 자식의 탐색 결과를 반환한다. 삽입은 빈자리에서 새 노드를 반환한다. 호출한 쪽에서 그 반환값을 left나 right에 대입해야 새 가지가 트리에 남는다. 최상위 호출도 같은 이유로 root를 갱신한다. [Open Data Structures §6.2](https://opendatastructures.org/ods-java/6_2_BinarySearchTree_Unbala.html) · [Open Data Structures §6.1](https://opendatastructures.org/ods-java/6_1_BinaryTree_Basic_Binary.html)

## 2. 삭제할 때 반환할 노드 고르기

대상이 없으면 빈 서브트리를 그대로 반환한다. 잎을 지우면 빈자리, 왼쪽 자식만 있으면 왼쪽 자식, 오른쪽 자식만 있으면 오른쪽 자식이 그 자리를 이어받는다. 양쪽 자식이 있으면 오른쪽 서브트리의 최솟값을 복사하고 그 값을 원래 자리에서 한 번 지운다. 후계자에게 오른쪽 자식이 있으면 그 자식도 이어 붙여야 한다. [Open Data Structures §6.2](https://opendatastructures.org/ods-java/6_2_BinarySearchTree_Unbala.html)

![8을 삭제하면 후계자 9가 루트를 대신하고 9의 오른쪽 자식 10은 12의 왼쪽으로 연결된다.](image/15_bst_successor.png)

## 3. 루트를 지우는 예제로 반환값 확인하기

아래 트리에서 8의 후계자는 9다. 삭제 후 새 루트는 9이고 12의 왼쪽에는 10이 남는다. 후계자의 옛 자리를 단순히 비워 버리면 이 10을 잃는다. 탐색·삽입·삭제는 모두 높이에 비례하는 경로를 걷고, 재귀 구현은 경로 길이만큼 호출 공간을 쓴다. [Open Data Structures §6.2](https://opendatastructures.org/ods-java/6_2_BinarySearchTree_Unbala.html) · [Open Data Structures §6.1](https://opendatastructures.org/ods-java/6_1_BinaryTree_Basic_Binary.html)

### Java 21

```java
class Demo {
    static class Node {
        int key;
        Node left, right;
        Node(int key) { this.key = key; }
    }
    static Node put(Node n, int k) {
        if (n == null) return new Node(k);
        if (k < n.key) n.left = put(n.left, k);
        if (k > n.key) n.right = put(n.right, k);
        return n;
    }
    static Node remove(Node n, int k) {
        if (n == null) return null;
        if (k < n.key) n.left = remove(n.left, k);
        else if (k > n.key) n.right = remove(n.right, k);
        else {
            if (n.left == null) return n.right;
            if (n.right == null) return n.left;
            Node next = n.right;
            while (next.left != null) next = next.left;
            n.key = next.key;
            n.right = remove(n.right, next.key);
        }
        return n;
    }
    public static void main(String[] args) {
        Node root = null;
        for (int k : new int[]{8, 3, 12, 9, 10}) root = put(root, k);
        root = remove(root, 8);
        System.out.println(root.key + " " + root.right.left.key); // 9 10
    }
}
```

### Python 3

```python
class Node:
    def __init__(self, key):
        self.key, self.left, self.right = key, None, None

def put(n, k):
    if n is None:
        return Node(k)
    if k < n.key:
        n.left = put(n.left, k)
    elif k > n.key:
        n.right = put(n.right, k)
    return n

def remove(n, k):
    if n is None:
        return None
    if k < n.key:
        n.left = remove(n.left, k)
    elif k > n.key:
        n.right = remove(n.right, k)
    else:
        if n.left is None:
            return n.right
        if n.right is None:
            return n.left
        successor = n.right
        while successor.left is not None:
            successor = successor.left
        n.key = successor.key
        n.right = remove(n.right, successor.key)
    return n

root = None
for key in (8, 3, 12, 9, 10):
    root = put(root, key)
root = remove(root, 8)
assert (root.key, root.right.left.key) == (9, 10)
```
