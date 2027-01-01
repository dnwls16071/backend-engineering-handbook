# Redis를 활용한 좌석 조회 캐싱과 입장 요청 제어

E1의 좌석 48개를 표시하려고 300명이 동시에 배치도를 연다. 같은 순간 민지가 A01을 선점한다. 배치도를 매번 DB에서 읽으면 원본 조회가 몰리고, 캐시를 오래 쓰면 이미 선점된 좌석을 여러 사람이 선택한다.
조회 지연과 잘못 표시될 수 있는 시간을 함께 제한해 보자.

![좌석 조회는 유예 구간의 이전 배치도를 먼저 반환하고, 키별 single-flight로 갱신을 합친다. 캐시 미스나 장애 시에는 DB 보호 한도 안에서 원본을 조회한다. 신규 선점은 Redis 입장 예산을 확인한 뒤 PostgreSQL에서 판정한다.](image/09_redis_cache_and_admission_paths.png)

## 1. 좌석 목록에는 최신성 정책을 둔다

배치도는 `seats:E1`에 저장하고 생성 시각을 함께 기록한다. 신선한 기간을 2초, 이전 값을 보여 줄 수 있는 유예 기간을 3초로 정한다. 이 예제는 HTTP의 stale-while-revalidate
(SWR) 방식을 애플리케이션 캐시에 적용한다. Redis 키는 총 5초 동안 유지한다.

| 생성 후 경과 시간     | 조회 요청의 응답             | 뒤에서 할 일                                                           |
|-----------------------|------------------------------|------------------------------------------------------------------------|
| 0초 이상 2초 미만     | 캐시된 좌석을 바로 반환한다. | 추가 조회 없음                                                         |
| 2초 이상 5초 미만     | 이전 배치도를 먼저 반환한다. | 같은 공연의 갱신 작업 한 개를 시작하거나 이미 진행 중인 작업에 맡긴다. |
| 5초 이상 또는 키 없음 | 이전 값을 쓰지 않는다.       | 제한 시간 안에 DB 결과를 얻지 못하면 재시도를 안내한다.                |

갱신이 실패해도 생성 시각과 유예 종료 시각은 그대로 둔다. 예를 들어 4.9초에 갱신에 실패한 값을 다시 5초 동안 저장하면 오래된 좌석이 계속 보일 수 있다.

### 같은 공연의 배치도 갱신을 합친다

300건이 세 서버에 100건씩 도착한다고 가정한다. 첫 갱신이 끝나기 전에 모든 요청이 같은 캐시 미스를 봤다면 각 서버에서 E1을 처음 조회한 작업만 DB에 보내고 나머지 99건은 그 결과를 공유할 수 있다.
이렇게 진행 중인 작업을 키별로 합치는 방식을 single-flight라고 한다.

서버마다 진행 중인 작업 목록이 다르므로 이 조건에서는 DB 조회가 세 건까지 나갈 수 있다. DB에 들어가기 직전에 공유 캐시를 다시 읽으면 다른 서버가 먼저 채운 결과를 사용할 수도 있다. 실패나 제한 시간
초과로 새 갱신이 시작되면 전체 조회 횟수는 더 늘어날 수 있다.

### 이전 값이 다시 저장되는 순서를 살펴본다

1. 조회 작업이 A01을 `AVAILABLE`로 읽고 잠시 멈춘다.
2. 민지가 H1을 커밋하고 기존 캐시를 무효화한다.
3. 멈췄던 작업이 옛 배치도를 다시 저장한다. 준호의 화면에 A01이 비어 보일 수 있다.
4. 준호가 선점을 요청하면 PostgreSQL의 현재 H1을 기준으로 `409`를 반환하고 화면은 상태를 갱신한다.

반대로 배치도의 48석이 모두 `HELD`라도 만료 후 좌석이 다시 열릴 수 있다. 애플리케이션의 로컬 캐시에서 매진으로 조기 차단하려면 재판매가 없고 원본에서 판매 종료까지 확인된 행사여야 한다.

> [!NOTE]
> **공식
문서** [Microsoft · Cache-Aside](https://learn.microsoft.com/en-us/azure/architecture/patterns/cache-aside) · [Cloudflare · Request Collapsing](https://developers.cloudflare.com/cache/concepts/default-cache-behavior/#request-collapsing) · [RFC 5861 · Stale-While-Revalidate](https://www.rfc-editor.org/rfc/rfc5861.html#section-3) · [Redis · EXPIRE](https://redis.io/docs/latest/commands/expire/)

## 2. 입장 허용량은 짧은 원자 연산으로 갱신한다

대기실을 붙이기 전에는 새 선점 시도가 예매 API에 들어올 때 잔여 허용량을 확인한다. 예를 들어 E1에서 이 구간에 한 번만 더 허용할 수 있다. 두 API 서버가 각각 남은 값 1을 읽고 둘 다 통과시키는 일이
없도록 잔여량 확인과 차감을 한 번에 실행한다.

```lua
local left = tonumber(redis.call('GET', KEYS[1]) or '0')
if left < 1 then
    return 0
end
redis.call('DECR', KEYS[1])
return 1
```

운영자가 정한 시간 구간별 키를 제한기가 미리 초기화한다고 가정한다. 키가 없으면 허용하지 않는다. 남은 값이 1인 키에 두 번 실행하면 반환값은 1과 0이고 잔여량은 0이다. 차감 직후 좌석 경합에서 패하더라도
이미 DB 작업을 수행했으므로 시도량을 다시 더하지 않는다.

이 스크립트는 입장 여부만 결정한다. 요청 키 재사용과 좌석 소유권은 별도로 확인한다. 대기실에서는 입장권 발급량과 실제 좌석 요청량을 별도 예산으로 관리해 같은 카운터에서 두 번 빼지 않는다.

> [!NOTE]
> **공식
문서** [Redis · Scripting with Lua](https://redis.io/docs/latest/develop/programmability/eval-intro/) · [Redis · DECR](https://redis.io/docs/latest/commands/decr/) · [Google SRE · Handling Overload](https://sre.google/sre-book/handling-overload/) · [PostgreSQL 18 · Row-Level Locks](https://www.postgresql.org/docs/18/explicit-locking.html)

## 3. 캐시 만료와 제한 저장소 장애를 따로 시험한다

| 주입할 조건                | 관찰할 값                                               | 실패로 볼 징후                                                   |
|----------------------------|---------------------------------------------------------|------------------------------------------------------------------|
| 동일 키에 300건 동시 조회  | 기본 캐시, single-flight, SWR 각각의 원본 조회 수와 p95 | 유예 구간에서도 대부분의 요청이 DB 결과를 기다린다.              |
| 2초부터 5초까지 갱신 실패  | 응답에 사용한 배치도의 나이                             | 5초가 지난 값을 계속 제공한다.                                   |
| Redis 중단, 동시 조회 10건 | DB 진입 수와 진입 전 거절 수                            | 보호 한도를 넘어 모든 요청이 DB로 몰린다.                        |
| 입장 저장소 장애           | 새 선점의 응답과 기존 결제 P1의 처리 결과               | 입장 자격을 확인하지 못했는데 선점하거나 기존 결제까지 중단한다. |

예를 들어 원본 조회 허용 슬롯이 4개이고 먼저 들어간 4건이 끝나기 전까지 추가 대기를 허용하지 않는다면, 서로 합칠 수 없는 조회 10건 중 6건을 DB 진입 전에 거절한다. 이 시험과 같은 키를 합치는 시험은
요청 구성이 다르다. Redis가 중단되면 새 입장은 `503`으로 막되 이미 접수한 결제의 확정과 환불은 DB 기록으로 계속 처리한다.

> [!NOTE]
> **공식
문서** [Microsoft · Cache-Aside](https://learn.microsoft.com/en-us/azure/architecture/patterns/cache-aside) · [Google SRE · Monitoring Distributed Systems](https://sre.google/sre-book/monitoring-distributed-systems/) · [Redis · Scripting with Lua](https://redis.io/docs/latest/develop/programmability/eval-intro/) · [Google SRE · Handling Overload](https://sre.google/sre-book/handling-overload/)
