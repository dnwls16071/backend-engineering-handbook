# Verification Engineering과 Codex

[4번 문서](../harness_engineering/04_harness_engineering_with_codex.md)에서는 Codex가 작업할 환경과 도구를 설계했다. 이 문서에서는 요구사항을 판정 기준으로
바꾸고, 어떤 근거를 모아 언제 변경을
받아들일지 정한다.

## 1. 빅테크 엔지니어들이 말하는 Verification Engineering

Shopify의 Tobi Lütke는 Vercel Ship 2026에서 개발팀이 변경을 검증할 수 있도록 하네스와 인수 테스트를 만드는 일을 강조했다. 사례로는 Ruby에서 Rust로 옮기는 스토어프런트 렌더러가
있었다. 전환 전에 두 구현의 출력을 바이트 단위로 비교할 수 있는 작업이다.

OpenAI의 Codex 팀은 자동 리뷰어에 저장소 탐색과 명령 실행을 제공해 diff에서 발견한 의심을 코드와 실행 결과로 확인한다. Google은 도구 호출이나 파일 변경처럼 에이전트가 실제로 한 일을 확인하는
행동 평가와, 최종 결과를 확인하는 종단 평가가 서로 보완한다고 설명한다.

이 문서에서 Verification Engineering은 **완료 조건을 실행 가능한 검사로 만들고, 검사 결과를 해당 변경에 연결해, 실패·승인·재검증을 운영하는 일**을 뜻한다. Codex에 결제 재시도 오류를
맡긴다면 “수정 완료”의 기준을 동일 키로 요청을 반복해도 결제 승인과 서비스의 결제 기록이 각각 한 건만 남는다는 관찰로 정의한다.

**공식
문서** [Vercel · Ship 2026 recap, Tobi Lütke와의 대화](https://vercel.com/blog/vercel-ship-2026-recap) · [OpenAI · A Practical Approach to Verifying Code at Scale](https://openai.com/safety-alignment/scaling-code-verification/) · [Google · The Anatomy of Harness Engineering](https://developers.googleblog.com/en/the-anatomy-of-harness-engineering-how-to-evaluate-iterate-and-guard-ai-coding-agents/)

## 2. 검증 원칙 1 — Cheap First

실패를 빠르게 구분할 수 있는 검사부터 실행한다. 영향받은 파일의 포맷·Lint·타입 검사와 재현 테스트를 작업 가까이에서 돌리고, 서비스 간 동작이 중요하면 통합·계약 테스트와 실행 중인 환경의 스모크 테스트로
넓힌다. 컴파일이 재현의 전제라면 해당 모듈을 먼저 빌드한다.

Codex에는 저장소에서 실제로 쓰는 검증 명령을 주고, 실패하면 명령·종료 상태·첫 유효한 오류를 기록하게 한다. 의존성 설치나 테스트 환경 문제가 생겼다면 제품 결함 재현과 구분해 기록한다. 빠른 검사를 통과한
뒤에는 해당 변경이 요구하는 검증까지 진행한다.

**공식
문서** [Anthropic · How the Claude Code team thinks about verification](https://claude.dev/blog/how-the-claude-code-team-thinks-about-verification/) · [OpenAI Cookbook · Iterating Development Workflows with Codex](https://developers.openai.com/cookbook/examples/codex/iterating-development-workflows-with-codex) · [Vercel · How do you verify code from a software factory?](https://vercel.com/i/verify-software-factory-code)

## 3. 검증 원칙 2 — Force, Don't Ask

반드시 통과해야 하는 검사는 병합 조건으로 설정한다. `AGENTS.md`에는 누구나 실행할 표준 검증 명령을 두고, 로컬 `Stop` 훅은 빠른 실패를 현재 작업에 돌려준다. 보호 브랜치의 필수 CI 검사는 실제
병합을 결정한다. 장기 작업에서 `/goal`로 검증 가능한 완료 기준을 줄 수 있으며, 브랜치 보호와 승인 정책은 별도로 설정한다.

합격 기준과 검사 설정도 보호한다. 변경 대상 PR이 검증 기준이나 CI 설정까지 고쳤다면 그 변경 자체를 담당자에게 리뷰받는다. 테스트 약화나 검증 생략을 발견할 수 있도록 수정된 테스트와 검사 범위를 확인하고,
증거가 적용되는 커밋을 기록한다. 새 검사를 도입할 때는 경고만 기록하는 기간에 오탐을 먼저 확인할 수 있다.

**공식
문서** [OpenAI · Custom instructions with AGENTS.md](https://learn.chatgpt.com/docs/agent-configuration/agents-md) · [OpenAI · Stop hook](https://learn.chatgpt.com/docs/hooks#stop) · [OpenAI · Follow a goal](https://learn.chatgpt.com/docs/use-cases/follow-goals) · [GitHub · About protected branches](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-protected-branches/about-protected-branches) · [Anthropic · How the Claude Code team thinks about verification](https://claude.dev/blog/how-the-claude-code-team-thinks-about-verification/)

## 4. 검증 원칙 3 — Cross-Check

구현과 다른 근거로 검사한다. 버그 수정이라면 같은 회귀 테스트가 변경 전에는 **보고된 이유로 실패**하고 변경 후에는 통과하는지 본다. 기대 결과는 독립된 픽스처나 계약에서 가져온다. 동작을 유지하는
마이그레이션에서는 같은 입력으로 기존·신규 구현의 결과를 비교하고, 달라져야 하는 항목은 승인된 예외로 명시한다.

Codex에서는 구현 세션과 검토 세션을 나눠 요구사항, 실제 diff, 테스트 출력, 대상 SHA를 검토자에게 전달할 수 있다. CLI에서 작업 트리를 검토할 때 `/review`를 사용한다. 리뷰 지적은 관련
경로·재현 조건·관찰 가능한 결과로 확인한다. 같은 불변식이라도 단위 테스트의 함수 결과와 통합 테스트의 저장 상태가 서로 다른 근거가 될 수 있다.

**공식
문서** [Vercel · Software factory의 테스트와 독립 리뷰](https://vercel.com/i/verify-software-factory-code) · [Anthropic · 속성 테스트와 차등 테스트](https://claude.dev/blog/how-the-claude-code-team-thinks-about-verification/) · [OpenAI · Codex CLI 명령](https://learn.chatgpt.com/docs/developer-commands?surface=cli) · [OpenAI · A Practical Approach to Verifying Code at Scale](https://openai.com/safety-alignment/scaling-code-verification/)

## 5. 검증 원칙 4 — Never Miss Twice

놓친 결함을 재현 가능한 검증으로 남긴다. 제품 동작의 결함은 회귀 테스트로, 기계적으로 판별할 수 있는 코드 규칙은 Lint나 구조 테스트로, 조건을 따져야 하는 반복 위험은 서비스별 리뷰 규칙으로 반영한다.
에이전트가 필요한 테스트를 실행하지 않고 완료했다고 보고한 경우에는 해당 명령 실행과 결과 기록을 하네스의 행동 평가로 검사한다.

Anthropic 팀은 장애를 일으킨 PR과 후속 수정·롤백을 리뷰어 평가에 활용한다. Codex 리뷰를 개선할 때도 과거 결함과 정상 변경을 함께 남겨 누락과 오탐을 확인한다. 예를 들어 결제 재시도에 따른 중복
기록을 놓쳤다면 연속 요청 사례를 회귀 테스트로 고정하고, 동시 요청이나 응답 유실도 기존 계약에 따른 별도 검증으로 추가할지 판단한다.

**공식
문서** [Anthropic · How the Claude Code team does code review, 평가 방법](https://claude.dev/blog/solving-code-review-at-anthropic/) · [Google · The Anatomy of Harness Engineering](https://developers.googleblog.com/en/the-anatomy-of-harness-engineering-how-to-evaluate-iterate-and-guard-ai-coding-agents/) · [OpenAI · Review GitHub pull requests with Codex](https://learn.chatgpt.com/docs/third-party/github)

## 6. 검증 원칙 5 — Stuck or Risky, Call a Human

중단 조건은 작업 전에 정한다. 같은 원인으로 검증 실패가 반복되거나, 제품 요구사항이 충돌하거나, 권한·데이터·배포 영향에 대해 담당자의 판단이 필요하면 결정을 요청한다. 안전한 로컬 재현이나 로그 확인처럼 이미
허용된 조사를 먼저 수행하고, 위험이 큰 작업은 실행 전 승인 지점에서 멈춘다.

Anthropic은 자체 검증에서 세 번의 수정 라운드 뒤에도 실패하면 사람을 부르는 사례를 공개했다. Foreman은 리뷰 수정 재시도를 최대 두 번으로 제한한다. 이 숫자는 각 팀의 운영 예시다. Codex에서
후속 검사를 `Stop` 훅으로 연결한다면 반복 제한을 두고, 마지막 실패 원인과 필요한 결정을 넘긴다. 인계에는 **검증 상태, 마지막 실패와 로그, 해본 조치, 영향 범위, 사람에게 필요한 결정**을 포함한다.

**공식
문서** [Anthropic · Failing tests require human attention](https://claude.dev/blog/how-the-claude-code-team-thinks-about-verification/) · [Vercel · Foreman의 독립 리뷰와 수정 한도](https://vercel.com/kb/guide/eve-software-factory) · [OpenAI · Agent approvals & security](https://learn.chatgpt.com/docs/agent-approvals-security) · [OpenAI · Stop hook](https://learn.chatgpt.com/docs/hooks#stop)

## 7. Anthropic이 공개한 여섯 겹의 검증 파이프라인

Anthropic의 Claude Code 팀은 검증을 여섯 층으로 설명한다. 아래 순서는 공개 글의 단계 설명을 따르며, 각각이 막는 실패를 Codex에 옮겨 적었다.

1. **PR 전 실행 검증.** 작성자가 테스트·빌드·스모크 테스트를 실행하고 결과를 남긴다. Codex가 현재 작업 트리에서 변경 전 실패와 수정 후 결과를 재현하도록 한다.
2. **PR의 AI 코드 리뷰.** 변경의 목적과 저장소를 함께 보고 결함 후보를 확인한다. Codex 리뷰에 해당 서비스의 리뷰 규칙을 주고, 지적에는 재현 조건과 근거 경로를 요구한다.
3. **병합을 막을 수 있는 보안 검토.** 일반 리뷰와 별도로 보안 영향을 확인한다. Codex 작업에서도 팀의 보안 검사와 승인 기준을 연결하고 열린 지적이 해결됐는지 확인한다.
4. **필수 자동 검사.** Lint, 타입 검사, 플랫폼별 테스트와 빌드를 실행한다. 팀 CI에서 필요한 작업을 필수 상태 검사로 설정한다.
5. **위험도별 사람 승인.** Anthropic 사례는 변경의 위험과 경로에 따라 승인 수를 정한다. Codex가 남긴 리뷰 의견은 근거로 쓰고, 사람 승인이 필요한 변경에는 코드 소유자와 보호 브랜치 정책을
   적용한다.
6. **병합 큐·기능 플래그·점진적 출시.** 병합할 조합으로 검증을 다시 실행하고, 변경을 제한된 범위에 먼저 노출한다. 해당 배포의 지표와 로그를 확인한 뒤 대상 범위를 확대한다.

원문 도식에서 빠른 탐지와 롤백은 여섯 층 아래에서 남은 실패를 처리한다. 플래그 비활성화나 이전 배포로 복구할 조건을 함께 정하고, 회고에서 어느 검사가 실패를 잡았어야 했는지 확인한다.

**공식
문서** [Anthropic · How the Claude Code team does code review, Layer by Layer](https://claude.dev/blog/solving-code-review-at-anthropic/) · [OpenAI · Review GitHub pull requests with Codex](https://learn.chatgpt.com/docs/third-party/github) · [GitHub · About protected branches](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-protected-branches/about-protected-branches)

## 8. Vercel이 공개한 Software Factory의 검증 파이프라인

**Foreman 템플릿**은 분류 → 분석 → 구현 → 독립 리뷰의 네 단계를 둔다. 분석 단계가 실제 저장소에서 인수 기준을 작성하고, 구현 단계는 저장소의 검사를 실행해 브랜치와 근거를 전달한다. 리뷰 단계는
푸시된 브랜치를 인수 기준과 대조해 각 항목의 통과 여부와 지적을 반환한다. 수정 요청에 따른 반복은 최대 두 번이며, 리뷰를 통과하면 Draft PR을 만들고 준비 완료와 병합은 사람이 결정한다.

**Vercel AI SDK 팀의 운영 사례**에서는 `blockedDomains` 지원을 추가할 때 기존 `main`에서 기능이 빠졌음을 먼저 프로브로 확인했다. 구현 에이전트는 실제 API 호출로 지정한 도메인이
제외되는지 검증했고, 자동 리뷰는 부작용·성능·호환성 위험을 평가했다. 담당자가 증거와 diff를 확인하고 PR #18033을 병합했으며, 백포트는 별도로 검토했다.

Codex에서 이 방식을 적용할 때는 요구사항별로 **변경 전 관찰, 변경 후 관찰, 검증한 SHA와 환경, 실행 명령·결과, 미확인 항목**을 PR에 남긴다. 실패·실행 불가·미실행은 구분해 기록한다. 브라우저나
프리뷰를 사용했다면 어느 배포와 계정 조건에서 어떤 동작을 실제로 관찰했는지 적는다.

**공식
문서** [Vercel · Build a software factory with eve](https://vercel.com/kb/guide/eve-software-factory) · [Vercel · Building a software factory for AI SDK](https://vercel.com/blog/building-a-software-factory-for-ai-sdk) · [Vercel · How do you verify code from a software factory?](https://vercel.com/i/verify-software-factory-code)

## 9. 적용 예시 — Codex에 검증 가능한 완료 기준 주기

아래 프롬프트는 결제 재시도 버그를 가정한다. 맡길 작업과 제출할 증거를 한 요청에 적고, 실서비스 승인 권한은 기존 배포 정책에서 관리한다.

```text
[목표]
같은 멱등 키로 요청을 재시도해도 결제 대역의 승인 건수와 서비스의 결제 기록은 각각 한 건만 남게 해.
기존 API 상태 코드와 응답 계약을 유지해.

[검증]
1. 결제 테스트 대역으로 중복을 재현하고, 기준 리비전에서 실패 이유를 기록해.
2. 수정 후 같은 입력을 다시 실행해 결제 대역의 승인 건수와 저장된 결제 기록 수를 확인해.
3. 변경 모듈의 빠른 검사와 관련 통합 테스트를 실행해. 기존 단건 결제도 검증해.
4. 결과에는 기준·수정 리비전, 명령, 관찰값, 결과 상태와 로그 경로를 남겨.

[인계]
같은 실패가 수정·재검증 두 차례 뒤에도 지속되거나 운영 데이터가 필요해지면,
확인한 근거와 영향 범위, 다음 단계에 필요한 결정을 보고해.
```

**공식
문서** [OpenAI · Follow a goal](https://learn.chatgpt.com/docs/use-cases/follow-goals) · [OpenAI Cookbook · Iterating Development Workflows with Codex](https://developers.openai.com/cookbook/examples/codex/iterating-development-workflows-with-codex) · [Vercel · Evidence for a proposed change](https://vercel.com/i/verify-software-factory-code)
