# Harness Engineering과 Codex

Codex가 무엇을 읽고, 어떤 도구로 작업하며, 어디까지 변경할 수 있고, 무엇으로 결과를 검증하는지
설계한다. [2번 문서](../context_engineering/02_context_engineering_for_codex.md)의 컨텍스트
관리와 [3번 문서](../second_brain/03_building_a_second_brain_with_codex.md)의 지식 관리가 이 작업 환경의 일부다.

## 1. 빅테크 엔지니어들이 말하는 Harness Engineering

OpenAI의 Ryan Lopopolo는 Codex로 제품을 만든 사례에서 엔지니어의 일을 **의도를 명시하고, 실행 환경을 설계하고, 결과를 검증하는 피드백 루프를 구축하는 일**로 설명한다. Google
Cloud는 모델에 도구와 실행 환경을 연결하는 소프트웨어를 에이전트 하네스로 설명하고, 도구 사용 같은 행동과 최종 결과를 각각 평가한다. Anthropic은 모델이 바뀌면 예전에 필요했던 절차와 제약도 다시
평가하라고 권한다.

Codex의 에이전트 루프에 팀이 더하는 하네스는 저장소 지침, 실행 환경, 검증 도구, 병합 정책이다. 예를 들어 결제 재시도 오류를 맡기려면 Codex가 계약과 정상 패턴을 찾고, 안전한 테스트 환경에서 실패를
재현하고, 수정 결과를 다시 검증할 수 있어야 한다.

**공식
문서** [OpenAI · Harness engineering](https://openai.com/index/harness-engineering/) · [Google Cloud · Agent harnesses](https://cloud.google.com/blog/topics/developers-practitioners/agent-factory-recap-agent-harnesses-shifting-left-and-autonomous-coding) · [Google · The Anatomy of Harness Engineering](https://developers.googleblog.com/en/the-anatomy-of-harness-engineering-how-to-evaluate-iterate-and-guard-ai-coding-agents/) · [Anthropic · Unhobbling agent harnesses](https://claude.dev/blog/unhobbling-agent-harnesses/)

## 2. 하네스를 개선할 때 손보는 다섯 곳

OpenAI·Google·Uber 사례를 Codex 저장소에 적용할 수 있도록 다섯 항목으로 정리하면 다음과 같다.

1. **지식과 기본 지침**. `AGENTS.md`에서 검증 명령, 팀 예외, 설계 문서와 대표 테스트의 위치를 안내한다.
2. **반복 작업 절차**. 장애 분류, 문서 확인, 릴리스 준비를 Skill로 만들고, 언제 실행해 무엇을 산출하는지 적는다.
3. **도구와 실행 환경**. 재현 가능한 테스트 환경과 필요한 CLI·MCP만 준비한다. 도구 결과는 다음 판단에 필요한 필드와 원문 위치를 반환한다.
4. **실행 통제**. 샌드박스와 승인 정책으로 작업 범위를 정한다. Hook으로 관찰 가능한 이벤트에서 검사를 실행하고, 공용 브랜치의 병합 조건은 CI에 둔다.
5. **피드백과 평가**. 빠른 Lint와 테스트로 수정에 필요한 오류를 전달한다. 같은 작업 입력으로 하네스 변경 전후의 도구 선택, 테스트 성공, 시간과 토큰 사용량을 비교한다.

**공식
문서** [OpenAI · Harness engineering](https://openai.com/index/harness-engineering/) · [OpenAI · Agent approvals & security](https://learn.chatgpt.com/docs/agent-approvals-security) · [Google · Behavioral evaluations](https://developers.googleblog.com/en/the-anatomy-of-harness-engineering-how-to-evaluate-iterate-and-guard-ai-coding-agents/) · [Uber · How Uber Evals 1 Million Agent Skill Invocations a Month](https://www.uber.com/us/en/blog/optimizing-ubers-agent-skills/)

## 3. 지시 파일에 적었는데 에이전트가 안 지킬 때

Anthropic은 `CLAUDE.md` 문제를 진단할 때 실제 로딩 여부, 구체성, 다른 지시와의 충돌을 확인하라고 안내한다. **Codex에서 점검할 파일은 `AGENTS.md`다.**

1. **읽혔는지 확인한다.** 새 세션을 대상 작업 디렉터리에서 시작해 적용된 지침을 확인한다. 전역과 저장소의 경로별 `AGENTS.md`, `AGENTS.override.md`, 지침 합산 상한 때문에 예상과
   다른 내용이 들어올 수 있다.
2. **실행할 행동으로 고친다.** “기존 규칙을 지켜”를 “결제 코드를 수정했다면 결제 모듈의 검증 명령을 실행하고 실패한 테스트 이름을 보고해”처럼 적는다. 이전 명령이나 중복·상충 지침은 현재 규칙에 맞춰
   정리한다.
3. **반드시 필요한 동작을 자동화한다.** 수정 후 검사에는 지원되는 Hook 이벤트를 쓰고, 병합 전에 꼭 통과해야 할 검증은 CI에 둔다. 파일·네트워크 권한은 샌드박스와 승인 정책으로 설정한다.

**공식
문서** [Anthropic · Claude Code 지시 로딩 및 충돌 진단](https://code.claude.com/docs/en/memory#claude-isnt-following-my-claudemd) · [OpenAI · Custom instructions with AGENTS.md](https://learn.chatgpt.com/docs/agent-configuration/agents-md) · [OpenAI · Hooks](https://learn.chatgpt.com/docs/hooks) · [OpenAI · Agent approvals & security](https://learn.chatgpt.com/docs/agent-approvals-security)

## 4. 최신 모델에서 상시 지침을 덜어내는 기준

Anthropic은 최신 Claude가 개선된 판단력을 발휘할 수 있도록 과거 모델에 맞춘 고정 절차를 재검토하라고 안내한다. 코드에서 쉽게 알아낼 수 있는 디렉터리 구조나 의존성 목록도 `CLAUDE.md`에서
덜어낼 후보로 본다. Gloaguen 등의 실험에서는 지침 파일을 추가했을 때 작업 성공률이 전반적으로 개선되지는 않았고 추론 비용은 평균 20% 넘게 증가했다. 이 결과는 연구가 비교한 에이전트와 작업에 해당한다.

Codex의 루트 `AGENTS.md`에는 팀만 아는 예외, 변경 시 지켜야 할 불변식, 정확한 검증 명령과 문서 위치를 남긴다. 모델에게 순서를 일일이 지정하던 지침은 완료 기준과 필수 제약으로 줄여 본다. 동일한
모델과 체크아웃에서 평소 작업을 다시 실행해 성공률, 빠뜨린 제약, 재작업과 비용을 비교한 뒤 채택한다.

**공식
문서** [Anthropic · Unhobbling agent harnesses](https://claude.dev/blog/unhobbling-agent-harnesses/) · [Anthropic · My CLAUDE.md is too large](https://code.claude.com/docs/en/memory#my-claude-md-is-too-large) · [Gloaguen 외 · Evaluating AGENTS.md, v3](https://arxiv.org/abs/2602.11988v3) · [OpenAI · Codex Best practices](https://learn.chatgpt.com/guides/best-practices)

## 5. 지시 파일과 Second Brain이 있어도 Skill이 필요한 이유

- **`AGENTS.md`**에는 프로젝트에서 매번 적용해야 하는 작업 규칙과 먼저 찾아갈 문서 위치를 둔다.
- **[Second Brain](../second_brain/03_building_a_second_brain_with_codex.md)**에는 재시도 정책을 선택한 이유, 이전 장애의 증거, 승인된 런북처럼 찾아볼
  지식을 둔다.
- **Skill**에는 “실패한 CI를 분류할 때 로그를 어떻게 추리고 어떤 결과를 반환할지”처럼 반복할 절차를 담는다. 필요하면 참조 문서, 스크립트와 출력 예시를 같이 묶는다.

Codex는 처음에 Skill 이름과 설명, 경로를 제공하고 선택한 Skill의 `SKILL.md` 전체를 읽는다. 작업마다 긴 절차를 미리 넣는 비용을 줄일 수 있다. 정책 원문은 기존 문서에 두고 Skill에서는
그 문서를 읽을 시점과 사용할 검증 방법을 지정한다.

**공식
문서** [OpenAI · Build skills](https://learn.chatgpt.com/docs/build-skills) · [OpenAI · Custom instructions with AGENTS.md](https://learn.chatgpt.com/docs/agent-configuration/agents-md) · [OpenAI · Harness engineering](https://openai.com/index/harness-engineering/)

## 6. 만들어 둔 Skill을 Codex가 안 불러 쓸 때

1. **목록에서 확인한다.** Codex CLI에서 `/skills` 또는 `$`로 목록을 열어 본다. 없으면 저장소의 `.agents/skills/<이름>/SKILL.md`가 시작 디렉터리에서 저장소 루트까지의
   탐색 경로에 있는지, `name`·`description`이 유효한지 확인한다. 같은 이름이 겹치면 해당 경로를 확인하고, 변경이 목록에 안 뜨면 재시작한다.
2. **명시적으로 실행한다.** `$ci-failure-triage`처럼 직접 선택해 필요한 도구와 파일에 접근하고, 지시한 산출물을 만드는지 확인한다.
3. **자동 선택을 점검한다.** 명시 호출만 되면 설명에 실제 사용자가 쓰는 표현과 사용 범위를 넣는다. `agents/openai.yaml`의 `allow_implicit_invocation: false`는
   자동 선택을 끄며 명시 호출은 허용한다. Skill이 많으면 초기 목록의 예산 때문에 설명이 축약되거나 일부가 빠질 수 있다.

```yaml
---
name: ci-failure-triage
description: CI가 실패했거나 테스트 잡의 원인 분류를 요청받았을 때 사용한다. 대상 체크아웃의 테스트 실패를 재현하고 첫 실패, 관련 파일, 재실행할 명령을 요약한다.
---
```

**공식 문서** [OpenAI · Build skills, 호출 방식·탐색 경로·자동 호출 정책](https://learn.chatgpt.com/docs/build-skills)

## 7. Skill이 오히려 성능을 떨어뜨리는 순간

기존 테스트와 다른 버전의 명령을 고정하거나, 관련 없는 작업에서도 호출되거나, 독립적으로 끝낼 수 있는 일을 긴 절차로 강제하면 재탐색과 불필요한 도구 호출이 늘어난다. SkillsBench v4에서는 검토해
작성한 Skill의 효과가 모델·하네스 조합마다 달랐고, 최대 세 모듈에 집중한 Skill이 큰 묶음보다 좋은 결과를 냈다. 실제 공개 Skill 집합의 선택까지 포함한 별도 연구에서는 조건이 복잡해질수록 이점이
줄었다.

Uber는 실제 요청을 사용해 적합한 Skill과 도구가 올바른 순서로 선택됐는지 평가하고, 격리 환경에서 작성자의 로컬 설정에 대한 숨은 의존성을 찾았다. Codex에서도 **Skill 없음·명시 호출·자동
선택**을 같은 요청으로 비교한다. 대상 작업과 비대상 작업을 모두 넣고, 테스트 통과, 호출 정확도, 읽은 자료와 재작업을 확인한다.

**공식
문서** [Li 외 · SkillsBench, v4](https://arxiv.org/abs/2602.12670v4) · [How Well Do Agentic Skills Work in the Wild](https://arxiv.org/abs/2604.04323) · [Uber · How Uber Evals 1 Million Agent Skill Invocations a Month](https://www.uber.com/us/en/blog/optimizing-ubers-agent-skills/)

## 8. MCP vs CLI, 무엇을 쓸까?

- **CLI**는 Codex가 작업하는 환경에 도구가 설치돼 있고, 빌드·테스트·Git처럼 입력과 출력이 명확한 작업에 먼저 검토한다. 질의, 상태 확인, 결과 필터링을 스크립트로 묶으면 중간 응답이 컨텍스트에
  반복해서 들어오는 일을 줄일 수 있다.
- **MCP**는 이슈 트래커, 문서 검색, 디자인처럼 외부 시스템의 도구를 구조화된 입력으로 호출하고, 여러 클라이언트에서 연결과 권한을 관리할 때 검토한다. Codex에는 그 작업에 쓸 서버와 도구를 선택해
  노출한다.
- **선택 기준**은 설치 가능 여부, 인증과 권한, 호출 횟수, 모델에게 반환되는 데이터량이다. Uber의 코드 실행 방식은 스크립트 안에서 조회와 상태 확인을 처리한 사례이며, 같은 업무에 두 연결 방식이 있을
  때 실제로 측정할 항목을 보여 준다.

**공식
문서** [OpenAI · Model Context Protocol](https://learn.chatgpt.com/docs/extend/mcp) · [Uber · Running a Software Factory Efficiently at Uber Scale](https://www.uber.com/us/en/blog/efficient-software-factory/) · [Anthropic · Code execution with MCP](https://www.anthropic.com/research/code-execution-with-mcp)

## 9. Skill + MCP Pattern

**Skill이 절차를 정하고 MCP가 작업 시점의 자료를 조회한다.** 예를 들어 라이브러리 호환성 검토 Skill은 저장소에서 실제 버전을 확인하고, Context7에서 해당 버전의 API 자료를 조회하고, 공식
원문과 컴파일·테스트로 검증하는 순서를 담는다.

```text
입력     변경할 API, 대상 모듈, 사용 중인 라이브러리
로컬     빌드 설정과 잠금 파일 또는 해석된 의존성에서 버전을 확인
MCP      Context7에서 라이브러리 ID와 버전을 지정해 관련 절을 조회
검증     반환 자료의 대상 버전과 공식 원문을 대조하고 관련 빌드·테스트를 실행
출력     적용한 API와 버전, 원문 링크, 실행한 검증, 남은 불확실성
```

Codex의 Skill은 `agents/openai.yaml`에 MCP 도구 의존성을 선언할 수 있다. 작업 지침에는 연결 실패나 권한 부족 때 사용할 확인 경로도 적는다. 공개 API를 조사하는 경우 공식 버전
문서로 넘어가고, 접근 권한이 필요한 사내 자료는 접근 가능한 근거까지만 보고한다.

**공식
문서** [OpenAI · Build skills, Tool dependencies](https://learn.chatgpt.com/docs/build-skills) · [OpenAI · Model Context Protocol](https://learn.chatgpt.com/docs/extend/mcp) · [Upstash · Context7 MCP](https://github.com/upstash/context7/blob/master/packages/mcp/README.md)

## 10. Context7을 연결해도 오래된 코드가 나오는 이유

1. **조회 자체가 빠졌다.** 도구가 연결됐어도 해당 작업에서 호출됐는지 확인해야 한다. 라이브러리 API나 설정을 바꿀 때 구현 전에 Context7으로 확인하라는 규칙을 두고, 결과에 근거 링크를 남기게
   한다.
2. **문서의 버전과 설치 버전이 다르다.** 라이브러리 이름과 실제 해석된 버전을 확인한다. Context7 MCP 4.8.0부터는 `query-docs`의 `version`에 버전을 넘긴다. 인덱스에 해당
   버전이 없으면 근접 버전 자료가 반환될 수 있으므로 원문과 적용 범위를 확인한다.
3. **조회와 검증이 이어지지 않았다.** 코드베이스에 오래된 사용례가 많으면 그대로 따라 할 수 있다. 변경할 API·옵션·적용 조건을 좁혀 조회하고, 설치 버전의 공식 문서와 변경 이력에 맞는지 대조한 뒤
   컴파일·테스트한다.

**공식
문서** [Upstash · Context7 MCP, 조회와 자동 호출 규칙](https://github.com/upstash/context7/blob/master/packages/mcp/README.md) · [Upstash · Context7 MCP 4.8.0 변경 이력](https://github.com/upstash/context7/blob/master/packages/mcp/CHANGELOG.md#480) · [OpenAI · Prompting Codex](https://learn.chatgpt.com/docs/prompting)

## 11. Codex가 처음 보는 CLI 명령을 잘 쓰게 하려면?

먼저 작업할 환경에서 실행 파일과 버전을 확인하고, 최상위 `--help`에서 하위 명령을 찾은 뒤 해당 하위 명령의 `--help`를 읽게 한다. 읽기 전용 예시나 테스트 환경에서 작은 입력으로 확인하고,
지원한다고 확인된 출력 형식과 옵션을 사용한다. 도움말에 없는 플래그는 해당 릴리스의 문서를 확인한다.

팀 CLI를 관리한다면 하위 명령별 `--help`에 필수 입력, 짧은 예시, 부작용을 명시한다. 자동화할 수 있도록 비대화형 실행과 구조화된 출력을 제공하고, 데이터는 stdout, 진단은 stderr로 보낸다.
실패 종료 코드와 오류에 어느 입력이 잘못됐는지, 다음에 무엇을 확인할지를 넣는다.

**공식
문서** [Command Line Interface Guidelines · Help, Output, Errors](https://clig.dev/) · [OpenAI · Prompting Codex](https://learn.chatgpt.com/docs/prompting) · [Uber · CLI tool resolution and Code-Mode](https://www.uber.com/us/en/blog/efficient-software-factory/)

## 12. Anthropic 공식 문서가 경고하는 Hook 차단 실패 두 가지

1. **Hook이 관찰하는 경로가 제한돼 있다.** 이벤트 또는 도구 이름이 매처와 맞지 않으면 Hook이 실행되지 않는다. 도구 사용 후 실행하는 Hook은 이미 수행된 동작을 되돌릴 수 없다.
2. **Hook 실행 실패가 유효한 차단 판정으로 이어지지 않았다.** Anthropic은 대부분의 이벤트에서 실행 실패나 타임아웃이 동작을 계속 진행시킬 수 있다고 설명한다. Claude Code의 실패 차단
   설정은 지원하는 이벤트와 조건이 정해져 있다.

Codex에서는 `/hooks`에서 해당 정의의 신뢰 상태와 적용 범위를 확인한다. `Bash`, `apply_patch`, MCP의 지원 범위를 현재 문서와 대조하고, 정상·거부·검사 오류가 의도한 결과가 되는지
별도의 테스트 환경에서 검사한다. 실제 파일과 서비스에 대한 접근은 샌드박스, 승인 정책, 서비스 권한에서 제한한다.

**공식
문서** [Anthropic · Hooks guide, Hook not firing와 Limitations](https://code.claude.com/docs/en/hooks-guide) · [Anthropic · Block the action when a hook fails](https://code.claude.com/docs/en/hooks#block-the-action-when-a-hook-fails) · [OpenAI · Hooks, Tool coverage와 Review and trust hooks](https://learn.chatgpt.com/docs/hooks) · [OpenAI · Agent approvals & security](https://learn.chatgpt.com/docs/agent-approvals-security)

## 13. Hook으로 테스트했는데 Codex가 실패 원인을 모르는 이유

테스트 프로세스에 실패 로그가 생기는 것과 Codex가 그 로그를 다음 턴에서 읽는 것은 별개다. `systemMessage`는 UI 경고 또는 이벤트 스트림에 표시된다. `PostToolUse`에서 모델에 진단을
덧붙이려면 `hookSpecificOutput.additionalContext`를 사용한다. `Stop`에서 종료 코드 0으로 반환할 때 stdout은 JSON이어야 하며, `decision: "block"`의
`reason`이 후속 프롬프트로 들어간다. 종료 코드 2를 쓰는 경우에는 이어서 할 일을 stderr로 전달한다.

실패한 테스트 이름, 첫 유효한 오류, 재현 명령, 접근 가능한 전체 로그 경로를 담는다. 테스트 러너의 실패 코드를 Hook의 응답 형식으로 변환하고, 제품 실패와 러너 실행 오류를 구분한다. 계속 같은 실패가
발생하면 `stop_hook_active`나 제한 횟수로 반복을 끊고 마지막 실패를 남긴다.

```json
{
  "decision": "block",
  "reason": "결제 테스트 실패. PaymentRetryTest.duplicateRequest에서 기대한 결제 호출은 1회, 실제는 2회였다. 동일 테스트를 단독 재현하고 재시도 분기의 호출 경로를 확인하라. 전체 로그는 .codex/test-results/payments.log에서 읽을 수 있다."
}
```

**공식
문서** [OpenAI · Hooks, Common output fields](https://learn.chatgpt.com/docs/hooks#common-output-fields) · [OpenAI · PostToolUse](https://learn.chatgpt.com/docs/hooks#posttooluse) · [OpenAI · Stop](https://learn.chatgpt.com/docs/hooks#stop)

## 14. 팀 컨벤션을 리뷰 대신 Lint로 강제하는 이유

OpenAI 팀은 스키마와 타입 이름, 구조화 로그, 파일 크기, 아키텍처 의존 방향처럼 판별할 수 있는 규칙을 커스텀 Lint와 구조 테스트로 검사했다. 오류 메시지에 고치는 방법도 넣었다. Codex는 위반한
파일과 규칙을 곧바로 확인할 수 있고, CI에서 같은 검사를 반복하면 사람과 에이전트의 변경에 동일한 병합 기준을 적용할 수 있다.

백엔드에서는 예를 들어 도메인 모듈이 인프라 구현에 직접 의존하는지를 구조 테스트로 판별한다. 실패 메시지에는 위반한 의존성과 허용된 인터페이스를 알려 준다. 리뷰에서는 경계가 실제 요구사항에 맞는지, 예외가
필요한지, 회귀 테스트가 위험을 충분히 다루는지 판단한다.

**공식
문서** [OpenAI · Harness engineering, Enforcing architecture and taste](https://openai.com/index/harness-engineering/) · [Google · What to look for in a code review](https://google.github.io/eng-practices/review/reviewer/looking-for.html) · [GitHub · About protected branches](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-protected-branches/about-protected-branches)
