# 재귀와 콜 스택

## 1. 멈추는 조건과 가까워지는 입력

0 이상의 정수에서 팩토리얼은 0! = 1이고 n! = n × (n−1)!이다. 종료 조건에 답을 적고, 다음 호출에서는 종료 조건까지의 거리가 줄어드는지 확인한다. 음수에서 계속 1을 빼면 0에 닿지 않으므로 호출 전에 입력 범위를 검사한다. [Runestone · 재귀의 조건](https://runestone.academy/ns/books/published/pythonds3/Recursion/TheThreeLawsofRecursion.html)

## 2. 호출할 때와 반환할 때를 나누어 읽기

factorial(3)이 factorial(2)를 부르면 첫 번째 호출은 3을 곱할 일을 남겨 둔다. 각 호출은 자기 인수와 복귀할 위치를 가진다. 가장 작은 호출이 답을 내면 대기하던 곱셈이 역순으로 끝난다. 이 구현의 곱셈 횟수는 n번이고 동시에 살아 있는 호출은 최대 n+1개다. [JVM 명세 §2.6 · 프레임](https://docs.oracle.com/javase/specs/jvms/se21/html/jvms-2.html#jvms-2.6) · [Runestone · 재귀의 조건](https://runestone.academy/ns/books/published/pythonds3/Recursion/TheThreeLawsofRecursion.html)

![f(3)이 f(0)까지 내려간 뒤 각 호출이 기다리던 곱셈을 역순으로 마친다.](image/13_factorial_frames.png)

## 3. 오류를 작은 입력에서 드러내기

종료 조건을 1에만 두면 0에서 시작하는 테스트가 실패한다. 재귀 인수를 n으로 두면 양수가 줄지 않는다. 직접 무한 호출하는 대신 처음 세 번의 인수를 적어 감소 여부를 판별할 수 있다. 아래 예제는 같은 범위에서 비교하기 위해 두 언어 모두 0~20만 받는다. Java long에는 20!까지 들어간다. [Runestone · 재귀의 조건](https://runestone.academy/ns/books/published/pythonds3/Recursion/TheThreeLawsofRecursion.html) · [JVM 명세 §2.6 · 프레임](https://docs.oracle.com/javase/specs/jvms/se21/html/jvms-2.html#jvms-2.6) · [Python 3.15 · 재귀 한도](https://docs.python.org/3.15/library/sys.html#sys.getrecursionlimit)

### Java 21

```java
class Demo {
    static long factorial(int n) {
        if (n < 0 || n > 20) throw new IllegalArgumentException("0..20");
        if (n == 0) return 1;
        return n * factorial(n - 1);
    }
    public static void main(String[] args) {
        System.out.println(factorial(0) + " " + factorial(3)); // 1 6
    }
}
```

### Python 3

```python
def factorial(n):
    if not 0 <= n <= 20:
        raise ValueError("0..20")
    if n == 0:
        return 1
    return n * factorial(n - 1)

assert (factorial(0), factorial(3)) == (1, 6)
```
