# Redis 캐싱과 접속 상태 관리

친구가 컴퓨터에서 로그아웃하자 휴대전화로 대화하는 중에도 오프라인으로 표시된다. 잠시 뒤에는 프로필 사진이 예전 사진으로 돌아간다. 둘 다 화면에 오래된 값이 보이는 문제지만 복구 방법이 다르다.

프로필은 원본에서 다시 읽어 올 수 있다. 반면 접속 상태(Presence)는 최근까지 살아 있던 연결을 바탕으로 추정한다. 원본에서 값을 복사해 두는 캐시와 일정 시간이 지나면 무효가 되는 접속 기록을 나눠 설계해
보자.

## 1. 프로필 조회 경로와 캐시 무효화

![앱이 공개 사진은 CDN에서 받고 사진 주소가 포함된 프로필 정보는 서버 캐시와 원본에서 조회한다.](image/50.png)

### 네 계층에서 무엇을 재사용할까

친구 목록을 열면 사진 파일과 그 사진의 주소, 표시 이름이 필요하다. 앱에서 같은 화면에 표시하더라도 파일과 프로필 정보의 요청은 서로 다른 경로를 거친다.

| 캐시 계층       | 보관하는 값                      | 재사용 범위                     |
|-----------------|----------------------------------|---------------------------------|
| 앱의 로컬 캐시  | 최근에 표시한 프로필과 사진      | 현재 기기와 계정                |
| CDN 엣지        | 공개가 허용된 버전별 사진 파일   | 같은 파일에 접근할 수 있는 요청 |
| API 서버 메모리 | 자주 조회하는 프로필의 공통 필드 | 해당 프로세스                   |
| 공유 Redis      | 사용자별 프로필 정보와 버전      | 여러 API 서버                   |

API 서버는 로컬 메모리와 Redis에서 차례로 값을 찾고 둘 다 비어 있으면 DB에서 읽어 캐시를 채운다. 이 방식을 Look-Aside 또는 Cache-Aside라고 한다. 특정 친구에게만 허용한 사진이나 차단
관계에 따라 달라지는 응답은 공용 키 하나로 공유하지 않는다.

### 새 사진을 등록했는데 예전 주소가 돌아오는 이유

먼저 새 사진을 새 경로에 저장하고 읽을 수 있는지 확인한다. DB의 프로필 버전을 7에서 8로 바꾸고 커밋한 뒤 공유 캐시의 프로필을 지우고 서버별 메모리에도 변경을 알린다. 앱은 새 주소로 사진을 받는다.

이 순서에서도 버전 7을 이미 읽은 느린 요청이 무효화 직후에 도착할 수 있다. 버전별 키를 쓰면 오래된 요청은 버전 7의 키에만 쓴다. 현재 버전을 가리키는 포인터 역시 역순으로 도착한 변경 때문에 8에서 7로
돌아가지 않도록 비교와 변경을 한 번에 처리한다. 포인터가 사라졌다면 원본에서 현재 버전을 다시 확인한다.

### 늦게 끝난 조회가 버전 8을 가리지 않는지 확인한다

공유 캐시의 `profile:mina:current`가 현재 버전을 가리키고 `profile:mina:v7`과 `profile:mina:v8`이 서로 다른 사진 경로를 저장한다고 하자. 변경 이벤트를 반영하는 코드는
버전별 값을 먼저 기록한 뒤 다음 Lua로 이미 존재하는 포인터만 전진시킨다. 실습에서는 작은 양의 정수 버전을 사용한다.

```lua
local current = redis.call('GET', KEYS[1])
if not current then return -1 end
if tonumber(ARGV[1]) <= tonumber(current) then return 0 end
redis.call('SET', KEYS[1], ARGV[1], 'KEEPTTL')
return 1
```

현재 값이 7이라면 후보 버전 8, 7, 8을 순서대로 보냈을 때 반환값은 1, 0, 0이다. 최종 값은 8이고 기존 만료 기한은 유지된다. 포인터가 축출됐다면 −1을 반환한다. 호출자는 과거 이벤트의 버전으로
포인터를 만들지 않고 원본에서 현재 버전을 다시 확인한다. 포인터가 가리키는 실제 값이 사라진 경우도 캐시 미스로 처리한다.

> [!NOTE]
> **공식
문서** [Microsoft · Cache-Aside](https://learn.microsoft.com/en-us/azure/architecture/patterns/cache-aside) · [RFC 9111 · HTTP 캐시](https://www.rfc-editor.org/rfc/rfc9111.html) · [Meta · 캐시 일관성](https://engineering.fb.com/2022/06/08/core-infra/cache-made-consistent/) · [Redis · 스크립트 원자성](https://redis.io/docs/latest/develop/programmability/eval-intro/) · [Redis · SET](https://redis.io/docs/latest/commands/set/) · [Redis · GET](https://redis.io/docs/latest/commands/get/)

## 2. 메모리 축출과 캐시 스탬피드, 핫 키

![같은 프로필을 찾는 1,000건의 요청을 서버별로 합치면 원본 조회가 최대 10회로 줄어드는 예시](image/51.png)

### 만료 시각이 남았는데 키가 사라진 경우

TTL은 값의 유효 기간을 정한다. 메모리 한도에 도달하면 Redis의 축출 정책에 따라 기한이 남은 키도 사라질 수 있다. `INFO stats`에서 같은 구간의 `expired_keys`와
`evicted_keys` 증가량을 비교해 만료가 몰렸는지, 메모리가 부족했는지 확인한다.

| 정책           | 메모리가 부족할 때                                       | 관찰할 위험                                                 |
|----------------|----------------------------------------------------------|-------------------------------------------------------------|
| `allkeys-lru`  | 전체 키에서 최근에 덜 사용한 키를 근사적으로 고른다.     | 함께 보관한 접속 기록도 사라질 수 있다.                     |
| `volatile-ttl` | 만료 시각이 있는 키 중 남은 기간이 짧은 키를 우선한다.   | 축출할 후보가 없으면 메모리를 늘리는 쓰기가 실패할 수 있다. |
| `noeviction`   | 키를 밀어내지 않고 추가 메모리가 필요한 쓰기를 거절한다. | 새 접속 등록이나 데이터 갱신에 실패할 수 있다.              |

프로필 캐시와 접속 기록에 서로 다른 축출 정책이 필요하다면 별도 인스턴스로 분리한다. 접속 기록이 사라졌을 때 사용자가 실제로 로그아웃한 것인지 구분하기 어렵기 때문이다.

### 키가 없을 때와 키가 있는데도 느릴 때

인기 프로필 하나가 만료됐다. 서버 10대에 같은 키의 요청이 각각 100건씩 들어오고 첫 조회가 끝나기 전에 모두 캐시 미스를 확인했다면 최대 1,000건이 원본으로 간다. 프로세스마다 같은 키의 진행 중인 조회에
합류하도록 하면 이 조건에서 최대 10건이다.

서로 다른 키가 동시에 만료되는 문제는 TTL에 무작위 편차를 주면 줄일 수 있다. 반면 하나의 키에 읽기가 계속 몰리는 핫 키는 적중률이 높아도 해당 샤드에 부하가 집중된다. 키별 요청량과 노드별 지연을 살피고,
짧은 시간 동안 이전 값을 허용할 수 있는 프로필이라면 서버 메모리에서 일부 요청을 흡수한다.

장애 시점의 통계는 누적 수치보다 같은 길이의 구간에서 얼마나 늘었는지 비교한다. 다음은 같은 Redis 프로세스를 1분 간격으로 관측한 예시다.

| 검사 항목        |   10:00 |   10:01 | 증가량 |
|------------------|--------:|--------:|-------:|
| `expired_keys`   | 410,000 | 410,030 |     30 |
| `evicted_keys`   |   2,500 |  12,500 | 10,000 |
| 프로필 원본 조회 |  70,000 |  79,000 |  9,000 |

이 구간에서는 유효 기간이 끝난 키보다 메모리 압박으로 밀려난 키가 훨씬 많다. 같은 인스턴스에 다른 기능의 키도 있다면 축출 1만 건을 전부 프로필로 단정할 수 없다. 프로필 경로의 캐시 미스와 원본 조회가 함께
늘었는지, 노드 하나에 특정 키 요청이 집중됐는지 추가로 확인한다.

> [!NOTE]
> **공식
문서** [Redis · 메모리 축출 정책](https://redis.io/docs/latest/develop/reference/eviction/) · [Redis · INFO](https://redis.io/docs/latest/commands/info/) · [Redis · 동시 캐시 미스](https://redis.io/blog/how-to-tame-the-thundering-herd-problem/) · [Go · singleflight](https://pkg.go.dev/golang.org/x/sync/singleflight) · [Redis · 핫 키](https://redis.io/tutorials/redis-anti-patterns-every-developer-should-avoid/)

## 3. 동시 연결 300만 개의 하트비트와 유효 기간

![30초와 60초에 접속 신호가 들어오면서 유효 기한이 연장되고 추가 신호가 없으면 150초에 만료된다.](image/52.png)

앱이 정상 종료되면 연결 서버가 종료를 감지해 접속 기록을 지울 수 있다. 지하철에서 전파가 끊기거나 서버 프로세스가 중단되면 종료 처리가 실행되지 않을 수 있다. 최근에 통신했다는 신호인 하트비트
(Heartbeat)로 연결의 유효 기한을 갱신한다.

### 온라인 표시가 실제보다 얼마나 오래 남을까

접속 시점에 연결별 키를 만들고 30초마다 신호를 확인할 때마다 TTL을 90초로 갱신한다고 하자. 서버가 수신한 시각을 기준으로 계산하고 배치 대기와 전송 지연은 우선 제외한다.

| 경과 시간    | 관찰한 사건                    | 유효 기한                 |
|--------------|--------------------------------|---------------------------|
| 0초          | 최초 연결                      | 90초                      |
| 30초         | 첫 신호 수신                   | 120초                     |
| 60초         | 두 번째 신호 수신 후 통신 중단 | 150초                     |
| 90초와 120초 | 신호가 오지 않음               | 150초 유지                |
| 150초        | 유효 기한 도달                 | 이후 조회에서 만료로 판단 |

정상적으로 신호를 보내다가 두 신호 사이에 연결이 끊겼다면 실제 단절 후 약 60~90초 동안 온라인으로 보일 수 있다. Redis의 만료 이벤트는 정확히 그 시각에 발행된다고 보장되지 않는다. 상태를 읽을 때
유효성도 검사하고, 누락된 상태 변경 알림은 다시 조회해 맞춘다.

### 배치로 줄어드는 비용을 구분한다

연결이 300만 개라면 평균 `3,000,000 ÷ 30 = 100,000건/초`의 신호가 들어온다. 연결마다 한 번씩 Redis를 갱신하되 명령을 100건씩 모아 보내면 이상적으로 초당 1,000개 배치가 된다.
파이프라이닝으로 왕복 대기는 줄어도 Redis가 실행하는 명령은 여전히 초당 10만 건이다.

신호 전송 시각을 분산하고 배치가 가득 차지 않아도 최대 대기 시간이 지나면 전송한다. 대기열이 길어질 때 오래된 신호에 새 TTL을 통째로 부여하면 이미 끊긴 연결이 오래 살아남는다. 수신 시각에 정한 기한에서
처리 지연을 차감하고 기한이 지난 신호는 버린다.

### 이미 사라진 연결을 늦은 신호가 되살리지 않게 한다

연결마다 새 식별자를 발급하는 구성이다. 별도 실습 Redis에서 `phone-b`의 등록·갱신·종료·지연 갱신을 순서대로 실행한다.

```redis
SET conn:mina:phone-b active EX 90
EXPIRE conn:mina:phone-b 90
TTL conn:mina:phone-b
DEL conn:mina:phone-b
EXPIRE conn:mina:phone-b 90
TTL conn:mina:phone-b
```

첫 갱신은 1을 반환하고 바로 조회한 TTL은 약 90초다. 종료 후 늦게 실행된 `EXPIRE`는 0, 마지막 `TTL`은 키가 없다는 뜻인 −2다. 이때 오래된 연결을 새로 등록하지 않는다. 재접속한 기기는
별도의 `phone-c` 키를 사용하므로 예전 신호가 새 기한을 바꾸지도 않는다.

> [!NOTE]
> **공식
문서** [Redis · EXPIRE](https://redis.io/docs/latest/commands/expire/) · [Redis · 파이프라이닝](https://redis.io/docs/latest/develop/using-commands/pipelining/) · [Redis · 만료 알림](https://redis.io/docs/latest/develop/pubsub/keyspace-notifications/) · [Firebase · 접속 상태](https://firebase.google.com/docs/database/web/offline-capabilities) · [Redis · SET](https://redis.io/docs/latest/commands/set/) · [Redis · TTL](https://redis.io/docs/latest/commands/ttl/) · [Redis · DEL](https://redis.io/docs/latest/commands/del/)

## 4. 여러 기기의 접속 상태와 사용자별 집계

![컴퓨터가 로그아웃해도 휴대전화가 남아 있으면 온라인을 유지하고 마지막 기기가 종료될 때 오프라인으로 전환한다.](image/53.png)

컴퓨터와 휴대전화가 같은 사용자의 `online` 키 하나를 덮어쓰면 마지막으로 도착한 신호가 전체 상태를 결정한다. 연결마다 별도 식별자를 부여하고 유효한 연결이 하나라도 있는지 집계해야 한다.

### 연결 수가 늘어나면 만료 시각을 점수로 저장한다

소규모에서는 연결 서버가 로컬의 사용자별 세션 목록을 직접 확인할 수 있다. 여러 서버에 걸쳐 접속하면 사용자마다 공유 정렬 집합을 두고 멤버는 연결 식별자, 점수는 유효 기한으로 관리할 수 있다. 아래는 Redis
6.2 이상에서 사용할 수 있는 예시다. 값이 없는 키에서 시작하고 시간은 접속 시작부터 경과한 초로 나타낸다.

```redis
ZADD presence:friends:mina 120 desktop-a 150 phone-b
ZREM presence:friends:mina desktop-a
ZCOUNT presence:friends:mina (120 +inf
ZADD presence:friends:mina XX GT 180 phone-b
ZCOUNT presence:friends:mina (150 +inf
ZCOUNT presence:friends:mina (180 +inf
```

컴퓨터 연결을 제거해도 120초 시점에 휴대전화의 기한은 150초다. 첫 `ZCOUNT`는 점수가 120보다 큰 멤버 한 개를 센다. 기존 휴대전화의 기한을 180초로 연장하면 150초에 1개, 정확히 180초에는
0개다. 정렬 집합의 점수에 기한을 적어도 멤버가 자동 삭제되지는 않으므로 오래된 멤버는 별도로 정리한다.

`XX`는 이미 제거된 연결을 늦은 갱신이 다시 만들지 못하게 하고 `GT`는 더 이른 기한으로 돌아가는 일을 막는다. 새 접속에는 새 식별자를 사용한다. 갱신 전후의 유효 연결 수를 비교해 상태 전환을 결정할 때는
한 번의 원자적 연산으로 묶는다. 신호 없이 기한이 지나가는 경우에는 별도의 만료 점검도 필요하다.

### 누구에게 어떤 상태를 보여 줄까

유효한 연결이 2개에서 1개로 줄어들면 친구 목록은 여전히 온라인이다. 1개에서 0개로 바뀔 때만 오프라인 전환을 알린다. 접속 여부 외에 자리 비움, 마지막 활동 시각, 상태 문구를 제공하는 Rich
Presence에서는 네트워크 신호와 사용자의 직접 입력을 구분한다. 공개 범위를 확인하고 해당 사용자의 상태를 보고 있는 대상에게만 변경을 전달한다.

### 만료된 멤버와 재접속한 멤버를 구별한다

앞 예시의 180초 시점에 유효한 연결은 0개지만 `phone-b` 멤버는 남아 있다. 기한에 도달한 항목을 포함해 정리한 뒤 과거 연결의 갱신과 새 연결 등록을 구분한다.

```redis
ZREMRANGEBYSCORE presence:friends:mina -inf 180
ZADD presence:friends:mina XX GT 240 phone-b
ZCOUNT presence:friends:mina (180 +inf
ZADD presence:friends:mina 270 phone-c
ZCOUNT presence:friends:mina (180 +inf
```

두 번의 조회 결과는 각각 0과 1이다. 정리 전에 늦은 신호가 들어오면 `XX`만으로는 만료된 멤버를 구분할 수 없다. 이 설계에서 만료 뒤에는 새 접속만 허용하므로 실제 갱신 경로에서는 현재 시각까지의 만료
정리와 `XX GT` 갱신을 같은 Lua 실행으로 묶는다. 여러 서버가 계산한 기한을 비교할 때는 공통 시간 기준도 필요하다.

> [!NOTE]
> **공식
문서** [Firebase · 접속 상태](https://firebase.google.com/docs/database/web/offline-capabilities) · [Redis · ZADD](https://redis.io/docs/latest/commands/zadd/) · [Redis · ZREM](https://redis.io/docs/latest/commands/zrem/) · [Redis · ZCOUNT](https://redis.io/docs/latest/commands/zcount/) · [Redis · 점수 경계](https://redis.io/docs/latest/commands/zrangebyscore/) · [Redis · 스크립트 원자성](https://redis.io/docs/latest/develop/programmability/eval-intro/) · [Matrix · 사용자 접속 상태](https://spec.matrix.org/latest/client-server-api/#presence) · [Redis · ZREMRANGEBYSCORE](https://redis.io/docs/latest/commands/zremrangebyscore/)

## 5. 새해 자정에 보낸 메시지 한 통의 처리 과정

![새해 인사를 대화 이력에 저장한 뒤 실시간 전달이 실패해도 수신자가 다시 연결하면 누락된 메시지를 복구한다.](image/54.png)

자정 직전에 친구가 마지막 하트비트를 보내고 지하철 터널에 들어갔다. 친구 목록에는 온라인으로 표시된다. 이때 보낸 새해 인사를 실시간 연결에만 의존해 전달하면 다음 접속까지 메시지가 남아 있지 않을 수 있다.

### 저장과 전달의 성공 조건을 따로 정한다

1. 발신 앱은 전송 전에 요청 식별자를 만든다. 대화 서버는 참여 권한을 확인하고 같은 요청이 이미 처리됐는지 검사한다.
2. 서버는 대화방 순번 82를 부여하고 메시지와 발행할 이벤트를 같은 DB 트랜잭션에 기록한다. 커밋 후 발신자에게 저장 완료를 알린다.
3. 발행 작업자는 저장된 이벤트를 전달한다. 발행 후 처리 기록을 남기기 전에 중단될 수 있으므로 같은 이벤트를 다시 받아도 중복 처리하지 않도록 한다.
4. 전송 서버는 수신자의 연결 위치를 확인한다. 온라인으로 표시돼도 실제 전송이 실패하면 저장된 이력을 그대로 두고 다음 접속에서 복구한다.
5. 친구의 앱은 마지막으로 반영한 81번 이후를 요청한다. 늦게 도착한 실시간 메시지와 이력 조회 결과에 82번이 모두 있으면 한 번만 표시한다. 읽은 위치는 별도 보고로 갱신한다.

### 어느 기능부터 복구할까

| 장애 상황             | 계속 제공할 수 있는 기능                               | 확인할 지표                               |
|-----------------------|--------------------------------------------------------|-------------------------------------------|
| 프로필 캐시 장애      | 조회량을 제한하고 임시 사진으로 대화를 표시한다.       | 원본 요청 수, 캐시 오류율                 |
| 접속 상태 저장소 장애 | 상태를 확인 중으로 표시하고 대화 저장은 계속한다.      | 신호 갱신 성공률, 기기별 상태 복구 시간   |
| 실시간 전달 중단      | 저장된 대화를 다음 조회로 복구한다.                    | 미발행 이벤트의 최대 대기 시간, 누락 순번 |
| 대화 저장 실패        | 발신 앱에 전송 대기로 남기고 같은 식별자로 재시도한다. | 저장 성공률, 중복 요청 처리 결과          |

대화 저장이 느려졌을 때 프로필 캐시 적중률만 높여서는 원인을 찾기 어렵다. 발신부터 저장 확인까지의 시간, 저장 후 상대 기기가 반영하기까지의 시간, 재접속 후 누락 구간을 모두 채우는 시간을 분리해 측정한다.

### 82번 한 건으로 장애 복구를 끝까지 검증한다

테스트에서는 발신 앱의 `new-year-greeting`, 저장된 메시지 `m-82`, 이벤트 E82를 연결한다. 서버 로그에는 이 식별자와 단계별 시각을 남긴다. 대화 본문은 없어도 다음 장애를 구분할 수 있다.

| 중단한 위치                             | 복구에 사용하는 기록                               | 다시 실행한 뒤 기대하는 결과                      |
|-----------------------------------------|----------------------------------------------------|---------------------------------------------------|
| DB 커밋 직후 발신 응답 유실             | 발신자·`friends`·`new-year-greeting`               | 원래 순번 82 반환, 메시지 행 1건                  |
| E82 발행 직후 처리 표시 유실            | 수신자와 E82의 처리 기록                           | 같은 사용자의 미확인 수는 4에서 5로 한 번만 증가  |
| 수신 서버의 구독이 끊긴 동안 전송       | 서버의 마지막 순번 82와 기기의 마지막 저장 순번 81 | 이력에서 82 복구, 실시간 재수신과 합쳐 한 번 표시 |
| 기존 연결 종료가 재접속보다 늦게 처리됨 | 기기별 연결 식별자와 세대                          | 새 경로 유지, 83번도 새 연결로 수신               |

마지막으로 수신 앱을 종료했다가 다시 열어 82번이 한 건만 보이는지 확인한다. 발신 앱의 전송 완료, 수신 앱의 저장 완료, 사용자의 읽음 보고는 각각 별도의 시각으로 남긴다.

> [!NOTE]
> **공식
문서** [AWS · 트랜잭셔널 아웃박스](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/transactional-outbox.html) · [Socket.IO · 전달 보장](https://socket.io/docs/v4/delivery-guarantees/) · [Redis · Pub/Sub](https://redis.io/docs/latest/develop/pubsub/) · [Firebase · 접속 상태](https://firebase.google.com/docs/database/web/offline-capabilities) · [Google SRE · 과부하와 연쇄 장애](https://sre.google/sre-book/addressing-cascading-failures/) · [PostgreSQL 18 · INSERT](https://www.postgresql.org/docs/18/sql-insert.html) · [PostgreSQL 18 · 트랜잭션](https://www.postgresql.org/docs/18/tutorial-transactions.html) · [XMPP · 수신 확인](https://xmpp.org/extensions/xep-0184.html) · [XMPP · 표시 위치](https://xmpp.org/extensions/xep-0333.html)
