# Microsoft 성능 안티패턴 상편 — 요청 경로에서 낭비를 어떻게 찾을까

Microsoft는 운영 부하에서 드러나는 성능 안티패턴을 문제, 개선, 진단 순서로 설명한다. 상편은 DB 연산 과다, 프런트엔드 자원 경합, 잦은 I/O, 과다 조회, 인스턴스 반복 생성 다섯 가지를 다룬다. 운영과 비슷한 입력 분포와 동시 요청으로 병목을 재현하고, 개선 전후를 같은 조건에서 비교한다. [Microsoft · 성능 테스트와 안티패턴](https://learn.microsoft.com/en-us/azure/architecture/antipatterns/)

## 1. Busy Database · 데이터 가공이 DB를 잠식하는지 본다

DB CPU와 쿼리 추적을 요청별로 대조해 데이터 접근보다 문자열 조합 등 가공에 시간이 쓰이는지 본다. 불필요한 가공을 애플리케이션으로 옮기되 필터·집계처럼 전송량을 줄이는 작업은 DB에 두는 편이 나을 수 있다. Microsoft의 문자열 가공 예제는 초당 12건에서 400건 이상으로 늘었고, 평균 응답 시간이 4초 이상에서 약 0.1초 수준으로 줄었다. [Microsoft · Busy Database](https://learn.microsoft.com/en-us/azure/architecture/antipatterns/busy-database/) · [Microsoft · Extraneous Fetching](https://learn.microsoft.com/en-us/azure/architecture/antipatterns/extraneous-fetching/)

## 2. Busy Front End · 오래 걸리는 작업을 요청 경로에서 떼어 낸다

CPU가 높은 시점에 무거운 POST 요청과 가벼운 조회의 지연이 함께 움직이는지 본다. CPU를 많이 쓰고 즉시 끝낼 필요가 없는 작업은 큐로 넘기고 별도 워커에서 처리한다. 요청 접수 응답과 완료 시간을 따로 재고, 워커 처리량과 큐 대기도 확인한다. [Microsoft · Busy Front End](https://learn.microsoft.com/en-us/azure/architecture/antipatterns/busy-front-end/)

## 3. Chatty I/O · 요청 한 건이 만드는 왕복을 센다

DB에서 하위 목록을 하나씩 읽거나 HTTP로 속성마다 조회하면 각 호출이 빨라도 왕복 시간이 누적될 수 있다. 트레이스에서 요청 한 건당 I/O 횟수를 세고 N+1 조회나 파일의 반복 열고 닫기를 확인한다. 관련 데이터를 한 번에 조회하거나 묶어서 쓰되, 묶음이 커지면서 필요 없는 데이터까지 읽는지도 본다. [Microsoft · Chatty I/O](https://learn.microsoft.com/en-us/azure/architecture/antipatterns/chatty-io/)

## 4. Extraneous Fetching · 불필요하게 옮기는 데이터를 줄인다

전체 열과 행을 읽은 뒤 애플리케이션에서 일부만 쓰거나 합산하면 DB·네트워크·애플리케이션 비용이 커진다. 전송 바이트와 실제 응답에 쓰인 데이터를 대조하고 필요한 열과 행만 선택한다. 합계만 필요하면 DB 집계를 검토한다. Chatty I/O가 호출 수의 문제라면 Extraneous Fetching은 가져오는 양의 문제이므로 두 지표를 같이 확인한다. [Microsoft · Extraneous Fetching](https://learn.microsoft.com/en-us/azure/architecture/antipatterns/extraneous-fetching/)

![상품 이름 세 개가 필요한 화면에서 상품마다 한 번씩 요청하면 DB 왕복이 세 번이다. 전체 상품의 모든 열을 읽으면 왕복은 한 번이지만 전송량이 커진다. 필요한 이름만 묶어 요청하면 한 번에 이름 세 개를 받는다.](image/35_chatty_io_versus_extraneous_fetching.png)

## 5. Improper Instantiation · 값비싼 객체의 생명주기를 관리한다

요청마다 연결을 관리하는 클라이언트나 생성 비용이 큰 객체를 만들면 소켓과 CPU를 소모한다. 오류가 늘 때 생성 스택과 연결 지표를 확인하고, 여러 요청에서 안전하게 공유할 수 있는 인스턴스는 해당 라이브러리의 생명주기에 맞춰 재사용한다. Microsoft의 HttpClient 예제에서는 재사용한 버전이 초당 500건까지 오류 없이 처리했고 평균 응답 시간이 절반으로 줄었다. [Microsoft · Improper Instantiation](https://learn.microsoft.com/en-us/azure/architecture/antipatterns/improper-instantiation/)
