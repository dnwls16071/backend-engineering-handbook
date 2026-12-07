# 하나로 부족할 때 어떤 사본을 늘릴까

연산 사본은 같은 기능을 수행하는 인스턴스에 요청을 나눈다. 데이터 사본은 읽기 복제본이나 캐시로 조회를 분산해 원본의 부하와 접근 지연을 줄인다. 어떤 자원이 병목인지, 사본을 늘린 뒤에도 무엇을 공유하는지 확인하고 적용할 전술을 고른다. [자원 관리의 연산 사본과 데이터 사본](https://ptgmedia.pearsoncmg.com/images/9780138108021/samplepages/9780138108021_Sample.pdf#page=29)

## 1. 채점 인스턴스를 여러 개 두고 요청을 나눈다

가상의 온라인 시험 서비스는 답안을 정상적으로 저장하지만 시험 종료 직전 채점 API가 느려진다. 짧은 피크에 초당 60건까지 도착하고, CPU가 포화된 채점 인스턴스 한 대의 최대 처리량은 초당 25건이라고 가정한다. 피크 시험에서 채점 API의 서버 측 p95는 5초이고 목표는 1초 이하다.

로드 밸런서가 같은 채점 기능을 수행하는 인스턴스 3대에 요청을 나눈다. 각 인스턴스가 초당 25건을 처리하고 공유 DB와 로드 밸런서에 여유가 있다고 가정하면 총 처리 용량은 초당 75건이다. 피크인 초당 60건이 고르게 분산되면 각 인스턴스에 초당 약 20건이 들어간다. [로드 밸런서 패턴](https://ptgmedia.pearsoncmg.com/images/9780138108021/samplepages/9780138108021_Sample.pdf#page=30)

## 2. 인스턴스가 빠졌을 때 남는 용량을 확인한다

다음 요청을 어느 인스턴스가 받아도 처리할 수 있도록, 답안과 채점 결과는 공유 DB에 저장하고 인스턴스가 이어서 처리하는 데 필요한 세션 상태는 공용 저장소에서 읽는다. 채점 서버를 늘리면 공유 DB의 쿼리·연결 대기나 로드 밸런서의 처리 한도가 다음 병목이 될 수 있다. 해당 구성 요소의 부하와 장애 시 우회 경로까지 확인한다. [Microsoft · 수평 확장 설계](https://learn.microsoft.com/en-us/azure/architecture/guide/design-principles/scale-out) · [로드 밸런서의 병목과 장애점](https://ptgmedia.pearsoncmg.com/images/9780138108021/samplepages/9780138108021_Sample.pdf#page=30)

한 대가 빠지면 남은 두 대의 용량은 초당 50건으로 줄어 피크 유입 60건보다 낮아진다. 장애 상황에서도 같은 목표를 지켜야 한다면 남은 인스턴스와 공유 자원에 필요한 여유를 계산하고, 한 대를 제외한 상태에서 지연과 오류율을 다시 측정한다. [Google SRE · 장애와 과부하 시험](https://sre.google/sre-book/addressing-cascading-failures/#test-until-failure-and-beyond)

![가상 채점 서비스는 인스턴스 3대가 모두 동작할 때 초당 75건을 처리할 수 있다. 한 대가 빠지면 초당 50건으로 줄어 피크 유입 60건에 못 미친다.](image/13_capacity_after_instance_loss.png)

## 3. 읽기 복제본과 캐시는 조회 패턴에 맞춰 고른다

| 구분 | 읽기 복제본 | 캐시 |
| --- | --- | --- |
| 잘 맞는 조회 | 목록·검색·통계처럼 다양한 읽기 질의가 원본 DB에 몰린다. | 인기 도서 상세처럼 같은 데이터를 반복해서 읽는다. |
| 사본에 담는 데이터 | 복제 설정 범위의 DB 데이터 | 조회에 자주 쓰는 일부 데이터 |
| 반영 방식 | DB가 원본의 변경을 복제본에 반영한다. | 애플리케이션이 적재하고 갱신·무효화·만료 정책을 적용한다. |
| 확인할 지표 | 원본과 복제본의 읽기량, 복제 지연, 저장 비용 | 적중률, 원본 읽기량, 갱신 반영 지연, 메모리 비용 |

MySQL 8.4의 소스·복제본 구성에서는 원본으로 쓰기를 보내고, 복제 지연을 허용할 수 있는 읽기를 복제본으로 분산할 수 있다. 복제는 기본적으로 비동기여서 원본에 방금 반영된 값이 복제본에는 아직 없을 수 있다. 쓰기 직후 확인처럼 최신 값이 필요한 조회는 원본으로 보내는 경로를 둔다. 읽기 특성이 섞여 있으면 복제본과 캐시를 함께 사용할 수 있다. [MySQL 8.4 · 복제](https://dev.mysql.com/doc/refman/8.4/en/replication.html) · [MySQL 8.4 · 읽기 부하 분산](https://dev.mysql.com/doc/refman/8.4/en/replication-solutions-scaleout.html)

## 4. 반복 조회에는 캐시를 먼저 읽는다

가상의 전자책 서비스에서는 인기 도서 상세에 초당 1,200건의 읽기가 몰리고 원본 DB CPU가 90%에 이른다. 같은 도서의 반복 조회가 많고 상세 정보의 변경이 드물어 캐시 어사이드(Cache-Aside)를 적용한다. [Microsoft · 캐시 어사이드 패턴](https://learn.microsoft.com/en-us/azure/architecture/patterns/cache-aside)

1. 도서 API가 Redis 같은 캐시에서 도서 ID로 상세 정보를 찾는다.
2. 캐시에 값이 있으면 그대로 응답한다.
3. 값이 없으면 원본 DB에서 읽어 캐시에 저장하고 응답한다. [Redis · 캐시 어사이드](https://redis.io/docs/latest/develop/use-cases/cache-aside/)

적중률이 약 94%이고 미스마다 원본에서 한 번 읽는다고 가정하면, 원본 읽기량은 1,200 × 0.06 = 72건/초로 약 70건/초다. 이 계산은 캐시를 거치는 상세 조회만을 대상으로 한다. 적용 효과는 같은 부하에서 캐시 적중률, 원본 읽기량, 서버 측 p95를 직접 비교한다. [Google Cloud · 부하 테스트와 처리량](https://docs.cloud.google.com/load-balancing/docs/backend-service-load-testing#capacity-planning-versus-overload-testing)

![읽기 복제본 방식에서는 쓰기와 최신 조회를 원본 DB로, 지연이 허용되는 조회를 복제본으로 보낸다. 캐시 어사이드에서는 먼저 캐시를 조회하고, 미스일 때 원본을 읽어 캐시에 적재한 뒤 응답한다.](image/13_read_replica_and_cache_paths.png)

## 5. 사본의 값이 늦게 반영되는 동안을 설계한다

도서 소개나 목차에는 허용할 갱신 지연을 정한다. 가격·재고처럼 최신 값이 필요한 조회는 그 조건을 지킬 수 있는 경로로 보낸다. 캐시에는 만료 시간(TTL)을 두고, 도서 정보가 원본에 반영되면 관련 항목을 무효화한다. TTL이 남아 있는 동안 이전 값이 반환될 수 있으므로 변경 직후의 조회와 무효화 실패도 시험한다. [Microsoft · 캐시 만료와 일관성](https://learn.microsoft.com/en-us/azure/architecture/patterns/cache-aside#problems-and-considerations)

인기 항목이 만료되거나 캐시 장애로 원본에 직접 조회가 몰리는 상황을 별도로 시험한다. 동일 키의 재적재를 한 요청으로 모으는 방식 등을 검토하고, 피크 때 원본의 처리량과 지연이 어디까지 버티는지 확인한다. [Redis · 캐시 미스 집중 완화](https://redis.io/docs/latest/develop/use-cases/cache-aside/) · [Google SRE · 과부하 시험](https://sre.google/sre-book/addressing-cascading-failures/#test-until-failure-and-beyond)

## 6. 같은 피크 부하에서 지연과 비용을 함께 본다

| 가상 사례 | 서버 측 p95 목표 | 적용 전후 예시 | 함께 검증할 항목 |
| --- | --- | --- | --- |
| 온라인 시험 채점 · 연산 사본 | 1초 이하 | 5초 → 0.6초 | 인스턴스별 요청 분배와 피크 CPU 약 95% → 약 80%, 공유 DB 부하, 인스턴스 비용 3배와 로드 밸런서 비용 |
| 도서 상세 조회 · 데이터 사본 | 300 ms 이하 | 900 ms → 180 ms | 캐시 적중률 약 94%, 원본 읽기 1,200건/초 → 약 70건/초, 변경 반영 지연과 무효화 동작 |

전후의 유입률과 요청 구성, 측정 시작점과 끝점을 맞춘다. 채점은 한 대가 빠진 피크를, 도서 조회는 갱신 직후와 캐시 장애 중 원본 부하를 추가로 확인한다. [Google Cloud · 부하 테스트와 용량 계획](https://docs.cloud.google.com/load-balancing/docs/backend-service-load-testing#capacity-planning-versus-overload-testing)
