# 해시 테이블의 저장 위치와 충돌 처리

## 1. 해시값, 버킷, 키 비교

해시 테이블은 키에서 해시값을 얻고 이를 저장소의 버킷 위치로 바꾼다. 교육용 정수 테이블의 버킷을 다섯 개로 정하고 `key mod 5`를 쓰면 2, 7, 12는 모두 2번에 들어간다. 소수 크기를 선택해도 서로 다른 키가 같은 위치에 들어갈 수 있다. Java에서 음수 키까지 다룰 때는 `Math.floorMod(key, 5)`, Python에서는 `key % 5`가 0~4를 보장한다. 이 예시의 배치 규칙은 표준 `HashMap`이나 `dict`의 내부 규격이 아니다. [Open Data Structures §5.1 · ChainedHashTable](https://opendatastructures.org/ods-java/5_1_ChainedHashTable_Hashin.html) · [HashMap](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/HashMap.html) · [Python · 내장 자료형](https://docs.python.org/3.15/library/stdtypes.html)

![세 키가 버킷 2에 함께 보관된다. get(7)은 그 버킷 안에서 키가 7인 항목의 값을 읽는다.](image/09_hash_collision.png)

## 2. set, get, keys를 조립하는 순서

체이닝 방식의 `set(k,v)`는 한 버킷에서 같은 키를 찾아 값을 덮어쓰고, 없으면 새 항목을 넣는다. `get(k)`도 같은 버킷에서 키가 일치할 때만 값을 반환한다. `keys()`는 모든 버킷과 그 안의 모든 항목을 돈다. 버킷 m개, 항목 n개라면 이 구현의 전체 순회는 O(m+n)이다. Python `dict`는 삽입 순서를 보장하고 Java `HashMap`은 순서를 보장하지 않는다. [Open Data Structures §5.1 · ChainedHashTable](https://opendatastructures.org/ods-java/5_1_ChainedHashTable_Hashin.html) · [HashMap](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/HashMap.html) · [Python · 내장 자료형](https://docs.python.org/3.15/library/stdtypes.html)

## 3. 평균 비용과 충돌 테스트

평균 버킷 길이는 n/m이다. 분포가 고르고 이 비율을 제한하며 키 해시·동등성 비교를 상수 비용으로 보면 조회는 기대 O(1)이다. 한 버킷에 전부 몰린 단순 체인은 O(n)이다. 테스트는 같은 버킷의 두 키를 넣은 다음 한 키만 갱신하고 다른 값이 보존되는지, 없는 키가 제대로 처리되는지 확인한다. 아래 코드는 해당 버킷 하나의 갱신 규칙을 직접 실행한다. [Open Data Structures §5.1 · ChainedHashTable](https://opendatastructures.org/ods-java/5_1_ChainedHashTable_Hashin.html)

### Java 21

```java
record Entry(int key, String value) {}
class Table {
    final List<List<Entry>> buckets = new ArrayList<>();
    Table() { for (int i = 0; i < 5; i++) buckets.add(new ArrayList<>()); }
    void put(int key, String value) {
        var chain = buckets.get(Math.floorMod(key, buckets.size()));
        for (int i = 0; i < chain.size(); i++) {
            if (chain.get(i).key() == key) {
                chain.set(i, new Entry(key, value));
                return;
            }
        }
        chain.add(new Entry(key, value));
    }
    String get(int key) {
        for (var entry : buckets.get(Math.floorMod(key, buckets.size()))) {
            if (entry.key() == key) return entry.value();
        }
        return null;
    }
    List<Integer> keys() {
        var result = new ArrayList<Integer>();
        for (var chain : buckets) {
            for (var entry : chain) result.add(entry.key());
        }
        return result;
    }
}
var table = new Table();
table.put(2, "A"); table.put(7, "B"); table.put(2, "C");
System.out.println(Arrays.asList(table.get(2), table.get(7), table.get(12))); // [C, B, null]
System.out.println(table.keys()); // [2, 7]
```

### Python 3

```python
buckets = [[] for _ in range(5)]

def put(key, value):
    chain = buckets[key % len(buckets)]
    for i, (stored, _) in enumerate(chain):
        if stored == key:
            chain[i] = (key, value)
            return
    chain.append((key, value))

def get(key):
    for stored, value in buckets[key % len(buckets)]:
        if stored == key:
            return value
    return None

def keys():
    return [key for chain in buckets for key, value in chain]

put(2, "A")
put(7, "B")
put(2, "C")
assert (get(2), get(7), get(12)) == ("C", "B", None)
assert keys() == [2, 7]
```
