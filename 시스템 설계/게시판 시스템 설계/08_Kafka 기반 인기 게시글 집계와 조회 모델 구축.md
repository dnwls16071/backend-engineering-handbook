# Kafka 기반 인기 게시글 집계와 조회 모델 구축

게시판 7에서 3위였던 글이 좋아요 하나로 1위가 됐다. 그런데 좋아요를 누른 직후 새로 고쳤을 때는 여전히 3위였다. 왜 두 계단을 올랐고, 왜 바로 보이지 않았을까?

08~10편에서는 같은 사례를 따라간다. **42번 글의 좋아요는 10개, 활성 댓글은 2개**다. 사용자 17이 좋아요를 누르면 MySQL 원본에서 좋아요가 11개로 바뀐다. 인기글 API는 조회에 필요한 값을
미리 모아 둔 행을 읽는다. 이 행을 만드는 작업을 투영이라고 한다. Kafka로 변경 소식이 전해지고 투영이 갱신돼야 순위도 바뀐다. 게시글 번호와 수치는 동작을 설명하기 위한
예시다. [Microsoft · CQRS의 읽기 모델과 쓰기 모델](https://learn.microsoft.com/en-us/azure/architecture/patterns/cqrs)

![MySQL 변경 이벤트는 Kafka를 통해 인기글 투영을 갱신하며, 순위는 점수와 고유 ID로 정한다.](image/08_kafka_popular_posts_projection.png)

그림의
근거 · [Microsoft · CQRS](https://learn.microsoft.com/en-us/azure/architecture/patterns/cqrs) · [Spring for Apache Kafka 3.3 · Receiving Messages](https://docs.spring.io/spring-kafka/reference/3.3/kafka/receiving-messages.html)

## 1. 501번 이벤트는 42번 글을 다시 읽으라는 알림이다

좋아요를 저장할 때 발행할 알림도 아웃박스 테이블에 함께 남긴다. 이번 알림의 번호를 501로 두고, 스키마 버전이 1인 JSON을 예로 들면 다음과
같다. [AWS · 트랜잭셔널 아웃박스](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/transactional-outbox.html)

```json
{
  "schemaVersion": 1,
  "eventId": 501,
  "postId": 42
}
```

`eventId`는 어떤 아웃박스 행에서 나온 알림인지, `postId`는 어느 글의 원본을 읽어야 하는지 알려 준다. 사용자 17이 좋아요를 취소하면 `eventId`는 502로 바뀌지만 `postId`는 여전히
42다. 두 메시지 모두 ‘1을 더하라’거나 ‘1을 빼라’는 지시를 담지 않는다.

소비자는 지원하는 `schemaVersion`인지, 두 ID가 양수인지 확인한다. 예를 들어 `postId`를 `articleId`로 즉시 바꾸면 기존 소비자는 어디를 읽을지 모른다. 두 형식을 모두 읽는 소비자를
먼저 배포하고 이전 메시지를 더 이상 다시 읽을 필요가 없을 때 옛 형식 지원을 끝내는 방법이 있다.

### 파티션 세 개가 있어도 42번 글은 한 곳으로 간다

로컬 `board-post-changed` 토픽은 파티션 3개와 복제 계수 1로 구성한다. 키를 게시글 ID로 정하고 같은 키를 같은 파티션으로 보내는 설정을 유지한다. 42번 글의 501이 파티션 1에 기록됐다면
502도 파티션 1로 간다. Kafka가 보장하는 순서는 그 파티션에 **기록된 순서**다. 발행자가 502를 먼저 보내면 Kafka가 이벤트 번호를 보고 재정렬해 주지
않는다. [Kafka 4.3 · 토픽과 파티션](https://kafka.apache.org/43/getting-started/introduction/)

`board-projector` 그룹에 소비자가 두 대라면 한 소비자가 파티션 0과 1을, 다른 소비자가 2를 맡을 수 있다. 첫 소비자를 중단한 뒤에는 재할당이 끝나고 남은 소비자가 1번 파티션까지 읽는지
확인한다. 소비자를 네 대로 늘려도 이 토픽만 구독하면 최소 한 대는 맡을 파티션이
없다. [Kafka 4.3 · 소비자 그룹과 할당](https://kafka.apache.org/43/javadoc/org/apache/kafka/clients/consumer/KafkaConsumer.html)

파티션 세 개는 데이터를 세 벌 보관한다는 뜻이 아니다. 복제 계수 1이면 각 파티션의 사본은 한 벌이다. 운영에서는 브로커 한 대를 잃어도 쓰기를 계속할지에 맞춰 브로커 수, 복제 계수와 `acks=all`에서
요구할 최소 동기화 복제본 수를 정한다. [Kafka 4.3 · 최소 ISR](https://kafka.apache.org/43/configuration/topic-configs/)

## 2. 좋아요 한 개로 3위에서 1위가 되는 과정

실습은 `like_count + comment_count`를 MySQL 생성 컬럼 `score`에 저장한다. 조회수는 별도로 집계하므로 42번 글을 백 번 더 읽어도 이 점수는 바뀌지 않는다. 41번 글은 13점,
43번 글은 12점으로 고정하고 세 글만
비교하자. [MySQL 8.4 · 생성 컬럼](https://dev.mysql.com/doc/refman/8.4/en/create-table-generated-columns.html)

| 42번 글의 상태             | 원본 좋아요 | 조회용 좋아요 + 댓글 | 인기글 순서  |
|----------------------------|------------:|----------------------|--------------|
| 누르기 전                  |          10 | 10 + 2 = 12          | 41 → 43 → 42 |
| 좋아요 커밋, 501 처리 전   |          11 | 10 + 2 = 12          | 41 → 43 → 42 |
| 501을 처리한 뒤            |          11 | 11 + 2 = 13          | 42 → 41 → 43 |
| 취소하고 502까지 처리한 뒤 |          10 | 10 + 2 = 12          | 41 → 43 → 42 |

처음에는 43번과 동점이라 ID가 작은 42번이 뒤에 선다. 13점이 되면 이번에는 41번과 동점이어서 ID가 큰 42번이 앞에 선다. 이 순서를
`WHERE board_id = 7 ORDER BY score DESC, post_id DESC`로 지정하고 `(board_id, score DESC, post_id DESC)` 인덱스를
둔다. [MySQL 8.4 · 내림차순 인덱스](https://dev.mysql.com/doc/refman/8.4/en/descending-indexes.html)

이 산식은 누적 인기 순위다. 한 달 전부터 13점을 쌓은 글과 방금 13점을 얻은 글을 구별하려면 ‘최근 1시간에 늘어난 점수’처럼 시간 범위를 정하고 이전 시점의 값이나 개별 반응 시각도 보관해야 한다.

## 3. 사용자에게 바뀐 순위가 보일 때까지 잰다

`GET /boards/7/popular?limit=20`의 응답에서 42번이 처음 1위로 보인 시각과 좋아요가 커밋된 시각의 차이를 잰다. 이 시험에서는 그때까지 취소를 미룬다. 먼저 취소하면 소비자가 원본을 다시
읽을 때 이미 10개로 돌아와 1위가 한 번도 표시되지 않을 수
있다. [Microsoft · 미리 만든 조회 결과의 갱신](https://learn.microsoft.com/en-us/azure/architecture/patterns/materialized-view)

원본이 좋아요 10개와 활성 댓글 2개인 초기 상태로 돌아가 이번에는 활성 댓글 하나만 삭제한다. 42번은 11점이 되어야 한다. 글 자체를 삭제한 경우에는 조회용 행이 잠시 남아 있어도 인기글 후보를 원본과 대조해
응답에서 숨긴다. 점수가 낮아져 밀린 글과 삭제돼 사라진 글을 구분해서 확인한다.

501을 다시 보내도 좋아요가 12개가 되어서는 안 된다. 같은 알림이 두 번 발행되는 과정은 [09편의 아웃박스 복구](09_트랜잭셔널%20아웃박스를%20활용한%20게시판%20이벤트%20발행.md)에서, 재전달이
순위를 바꾸지 않는 이유는 [10편의 투영 갱신](10_CQRS를%20활용한%20게시글%20상세%20조회%20최적화.md)에서 이어진다.
