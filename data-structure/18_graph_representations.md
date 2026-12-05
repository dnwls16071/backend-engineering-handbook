# 그래프의 두 표현과 무방향 간선 갱신

## 1. 같은 연결을 두 방식으로 적기

정점 A, B, C에 간선 A–B와 B–C가 있는 무방향 그래프를 보자. 행렬에서는 칸 [A,B]와 [B,A]가 함께 1이고, 인접 목록에서는 A의 이웃에 B가, B의 이웃에 A가 들어간다. 방향 그래프라면 출발점에서 도착점으로 가는 방향만 기록한다. [Open Data Structures §12.1](https://opendatastructures.org/ods-java/12_1_AdjacencyMatrix_Repres.html) · [Open Data Structures §12.2](https://opendatastructures.org/ods-java/12_2_AdjacencyLists_Graph_a.html)

![A–B–C의 두 간선을 대칭 행렬과 양방향 이웃 목록으로 표현한다.](image/18_graph_encodings.png)

## 2. 정점 수와 간선 수로 비용 비교하기

정점 V개인 행렬에는 V²개의 칸이 필요하고 두 정점의 연결 여부를 O(1)에 읽는다. 한 정점의 이웃을 전부 찾으려면 한 행을 훑는다. 인접 목록은 O(V+E) 공간에 간선 E개를 담는다. 선형 목록으로 특정 이웃을 찾으면 해당 정점의 차수만큼 비교할 수 있다. 예제는 이웃을 집합으로 저장해 같은 간선을 두 번 등록해도 하나만 남긴다. [Open Data Structures §12.2](https://opendatastructures.org/ods-java/12_2_AdjacencyLists_Graph_a.html) · [Open Data Structures §12.1](https://opendatastructures.org/ods-java/12_1_AdjacencyMatrix_Repres.html)

## 3. 정점을 지운 뒤 반대편에서 확인하기

먼저 모든 정점의 빈 이웃 집합을 만든다. 간선 추가와 삭제는 양쪽 집합에 같은 변경을 적용한다. B를 지울 때는 B의 이웃들이 가진 B 참조를 먼저 제거한다. A나 C의 집합에 B가 남아 있으면 정점 삭제가 덜 끝난 것이다. 예제의 입력은 자기 루프가 없는 무방향 그래프다. [Open Data Structures §12.2](https://opendatastructures.org/ods-java/12_2_AdjacencyLists_Graph_a.html)

### Java 21

```java
import java.util.*;

class Demo {
    public static void main(String[] args) {
        var graph = new HashMap<String, Set<String>>();
        for (var v : List.of("A", "B", "C")) graph.put(v, new HashSet<>());
        for (var v : List.of("A", "C")) {
            graph.get(v).add("B");
            graph.get("B").add(v);
        }
        graph.get("C").remove("B");
        graph.get("B").remove("C");
        for (var v : graph.get("B")) graph.get(v).remove("B");
        graph.remove("B");
        System.out.println(graph.equals(Map.of("A", Set.of(), "C", Set.of()))); // true
    }
}
```

### Python 3

```python
graph = {v: set() for v in "ABC"}
for v in ("A", "C"):
    graph[v].add("B")
    graph["B"].add(v)

graph["C"].remove("B")
graph["B"].remove("C")
for v in graph["B"]:
    graph[v].remove("B")
del graph["B"]
assert graph == {"A": set(), "C": set()}
```
