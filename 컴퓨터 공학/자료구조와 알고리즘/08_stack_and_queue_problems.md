# 스택과 큐 문제 풀이

## 1. 배열 끝을 스택으로 쓰기

동적 배열 끝에서만 넣고 빼면 뒤 원소를 밀지 않는다. Java `ArrayList`의 `add`·`removeLast`, Python `list`의 `append`·`pop`이 이에 해당한다. 문자열을 뒤집을 때는
읽는 순서로 넣고 모두 꺼내 이어 붙인다. 문자 단위를 정해야 한다. Java `char`는 UTF-16 코드 유닛이므로 보조 평면 문자까지 포함한 코드 포인트 순서 반전에는 `String.codePoints()`
를, Python에서는 `str` 순회를 쓸 수 있다. 결합 문자를 포함한 화면상의 한 글자는 별도
단위다. [ArrayList](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/ArrayList.html) · [Python · 자료구조](https://docs.python.org/3.15/tutorial/datastructures.html) · [Java 21 · String](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/lang/String.html) · [Python · 내장 자료형](https://docs.python.org/3.15/library/stdtypes.html)

## 2. 괄호와 보조 스택 정렬

여는 괄호를 스택에 넣고 닫는 괄호마다 맨 위가 대응하는 여는 괄호인지 검사한다. `([)]`는 개수가 맞아도 `)`를 읽을 때 맨 위가 `[`여서 실패한다. 입력 끝에 남은 여는 괄호도 실패다. 괄호만 입력받는
계약이면 O(n) 시간과 최악 O(n) 공간으로 판정할 수
있다. [Valid Parentheses](https://leetcode.com/problems/valid-parentheses/) · [Deque](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/Deque.html)

스택 정렬은 보조 스택의 아래에서 위로 값이 커지게 유지하는 방식으로 풀 수 있다. 원본에서 x를 꺼내고 보조의 맨 위가 x보다 큰 동안 원본으로 돌려보낸 뒤 x를 보조에 넣는다. 모두 처리하면 보조의 맨 위가
최댓값이다. 다시 원본으로 옮기면 작은 값부터 pop할 수 있다. 역순 입력 방향에 따라 원소를 반복 이동하므로 최악 시간 O(n²), 보조 공간 O(n)
이다. [Deque](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/Deque.html) · [Python · 자료구조](https://docs.python.org/3.15/tutorial/datastructures.html)

## 3. 스택 두 개로 큐 만들기

새 값은 `in`에 쌓고, 꺼낼 값은 `out`에서 뺀다. `out`이 비었을 때만 `in` 전체를 옮기면 가장 오래된 값이 맨 위로 온다. `out`이 남아 있는데 옮기면 새 값이 옛값보다 먼저 나온다. 한 번의
이동은 O(n)이지만 각 값이 `in`에서 `out`으로 최대 한 번만 이동하므로 일련의 큐 연산은 건당 상각 O(1)
이다. [Implement Queue using Stacks](https://leetcode.com/problems/implement-queue-using-stacks/) · [Deque](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/Deque.html) · [Python · 자료구조](https://docs.python.org/3.15/tutorial/datastructures.html)

![입력 스택의 1과 2를 뒤집어 1을 먼저 꺼내고 새로 들어온 3은 2 뒤에 둔다.](image/08_two_stack_queue.png)

### Java 21

```java
class TwoStackQueue {
    final Deque<Integer> in = new ArrayDeque<>(), out = new ArrayDeque<>();
    void add(int x) { in.push(x); }
    int remove() {
        if (out.isEmpty()) {
            while (!in.isEmpty()) out.push(in.pop());
        }
        return out.pop();
    }
}
var q = new TwoStackQueue();
q.add(1); q.add(2);
System.out.println(q.remove()); // 1
q.add(3);
System.out.println(List.of(q.remove(), q.remove())); // [2, 3]
```

### Python 3

```python
class TwoStackQueue:
    def __init__(self):
        self.incoming, self.outgoing = [], []

    def add(self, value):
        self.incoming.append(value)

    def remove(self):
        if not self.outgoing:
            while self.incoming:
                self.outgoing.append(self.incoming.pop())
        return self.outgoing.pop()

q = TwoStackQueue()
q.add(1)
q.add(2)
assert q.remove() == 1
q.add(3)
assert [q.remove(), q.remove()] == [2, 3]
```
