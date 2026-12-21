# 브라우저부터 데이터베이스까지, 캐시는 어디에 둘까

캐시는 데이터나 연산 결과를 다시 쓰기 위해 보관하는 사본이다. 응답이 느리면 같은 요청이 어디에서 반복되는지 확인하고, 그 구간의 전송·조회·연산 비용을 줄일 수 있는 위치에 캐시를
둔다. [자원 관리 · 데이터 사본 유지](https://ptgmedia.pearsoncmg.com/images/9780138108021/samplepages/9780138108021_Sample.pdf#page=29) · [Microsoft · 로컬 캐시와 공유 캐시](https://learn.microsoft.com/en-us/azure/architecture/best-practices/caching)

## 1. 요청 경로에서 다섯 캐시의 역할을 구분한다

브라우저와 CDN은 HTTP 응답을, 애플리케이션의 로컬·공유 캐시는 데이터와 연산 결과를, DB 버퍼는 테이블과 인덱스의 페이지를 재사용한다. 앞단에서 요청에 답할 수 있으면 그 요청은 뒷단까지 가지
않는다. [RFC 9111 · 응답 재사용과 신선도](https://www.rfc-editor.org/rfc/rfc9111.html#section-4) · [Microsoft · 로컬 캐시와 공유 캐시](https://learn.microsoft.com/en-us/azure/architecture/best-practices/caching) · [MySQL 8.0 · InnoDB 버퍼 풀](https://dev.mysql.com/doc/refman/8.0/en/innodb-buffer-pool.html)

![캐시 가능한 요청은 브라우저에서 재사용할 응답이 없으면 CDN 엣지로, 엣지에서도 미스면 애플리케이션으로 간다. 애플리케이션은 로컬 캐시에서 미스가 나면 공유 캐시를 조회하고, 거기에도 없으면 DB에 쿼리한다. DB 버퍼에서 페이지를 찾지 못하면 저장 계층에 읽기를 요청한다.](image/16_cache_layers_on_the_request_path.png)

| 위치                   | 저장하는 것                                        | 적중 시 줄이는 비용            | 관리 주체                                                                                                                          |
|------------------------|----------------------------------------------------|--------------------------------|------------------------------------------------------------------------------------------------------------------------------------|
| 브라우저               | 이미지·JS·CSS 등의 HTTP 응답                       | 반복 요청과 전송량             | 서버의 응답 헤더와 브라우저 정책 [RFC 9111 · 응답 재사용과 신선도](https://www.rfc-editor.org/rfc/rfc9111.html#section-4)          |
| CDN 엣지               | 정적 파일이나 여러 사용자가 공유해도 되는 API 응답 | 원본까지의 왕복과 원본 요청 수 | 응답 헤더와 CDN 설정 [MDN · HTTP 공유 캐시](https://developer.mozilla.org/en-US/docs/Web/HTTP/Guides/Caching#shared_cache)         |
| 애플리케이션 로컬 캐시 | 설정·코드 목록 등 프로세스별 사본                  | 공유 캐시나 DB 조회, 반복 연산 | 애플리케이션 코드 [Microsoft · 로컬 캐시와 공유 캐시](https://learn.microsoft.com/en-us/azure/architecture/best-practices/caching) |
| 애플리케이션 공유 캐시 | 상품 정보·조회 결과 등 여러 인스턴스가 읽는 데이터 | 반복 DB 조회와 원본 부하       | 애플리케이션 코드와 캐시 서버 [Redis · 캐시 어사이드](https://redis.io/docs/latest/develop/use-cases/cache-aside/)                 |
| DB 버퍼                | 테이블·인덱스 페이지                               | 저장 장치에서 읽는 작업        | DB 엔진과 버퍼 설정 [MySQL 8.0 · InnoDB 버퍼 풀](https://dev.mysql.com/doc/refman/8.0/en/innodb-buffer-pool.html)                  |

## 2. 브라우저와 CDN은 HTTP 응답을 재사용한다

브라우저에 유효한 응답이 있고 재검증이 필요 없으면 네트워크 요청 없이 재사용할 수 있다. 파일 내용이 바뀔 때 URL에 붙인 해시도 바꾸는 이미지·JS·CSS에는 긴 max-age를 적용할 수
있다. [RFC 9111 · 응답 재사용과 신선도](https://www.rfc-editor.org/rfc/rfc9111.html#section-4) · [MDN · 정적 파일의 캐시 키 변경](https://developer.mozilla.org/en-US/docs/Web/HTTP/Guides/Caching#cache_busting)

CDN은 여러 사용자가 써도 되는 응답을 가까운 엣지에서 보낸다. Cache-Control의 s-maxage는 공유 캐시에서 max-age보다 우선한다. 사용자별 응답에는 Cache-Control의 private를
지정하고 실제 CDN 정책에서도 공유 캐시를 우회하는지
확인한다. [MDN · HTTP 공유 캐시](https://developer.mozilla.org/en-US/docs/Web/HTTP/Guides/Caching#shared_cache) · [RFC 9111 · Cache-Control](https://www.rfc-editor.org/rfc/rfc9111.html#section-5.2.2)

## 3. 애플리케이션은 로컬과 공유 캐시를 선택한다

로컬 캐시는 프로세스 메모리에서 읽으므로 네트워크 호출이 없다. 여러 인스턴스가 운영되면 각자 메모리를 쓰고 원본 변경 뒤 서로 다른 값을 반환할 수 있다. 공유 캐시는 여러 인스턴스가 같은 사본을 쓰지만 조회할 때
네트워크 왕복이
생긴다. [Microsoft · 로컬 캐시와 공유 캐시](https://learn.microsoft.com/en-us/azure/architecture/best-practices/caching) · [Microsoft · 캐시 어사이드](https://learn.microsoft.com/en-us/azure/architecture/patterns/cache-aside)

두 캐시를 함께 두는 상품 조회를 예로 들면, 애플리케이션이 로컬 캐시를 먼저 읽고 없으면 Redis 같은 공유 캐시를 조회한다. 거기에도 없으면 DB에서 읽은 결과를 두 캐시에 채운 뒤 응답한다. 만료 시간과 원본
갱신 시 무효화 정책은 두 캐시의 사본 각각에
적용한다. [Microsoft · 로컬 캐시와 공유 캐시](https://learn.microsoft.com/en-us/azure/architecture/best-practices/caching) · [Microsoft · 캐시 어사이드](https://learn.microsoft.com/en-us/azure/architecture/patterns/cache-aside) · [Redis · 캐시 어사이드](https://redis.io/docs/latest/develop/use-cases/cache-aside/)

## 4. DB 버퍼는 쿼리가 읽을 페이지를 재사용한다

MySQL 8.0의 InnoDB 버퍼 풀과 PostgreSQL 18의 shared_buffers는 DB 페이지를 메모리에 둔다. 페이지가 메모리에 있으면 읽기 I/O를 줄일 수 있고, 쿼리의 필터·조인·정렬은 실행
계획에 따라
수행된다. [MySQL 8.0 · InnoDB 버퍼 풀](https://dev.mysql.com/doc/refman/8.0/en/innodb-buffer-pool.html) · [PostgreSQL 18 · shared_buffers](https://www.postgresql.org/docs/18/runtime-config-resource.html#GUC-SHARED-BUFFERS) · [MySQL 8.0 · EXPLAIN](https://dev.mysql.com/doc/refman/8.0/en/explain.html)

디스크 읽기가 잦으면 버퍼 적중률과 실제 저장 장치 읽기량을 함께 본다. PostgreSQL의 읽기 통계에는 운영체제 페이지 캐시에서 충족된 읽기도 들어갈 수 있다. 실행 계획에 불필요한 스캔이 보이면 애플리케이션
캐시를 추가하기 전에 쿼리와 인덱스를
점검한다. [PostgreSQL 18 · I/O 통계](https://www.postgresql.org/docs/18/monitoring-stats.html) · [MySQL 8.0 · EXPLAIN](https://dev.mysql.com/doc/refman/8.0/en/explain.html) · [MySQL 8.0 · InnoDB 버퍼 지표](https://dev.mysql.com/doc/refman/8.0/en/innodb-buffer-pool.html)

## 5. 사본마다 만료와 장애 동작을 정한다

같은 상품 정보라도 브라우저의 HTTP 응답과 애플리케이션의 객체로 중복 저장될 수 있다. 메모리와 저장 공간을 쓰고, 층마다 만료와 무효화 방법도 다르다. CDN에서 응답을 삭제해도 브라우저에 남은 응답은 자체
캐시 정책에 따라 다시 쓰일 수
있다. [Microsoft · 로컬 캐시와 공유 캐시](https://learn.microsoft.com/en-us/azure/architecture/best-practices/caching) · [MDN · CDN 무효화](https://developer.mozilla.org/en-US/docs/Web/HTTP/Guides/Caching#more_about_managed_caches) · [RFC 9111 · 응답 재사용과 신선도](https://www.rfc-editor.org/rfc/rfc9111.html#section-4)

원본을 갱신한 뒤 캐시를 무효화하는 경우에도 층별로 변경이 언제 보이는지 확인한다. 캐시 장애나 재시작으로 미스가 늘면 DB 요청이 급증할 수 있다. 원본으로 우회할 요청은 DB가 감당할 수 있는 범위로 제한하고,
초과 시 어떤 응답을 줄지
정한다. [Microsoft · 캐시 어사이드](https://learn.microsoft.com/en-us/azure/architecture/patterns/cache-aside) · [Google SRE · 빈 캐시와 과부하](https://sre.google/sre-book/addressing-cascading-failures/#slow-startup-and-cold-caching)

## 6. 병목과 같은 구간에서 적용 효과를 측정한다

브라우저의 반복 다운로드가 문제라면 브라우저가 보낸 네트워크 요청 수와 받은 바이트를 확인한다. CDN은 엣지 적중률과 원본 요청 수를, 애플리케이션은 로컬·공유 캐시별 적중률과 DB 조회 수를 함께 본다. 적중률을
계산할 때는 각 캐시에 실제로 도달한 조회를 분모로
삼는다. [RFC 9111 · 응답 재사용과 신선도](https://www.rfc-editor.org/rfc/rfc9111.html#section-4) · [MDN · HTTP 공유 캐시](https://developer.mozilla.org/en-US/docs/Web/HTTP/Guides/Caching#shared_cache) · [Redis · 캐시 어사이드](https://redis.io/docs/latest/develop/use-cases/cache-aside/)

적용 전후에는 같은 요청 구성과 유입률, 같은 측정 구간과 백분위로 응답 시간을 비교한다. 평상시 적중률에 더해 원본을 바꾼 뒤 새 값이 보이기까지의 시간, 캐시가 비었을 때의 원본 요청량과 오류율도
확인한다. [Google Cloud · 부하 테스트](https://docs.cloud.google.com/load-balancing/docs/backend-service-load-testing#capacity-planning-versus-overload-testing) · [Google SRE · 지연 집계와 측정 범위](https://sre.google/sre-book/service-level-objectives/#aggregation) · [Microsoft · 캐시 어사이드](https://learn.microsoft.com/en-us/azure/architecture/patterns/cache-aside) · [Google SRE · 빈 캐시와 과부하](https://sre.google/sre-book/addressing-cascading-failures/#slow-startup-and-cold-caching)
