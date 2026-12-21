# 애플리케이션은 무엇을 어디에 캐싱할까

애플리케이션 캐시는 반복 DB 조회와 연산을 줄인다. 같은 화면의 데이터라도 재사용 빈도, 원본 조회 비용, 변경 빈도와 허용할 수 있는 갱신 지연에 따라 저장 위치와 만료 정책을 다르게
정한다. [Microsoft · 캐시 대상과 배치](https://learn.microsoft.com/en-us/azure/architecture/best-practices/caching) · [Microsoft · 캐시 어사이드](https://learn.microsoft.com/en-us/azure/architecture/patterns/cache-aside)

## 1. 도서 상세에서 반복되는 DB 조회를 찾는다

가상의 온라인 서점은 피크에 비로그인과 로그인 도서 상세 요청을 각각 초당 800건 받는다. 한 요청에 도서 정보·가격·재고를 한 번씩 조회하고, 로그인 요청은 회원 혜택도 조회한다. 캐시를 쓰기 전 원본 DB는
800 × 3 + 800 × 4 = 5,600건/초를 받는다. 가정한 처리 한계는 6,500건/초이고, 서버 측 p95는 1.2초로 목표인 300 ms를
넘는다. [Microsoft · 캐시 대상과 배치](https://learn.microsoft.com/en-us/azure/architecture/best-practices/caching) · [Google SRE · 지연 집계와 측정 범위](https://sre.google/sre-book/service-level-objectives/#aggregation)

캐시 어사이드(Cache-Aside)는 애플리케이션이 캐시를 먼저 조회하고, 적중하면 저장한 값을 반환하는 방식이다. 미스가 나면 원본 DB를 조회해 캐시에 채운 뒤 응답한다. 반복 조회가 캐시에서 끝나면 DB 조회
비용과 원본에서의 대기를 줄일 수
있다. [Microsoft · 캐시 어사이드](https://learn.microsoft.com/en-us/azure/architecture/patterns/cache-aside) · [Redis · 캐시 어사이드](https://redis.io/docs/latest/develop/use-cases/cache-aside/) · [Microsoft · 캐시 대상과 배치](https://learn.microsoft.com/en-us/azure/architecture/best-practices/caching)

## 2. 상품 화면과 구매 단계에 필요한 값이 다르다

재사용 빈도와 원본 조회 비용이 높으면 캐시 효과가 커질 수 있다. 변경이 잦으면 갱신 비용과 이전 값이 보이는 시간을 함께 따진다. 이 서점은 도서 상세를 데이터 종류별로 나누고, 다음 TTL과 원본 확인 시점을
가정한다. [Microsoft · 캐시 대상과 배치](https://learn.microsoft.com/en-us/azure/architecture/best-practices/caching) · [Microsoft · 캐시 어사이드](https://learn.microsoft.com/en-us/azure/architecture/patterns/cache-aside)

| 데이터    | 캐시 위치와 갱신 정책                                                                             | 최신성 기준                                                                                                                                                                                                                                                                                     |
|-----------|---------------------------------------------------------------------------------------------------|-------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| 도서 정보 | 공유 캐시에 보조 TTL 1시간을 두고 변경 시 키를 지운다. 인기 도서는 로컬 캐시에도 TTL 30초로 둔다. | 상세 화면에서 변경 전 소개가 잠시 보이는 것을 허용한다. [Microsoft · 캐시 대상과 배치](https://learn.microsoft.com/en-us/azure/architecture/best-practices/caching) · [Microsoft · 캐시 어사이드](https://learn.microsoft.com/en-us/azure/architecture/patterns/cache-aside)                    |
| 가격      | 상세 화면의 표시값을 공유 캐시에 보조 TTL 5분으로 두고 가격 변경 시 키를 지운다.                  | 결제 가격은 원본에서 확인한다. [Microsoft · 캐시 대상과 배치](https://learn.microsoft.com/en-us/azure/architecture/best-practices/caching) · [Microsoft · 쓰기 시 캐시 일관성](https://learn.microsoft.com/en-us/azure/architecture/best-practices/caching#keep-the-cache-consistent-on-writes) |
| 재고      | 재고 있음·품절 임박 같은 표시값만 공유 캐시에 TTL 5초로 둔다.                                     | 주문에 필요한 재고는 원본에서 확인한다. [Microsoft · 캐시 대상과 배치](https://learn.microsoft.com/en-us/azure/architecture/best-practices/caching) · [Microsoft · 캐시 어사이드](https://learn.microsoft.com/en-us/azure/architecture/patterns/cache-aside)                                    |
| 회원 혜택 | 사용자별 재사용이 적다는 가정으로 원본에서 조회한다.                                              | 요청마다 사용자 권한과 혜택을 확인한다. [Microsoft · 캐시 어사이드](https://learn.microsoft.com/en-us/azure/architecture/patterns/cache-aside)                                                                                                                                                  |

도서 1024의 정보·가격·재고 표시값을 book:1024:info, book:1024:price, book:1024:stock처럼 분리하면 바뀐 항목만 지울 수 있다. 사용자별 값을 캐싱하는 경우에는 사용자 ID를
키에 포함해 사본을 구분하고, 그 값을 읽을 권한도 요청마다 확인한다. 민감한 정보는 공유 캐시를 피하고 원본에서 조회하는 방식을 우선
검토한다. [Microsoft · 캐시 대상과 배치](https://learn.microsoft.com/en-us/azure/architecture/best-practices/caching) · [Microsoft · 캐시 어사이드](https://learn.microsoft.com/en-us/azure/architecture/patterns/cache-aside)

## 3. 로컬 캐시와 공유 캐시를 필요한 곳에 둔다

로컬 캐시는 인스턴스의 프로세스 메모리에서 읽어 네트워크 왕복을 줄인다. 대신 인스턴스마다 사본과 메모리 사용량이 생기고, 프로세스가 재시작되면 빈 캐시로 시작한다. Redis 같은 공유 캐시를 쓰면 여러 인스턴스가
같은 항목을 재사용하지만, 네트워크 왕복과 별도 캐시 서비스 운영이
필요하다. [Microsoft · 캐시 대상과 배치](https://learn.microsoft.com/en-us/azure/architecture/best-practices/caching) · [Amazon Builders’ Library · 캐시 운영과 장애 대응](https://aws.amazon.com/builders-library/caching-challenges-and-strategies/) · [Redis · 캐시 어사이드](https://redis.io/docs/latest/develop/use-cases/cache-aside/)

이 서점에서는 도서 상세 API 인스턴스 4대가 인기 도서 정보에 한해 로컬 캐시 → 공유 캐시 → 원본 DB 순서로 확인한다. 공유 캐시에 적중하면 로컬도 채울 수 있다. 원본에서 읽었다면 두 계층에 적재한다.
공유 키만 지우면 각 로컬 사본은 자체 TTL까지 남을 수 있으므로, 이전 값이 잠시 보여도 되는 도서 정보에 이 경로를
적용한다. [Microsoft · 캐시 대상과 배치](https://learn.microsoft.com/en-us/azure/architecture/best-practices/caching) · [Microsoft · 캐시 어사이드](https://learn.microsoft.com/en-us/azure/architecture/patterns/cache-aside)

## 4. 원본을 갱신한 뒤 무효화하고 TTL을 둔다

쓰기 시 무효화는 DB 갱신을 커밋한 뒤 캐시 키를 지우는 순서로 처리한다. 키를 먼저 지우면 그 사이에 들어온 조회가 아직 바뀌지 않은 DB에서 이전 값을 읽어 캐시를 다시 채울 수 있다. 커밋을 먼저 해도 캐시
삭제가 실패하거나 먼저 시작한 조회가 늦게 끝나면 이전 값이 남을 수
있다. [Microsoft · 캐시 어사이드](https://learn.microsoft.com/en-us/azure/architecture/patterns/cache-aside) · [Microsoft · 쓰기 시 캐시 일관성](https://learn.microsoft.com/en-us/azure/architecture/best-practices/caching#keep-the-cache-consistent-on-writes) · [USENIX · 무효화와 이전 값 재적재 경합](https://www.usenix.org/system/files/conference/nsdi13/nsdi13-final170_update.pdf#page=4)

![조회 A가 원본 DB에서 가격 v1을 읽고 적재 직전에 지연된다. 갱신 B가 DB에 v2를 커밋하고 공유 캐시의 가격 키를 지운 뒤, A가 v1을 뒤늦게 적재한다. 이때 원본에는 v2가, 캐시에는 v1이 남는다.](image/19_cache_invalidation_and_stale_refill_race.png)

TTL은 캐시에 한 번 저장된 사본의 만료 기준이다. 너무 짧으면 원본 재조회가 늘고, 너무 길면 이전 값이 오래 남을 수 있다. 다른 시스템이 무효화 없이 DB를 갱신하거나 아직 반영되지 않은 읽기 복제본에서 이전
값을 가져오면 새 TTL로 다시 캐싱될 수 있다. 허용할 갱신 지연은 원본 변경부터 새 값이 보일 때까지 따로
측정한다. [Microsoft · 캐시 어사이드](https://learn.microsoft.com/en-us/azure/architecture/patterns/cache-aside) · [AWS · 만료 시간과 갱신 전략](https://docs.aws.amazon.com/AmazonElastiCache/latest/dg/Strategies.html#Strategies.WithTTL)

쓰기 직후 새 값이 필요한 읽기 경로에서는 원본과 캐시를 같은 쓰기에서 동기적으로 갱신하는 write-through를 검토할 수 있다. 두 갱신 성공을 확인한 뒤 응답하면 쓰기 경로가 길어지고 한쪽만 성공한 경우의
복구도 필요하다. 이 서점은 상세 화면의 짧은 지연을 허용해 쓰기 시 무효화를 택하고, 결제·주문에서는 원본을
조회한다. [Microsoft · 쓰기 시 캐시 일관성](https://learn.microsoft.com/en-us/azure/architecture/best-practices/caching#keep-the-cache-consistent-on-writes) · [AWS · Write-through](https://docs.aws.amazon.com/AmazonElastiCache/latest/dg/Strategies.html#Strategies.WriteThrough)

## 5. 동시 만료와 공유 캐시 장애에서 원본을 보호한다

인기 도서 한 권에 초당 800건이 도착하고 만료 후 다시 채우는 데 0.1초가 걸린다면, 그동안 각 미스가 독립적으로 원본을 읽을 때 약 80건의 조회가 몰린다. 이 현상을 캐시 스탬피드(cache
stampede)라고 한다. 같은 키의 동시 미스를 요청 병합으로 묶어 한 조회 결과를 나눠 쓸 수 있다. 병합 범위가 프로세스 하나라면 여러 인스턴스가 각각 원본을 조회할 수
있다. [Amazon Builders’ Library · 캐시 운영과 장애 대응](https://aws.amazon.com/builders-library/caching-challenges-and-strategies/) · [Redis · 캐시 어사이드](https://redis.io/docs/latest/develop/use-cases/cache-aside/)

![가상 인기 도서의 캐시를 다시 채우는 0.1초 동안 초당 800건이 들어오면 약 80건이 미스한다. 각각 원본을 조회하면 약 80회가 발생한다. 하나의 병합 범위에서 대표 조회 한 번이 성공하면 나머지는 그 결과를 기다려 함께 쓴다.](image/19_cache_stampede_and_request_coalescing.png)

이전 값을 임시로 제공해도 되는 항목에는 soft TTL과 hard TTL을 둘 수 있다. soft TTL이 지나면 갱신을 시도하고, 원본이 응답하지 않을 때는 hard TTL에 도달하기 전까지 저장된 값을
사용한다. [Amazon Builders’ Library · 캐시 운영과 장애 대응](https://aws.amazon.com/builders-library/caching-challenges-and-strategies/)

같은 피크 부하에서 공유 캐시가 멈추고 로컬 캐시가 도서 정보 조회의 95%를 계속 처리한다고 가정하면 원본 조회는 5,600 − 1,600 × 0.95 = 4,080건/초다. 로컬 캐시까지 비면 5,600건/초로
돌아간다. 정상 운영 수치만 보고 DB 처리 한계를 6,500건에서 3,000건/초로 줄이면 두 장애 상태 모두 새 한계를
넘는다. [Amazon Builders’ Library · 캐시 운영과 장애 대응](https://aws.amazon.com/builders-library/caching-challenges-and-strategies/) · [Google SRE · 빈 캐시와 과부하](https://sre.google/sre-book/addressing-cascading-failures/#slow-startup-and-cold-caching)

![같은 피크 부하에서 우회 상한을 적용하기 전 원본 조회량은 가상 예시의 정상 상태에서 1,360건/초다. 공유 캐시 장애 중 로컬에서 도서 정보의 95%를 처리하면 4,080건/초, 로컬도 비면 5,600건/초다. 두 장애 상태에서 축소한 DB의 3,000건/초 한계를 초과한다.](image/19_origin_load_after_shared_cache_failure.png)

장애 우회 요청은 원본의 처리 여유에 맞춰 상한을 두고, 초과 시 일부 요청을 거절하거나 화면의 일부 항목만 제공한다. 서킷 브레이커는 원본 호출이 계속 실패할 때 호출을 잠시 중단한다. 캐시를 끈 상태에서도 원본
요청 상한이 실제로 동작하는지
시험한다. [Amazon Builders’ Library · 캐시 운영과 장애 대응](https://aws.amazon.com/builders-library/caching-challenges-and-strategies/) · [Google SRE · 빈 캐시와 과부하](https://sre.google/sre-book/addressing-cascading-failures/#slow-startup-and-cold-caching) · [Microsoft · 서킷 브레이커](https://learn.microsoft.com/en-us/azure/architecture/patterns/circuit-breaker)

## 6. 성능 목표와 갱신 지연을 함께 검증한다

캐시가 채워진 상태에서 도서 정보·가격·재고 표시값의 로컬·공유 통합 적중률을 각각 95%, 90%, 80%로 가정한다. 미스마다 원본을 한 번 조회하면 세 항목에서 80 + 160 + 320건/초가 발생한다.
캐시를 쓰지 않는 회원 혜택 800건/초를 더하면 원본 조회는 5,600건/초에서 약 1,360건/초로 줄고, 기존 처리 한계 6,500건/초 대비 조회량은 약 86%에서 21%가
된다. [Amazon Builders’ Library · 캐시 운영과 장애 대응](https://aws.amazon.com/builders-library/caching-challenges-and-strategies/) · [Redis · 캐시 어사이드](https://redis.io/docs/latest/develop/use-cases/cache-aside/)

가상의 부하 시험에서 서버 측 p95가 1.2초에서 250 ms로 줄면 300 ms 목표를 충족한다. 같은 피크 유입량과 요청 구성에서 예열 상태를 밝혀 비교한다. 응답 시간, DB 조회량, 계층별 적중률과 용량에
따른 캐시 제거 건수를 보고, 가격 변경 후 이전 값이 얼마나 남는지와 결제 가격·주문 재고가 원본 기준인지도
확인한다. [Google SRE · 지연 집계와 측정 범위](https://sre.google/sre-book/service-level-objectives/#aggregation) · [Amazon Builders’ Library · 캐시 운영과 장애 대응](https://aws.amazon.com/builders-library/caching-challenges-and-strategies/) · [Microsoft · 캐시 어사이드](https://learn.microsoft.com/en-us/azure/architecture/patterns/cache-aside)
