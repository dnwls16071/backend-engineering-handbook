# 병합 정렬과 정렬된 연결 리스트 병합

## 1. 반으로 나눈 뒤 두 정렬 구간 합치기

길이 0이나 1인 구간은 이미 정렬되어 있다. 양쪽 구간을 각각 정렬한 뒤 읽기 위치를 하나씩 둔다. 두 맨 앞 값 중 작은 쪽만 결과에 쓰고 그쪽 위치를 옮긴다. 한쪽을 모두 읽으면 반대편의 남은 값을 순서대로 복사한다. 같을 때 왼쪽 값을 먼저 쓰면 같은 키의 원래 순서를 지킨다. [Open Data Structures §11.1](https://opendatastructures.org/ods-java/11_1_Comparison_Based_Sorti.html)

![4·1·3·2를 한 원소씩 나눈 뒤 정렬된 두 구간 1·4와 2·3을 병합한다.](image/21_merge_levels.png)

## 2. 경계를 반열린 구간으로 통일하기

아래 구현은 [lo, hi)를 정렬하며 mid는 오른쪽 구간의 첫 인덱스다. 각 층의 병합은 전체 O(n), 분할 깊이는 O(log n)이므로 시간은 O(n log n)이다. 보조 배열 하나를 재사용해 O(n) 공간을 쓰고, 호출 스택은 O(log n)이다. 홀수 길이와 빈 배열로 시험하면 경계 하나를 빠뜨리거나 끝없이 나누는 오류를 찾기 쉽다. [Open Data Structures §11.1](https://opendatastructures.org/ods-java/11_1_Comparison_Based_Sorti.html)

## 3. 정렬된 연결 리스트 두 개라면

더미 머리와 결과 꼬리를 두고, 두 머리 중 작은 노드를 꼬리 뒤에 연결한다. 선택한 쪽의 머리와 결과 꼬리만 한 칸 움직인다. 한쪽이 비면 나머지 체인을 한 번에 연결한다. 예를 들어 1→4와 2→3에서는 1, 2, 3을 차례로 붙이고 4를 잇는다. 서로 분리된 두 체인의 기존 노드를 재사용하면 O(m+n) 시간, O(1) 추가 공간이다. [Merge Two Sorted Lists](https://leetcode.com/problems/merge-two-sorted-lists/)

### Java 21

```java
import java.util.*;

class Demo {
    static void sort(int[] a, int[] tmp, int lo, int hi) {
        if (hi - lo < 2) return;
        int mid = lo + (hi - lo) / 2;
        sort(a, tmp, lo, mid);
        sort(a, tmp, mid, hi);
        int i = lo, j = mid;
        for (int k = lo; k < hi; k++) {
            if (j == hi || (i < mid && a[i] <= a[j])) tmp[k] = a[i++];
            else tmp[k] = a[j++];
        }
        System.arraycopy(tmp, lo, a, lo, hi - lo);
    }
    public static void main(String[] args) {
        int[] a = {4, 1, 3, 2, 1};
        sort(a, new int[a.length], 0, a.length);
        System.out.println(Arrays.toString(a)); // [1, 1, 2, 3, 4]
    }
}
```

### Python 3

```python
def merge_sort(a):
    tmp = [None] * len(a)

    def sort(lo, hi):
        if hi - lo < 2:
            return
        mid = (lo + hi) // 2
        sort(lo, mid)
        sort(mid, hi)
        i, j = lo, mid
        for k in range(lo, hi):
            if j == hi or (i < mid and a[i] <= a[j]):
                tmp[k] = a[i]
                i += 1
            else:
                tmp[k] = a[j]
                j += 1
        for k in range(lo, hi):
            a[k] = tmp[k]
    sort(0, len(a))

a = [4, 1, 3, 2, 1]
merge_sort(a)
assert a == [1, 1, 2, 3, 4]
```
