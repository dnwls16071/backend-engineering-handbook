# 비선형 자료구조의 학습 지도

## 1. 한 항목의 다음 후보가 여러 개라면

주문 대기열에서는 맨 앞 주문을 꺼낸 뒤 볼 위치가 정해져 있다. 폴더에서는 한 디렉터리에 하위 디렉터리가 여럿일 수 있다. 루트에서 각 폴더로 가는 경로가 하나면 트리로 그릴 수 있다. 서로 다른 두 경로가 같은 폴더로 합쳐지거나 링크를 따라 제자리로 돌아올 수 있다면 그래프로 모델링하고 이미 본 정점을 어떻게 처리할지 정한다. [Open Data Structures §6.1](https://opendatastructures.org/ods-java/6_1_BinaryTree_Basic_Binary.html) · [Open Data Structures §12.2](https://opendatastructures.org/ods-java/12_2_AdjacencyLists_Graph_a.html)

## 2. 어떤 질문을 풀고 있는가

특정 키를 찾으려면 이진 탐색 트리의 대소 관계가 다음 가지를 정해 준다. 가장 급한 일만 꺼내려면 힙의 루트면 충분하다. 모든 경로의 연결 관계가 궁금하다면 그래프의 이웃을 따라간다. 입력을 둘로 나누어 푸는 정렬까지 익히고 나면, 동적 계획법에서는 서로 다른 호출이 같은 부분 문제를 다시 계산하는지 살펴본다. [Open Data Structures §6.2](https://opendatastructures.org/ods-java/6_2_BinarySearchTree_Unbala.html) · [Open Data Structures §10.1](https://opendatastructures.org/ods-java/10_1_BinaryHeap_Implicit_Bi.html) · [Open Data Structures §12.2](https://opendatastructures.org/ods-java/12_2_AdjacencyLists_Graph_a.html) · [Open Data Structures §11.1](https://opendatastructures.org/ods-java/11_1_Comparison_Based_Sorti.html) · [MIT 6.006 · 동적 계획법과 피보나치](https://ocw.mit.edu/courses/6-006-introduction-to-algorithms-fall-2011/resources/lecture-19-dynamic-programming-i-fibonacci-shortest-paths/)

## 3. 폴더 예제로 재귀의 결과 읽기

아래 두 예제에서 루트 A의 자식은 B와 C이고 B의 자식은 D다. 각 호출은 자기 자신 한 개와 자식들이 돌려준 개수의 합을 반환한다. D와 C가 각각 1, B가 2를 반환하므로 전체는 4다. 입력은 자식 목록이 모두 주어진 유한 트리라고 가정한다. [Open Data Structures §6.1](https://opendatastructures.org/ods-java/6_1_BinaryTree_Basic_Binary.html)

![D와 C가 각각 1을 반환하고 B의 부분합 2가 루트 A로 올라가 총 4개가 된다.](image/12_subtree_counts.png)

### Java 21

```java
import java.util.*;

class Demo {
    static int size(String node, Map<String, List<String>> children) {
        int total = 1;
        for (String child : children.get(node)) total += size(child, children);
        return total;
    }

    public static void main(String[] args) {
        Map<String, List<String>> tree = Map.of(
            "A", List.of("B", "C"), "B", List.of("D"), "C", List.of(), "D", List.of());
        System.out.println(size("A", tree)); // 4
    }
}
```

### Python 3

```python
def size(node, children):
    return 1 + sum(size(child, children) for child in children[node])

tree = {"A": ["B", "C"], "B": ["D"], "C": [], "D": []}
assert size("A", tree) == 4
```
