# Big O로 연산 횟수와 입력 증가율 비교하기

## 1. 경우를 정한 뒤 상한과 하한 읽기

분석의 출발점은 입력 크기 n과 셀 연산이다. 선형 탐색의 값 비교 횟수는 첫 칸에서 찾으면 1, 맨 끝에서 찾거나 없으면 n이다. 찾을 값이 존재하고 위치가 균등할 때의 평균은 (n+1)/2다. 최선·평균·최악은 어떤 입력을 세느냐의 구분이다. O는 점근적 상한, Ω는 하한, Θ는 두 경계가 같은 차수임을 뜻한다. 예컨대 최악 비교 횟수 n은 Θ(n)이면서 O(n²)이기도 하다. [Open Data Structures §1.3 · 점근 표기](https://opendatastructures.org/ods-java/1_3_Mathematical_Background.html)

## 2. 반복문은 모양보다 실제 횟수로 판단하기

배열 원소 하나를 인덱스로 읽으면 Θ(1), 전부 한 번 읽으면 Θ(n)이다. n번씩 두 번 연달아 읽으면 2n이라 Θ(n), 각 원소마다 전체를 읽으면 n²이라 Θ(n²)이다. 입력이 서로 다른 길이 a와 b라면 각각 순회할 때는 Θ(a+b), 가능한 모든 쌍을 방문할 때는 Θ(ab)다. n²+3n+2에서 n²만 남기는 것도 충분히 큰 n에서 상수 배의 n²가 전체를 위아래로 감싸기 때문이다. [Open Data Structures §1.3 · 점근 표기](https://opendatastructures.org/ods-java/1_3_Mathematical_Background.html) · [ArrayList](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/ArrayList.html)

## 3. 크기를 두 배로 늘려 차이 보기

정렬된 배열의 이진 탐색은 후보 구간을 매번 절반으로 줄여 최악 Θ(log n)번 비교한다. 예를 들어 n을 16에서 32로 늘리면 `log₂ n`은 4에서 5, n은 16에서 32, n²은 256에서 1024가 된다. 이 수들은 증가율 비교용이다. 실제 실행 시간에는 원소 비교 비용과 메모리 접근 비용도 포함된다. [Python · bisect](https://docs.python.org/3.15/library/bisect.html) · [Open Data Structures §1.3 · 점근 표기](https://opendatastructures.org/ods-java/1_3_Mathematical_Background.html)

![입력 크기가 16에서 32로 늘 때 log₂ n, n, n²의 변화를 비교한다.](image/02_growth_rates.png)

## 4. 배열의 어느 위치를 바꾸는가

길이 n인 동적 배열에서 인덱스 i에 삽입하면 원래 뒤에 있던 n−i개를 옮긴다. 삭제 때는 n−i−1개다. 끝 추가는 공간이 있으면 상수 시간이지만 확장하는 한 번은 기존 원소를 복사할 수 있다. 여러 번의 끝 추가를 합치면 상각 O(1)이다. 아래 예제는 `[10, 20, 30, 40]`의 1번 위치에 하나를 넣을 때 뒤로 밀리는 원소 수를 센다. [Open Data Structures §2.1 · ArrayStack](https://opendatastructures.org/ods-java/2_1_ArrayStack_Fast_Stack_O.html) · [ArrayList](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/ArrayList.html) · [Python · 자료구조](https://docs.python.org/3.15/tutorial/datastructures.html)

### Java 21

```java
var values = new ArrayList<>(List.of(10, 20, 30, 40));
int index = 1;
int shifted = values.size() - index;
values.add(index, 15);
System.out.println(shifted + " " + values); // 3 [10, 15, 20, 30, 40]
```

### Python 3

```python
values = [10, 20, 30, 40]
index = 1
shifted = len(values) - index
values.insert(index, 15)
assert (shifted, values) == (3, [10, 15, 20, 30, 40])
```
