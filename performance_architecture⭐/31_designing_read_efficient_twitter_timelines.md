# 트위터 타임라인은 읽기와 쓰기 비용을 어떻게 나눴을까

작성자의 트윗 목록은 사용자 타임라인이고, 내가 팔로우한 사람들이 쓴 글을 모은 목록은 홈 타임라인이다. 트위터는 홈 타임라인 목록을 쓰기 경로에서 미리 만들어 조회 시 합치는 비용을 줄였다. 그만큼 트윗 하나를 여러 팔로워에게 배포하는 비용과 반영 지연을 관리해야 했다. [QCon SF · Timelines at Scale](https://qconsf.com/sf2012/sf2012/presentation/Timelines%2Bat%2BScale.html) · [발표 슬라이드 · 조회와 배포](https://www.slideshare.net/slideshow/raffi-krikorian-twitter-timelines-at-scale/24040648)

## 1. 읽을 때 모을지 쓸 때 미리 넣을지 정한다

읽기 시 팬아웃은 트윗을 작성자 기준으로 저장하고, 홈 타임라인을 열 때 팔로우한 작성자들의 최근 글을 모아 정렬한다. 쓰기 시 팬아웃은 게시 후 팔로워의 홈 타임라인을 갱신하므로 조회 때 미리 만들어 둔 목록을 읽을 수 있다. 전자는 조회 비용이 팔로우 범위에, 후자는 갱신 비용이 배포 대상 수에 영향을 받는다. [발표 슬라이드 · 타임라인 조회와 Fanout](https://www.slideshare.net/slideshow/raffi-krikorian-twitter-timelines-at-scale/24040648)

## 2. 홈 타임라인에는 본문 대신 참조를 보관한다

발표 당시 작성 API의 동기 경로와 배포 경로는 분리되어 있었다. 배포기는 팔로우 관계를 바탕으로 팔로워별 Redis 목록을 갱신했다. 항목에는 트윗 ID, 작성자 ID와 플래그를 넣었고, 이미 캐시에 들어 있는 목록만 갱신했다. 읽을 때는 목록의 참조를 바탕으로 본문과 작성자 정보를 채웠다. [발표 슬라이드 · Redis 타임라인과 조회 경로](https://www.slideshare.net/slideshow/raffi-krikorian-twitter-timelines-at-scale/24040648)

## 3. 쓰기 배포가 큰 계정은 조회 시 병합을 검토한다

팔로워가 많은 계정은 게시물 한 건의 배포량이 커지고 반영이 늦어질 수 있다. 발표의 질의 예시는 미리 만들어 둔 홈 타임라인에 특정 작성자의 트윗을 조회 시 합치는 방법을 보여 준다. 혼합 방식에서는 큰 팬아웃을 줄이는 대신 읽기에서 병합 비용이 생긴다. 적용할 계정은 팔로워 수에 더해 게시 빈도와 실제 읽기 부하를 보고 정한다. [발표 슬라이드 · 팬아웃 한계와 혼합 질의](https://www.slideshare.net/slideshow/raffi-krikorian-twitter-timelines-at-scale/24040648)

![일반 계정의 트윗 참조는 팔로워별 홈 목록에 비동기로 배포한다. 조회 서비스는 미리 만든 홈 목록과 팔로워가 많은 계정의 작성자 목록을 읽어 병합한다.](image/31_timeline_write_fanout_and_read_merge.png)

## 4. 조회 응답 시간과 새 글 반영 시간을 따로 측정한다

발표 당시 폴링 기반 타임라인 조회는 p50 1ms, p99 4ms였다. 팔로워 100만 명에게 배포하는 데 걸린 시간은 p50 3.5초였다. 앞 수치는 읽기 성능이고 뒤 수치는 쓰기 후 반영 지연이다. 같은 설계를 검토할 때도 조회 백분위와 게시 후 반영 백분위를 각각 두고, 팔로워 수가 큰 계정의 배포 지연을 따로 확인할 수 있다. [발표 슬라이드 · 조회 및 배포 통계](https://www.slideshare.net/slideshow/raffi-krikorian-twitter-timelines-at-scale/24040648)
