# 업로드는 먼저 응답하고 썸네일은 감당할 속도로 만든다

비동기 처리는 작업 접수와 결과 완료 시점을 분리한다. 큐 기반 부하 평준화는 생산자와 소비자 사이에 작업을 보관하고, 소비자가 감당할 속도로 가져가도록 제어한다. 결과가 지연돼도 되고 작업 실패를 찾아 다시 처리할
수 있는 경우에 적용하기
쉽다. [Microsoft · 비동기 요청과 응답](https://learn.microsoft.com/en-us/azure/architecture/patterns/asynchronous-request-reply) · [Microsoft · 큐 기반 부하 평준화](https://learn.microsoft.com/en-us/azure/architecture/patterns/queue-based-load-leveling)

## 1. 업로드 접수와 썸네일 완료를 분리한다

가상의 사진 서비스는 업로드 1건마다 썸네일 작업 1건을 만든다. 평소 유입은 초당 20건이고 공모전 마감 직전 2분은 100건이다. 원본 저장은 피크를 감당하지만, 썸네일 워커의 처리율은 초당 40건으로 가정한다.
동기 경로에서는 썸네일이 늦어질수록 업로드 응답도
밀린다. [Microsoft · 큐 기반 부하 평준화](https://learn.microsoft.com/en-us/azure/architecture/patterns/queue-based-load-leveling) · [Microsoft · 비동기 요청과 응답](https://learn.microsoft.com/en-us/azure/architecture/patterns/asynchronous-request-reply)

업로드 API는 원본 저장과 내구성 있는 작업 등록을 확인한 뒤 202 Accepted와 상태 조회 주소를 응답할 수 있다. Location으로 주소를, Retry-After로 다음 조회까지 기다릴 시간을 알린다.
상태 조회는 처리 중이나 실패를 알려 주고, 완료하면 결과 주소를 반환하거나 303 See Other로 안내할 수
있다. [Microsoft · 비동기 요청과 응답](https://learn.microsoft.com/en-us/azure/architecture/patterns/asynchronous-request-reply) · [RFC 9110 · 202 Accepted](https://www.rfc-editor.org/rfc/rfc9110.html#section-15.3.3)

![사진 업로드 후 API가 원본을 저장하고 큐에 작업을 등록한다. 큐 등록이 확인되면 API는 202와 상태 조회 주소를 보내며, 워커는 별도 흐름에서 썸네일을 생성하고 상태를 갱신한다. 사용자는 상태 조회로 접수 이후의 진행을 확인한다.](image/22_23_upload_acceptance_and_thumbnail_completion.png)

원본만 저장되고 작업 등록이 실패하는 경우를 고려한다. 등록 재시도를 안전하게 만들고, 누락된 사진을 다시 등록할 경로를 둔다. 작업 메타데이터를 DB에 저장한다면 등록할 이벤트를 같은 트랜잭션에 기록하는 아웃박스를
쓸 수
있다. [Microsoft · 큐 기반 부하 평준화](https://learn.microsoft.com/en-us/azure/architecture/patterns/queue-based-load-leveling) · [AWS · 트랜잭셔널 아웃박스](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/transactional-outbox.html)

## 2. 새 작업의 대기와 큐 전체의 해소 시간을 계산한다

가상 FIFO 큐는 비어 있고 유입·처리율은 구간별로 일정하며 손실과 거절은 없다고 가정한다. 급증한 120초 동안 (100 − 40) × 120 = 7,200건이 쌓인다. 급증 끝에 들어온 작업은 앞에 있는 작업을
초당 40건씩 처리해야 하므로 약 3분 뒤에 실행을 시작한다. 평상시 유입이 초당 20건으로 돌아와도 큐는 초당 20건씩만 줄어, 급증이 끝난 뒤 6분에
비워진다. [Microsoft · 큐 기반 부하 평준화](https://learn.microsoft.com/en-us/azure/architecture/patterns/queue-based-load-leveling) · [Amazon Builders’ Library · 큐 적체와 복구](https://aws.amazon.com/builders-library/avoiding-insurmountable-queue-backlogs/)

![급증 시작 후 2분에 대기 작업이 7,200건에 이른다. 급증 마지막에 들어온 작업은 약 3분을 기다려 시작 후 5분 무렵에 처리되며, 전체 큐는 평시 유입이 계속되는 가운데 시작 후 8분에 비워진다.](image/22_23_peak_queue_growth_and_drain.png)

## 3. 소비율은 보호할 자원에 맞춘다

썸네일은 워커 CPU와 결과 저장소, 대량 알림은 외부 발송 API의 한도, 검색 색인은 색인 처리율을 기준으로 소비 속도를 정한다. 워커 수와 워커별 동시 실행 수를 바꿔 부하 시험을 하고, 저장소나 외부 서비스가
한계에 닿기 전에 전체 소비율에 상한을
둔다. [Microsoft · 큐 기반 부하 평준화](https://learn.microsoft.com/en-us/azure/architecture/patterns/queue-based-load-leveling) · [Amazon Builders’ Library · 큐 적체와 복구](https://aws.amazon.com/builders-library/avoiding-insurmountable-queue-backlogs/)

평소 초당 20건 유입 중 처리가 한 시간 멈추면 보존 조건 안에서 72,000건이 쌓인다. 복구 후 초당 40건을 처리하면 계속 들어오는 20건을 빼고 초당 20건씩 줄어 한 시간이 더 필요하다. 큐 길이나 대기
시간을 생산자에게 알려 전송을 줄이는 백프레셔를 적용할 수 있다. 제어할 수 없는 유입에는 별도 수락 한도와 거절 정책을
둔다. [Microsoft · 큐 기반 부하 평준화](https://learn.microsoft.com/en-us/azure/architecture/patterns/queue-based-load-leveling) · [Amazon Builders’ Library · 큐 적체와 복구](https://aws.amazon.com/builders-library/avoiding-insurmountable-queue-backlogs/)

## 4. 작업 실패와 중복 전달을 처리한다

최소 한 번 전달에서는 작업을 마쳤어도 확인 전에 워커가 멈추면 메시지를 다시 받을 수 있다. 같은 사진 ID와 변환 버전의 결과를 같은 저장 위치에 기록하는 방식으로 중복 실행 결과를 제어한다. 계속 실패하는
메시지는 재시도 횟수를 제한하고, 설정한 DLQ로 보내 원인을 수정한 뒤 다시
처리한다. [Amazon SQS · 가시성 시간 제한](https://docs.aws.amazon.com/AWSSimpleQueueService/latest/SQSDeveloperGuide/sqs-visibility-timeout.html) · [Amazon SQS · DLQ와 재수신 정책](https://docs.aws.amazon.com/AWSSimpleQueueService/latest/SQSDeveloperGuide/sqs-dead-letter-queues.html) · [Microsoft · 큐 기반 부하 평준화](https://learn.microsoft.com/en-us/azure/architecture/patterns/queue-based-load-leveling)

| 구현 예          | 소비와 실패 처리에서 확인할 점                                                                                                                                                                                                                                                                                                                                                                                                            |
|------------------|-------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| Amazon SQS       | 수신한 메시지는 가시성 제한 시간 동안 숨겨지며, 성공 후 삭제한다. 삭제 전에 시간이 지나면 다시 수신될 수 있다. 재수신 정책에서 DLQ 이동 기준을 정한다. [Amazon SQS · 가시성 시간 제한](https://docs.aws.amazon.com/AWSSimpleQueueService/latest/SQSDeveloperGuide/sqs-visibility-timeout.html) · [Amazon SQS · DLQ와 재수신 정책](https://docs.aws.amazon.com/AWSSimpleQueueService/latest/SQSDeveloperGuide/sqs-dead-letter-queues.html) |
| RabbitMQ 4.4     | 수동 확인과 prefetch로 미확인 전달 수를 제한한다. 재등록 없이 거절한 메시지는 DLX가 설정된 경우 그쪽으로 전달된다. [RabbitMQ 4.4 · 소비자 prefetch](https://www.rabbitmq.com/docs/consumer-prefetch) · [RabbitMQ 4.4 · Dead Letter Exchanges](https://www.rabbitmq.com/docs/dlx)                                                                                                                                                          |
| Apache Kafka 4.2 | 일반 소비자 그룹에서는 파티션 하나를 그룹 내 소비자 한 명이 맡고, 그룹의 오프셋을 기록한다. 소비 후에도 레코드는 보존 정책에 따라 남는다. 4.2부터 운영용 Share Groups를 사용하면 파티션을 여러 소비자가 함께 읽고 레코드 단위 확인을 할 수 있다. [Apache Kafka 4.2 · 로그와 소비자 설계](https://kafka.apache.org/42/design/design/) · [Apache Kafka 4.2 · Share Groups](https://kafka.apache.org/42/getting-started/upgrade/)            |

## 5. 응답 시간과 작업 완료 시간을 따로 본다

업로드 접수 p95와 썸네일 저장 완료까지의 p95를 각각 측정한다. 큐 길이, 가장 오래 기다린 작업의 나이, 재시도와 DLQ 유입량도 본다. SQS의 ApproximateAgeOfOldestMessage는
근삿값이므로 작업 접수 시각부터 완료까지의 측정과 함께 사용한다. 짧은 피크, 지속 고부하, 워커 장애와 복구를 따로
시험한다. [Microsoft · 큐 기반 부하 평준화](https://learn.microsoft.com/en-us/azure/architecture/patterns/queue-based-load-leveling) · [Amazon Builders’ Library · 큐 적체와 복구](https://aws.amazon.com/builders-library/avoiding-insurmountable-queue-backlogs/) · [Amazon SQS · CloudWatch 지표](https://docs.aws.amazon.com/AWSSimpleQueueService/latest/SQSDeveloperGuide/sqs-available-cloudwatch-metrics.html) · [Google SRE · 지연 집계와 측정 범위](https://sre.google/sre-book/service-level-objectives/#aggregation)
