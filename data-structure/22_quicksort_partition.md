# 퀵 정렬의 피벗과 분할 경계

## 1. 피벗 하나의 자리를 먼저 확정하기

마지막 값을 피벗으로 정하고 왼쪽부터 읽는다. 경계 write 앞에는 피벗보다 작은 값만, write부터 읽은 위치 직전까지는 피벗 이상인 값만 둔다. 작은 값을 만나면 write 위치와 교환하고 경계를 한 칸 옮긴다. 마지막에 피벗을 write로 옮기면 그 한 자리가 확정된다. [Open Data Structures §11.1](https://opendatastructures.org/ods-java/11_1_Comparison_Based_Sorti.html)

![끝값 2를 피벗으로 삼아 작은 값 1을 앞에 모으고 인덱스 1에서 피벗을 확정한다.](image/22_pivot_boundary.png)

## 2. 재귀 호출에서 확정된 자리 빼기

포함 구간 [lo, hi]에서 피벗이 p에 들어갔다면 다음 구간은 [lo, p−1]과 [p+1, hi]다. 원소가 하나 이하일 때 멈춘다. [1,2]에서 끝 피벗을 다시 왼쪽 구간에 포함하면 같은 구간이 반복된다. 분할 직후 왼쪽의 모든 값이 피벗보다 작은지, 오른쪽은 모두 피벗 이상인지 확인한다. [Open Data Structures §11.1](https://opendatastructures.org/ods-java/11_1_Comparison_Based_Sorti.html)

## 3. 제자리 교환과 호출 공간 따로 세기

분할 한 번은 구간 길이에 선형이며 교환용 변수만 더 쓴다. 균형 있게 나뉘면 전체 O(n log n) 시간과 O(log n) 호출 공간을 쓴다. 아래처럼 끝 피벗을 고정하면 이미 정렬된 입력이나 모두 같은 값에서 O(n²) 시간과 O(n) 깊이가 된다. 무작위 피벗은 서로 다른 키에서 기대 O(n log n)을 주며, 중복이 많으면 같은 키를 한 구간으로 모으는 3방향 분할도 고려할 수 있다. [Open Data Structures §11.1](https://opendatastructures.org/ods-java/11_1_Comparison_Based_Sorti.html)

### Java 21

```java
import java.util.*;

class Demo {
    static void swap(int[] a, int i, int j) {
        int tmp = a[i]; a[i] = a[j]; a[j] = tmp;
    }
    static int partition(int[] a, int lo, int hi) {
        int pivot = a[hi], write = lo;
        for (int i = lo; i < hi; i++) {
            if (a[i] < pivot) { swap(a, i, write); write++; }
        }
        swap(a, write, hi);
        return write;
    }
    static void sort(int[] a, int lo, int hi) {
        if (lo >= hi) return;
        int p = partition(a, lo, hi);
        sort(a, lo, p - 1);
        sort(a, p + 1, hi);
    }
    public static void main(String[] args) {
        int[] a = {4, 1, 3, 2, 2};
        sort(a, 0, a.length - 1);
        System.out.println(Arrays.toString(a)); // [1, 2, 2, 3, 4]
    }
}
```

### Python 3

```python
def partition(a, lo, hi):
    pivot, write = a[hi], lo
    for i in range(lo, hi):
        if a[i] < pivot:
            a[write], a[i] = a[i], a[write]
            write += 1
    a[write], a[hi] = a[hi], a[write]
    return write

def sort(a, lo, hi):
    if lo >= hi:
        return
    p = partition(a, lo, hi)
    sort(a, lo, p - 1)
    sort(a, p + 1, hi)

a = [4, 1, 3, 2, 2]
sort(a, 0, len(a) - 1)
assert a == [1, 2, 2, 3, 4]
```
