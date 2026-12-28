# CDN을 활용한 비공개 미디어 제공

팔로워 전용 글 501의 이미지 701을 민지가 내려받은 직후 팔로우를 끊었다. 새 링크 발급을 막은 시각과 이미 받은 링크가 만료되는 시각은 다를 수 있다.

비공개 미디어 조회는 애플리케이션의 게시글 접근 판단과 CDN의 전송으로 나눈다. 이 설계의 CDN은 서명 기반 뷰어 접근 제어와 비공개 원본 경로를 사용한다. 운영 구성 예시로 Amazon CloudFront와
Amazon S3를 대조한다.

![브라우저가 게시글 접근 권한을 확인받아 짧은 서명 URL을 얻는다. CDN은 서명 검증 후 캐시 적중이면 바로 전송하고, 캐시 미스이면 승인된 연결로 비공개 원본에서 읽는다.](image/12_signed_cdn_access_and_private_origin.png)

## 1. 접근 권한을 확인한 뒤 CDN 서명을 발급한다

Spring Boot API는 사용자와 게시글의 공개 범위, 삭제 상태, 첨부 관계를 확인한다. 권한을 확인한 파일에는 짧은 CDN 서명 URL을 발급한다. 한 파일에 URL을 붙일 때는 서명 URL을, 일정 경로의
여러 파일에 같은 권한을 부여할 때는 범위를 제한한 서명 쿠키를 검토한다.

CDN은 요청의 서명과 유효 시간을 확인한 뒤 캐시를 사용하거나 원본에서 읽는다. 캐시 키는 같은 바이트를 반환하는 객체 버전과 변환 옵션에 맞춘다. 캐시를 공유하더라도 비공개 경로의 뷰어 검증은 계속 적용한다.

예시 요청은 `GET /posts/501/media/701/url`이다. 서버는 701이 실제로 501에 붙어 있고 상태가 `ATTACHED`인지 먼저 확인한다. 이어 게시글 작성자 202와 조회자 101의 관계를
검사한다. 공개 글의 번호와 다른 비공개 글의 자산 번호를 섞어 요청해도 URL을 발급하지 않는다.

썸네일과 원본은 `/701/v1/thumb.webp`와 `/701/v1/original.jpg`처럼 구별한다. 썸네일만 허용한 요청에 원본까지 읽을 수 있는 경로 범위를 부여하지 않는다. 같은 썸네일을 여러 사용자가
읽을 때도 각 요청의 서명 검사는 유지한다.

> [!NOTE]
> **공식
문서** [OWASP 인가 기준](https://cheatsheetseries.owasp.org/cheatsheets/Authorization_Cheat_Sheet.html) · [CloudFront 비공개 콘텐츠](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-overview.html) · [CloudFront 서명 URL](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-signed-urls.html) · [CloudFront URL·쿠키 선택](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-choosing-signed-urls-cookies.html) · [CloudFront 캐시 키](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/controlling-the-cache-key.html)

## 2. 원본 접근과 권한 철회가 만나는 경계를 정한다

CloudFront와 일반 Amazon S3 버킷을 쓰는 경우 Origin Access Control(OAC)과 버킷 정책으로 배포의 원본 접근을 허용하고 공개 직접 접근을 차단한다. S3 웹사이트 엔드포인트에는
OAC를 적용할 수 없다. 로컬 RustFS를 쓰는 실습은 원본 비공개 접근을 별도로 검증한다.

게시글의 공개 범위가 바뀌거나 삭제되면 API는 새 서명 발급을 중단한다. 먼저 발급한 서명은 정책 만료 전까지 유효할 수 있으므로 허용할 노출 시간에 맞춰 만료를 짧게 둔다. 캐시 무효화는 저장된 객체 사본을
제거하는 절차다. 즉시 철회가 필요하면 전송 시점에 최신 권한을 확인할 경계를 별도로 설계한다.

| 시각     | 사건                                | 허용되는 동작                              |
|----------|-------------------------------------|--------------------------------------------|
| 10:00:00 | 민지에게 60초 동안 유효한 링크 발급 | 해당 파일 요청 가능                        |
| 10:00:15 | 민지의 언팔로우 커밋                | API가 이후 새 링크 발급 거절               |
| 10:00:30 | 민지가 기존 링크로 다시 요청        | 다른 제한이 없다면 여전히 내려받을 수 있음 |
| 10:01:01 | 같은 링크로 새 요청 시작            | 서명 만료로 거절                           |

이 예시의 남은 접근 가능 시간은 언팔로우 시점부터 약 45초다. CloudFront는 요청 시 유효 시간을 확인하므로 만료 전에 시작한 전송은 그 뒤에도 계속될 수 있다. 이미 단말에 저장된 파일도 링크 만료로
회수되지 않는다.

> [!NOTE]
> **공식
문서** [CloudFront S3 원본 접근 제어](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-restricting-access-to-s3.html) · [CloudFront 서명 URL](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-signed-urls.html) · [CloudFront 캐시 무효화](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/Invalidation.html) · [RustFS · S3 Compatibility](https://docs.rustfs.com/en/reference/s3-compatibility)

## 3. 캐시 적중 상태에서도 접근 제어를 검증한다

정상 요청으로 CDN 캐시를 채운 뒤 서명 없는 요청과 만료된 요청이 거절되는지 확인한다. 비공개 원본에 직접 접근하는 경우와 게시글을 비공개로 바꾼 뒤 재발급을 요청하는 경우도 각각 검증한다. 기존 서명으로 접근할
수 있는 시간은 새 서명 발급 차단과 별도 항목으로 기록한다.

캐시를 먼저 채운 뒤 같은 객체에 대해 유효한 서명, 서명 누락, 만료된 서명을 차례로 시험한다. 첫 요청만 성공해야 한다. 원본 검사에서는 브라우저가 공개 S3 URL만으로 파일을 받지 못하는지도 확인한다.
마지막으로 캐시 무효화 뒤 유효한 기존 링크를 다시 요청해 본다. 원본이 남아 있고 서명도 유효하다면 캐시 미스 후 파일을 다시 가져올 수 있다.

> [!NOTE]
> **공식
문서** [CloudFront 비공개 콘텐츠](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-overview.html) · [CloudFront 서명 URL](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-signed-urls.html) · [CloudFront S3 원본 접근 제어](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-restricting-access-to-s3.html) · [CloudFront 캐시 무효화](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/Invalidation.html)
