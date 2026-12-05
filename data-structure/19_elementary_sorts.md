# 버블·선택·삽입 정렬의 한 회전 비교

## 1. 같은 세 값으로 첫 회전 비교하기

버블 정렬은 이웃한 두 값을 비교해 큰 값을 오른쪽 끝까지 보낸다. 선택 정렬은 남은 구간의 최솟값 위치를 기억한 뒤 맨 앞과 한 번 교환한다. 삽입 정렬은 앞부분이 정렬되어 있다고 보고 새 값보다 큰 항목만 오른쪽으로 밀어 빈자리를 만든다. [Runestone · 버블 정렬](https://runestone.academy/ns/books/published/pythonds3/SortSearch/TheBubbleSort.html) · [Runestone · 선택 정렬](https://runestone.academy/ns/books/published/pythonds3/SortSearch/TheSelectionSort.html) · [Runestone · 삽입 정렬](https://runestone.academy/ns/books/published/pythonds3/SortSearch/TheInsertionSort.html)

![3·2·1의 첫 회전에서 버블은 끝의 3, 선택은 앞의 1, 삽입은 앞의 두 칸을 정렬한다.](image/19_sort_first_pass.png)

## 2. 비교 횟수와 이동 횟수 구분하기

세 방식의 최악 시간은 O(n²), 아래 배열 구현의 추가 공간은 O(1)이다. 선택 정렬은 입력이 정렬돼도 나머지 구간을 훑는다. 교환 없는 회전에 멈추는 버블과 큰 값만 미는 삽입은 이미 정렬된 입력을 O(n)에 끝낸다. 역순 입력에서 삽입 정렬은 새 값마다 앞선 값을 모두 민다. [Runestone · 삽입 정렬](https://runestone.academy/ns/books/published/pythonds3/SortSearch/TheInsertionSort.html) · [Runestone · 버블 정렬](https://runestone.academy/ns/books/published/pythonds3/SortSearch/TheBubbleSort.html) · [Runestone · 선택 정렬](https://runestone.academy/ns/books/published/pythonds3/SortSearch/TheSelectionSort.html)

## 3. 같은 키의 원래 순서로 검증하기

동일한 키에 A와 B 표시를 붙이면 안정성을 검사할 수 있다. 버블이 클 때만 교환하고 삽입이 클 때만 밀면 같은 키의 순서가 보존된다. 선택 정렬에서는 [2A, 2B, 1]의 처음과 끝을 바꾸는 순간 2B가 2A보다 앞선다. 두 언어 예제는 같은 입력을 복제해 세 구현의 출력을 비교한다. [Runestone · 선택 정렬](https://runestone.academy/ns/books/published/pythonds3/SortSearch/TheSelectionSort.html) · [Runestone · 버블 정렬](https://runestone.academy/ns/books/published/pythonds3/SortSearch/TheBubbleSort.html) · [Runestone · 삽입 정렬](https://runestone.academy/ns/books/published/pythonds3/SortSearch/TheInsertionSort.html)

### Java 21

```java
import java.util.*;

class Demo {
    static void swap(int[] a, int i, int j) {
        int tmp = a[i]; a[i] = a[j]; a[j] = tmp;
    }
    static void bubble(int[] a) {
        for (int end = a.length - 1; end > 0; end--) {
            boolean moved = false;
            for (int i = 0; i < end; i++) {
                if (a[i] > a[i + 1]) { swap(a, i, i + 1); moved = true; }
            }
            if (!moved) break;
        }
    }
    static void select(int[] a) {
        for (int i = 0; i < a.length - 1; i++) {
            int min = i;
            for (int j = i + 1; j < a.length; j++) if (a[j] < a[min]) min = j;
            swap(a, i, min);
        }
    }
    static void insert(int[] a) {
        for (int i = 1; i < a.length; i++) {
            int key = a[i], j = i;
            while (j > 0 && a[j - 1] > key) { a[j] = a[j - 1]; j--; }
            a[j] = key;
        }
    }
    public static void main(String[] args) {
        int[] a = {3, 2, 1, 2}, b = a.clone(), c = a.clone();
        bubble(a); select(b); insert(c);
        System.out.println(Arrays.toString(a));
        System.out.println(Arrays.equals(a, b) && Arrays.equals(b, c)); // true
    }
}
```

### Python 3

```python
def bubble(a):
    for end in range(len(a) - 1, 0, -1):
        moved = False
        for i in range(end):
            if a[i] > a[i + 1]:
                a[i], a[i + 1] = a[i + 1], a[i]
                moved = True
        if not moved:
            break

def select(a):
    for i in range(len(a) - 1):
        smallest = i
        for j in range(i + 1, len(a)):
            if a[j] < a[smallest]:
                smallest = j
        a[i], a[smallest] = a[smallest], a[i]

def insert(a):
    for i in range(1, len(a)):
        key, j = a[i], i
        while j > 0 and a[j - 1] > key:
            a[j] = a[j - 1]
            j -= 1
        a[j] = key

for sort in (bubble, select, insert):
    a = [3, 2, 1, 2]
    sort(a)
    assert a == [1, 2, 2, 3]
```
