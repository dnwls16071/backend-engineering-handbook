# 배열 문제 풀이와 제자리 갱신

## 1. 읽기 위치와 쓰기 위치 나누기

특정 값 2를 빼려면 배열을 읽는 동안 남길 값만 쓰기 위치 w에 넣고 w를 증가시킨다. `[2,1,2,3]`의 결과는 길이 2와 유효 접두사 `[1,3]`이다. 뒤에 남은 값은 결과에 포함하지 않는다. 정렬 배열
중복 제거도 같은 구조다. 첫 값이거나 마지막으로 쓴 값과 다를 때만 쓴다. 비정렬 배열의 떨어진 중복까지 없애려면 다른 기준이
필요하다. [Remove Element](https://leetcode.com/problems/remove-element/) · [Remove Duplicates from Sorted Array](https://leetcode.com/problems/remove-duplicates-from-sorted-array/)

## 2. 한 번 순회해 최솟값·최댓값·가장 긴 항목 찾기

최솟값과 최댓값을 첫 원소로 초기화하고 나머지 각 원소로 양쪽을 갱신한다. 0으로 시작하면 모두 음수이거나 모두 양수일 때 목록에 없는 답이 나올 수 있다. 가장 긴 문자열도 현재 답보다 길 때만 바꾸면 동률에서 첫
항목을 보존한다. 빈 입력의 반환값이나 예외를 먼저 정한다. Java `String.length()`는 UTF-16 코드 유닛, Python `len(str)`는 코드 포인트 수이므로 같은 기준이 필요하면
Java에서 `codePointCount`를
쓴다.

## 3. 미래의 매도가에 과거의 최저가 대응시키기

주식을 한 번 사서 더 나중에 한 번 파는 문제에서, 오늘 가격으로 가능한 이익은 `오늘 가격 − 어제까지의 최저가`다. 최선의 이익을 갱신한 뒤 최저가에 오늘 가격을 반영한다. `[7,1,5,3,6,4]`는 1에
사서 6에 팔아 5, 하락만 하면 거래를 생략해 0이다. 각 원소를 한 번 보고 두 값만
유지한다. [Best Time to Buy and Sell Stock](https://leetcode.com/problems/best-time-to-buy-and-sell-stock/)

## 4. 오른쪽 회전을 세 번의 뒤집기로 구현하기

길이 n이 0이면 먼저 끝낸다. 오른쪽 회전 수를 `r = k mod n`으로 줄이고 전체를 뒤집은 뒤 앞 r개, 뒤 n−r개를 각각 뒤집는다. `[1,2,3,4,5]`를 두 칸 돌리면
`[5,4,3,2,1] → [4,5,3,2,1] → [4,5,1,2,3]`이다. 각 구간의 양 끝을 교환해 안으로 좁히면 O(n) 시간, O(1) 추가 공간이다. Python 슬라이스 복사를 쓰면 같은 공간 분석이
적용되지
않는다. [Rotate Array](https://leetcode.com/problems/rotate-array/)

![다섯 원소를 전체, 앞 두 칸, 뒤 세 칸 순으로 뒤집어 오른쪽으로 두 칸 회전한다.](image/11_array_rotation.png)

## 5. 카데인 알고리즘으로 최대 연속 구간합 구하기

i에서 끝나는 최선의 구간은 현재 값 하나로 새로 시작하거나, 직전 위치에서 끝나는 최선의 구간에 현재 값을 붙인 경우다. `ending`은 그 둘의 최댓값이고 `best`는 지금까지의 전체 최댓값이다. 비어 있지
않은 구간을 요구하면 둘 다 첫 원소로 초기화한다. 그래야 `[-4,-2,-7]`에서도 답이 −2다. 아래 예의 답은 `[4,-1,2,1]`의 합
6이다. [Maximum Subarray](https://leetcode.com/problems/maximum-subarray/)

### Java 21

```java
int[] a = {-2, 1, -3, 4, -1, 2, 1, -5, 4};
long ending = a[0], best = a[0];
for (int i = 1; i < a.length; i++) {
    ending = Math.max(a[i], ending + a[i]);
    best = Math.max(best, ending);
}
System.out.println(best); // 6
```

### Python 3

```python
def max_subarray(values):
    if not values:
        raise ValueError("원소가 하나 이상 필요합니다")
    ending = best = values[0]
    for i in range(1, len(values)):
        ending = max(values[i], ending + values[i])
        best = max(best, ending)
    return best

assert max_subarray([-2, 1, -3, 4, -1, 2, 1, -5, 4]) == 6
assert max_subarray([-4, -2, -7]) == -2
```

> **공식
> 문서** [Java 21 · String](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/lang/String.html) · [Python · 내장 자료형](https://docs.python.org/3.15/library/stdtypes.html) · [Python · 자료구조](https://docs.python.org/3.15/tutorial/datastructures.html)
