# 동적 계획법과 피보나치의 중복 호출

## 1. 같은 상태가 몇 번 등장하는가

F(0)=0, F(1)=1, F(n)=F(n−1)+F(n−2)로 두면 F(5)의 두 가지 모두 F(3)을 요구한다. 단순 재귀의 호출 수는 지수적으로 늘지만 필요한 상태는 0~5 여섯 개다. 최적화 문제에서는 더 작은 문제의 최적해로 전체 최적해를 만들 수 있는지 따져 본다. 피보나치는 최솟값이나 최댓값을 고르는 과정 없이 중복 상태를 보여 주는 예다. [MIT 6.006 · 동적 계획법과 피보나치](https://ocw.mit.edu/courses/6-006-introduction-to-algorithms-fall-2011/resources/lecture-19-dynamic-programming-i-fibonacci-shortest-paths/)

![F(5)의 두 가지가 F(3)을 함께 사용하며 표에서는 0부터 5까지 각 상태를 한 번씩 채운다.](image/23_fibonacci_states.png)

## 2. 위에서 기억하기와 아래에서 채우기

메모이제이션은 요청한 상태의 답이 캐시에 있으면 꺼내고, 없으면 자식의 답으로 계산해 저장한다. 타뷸레이션은 의존하는 두 값이 이미 준비되어 있도록 0, 1부터 표를 채운다. 둘 다 F(n)까지 덧셈 횟수는 O(n)이다. 전체 표는 O(n)칸이고, 마지막 답만 필요하면 직전 두 값만 남겨 저장 칸 수를 상수로 줄일 수 있다. [MIT 6.006 · 동적 계획법과 피보나치](https://ocw.mit.edu/courses/6-006-introduction-to-algorithms-fall-2011/resources/lecture-19-dynamic-programming-i-fibonacci-shortest-paths/)

## 3. 기본값 0과 미계산 상태 구별하기

아래 예제는 두 방법에 같은 입력을 주고 결과를 대조한다. 0도 정답이므로 캐시에서 키의 존재로 계산 여부를 판단한다. 표의 길이가 1인 n=0에서는 두 번째 칸에 기본값을 쓰기 전에 반환한다. 같은 정수 범위에서 비교하려고 Java long에 F(n)이 들어가는 0~92를 두 예제의 입력으로 정한다. [MIT 6.006 · 동적 계획법과 피보나치](https://ocw.mit.edu/courses/6-006-introduction-to-algorithms-fall-2011/resources/lecture-19-dynamic-programming-i-fibonacci-shortest-paths/)

### Java 21

```java
import java.util.*;

class Demo {
    static void check(int n) {
        if (n < 0 || n > 92) throw new IllegalArgumentException("0..92");
    }
    static long memo(int n, Map<Integer, Long> cache) {
        check(n);
        if (n < 2) return n;
        if (cache.containsKey(n)) return cache.get(n);
        long value = memo(n - 1, cache) + memo(n - 2, cache);
        cache.put(n, value);
        return value;
    }
    static long table(int n) {
        check(n);
        if (n < 2) return n;
        long[] f = new long[n + 1];
        f[1] = 1;
        for (int i = 2; i <= n; i++) f[i] = f[i - 1] + f[i - 2];
        return f[n];
    }
    public static void main(String[] args) {
        for (int n : new int[]{0, 1, 5, 92})
            System.out.println(memo(n, new HashMap<>()) == table(n));
    }
}
```

### Python 3

```python
def check(n):
    if not 0 <= n <= 92:
        raise ValueError("0..92")

def memo(n, cache):
    check(n)
    if n < 2:
        return n
    if n not in cache:
        cache[n] = memo(n - 1, cache) + memo(n - 2, cache)
    return cache[n]

def table(n):
    check(n)
    if n < 2:
        return n
    f = [0] * (n + 1)
    f[1] = 1
    for i in range(2, n + 1):
        f[i] = f[i - 1] + f[i - 2]
    return f[n]

for n, expected in [(0, 0), (1, 1), (5, 5), (92, 7540113804746346429)]:
    assert memo(n, {}) == table(n) == expected
```
