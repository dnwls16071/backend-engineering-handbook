# 게시글 CRUD와 분산 ID 설계

사용자 17이 글 42를 삭제했다. 서버는 처리를 끝냈지만 지하철에서 연결이 끊겨 앱은 응답을 받지 못했다. 앱이 같은 삭제 요청을 다시 보내면 게시판의 글 수는 몇 번 줄어야 할까? 글을 식별하는 번호와 요청으로
실제 바뀐 상태를 함께 살펴보자.

![게시글 요청은 키를 발급하고 MySQL에 저장한다. Snowflake는 부호·시각·워커·순번으로 나뉘며 API는 ID를 문자열로 반환한다.](image/02_post_writes_and_snowflake_ids.png)

그림의
근거 · [RFC 9110 · Idempotent Methods](https://www.rfc-editor.org/rfc/rfc9110.html#section-9.2.2) · [MySQL 8.4 · Locking Reads](https://dev.mysql.com/doc/refman/8.4/en/innodb-locking-reads.html)

## 1. 게시글과 변경 계약을 정의한다

게시판 7에 공개된 글이 네 개 있다고 하자. 사용자 17이 ‘주말 모임’이라는 글을 쓰면 API는 게시글 ID를 발급하고 게시판 ID, 작성자 ID, 제목, 본문, 작성·변경 시각을 저장한다. 저장에 성공하면
`201 Created`와 함께 ID를 십진 문자열로 돌려준다. 여기서는 읽기 쉽게 `"42"`라고 줄여
부른다. [RFC 9110 · 201 Created](https://www.rfc-editor.org/rfc/rfc9110.html#section-15.3.2)

| 요청                  | 글 42의 원본 행                                     | 게시판 7의 공개 글 수 | 다음 조회에서 보이는 결과     |
|-----------------------|-----------------------------------------------------|----------------------:|-------------------------------|
| 17이 작성             | 제목 ‘주말 모임’, 삭제 시각 없음                    |                     5 | 목록과 상세에 새 글이 보인다. |
| 18이 제목 수정 시도   | 작성자가 달라 변경하지 않는다.                      |                     5 | 기존 제목이 보인다.           |
| 17이 제목 수정        | 제목을 ‘토요일 모임’으로 바꾸고 변경 시각을 남긴다. |                     5 | 수정된 제목이 보인다.         |
| 17이 첫 삭제          | 삭제 시각을 10시 5분으로 기록한다.                  |                     4 | 목록과 상세에서 숨긴다.       |
| 17이 같은 삭제 재시도 | 이미 삭제돼 원래 삭제 시각을 유지한다.              |                     4 | 계속 보이지 않는다.           |

표는 각 변경을 마치고 원본을 새로 읽은 결과다. 삭제 시각만 저장하고 게시판의 글 수를 줄이기 전에 서버가 멈추면 두 값이 어긋날 수 있다. 이 실습에서는 게시글 변경과 카운터 변경을 같은 트랜잭션에 넣어 함께
커밋하거나 함께 되돌린다. [MySQL 8.4 · 커밋과 롤백](https://dev.mysql.com/doc/refman/8.4/en/innodb-autocommit-commit-rollback.html)

### 삭제 요청 두 건이 동시에 도착하면

두 요청이 모두 ‘삭제 시각 없음’을 읽고 각각 1을 빼면 글 수가 3이 된다. 이를 막는 방법 하나는 트랜잭션 안에서 글 42를 `SELECT ... FOR UPDATE`로 잠근 뒤 작성자와 삭제 시각을 확인하는
것이다. 첫 요청이 삭제를 커밋하면 기다리던 두 번째 요청은 삭제 시각이 채워진 행을 읽는다. 두 번째에는 글 수를 바꾸지
않는다. [MySQL 8.4 · 잠금 읽기](https://dev.mysql.com/doc/refman/8.4/en/innodb-locking-reads.html)

같은 DELETE를 반복해도 서버에 남는 삭제 효과가 한 번과 같다는 것이 멱등성이다. 응답 코드까지 매번 같아야 하는 조건은 없다. 반대로 생성 요청을 다시 받을 때마다 새 ID를 발급하면, 두 ID가 모두
고유해도 같은 내용의 글 두 개가 생길 수 있다. [RFC 9110 · DELETE의 멱등성](https://www.rfc-editor.org/rfc/rfc9110.html#section-9.2.2)

## 2. Snowflake에서 충돌 조건을 관리한다

실습의 Snowflake ID는 부호 비트를 0으로 두고 나머지 63비트를 세 부분으로 나눈다. 시각은 기준 시점부터 지난 밀리초를 41비트에, 발급 프로세스를 구분할 워커 번호는 10비트에, 같은 워커가 같은
밀리초에 발급한 순번은 12비트에 넣는다.

| 발급 상황     | 경과 밀리초 | 워커 | 순번 | 구별되는 이유           |
|---------------|------------:|-----:|-----:|-------------------------|
| A의 첫 발급   |        1000 |    7 |    0 | 이 시각에 쓴 첫 번호다. |
| A의 다음 발급 |        1000 |    7 |    1 | 순번이 다르다.          |
| B의 첫 발급   |        1000 |    8 |    0 | 워커가 다르다.          |

B에도 워커 7을 주면 첫 줄과 마지막 줄의 세 값이 모두 같아진다. 프로세스마다 서로 다른 워커 번호를 배정하는 이유다. 10비트로 구분할 수 있는 번호는 0부터 1,023까지다. 워커마다 1밀리초에 순번 0부터
4,095까지 쓸 수 있다.

같은 밀리초에 4,097번째 ID를 발급하려고 순번을 0으로 돌리면 첫 ID를 다시 만든다. 이 실습은 순번이 다 차거나 시계가 뒤로 가면 발급을 중단한다. Twitter가 공개한 원래 구현은 워커와 데이터센터에
각각 5비트를 쓰고, 순번이 다 차면 다음 밀리초까지
기다린다. [Twitter · Snowflake 발급 코드](https://github.com/twitter-archive/snowflake/blob/snowflake-2010/src/main/scala/com/twitter/service/snowflake/IdWorker.scala)

## 3. 기본 키 후보와 테스트 데이터를 검증한다

글을 한 곳의 MySQL에 저장하고 저장할 때 번호를 받아도 된다면 `AUTO_INCREMENT` 기본 키를 쓸 수 있다. 반면 여러 쓰기 서버가 DB에 넣기 전에 각자 번호를 정해야 한다면 위와 같은 분산 발급
방식을 검토한다. 이때는 새 서버를 띄우거나 재시작할 때 워커 번호가 겹치지 않는지도
시험한다. [MySQL 8.4 · AUTO_INCREMENT](https://dev.mysql.com/doc/refman/8.4/en/innodb-auto-increment-handling.html)

실습의 양수 ID는 MySQL의 부호 있는 `BIGINT`에 들어간다. 이 형식은 8바이트를 쓰고 최댓값은 `2^63 − 1`이다. 브라우저까지 숫자를 그대로 전달할 수
있는지는 [11편의 정밀도 예시](11_게시글%20목록%20조회%20최적화와%2064비트%20ID%20정밀도%20보존.md)에서
확인한다. [MySQL 8.4 · 정수형](https://dev.mysql.com/doc/refman/8.4/en/integer-types.html)

UUIDv7을 선택하면 앞 48비트에 밀리초 단위 시각을 넣는 128비트 ID를 사용한다. 이진 값만 16바이트이므로 같은 글 수로 인덱스 크기와 응답에 쓰는 문자열 길이를 다시
비교한다. [RFC 9562 · UUIDv7](https://www.rfc-editor.org/rfc/rfc9562.html#section-5.7)

기능 시험에서는 표의 동작을 순서대로 보내고, 매번 게시판 7의 공개 글 수와 삭제되지 않은 실제 행 수를 대조한다. 목록 시험에는 다른 게시판과 여러 작성자의 글, 작성 시각이 같은 글을 섞는다. 그래야 다른
게시판의 글이 끼어드는 문제나 페이지를 넘길 때 동점인 글이 빠지는 문제를 드러낼 수
있다. [MySQL 8.4 · LIMIT과 정렬](https://dev.mysql.com/doc/refman/8.4/en/limit-optimization.html)

> [!NOTE]
> **공식 문서** [RFC 9110 · Idempotent Methods](https://www.rfc-editor.org/rfc/rfc9110.html#section-9.2.2) · [MySQL 8.4 · Locking Reads](https://dev.mysql.com/doc/refman/8.4/en/innodb-locking-reads.html) · [Twitter · Snowflake Archive](https://github.com/twitter-archive/snowflake) · [ECMAScript · Number.MAX_SAFE_INTEGER](https://tc39.es/ecma262/multipage/numbers-and-dates.html#sec-number.max_safe_integer) · [MySQL 8.4 · AUTO_INCREMENT Handling in InnoDB](https://dev.mysql.com/doc/refman/8.4/en/innodb-auto-increment-handling.html) · [RFC 9562 · UUID Version 7](https://www.rfc-editor.org/rfc/rfc9562.html#section-5.7)
