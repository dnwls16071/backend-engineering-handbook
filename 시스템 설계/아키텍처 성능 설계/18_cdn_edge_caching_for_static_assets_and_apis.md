# CDN 엣지에서 어디까지 응답할까

CDN은 여러 사용자가 재사용할 수 있는 HTTP 응답을 사용자와 가까운 엣지에 보관한다. 엣지에서 응답이 끝나면 원본까지의 왕복과 원본의 반복 처리를 줄일 수 있다. 무엇을 얼마나 오래 공유할지는 응답이 사용자마다
달라지는지, 이전 값을 얼마나 허용할 수 있는지에 따라
정한다. [Microsoft · 정적 콘텐츠 호스팅](https://learn.microsoft.com/en-us/azure/architecture/patterns/static-content-hosting) · [RFC 9111 · 공유 캐시의 응답 재사용](https://www.rfc-editor.org/rfc/rfc9111.html#section-4)

## 1. 원본에 반복해서 가는 요청을 엣지에서 줄인다

가상의 공연 예매 서비스는 서울 리전의 원본에서 공연 페이지를 제공한다. 서울·부산·도쿄에서 페이지를 열 때마다 포스터·JS·CSS 등 정적 파일 8건과 공연 상세·잔여 좌석 API 2건을 요청한다고 가정한다.
CDN이 없고 브라우저 캐시도 참여하지 않으면 페이지를 열 때마다 10건이 원본에
도달한다. [Microsoft · 정적 콘텐츠 호스팅](https://learn.microsoft.com/en-us/azure/architecture/patterns/static-content-hosting)

신선하고 재사용 가능한 사본이 엣지에 있으면 HIT로 응답한다. 사본이 없는 MISS나 신선도가 지난 응답의 재검증에는 상위 캐시 또는 원본 요청이 필요할 수 있다. 원본에서 새 응답을 받으면 응답 헤더와 CDN
규칙에 따라 저장 여부를
정한다. [RFC 9111 · 공유 캐시의 응답 재사용](https://www.rfc-editor.org/rfc/rfc9111.html#section-4) · [Cloudflare · 캐시 규칙](https://developers.cloudflare.com/cache/how-to/cache-rules/settings/)

동시 요청을 합치는 CDN도 있다. Cloudflare는 같은 데이터센터에 동일한 캐시 대상의 MISS가 동시에 들어오면 첫 요청을 원본으로 보내고, 나머지는 그 응답을 기다리게 할 수
있다. [Cloudflare · 동시 미스 병합](https://developers.cloudflare.com/cache/concepts/default-cache-behavior/#request-collapsing)

## 2. 정적 파일은 버전을 붙여 오래 재사용한다

포스터·JS·CSS처럼 공개된 정적 파일은 저장소와 CDN에서 제공할 수 있다. 파일 내용을 바꿀 때 app.3f9a2c.js에서 app.81d0e7.js처럼 파일명도 바꾼다. 내용이 고정된 버전에는
Cache-Control: public, max-age=31536000, immutable을 적용할 수 있다. 새 파일을 먼저 게시한 뒤 해당 URL을 가리키는 HTML을 배포하고, 같은 URL의 HTML에는 재검증
정책을
둔다. [Microsoft · 정적 콘텐츠 호스팅](https://learn.microsoft.com/en-us/azure/architecture/patterns/static-content-hosting) · [MDN · 파일 버전에 따른 캐싱](https://developer.mozilla.org/en-US/docs/Web/HTTP/Guides/Caching#cache_busting)

파일명을 바꾸기 어려운 포스터나 잘못 배포한 파일은 CDN의 무효화(purge)로 엣지 사본을 제거한다. 엣지가 새 파일을 받기 시작해도 브라우저에 남은 오래된 사본은 브라우저의 신선도 정책에 따라 재사용될 수
있다. [Cloudflare · URL 단위 무효화](https://developers.cloudflare.com/cache/how-to/purge-cache/purge-by-single-file/) · [Microsoft · 정적 콘텐츠 호스팅](https://learn.microsoft.com/en-us/azure/architecture/patterns/static-content-hosting)

## 3. 동적 API는 공유 범위와 최신성으로 고른다

아래 재사용 시간은 가상의 예매 서비스에 적용한 예다. 원본 헤더가 캐시 정책에 반영된다고
가정한다. [RFC 9111 · Cache-Control 지시어](https://www.rfc-editor.org/rfc/rfc9111.html#section-5.2.2) · [Cloudflare · 캐시 규칙](https://developers.cloudflare.com/cache/how-to/cache-rules/settings/)

| 응답                                    | 공유 범위                            | 엣지 정책 예시                                                                                                                                                                                                                                                       |
|-----------------------------------------|--------------------------------------|----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| 공연 상세 · GET /api/events/42          | 일정·출연진처럼 누구에게나 같은 정보 | 엣지에서 60초간 재사용한다. [RFC 9111 · Cache-Control 지시어](https://www.rfc-editor.org/rfc/rfc9111.html#section-5.2.2)                                                                                                                                             |
| 잔여 좌석 수 · GET /api/events/42/seats | 누구에게나 같은 표시용 수치          | 표시용 값만 2초간 재사용한다. 좌석 선택과 예매 확정은 원본의 최신 재고를 기준으로 한다. [RFC 9111 · Cache-Control 지시어](https://www.rfc-editor.org/rfc/rfc9111.html#section-5.2.2)                                                                                 |
| 내 예매 내역 · GET /api/me/bookings     | 로그인 계정별로 달라지는 정보        | 공유 캐시를 우회하고 Cache-Control: no-store로 브라우저 저장도 막는다. [RFC 9111 · Cache-Control 지시어](https://www.rfc-editor.org/rfc/rfc9111.html#section-5.2.2) · [Cloudflare · 캐시 규칙](https://developers.cloudflare.com/cache/how-to/cache-rules/settings/) |

공연 상세에 로그인 사용자의 예매 여부를 포함하면 응답 전체가 사용자별로 달라진다. 누구나 볼 수 있는 공연 상세와 내 예매 상태를 서로 다른 응답으로 제공하면 공개 응답만 공유할 수
있다. [RFC 9111 · 인증 요청과 공유 캐시](https://www.rfc-editor.org/rfc/rfc9111.html#section-3.5) · [RFC 9111 · Cache-Control 지시어](https://www.rfc-editor.org/rfc/rfc9111.html#section-5.2.2)

## 4. 원본 헤더, CDN 규칙, 캐시 키를 함께 확인한다

공연 상세에 Cache-Control: max-age=0, s-maxage=60을 보내면 HTTP 표준상 브라우저의 신선도 수명은 0초이고 공유 캐시는 60초를 사용한다. 실제 재사용 여부는 CDN의 캐시 대상
규칙과 TTL 설정에도 달려
있다. [RFC 9111 · Cache-Control 지시어](https://www.rfc-editor.org/rfc/rfc9111.html#section-5.2.2) · [Cloudflare · 원본 캐시 헤더](https://developers.cloudflare.com/cache/concepts/cache-control/)

Cloudflare는 기본적으로 파일 확장자를 기준으로 캐시 대상을 고르며 HTML·JSON은 기본 대상에서 제외한다. 기본 정책에서 Set-Cookie가 붙은 응답도 저장하지 않는다. 공개 JSON API는 경로를
한정해 Cache Rules에서 캐시 대상으로 지정하고, Edge TTL이나 Browser Cache TTL이 의도한 헤더 값을 덮어쓰는지
확인한다. [Cloudflare · 기본 캐시 동작](https://developers.cloudflare.com/cache/concepts/default-cache-behavior/) · [Cloudflare · 캐시 규칙](https://developers.cloudflare.com/cache/how-to/cache-rules/settings/) · [Cloudflare · 원본 캐시 헤더](https://developers.cloudflare.com/cache/concepts/cache-control/)

캐시 키는 어느 요청들이 같은 사본을 써도 되는지 정한다. lang=ko와 lang=en에서 내용이 달라지면 언어 값은 키에 포함한다. 응답을 바꾸지 않는 광고 추적 매개변수는 키에서 빼면 같은 사본이 불필요하게
나뉘는 일을 줄일 수
있다. [RFC 9111 · 공유 캐시의 응답 재사용](https://www.rfc-editor.org/rfc/rfc9111.html#section-4) · [Cloudflare · 캐시 키](https://developers.cloudflare.com/cache/how-to/cache-keys/)

![공개 공연 상세 응답이 언어에 따라 달라지는 예시. lang=ko 요청 두 건은 추적 매개변수 값이 달라도 같은 한국어 캐시 항목을 쓴다. lang=en 요청은 영어 항목을 쓴다. 추적 값은 응답에 영향을 주지 않는다고 가정한다.](image/18_cdn_cache_keys_for_language_variants.png)

## 5. 개인화 응답은 엣지에서도 우회시킨다

2015년 12월 25일 Steam Store는 서비스 거부 공격에 대응하다 적용한 캐시 규칙 때문에 인증된 사용자의 응답을 다른 사용자에게 반환했다. Valve는 약 3만 4천 명의 스토어 페이지 응답이 다른
사용자에게 보였을 가능성을 공지했다. 스토어는 새 설정의 배포와 엣지 데이터 무효화를 확인할 때까지
중단됐다. [Valve · 2015년 12월 Steam Store 장애 공지](https://store.steampowered.com/oldnews/19852)

개인화 응답은 원본에서 private로 공유 저장을 금지하거나, 브라우저 저장까지 막아야 할 때 no-store를 사용한다. CDN에서도 계정별 경로나 세션 쿠키·인증 헤더가 붙어 응답이 달라지는 요청은 캐시 우회
규칙을 적용한다. 규칙을 바꾼 뒤 분리된 세션의 두 테스트 계정으로 같은 URL을 열어 각자의 응답만 받는지
확인한다. [RFC 9111 · Cache-Control 지시어](https://www.rfc-editor.org/rfc/rfc9111.html#section-5.2.2) · [Cloudflare · 캐시 규칙](https://developers.cloudflare.com/cache/how-to/cache-rules/settings/) · [Valve · 2015년 12월 Steam Store 장애 공지](https://store.steampowered.com/oldnews/19852)

## 6. 적중률과 원본 요청량, 변경 반영을 함께 본다

같은 부하와 같은 측정 구간에서 지역별 클라이언트 페이지 표시 시간 p95, 파일·API별 엣지 적중률, 원본 요청량과 전송량을 비교한다. 엣지와 원본 지표를 함께 보면 어느 쪽에서 지연과 오류가 늘었는지 좁힐 수
있다. CDN 비용과 원본에서 줄어든 전송·처리 비용도
비교한다. [Google SRE · 지연 집계와 측정 범위](https://sre.google/sre-book/service-level-objectives/#aggregation) · [Cloudflare · 적중률과 원본 요청 집계](https://developers.cloudflare.com/cache/performance-review/cache-analytics/) · [Microsoft · 정적 콘텐츠 호스팅](https://learn.microsoft.com/en-us/azure/architecture/patterns/static-content-hosting)

가상 부하 시험에서 클라이언트의 페이지 표시 시간 p95가 2.8초에서 0.9초로 줄면 1.5초 이하 목표를 충족한다. 초당 2만 건을 정적 파일 1만 6천 건, 공연 상세 2천 건, 잔여 좌석 2천 건으로 나누면
적중률이 각각 97%, 95%, 80%일 때 미스는 480 + 100 + 400 = 980건/초다. 미스마다 원본을 한 번 호출하고 별도 재검증·우회 요청이 없다면 원본도 약 980건/초를 받는다. 실제 도달량은
원본 지표로
확인한다. [Google SRE · 지연 집계와 측정 범위](https://sre.google/sre-book/service-level-objectives/#aggregation) · [Cloudflare · 적중률과 원본 요청 집계](https://developers.cloudflare.com/cache/performance-review/cache-analytics/)

공연 정보가 바뀐 뒤 언제 새 값이 보이는지, 배포 뒤 HTML이 새 파일 URL을 가리키는지 확인한다. Cloudflare에서는 CF-Cache-Status의 HIT와 MISS를 보고, 개인화 응답은 BYPASS
또는 DYNAMIC 등 캐시 상태와 실제 응답 본문을 함께
확인한다. [MDN · 파일 버전에 따른 캐싱](https://developer.mozilla.org/en-US/docs/Web/HTTP/Guides/Caching#cache_busting) · [Cloudflare · 캐시 응답 상태](https://developers.cloudflare.com/cache/concepts/cache-responses/)
