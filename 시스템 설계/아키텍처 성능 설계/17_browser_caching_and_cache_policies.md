# 브라우저 캐시는 언제 응답을 다시 쓸까

브라우저는 저장해 둔 HTTP 응답이 신선하고 재사용 조건을 충족하면 네트워크 요청 없이 쓸 수 있다. 재검증이 필요할 때는 서버에 변경 여부를 물어 응답 본문을 다시 내려받는 비용을 줄인다. 재사용하거나 검증할
저장 응답이 없으면 네트워크로 새 응답을
요청한다. [RFC 9111 · 캐시 재사용](https://www.rfc-editor.org/rfc/rfc9111.html#section-4) · [RFC 9111 · 재검증](https://www.rfc-editor.org/rfc/rfc9111.html#section-4.3)

## 1. Cache-Control과 Expires로 신선도를 정한다

Cache-Control: max-age=3600은 응답의 신선도 수명을 3,600초로 정한다. 캐시는 원본이 응답을 생성하거나 마지막으로 검증한 뒤의 경과 시간을 추정해 신선도를 판단한다. 중간 캐시에 머문 시간은
Age에 반영될 수 있다. [RFC 9111 · 신선도 계산](https://www.rfc-editor.org/rfc/rfc9111.html#section-4.2)

Expires는 응답이 신선도를 잃는 절대 시각이다. 브라우저 캐시의 신선도를 계산할 때 max-age가 있으면 Expires보다
우선한다. [RFC 9111 · 신선도 계산](https://www.rfc-editor.org/rfc/rfc9111.html#section-4.2)

## 2. 재검증이 필요하면 조건부 요청을 보낸다

서버가 ETag를 보냈다면 브라우저는 그 값을 If-None-Match에 담아 보낼 수 있다. ETag는 서버가 응답 표현에 부여한 식별자이며, 해시나 버전 등으로 만들 수 있다. Last-Modified가 있으면
마지막 수정 시각을 If-Modified-Since에 담아 검증할 수 있다. 두 조건이 함께 오면 서버는 If-None-Match를
우선한다. [RFC 9110 · 검증자](https://www.rfc-editor.org/rfc/rfc9110.html#section-8.8) · [RFC 9110 · 조건부 요청](https://www.rfc-editor.org/rfc/rfc9110.html#section-13.1)

예를 들어 메뉴를 최초 조회해 ETag 값 "menu-v1"을 받았다고 하자. 다음 조건부 GET의 If-None-Match 값이 현재 메뉴의 ETag와 일치하면 서버는 본문 없이 304 Not Modified를
반환하고, 브라우저는 저장한 본문을 재사용한다. 태그가 일치하지 않고 조회가 성공하면 새 본문을 200 OK로
받는다. [RFC 9110 · 조건부 요청](https://www.rfc-editor.org/rfc/rfc9110.html#section-13.1) · [RFC 9110 · 304 Not Modified](https://www.rfc-editor.org/rfc/rfc9110.html#section-15.4.5) · [RFC 9111 · 재검증](https://www.rfc-editor.org/rfc/rfc9111.html#section-4.3)

![저장한 메뉴 응답이 신선하고 재사용 조건을 충족하면 브라우저가 네트워크 요청 없이 본문을 쓴다. 재검증 시에는 If-None-Match로 "menu-v1"을 보낸다. 태그가 일치하면 304로 기존 본문을 재사용하고, 일치하지 않은 정상 조회는 200으로 새 본문을 받는다.](image/17_browser_cache_reuse_and_revalidation.png)

## 3. 저장 범위와 재사용 조건을 따로 정한다

| 응답 지시어     | 브라우저 및 공유 캐시 동작                                                                                                                                                         |
|-----------------|------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| public          | 다른 저장 조건을 충족하는 응답을 공유 캐시에도 저장할 수 있게 한다. [RFC 9111 · 응답 지시어](https://www.rfc-editor.org/rfc/rfc9111.html#section-5.2.2)                            |
| private         | 브라우저처럼 특정 사용자 전용 캐시에 저장을 허용하고 공유 캐시의 저장을 막는다. [RFC 9111 · 응답 지시어](https://www.rfc-editor.org/rfc/rfc9111.html#section-5.2.2)                |
| no-store        | 캐시가 해당 응답을 저장하거나 다른 요청에 재사용하는 것을 금지한다. [RFC 9111 · 응답 지시어](https://www.rfc-editor.org/rfc/rfc9111.html#section-5.2.2)                            |
| no-cache        | 다른 저장 조건을 충족하면 저장할 수 있으며, 재사용 전에는 매번 검증에 성공해야 한다. [RFC 9111 · 응답 지시어](https://www.rfc-editor.org/rfc/rfc9111.html#section-5.2.2)           |
| must-revalidate | 신선한 동안 재사용할 수 있다. 신선도가 지나면 재검증에 성공해야 다시 쓸 수 있다. [RFC 9111 · 응답 지시어](https://www.rfc-editor.org/rfc/rfc9111.html#section-5.2.2)               |
| immutable       | 지원하는 브라우저는 신선한 동안 일반 새로고침에서도 재검증을 생략할 수 있다. 강제 새로고침은 예외다. [RFC 8246 · immutable](https://www.rfc-editor.org/rfc/rfc8246.html#section-2) |

## 4. HTML은 재검증하고 정적 파일은 해시로 버전을 구분한다

같은 URL로 배포하는 공개 HTML에는 Cache-Control: no-cache와 ETag를 적용할 수 있다. 브라우저는 다음 조회 때 HTML이 바뀌었는지 확인하고, 변경이 없으면 304로 기존 본문을 쓴다.
로그인 상태에 따라 달라지는 HTML을 브라우저에서만 저장하려면 private를 함께
지정한다. [MDN · 정적 파일의 버전별 URL](https://developer.mozilla.org/en-US/docs/Web/HTTP/Guides/Caching#cache_busting) · [RFC 9111 · 응답 지시어](https://www.rfc-editor.org/rfc/rfc9111.html#section-5.2.2) · [RFC 9110 · 304 Not Modified](https://www.rfc-editor.org/rfc/rfc9110.html#section-15.4.5)

JS·CSS·이미지의 내용 해시를 파일명에 넣는 방식을 핑거프린팅(Fingerprinting)이라고 한다. main.a1b2c3.js처럼 내용이 바뀔 때 URL도 바뀌는 공개 파일에는 Cache-Control:
public, max-age=31536000, immutable을 적용할 수 있다. 새 HTML을 받은 브라우저는 새 URL을 요청하므로 이전 URL의 신선도가 끝날 때까지 기다릴 필요가
없다. [MDN · 정적 파일의 버전별 URL](https://developer.mozilla.org/en-US/docs/Web/HTTP/Guides/Caching#cache_busting) · [RFC 8246 · immutable](https://www.rfc-editor.org/rfc/rfc8246.html#section-2) · [RFC 9111 · 캐시 재사용](https://www.rfc-editor.org/rfc/rfc9111.html#section-4)

## 5. 재방문과 배포 직후의 요청을 확인한다

1. Chrome DevTools의 Network에서 브라우저 캐시를 한 번 지우고 Disable cache를 해제한 상태로 첫 방문을 기록한다. 일반 탐색으로 다시 방문해 정적 파일의 로컬 캐시 사용 여부를
   확인한다. HTML은 조건부 요청 헤더와 변경이 없을 때의 304 응답을 확인하고, 두 방문의 실제 전송량을
   비교한다. [Chrome DevTools · Network 패널](https://developer.chrome.com/docs/devtools/network/reference) · [RFC 9111 · 재검증](https://www.rfc-editor.org/rfc/rfc9111.html#section-4.3)
2. 정적 파일을 바꿔 배포한 뒤 같은 브라우저에서 새 HTML이 새 파일 URL을 가리키는지 확인한다. 바뀐 파일은 새로 내려받고, URL이 그대로인 파일은 신선한 캐시에서 재사용할 수
   있다. [MDN · 정적 파일의 버전별 URL](https://developer.mozilla.org/en-US/docs/Web/HTTP/Guides/Caching#cache_busting) · [RFC 9111 · 캐시 재사용](https://www.rfc-editor.org/rfc/rfc9111.html#section-4)
