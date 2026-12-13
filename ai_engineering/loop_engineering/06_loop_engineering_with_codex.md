# Loop Engineering과 Codex

[5번 문서](../verification_engineering/05_verification_engineering_with_codex.md)에서는 변경을 받아들일 증거를 정했다. 6번 문서에서는 그 증거로 다음
시도를 결정하고, 여러 회차를 어디서 끝낼지 설계한다. Codex 명령 중심의 요약은 [Codex 루프 엔지니어링](../../codex/13_loop_engineering_with_codex.md)에도 있다.

## 1. 빅테크 엔지니어들이 말하는 Loop Engineering

Anthropic의 Claude Code 팀은 에이전트 루프를 종료 조건이 충족될 때까지 작업 주기를 반복하는 것으로 설명한다. OpenAI의 Codex Cookbook은 검토 → 수정 → 검증을 한 회차로 두고,
검증에서 남은 문제를 다음 수정의 입력으로 돌려보낸다. 이 문서에서 **Loop Engineering**은 이 반복에 필요한 목표, 검증, 상태 기록, 다음 회차와 종료 조건을 설계하는 일을 뜻한다.

OpenAI의 **Performance Factory**는 이를 운영에 적용했다. 성능 알림이 작업을 열면 Codex가 로그·트레이스·프로파일로 원인을 조사하고 수정안을 제안한다. 엔지니어가 검토한 변경이 배포되면
다른 에이전트가 같은 작업을 이어받아 성능이 기준선으로 돌아왔는지 확인한다. 검토나 배포를 기다릴 때는 이벤트가 다음 회차를 깨운다.

Codex에서 사람이 시작하는 단일 장기 작업은 CLI의 `/goal`에 결과와 확인 방법을 적어 진행할 수 있다. 스케줄이나 CI 이벤트로 여러 실행을 연결해야 한다면 외부 실행기가 `codex exec`를
호출하고 검사 결과에 따라 재시도·보류·종료를 결정하는 구조를 쓸 수 있다.

**공식
문서** [Anthropic · Getting started with loops](https://claude.com/resources/articles/getting-started-with-loops) · [OpenAI Cookbook · Build iterative repair loops with Codex](https://developers.openai.com/cookbook/examples/codex/build_iterative_repair_loops_with_codex) · [OpenAI · Performance Factory](https://openai.com/index/how-openai-performance-factory-keeps-chatgpt-fast/) · [OpenAI · Codex 장기 작업](https://learn.chatgpt.com/docs/long-running-work?surface=cli) · [OpenAI · 비대화형 실행](https://learn.chatgpt.com/docs/non-interactive-mode)

## 2. 루프 설계 체크리스트 4가지

1. **작업 명세.** 산출물과 변경 범위, 지켜야 할 계약을 적는다. 예를 들어 주문 목록의 조회 경로를 최적화하되 API 응답, 항목 순서와 페이지네이션을 보존한다.
2. **합격 체크리스트.** 기준 리비전과 입력 데이터, 실행할 검사, 채택할 개선 폭을 먼저 고정한다. 성능 목표와 정확성 조건을 함께 둔다. 목표를 수치로 만들기 어렵다면 다음 절의 관찰 가능한 합격 조건을
   쓴다.
3. **판정자와 피드백.** 테스트나 벤치마크가 산출물에서 증거를 읽게 하고, 정성 검토에는 구현과 분리된 리뷰를 붙인다. 매 회차에 가설, 대상 리비전, 실행 명령, 측정값, 판정 이유를 남긴다. 성공 후보와
   실패 이유가 기록되어야 새 세션에서도 이어갈 수 있다.
4. **예산과 종료.** 필수 검사를 통과하면 성공으로 끝낸다. 시도·시간 상한, 진전 없는 연속 회차 수, 사람에게 넘길 조건도 함께 정한다. 프롬프트에 적은 예산으로 시작하고, 시간을 강제로 제한해야 하는
   자동화에서는 실행기가 타임아웃과 재시도 상한을 적용한다.

`/goal`에 목표를 설정해도 권한과 승인 정책은 그대로 적용된다. 별도 워크트리마다 실험 대상과 기록을 분리하고, 성능을 비교할 때는 동일한 측정 환경을 사용한다. 같은 머신에서 성능 측정을 동시에 돌리면 서로의
자원 사용이 결과에 섞일 수 있으므로 탐색과 최종 측정을 분리한다.

**공식
문서** [OpenAI · Long-running work](https://learn.chatgpt.com/docs/long-running-work?surface=cli) · [OpenAI Cookbook · 반복 기록과 종료 조건](https://developers.openai.com/cookbook/examples/codex/build_iterative_repair_loops_with_codex#generalize-to-a-continuous-loop) · [OpenAI · 비대화형 실행](https://learn.chatgpt.com/docs/non-interactive-mode) · [OpenAI · Git worktrees](https://learn.chatgpt.com/docs/environments/git-worktrees) · [Karpathy · autoresearch 실험 명세](https://github.com/karpathy/autoresearch/blob/master/program.md)

## 3. 목표를 수치로 나타내기 어려울 때

품질 목표를 **관찰 가능한 필수 조건**과 **사람이 판단할 선호**로 나눈다. 첫 번째는 실행 결과로 통과 여부를 확인하고, 두 번째는 합의한 기준으로 후보를 비교한다. 예를 들어 “결제 실패 후 재시도하기
쉽게”를 다음처럼 검증할 수 있다.

| 검증 항목   | 합격 근거                                                                                                        |
|-------------|------------------------------------------------------------------------------------------------------------------|
| 입력 보존   | 결제 대역에서 실패를 주입한 뒤 장바구니와 배송 입력이 유지된다.                                                  |
| 재시도 결과 | 결제 승인 직후 응답이 유실된 상황에서 같은 멱등 키로 재시도하면 승인 기록과 서비스의 결제 기록이 각각 한 건이다. |
| 오류 안내   | 동일한 실패 시나리오를 재현한 두 화면에서 원인, 다음 행동, 입력 유지 여부가 드러나는지 독립 검토자가 비교한다.   |

Codex에 구현을 맡기고 검토는 별도 세션에서 수행할 수 있다. 검토자에게 동일한 재현 절차와 이전·이후 증거, 기준별 합격·불합격 예시를 준다. 모델이 정성 판정을 보조한다면 먼저 사람이 라벨링한 결과와 판정이
얼마나 일치하는지 확인하고, 불일치가 남은 항목은 담당자가 결정하게 한다.

직접 측정이 느리거나 흔들릴 때는 대리 지표로 짧은 루프를 만들 수 있다. 예를 들어 요청당 DB 쿼리 수를 실험 중 확인하고, 실제 쿼리 비용과 사용자 응답 시간도 별도로 측정한다. 쿼리 수가 줄어도 응답 시간이
개선되지 않는다면 채택 근거를 다시 확인한다.

**공식
문서** [OpenAI · Evaluation best practices](https://developers.openai.com/api/docs/guides/evaluation-best-practices) · [Anthropic · Demystifying evals for AI agents](https://www.anthropic.com/research/demystifying-evals-for-ai-agents) · [OpenAI Cookbook · 검토·수정·검증](https://developers.openai.com/cookbook/examples/codex/build_iterative_repair_loops_with_codex) · [Anthropic · 성능 대리 지표와 실측](https://claude.dev/blog/how-we-made-claude-ai-faster/)

## 4. Anthropic이 2주 만에 핵심 사용자 경험을 약 3배 개선한 방법

Anthropic은 2026년 8월 2주간의 스프린트에서 claude.ai와 데스크톱 앱의 핵심 사용자 경험을 약 3배 빠르게 만들었다고 보고했다. 앱 시작, 대화 시작·열기, 메시지 전송을 중심으로 13개 측정
항목을 잡았고, 실제 사용자 모니터링에서 새로 연 웹 페이지에 입력할 수 있기까지 걸리는 시간은 p75 기준 3.1초에서 0.55초로 줄었다.

1. **사용자 지연을 재현한다.** 느린 구간의 화면 녹화나 트레이스로 문제를 좁히고, 배포를 기다리지 않고 비교할 실험실 벤치마크를 만든다.
2. **대리 지표가 실제 시간을 설명하는지 확인한다.** CI에서 밀리초 측정이 불안정한 경로에는 CPU 명령어 실행 횟수를 후보로 삼았다. 메시지 트리 구성과 상태 줄 스캔에서 명령어 수는 각각 48%, 31%
   줄었고, 같은 경로의 경과 시간도 각각 78%, 44% 줄었다.
3. **검증된 개선을 고정한다.** 두 경로의 명령어 수가 상한을 넘으면 CI가 실패하도록 했다. 일일 작업은 더 낮은 값이 나올 때 상한을 낮췄다. 이런 식으로 허용 상한을 개선 방향으로만 조이는 방식을 **래칫
   (ratchet)**이라고 한다.
4. **출시 결과를 다음 회차에 반영한다.** 사람 승인과 자동 리뷰를 거쳐 점진적으로 출시했다. 실사용 지표로 개선을 확인했고, 개선되지 않으면 기능 플래그를 끄고 다시 실험했다.

Codex로 옮길 때도 피드백을 두 단계로 둔다. 로컬에서는 짧은 벤치마크로 후보를 좁히고, 테스트와 같은 환경에서의 반복 측정으로 후보를 채택한다. 출시를 맡은 팀은 실제 트래픽의 지표를 확인하고 다음 탐색과 회귀
검사에 반영한다.

**공식
문서** [Anthropic · How we made claude.ai 3x faster in two weeks](https://claude.dev/blog/how-we-made-claude-ai-faster/) · [OpenAI · Codex로 성능 회귀 조사와 배포 후 확인](https://openai.com/index/how-openai-performance-factory-keeps-chatgpt-fast/)

## 5. 밤새 실행하는 코드 최적화 루프

**OpenAI의 야간 Codex 프로토타입.** Codex 팀 엔지니어는 야간 실행으로 Responses API의 WebSocket 프로토타입을 만들었다. 이후 API 팀과 설계를 다듬어 연결 안에서 이전 응답
상태를 재사용하고 반복 처리를 줄였다. OpenAI가 보고한 에이전트 루프의 종단 간 약 40% 개선은 캐싱·네트워크 경로·WebSocket 등을 포함한 전체 작업의 결과다.

**GPU MODE의 Codex 최적화 사례.** 참가자 Sankalp는 `/goal`로 특정 입력 크기의 QR 커널을 최적화하고, 입력 크기별 검증 결과와 실행 시간으로 후보를 평가했다. 여러 날 중 일부는 밤새
실행했다. 참가자가 보고한 약 232배는 14일간의 대회에서 B200의 초기 `torch.geqrf` 기준 약 419,000 µs와 최종 추적값 1,805 µs를 비교한 수치다. 중간에 정체되자 유망한 구현을 여러
개 유지해 추가로 탐색했다.

### Codex에 맡길 수 있는 야간 목표 예시

주문 목록 API를 가정한다. 잠들기 전에 별도 워크트리에서 기준선과 첫 회차를 한 번 확인한다. 아래의 시간·시도 상한은 예시다. 실제 상한은 측정 1회에 걸리는 시간과 실행 비용을 기준으로 정한다.

~~~text
/goal 주문 목록 조회 경로의 p95를 기준 리비전의 절반 이하로 낮춰.
같은 데이터 스냅샷, 동시성, 워밍업 조건, 표본 수로 변경 전후를 비교하고 API 계약과 정렬 순서를 유지해.
프로파일로 가설을 하나 세우고 수정한 뒤 관련 테스트와 벤치마크를 다시 실행해.
테스트가 통과하고 반복 측정에서도 개선이 재현되는 후보만 채택해.
회차별 가설, 리비전, 명령, p95, 메모리 사용량, 채택 여부와 로그 경로를 남겨.
목표 달성, 6시간 경과, 10회 시도, 3회 연속 개선 없음 중 먼저 도달한 조건에서 멈춰.
권한이나 계약 변경이 필요하면 확인한 근거와 필요한 결정을 보고해.
마지막에 채택 후보와 기준선의 비교 결과, 남은 실패, 재현 절차를 정리해.
~~~

시간을 강제로 제한하거나 실행 증거를 자동 수집할 때는 외부 실행기가 `codex exec --json`의 이벤트를 기록하고 자체 타이머와 검증 명령으로 다음 회차를 판단할 수 있다. 아침에는 채택 후보를 동일한
환경에서 다시 측정하고, diff와 정확성 테스트를 확인한 뒤 검토에 올린다.

**공식
문서** [OpenAI · Speeding up agentic workflows with WebSockets](https://openai.com/index/speeding-up-agentic-workflows-with-websockets/) · [GPU MODE · QR v2 대회 결과](https://www.gpumode.com/leaderboard/774?tab=rankings) · [OpenAI · Long-running work](https://learn.chatgpt.com/docs/long-running-work?surface=cli) · [OpenAI · 비대화형 실행과 JSONL](https://learn.chatgpt.com/docs/non-interactive-mode) · [Sankalp · Codex 실험 기록](https://sankalp.bearblog.dev/autoresearch/)
