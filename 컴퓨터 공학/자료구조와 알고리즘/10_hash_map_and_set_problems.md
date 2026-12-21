# 해시 맵과 집합 문제 풀이

## 1. 존재, 횟수, 첫 등장 순서 중 무엇이 필요한가

두 목록에 공통 원소가 있는지만 확인할 때는 작은 쪽을 집합으로 만들고 다른 쪽을 순회해 첫 일치에서 멈춘다. 길이가 a, b이고 키 처리가 상수 비용이면 기대 시간 O(a+b), 추가 공간 O(min(a,b))다.
첫 등장 순서를 지키며 중복을 없애려면 Java는 `LinkedHashSet`, Python은 `list(dict.fromkeys(values))`를 쓸 수 있다. Python `set` 자체에는 삽입 순서 계약이
없다. [LinkedHashSet](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/LinkedHashSet.html) · [HashSet](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/HashSet.html) · [Python · 내장 자료형](https://docs.python.org/3.15/library/stdtypes.html)

중복 값만 한 번씩 뽑으려면 빈도 맵에서 횟수가 2 이상인 키를 고른다. 첫 번째 고유 문자는 빈도를 다 센 뒤 **원래 문자열 순서로** 처음 횟수 1인 문자를 찾는다. 반면 반복 문자의 존재만 필요하면 왼쪽부터
`seen`에 넣다가 이미 있던 문자를 만난 즉시 끝낸다. Java `Set`과 Python `set`은 동등한 값을 중복 보관하지 않으므로, 사용자 정의 키의 동등성과 해시 기준도 일치시켜야
한다. [HashSet](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/HashSet.html) · [Python · 데이터 모델](https://docs.python.org/3.15/reference/datamodel.html) · [Java 21 · Object](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/lang/Object.html)

## 2. 여러 입력을 같은 키로 묶기

애너그램은 문자 단위를 정한 뒤 정렬한 결과를 그룹 키로 삼을 수 있다. 소문자 영문 입력에서 `eat`, `tea`, `ate`는 모두 `aet`다. Java는 `computeIfAbsent`로 목록을 만들고
Python은 `setdefault(key, [])` 또는 `defaultdict(list)`를 쓴다. 길이 L인 단어 하나의 정렬 키를 만드는 비용은 비교 정렬 기준 O(L log L)이며, 해시 테이블 조회만
세면 이 비용을
놓친다. [Group Anagrams](https://leetcode.com/problems/group-anagrams/) · [Map](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/Map.html) · [Python · 내장 자료형](https://docs.python.org/3.15/library/stdtypes.html)

![eat, tea, ate의 정렬 키가 모두 aet라서 같은 그룹에 저장된다.](image/10_anagram_groups.png)

## 3. 두 수의 합과 두 목록의 모든 쌍

한 배열에서 서로 다른 두 인덱스의 합을 찾을 때는 현재 값 x를 저장하기 **전에** `target−x`가 이전 인덱스 맵에 있는지 확인한다. `[3,3]`, 목표 6에서 두 위치가 짝을 이루며 `[3]`은 자기
자신과 짝지어지지 않는다. 두 목록에서 모든 **값 쌍**을 구한다면 B를 집합으로 만들고 A의 서로 다른 x마다 보수 존재를 확인한다. 모든 **인덱스 쌍**을 요구한다면 B의 값마다 인덱스 목록을 저장해야 하고
결과 k개를 내보내는 데만 Ω(k)가
든다. [Two Sum](https://leetcode.com/problems/two-sum/) · [HashMap](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/HashMap.html) · [Python · 내장 자료형](https://docs.python.org/3.15/library/stdtypes.html)

## 4. 누적합으로 연속 구간 찾기

구간 `[i,j)`의 합은 `prefix[j]−prefix[i]`다. 목표가 t라면 현재 누적합에서 t를 뺀 값이 전에 있었는지 찾는다. 입력 `[3,-2,4]`, 목표 2에서는 전체 진행 중 합 2인
`[-2,4]`를 찾는다. 한 구간의 위치가 필요하면 누적합의 인덱스를, 전체 개수가 필요하면 등장 횟수를 저장한다. 빈 접두사의 누적합 0을 먼저 넣어 인덱스 0부터 시작하는 답도
센다. [Subarray Sum Equals K](https://leetcode.com/problems/subarray-sum-equals-k/)

### Java 21

```java
int[] values = {1, -1, 1};
long target = 1, prefix = 0, count = 0;
var seen = new HashMap<Long, Long>();
seen.put(0L, 1L);
for (int x : values) {
    prefix += x;
    count += seen.getOrDefault(prefix - target, 0L);
    seen.merge(prefix, 1L, Long::sum);
}
System.out.println(count); // 3
```

### Python 3

```python
values, target = [1, -1, 1], 1
seen = {0: 1}
prefix = count = 0
for x in values:
    prefix += x
    count += seen.get(prefix - target, 0)
    seen[prefix] = seen.get(prefix, 0) + 1
assert count == 3
```

## 5. 연속 정수 구간은 시작점에서만 늘리기

입력 `[100,4,200,1,3,2,2]`를 집합으로 만들면 가장 긴 구간은 1부터 4까지다. 집합의 각 x에 대해 `x−1`이 없을 때만 오른쪽으로 뻗는다. 그래서 각 연속 구간을 한 번만 확장하며 기대 시간 O
(n), 공간 O(n)이다. Java `int` 경계에서 최솟값과 최댓값이 이웃처럼 이어지지 않게 하려면 먼저 `long`으로 넓혀
저장·비교한다. [Longest Consecutive Sequence](https://leetcode.com/problems/longest-consecutive-sequence/) · [HashSet](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/HashSet.html) · [Python · 내장 자료형](https://docs.python.org/3.15/library/stdtypes.html)
