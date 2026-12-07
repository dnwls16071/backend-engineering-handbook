# Amazon은 과부하에서 어떻게 Goodput을 지킬까

Amazon은 서버가 받아들인 요청을 클라이언트가 쓸 수 있는 시간 안에 완료하기 위해 초과 요청을 일찍 거절한다. 글에서 유입 처리량은 서버가 받는 초당 요청 수이고, Goodput은 그중 오류 없이 제시간에 완료된 초당 요청 수다. [AWS · Using load shedding to avoid overload](https://builder.aws.com/content/3Eun1EEyX6p2e3VYNyRLSJzLuMV/using-load-shedding-to-avoid-overload)

## 1. 타임아웃과 재시도가 만드는 과부하를 끊는다

동시 작업이 늘면 공유 자원 경합과 대기가 길어진다. 클라이언트가 타임아웃된 뒤에도 서버가 작업을 이어가면 그 자원이 낭비되고, 여러 호출 계층이 각각 재시도하면 하위 서비스의 부하가 다시 증가한다. 수락량을 제어하면 처리 중인 요청의 지연을 줄일 수 있다. 거절에도 비용이 들기 때문에 극단적인 유입에서는 Goodput이 다시 떨어질 수 있다. [AWS · 과부하와 Goodput](https://builder.aws.com/content/3Eun1EEyX6p2e3VYNyRLSJzLuMV/using-load-shedding-to-avoid-overload)

## 2. 서버의 여유를 보고 거절하고 진행 중인 작업을 보호한다

게이트웨이와 프록시는 대량 유입을 저렴하게 제한할 수 있고, 서버는 로컬 부하와 요청의 중요도를 보고 더 세밀하게 거절할 수 있다. 서버에 도달한 요청은 호출자의 데드라인을 받고 큐에서 꺼낼 때 남은 시간을 다시 확인한다. 시작과 완료가 나뉜 작업에서는 완료 요청을 우선하는 편이 이미 처리한 일을 보존하는 데 유리하다. 페이지 크기의 상한도 요청 한 건의 자원 비용을 예측하는 데 도움이 된다. [AWS · 계층별 거절과 요청 수명](https://builder.aws.com/content/3Eun1EEyX6p2e3VYNyRLSJzLuMV/using-load-shedding-to-avoid-overload)

프레임워크의 실행기와 로드밸런서, 운영체제 소켓 버퍼에도 요청이 쌓일 수 있다. 대기열 길이와 함께 대기 시간에도 상한을 두고, 처리할 때 이미 기한이 지난 요청은 버린다. 앞단에서 초과 요청을 즉시 거절한다면 대기열 깊이와 빠른 거절 건수를 함께 관측한다. [AWS · Watching out for queues](https://builder.aws.com/content/3Eun1EEyX6p2e3VYNyRLSJzLuMV/using-load-shedding-to-avoid-overload)

![수락 한도를 넘긴 요청은 실행 큐에 넣기 전에 거절한다. 수락한 요청은 큐에서 꺼낼 때 호출자의 데드라인을 확인해, 기한이 남으면 실행하고 지났으면 종료한다.](image/32_admission_and_queue_deadlines.png)

## 3. 빠른 거절을 성공 지연과 분리해서 본다

거절이 빨리 끝나면 성공과 거절을 합친 중앙값이 낮아져도 성공 응답은 느릴 수 있다. 수락한 요청의 응답 시간, 거절률과 이유, 클라이언트 기준 성공률·Goodput을 함께 본다. 여유가 있는데 거절하는 경우는 연결 수나 동시성 상한이 너무 낮은지 확인한다. [AWS · Visibility](https://builder.aws.com/content/3Eun1EEyX6p2e3VYNyRLSJzLuMV/using-load-shedding-to-avoid-overload)

## 4. 포화 이후와 가용 영역 손실까지 테스트한다

고정된 서버 수로 포화점을 넘어 유입을 올려 Goodput이 얼마나 유지되는지 본다. 같은 유입에서 서버를 줄이는 시험은 인스턴스당 부하를 올리는 데 유용하고, 전체 경로 시험은 의존 서비스 병목을 드러낸다. 셰딩이 CPU를 먼저 낮추면 CPU 기반 자동 확장이 늦어질 수 있으므로, 확장 신호와 가용 영역 하나를 잃은 뒤 남는 용량도 검증한다. [AWS · 한계 초과 시험과 자동 확장](https://builder.aws.com/content/3Eun1EEyX6p2e3VYNyRLSJzLuMV/using-load-shedding-to-avoid-overload)
