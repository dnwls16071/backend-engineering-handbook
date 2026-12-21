# Context Engineering과 Codex

[1번 문서](../prompt_engineering/01_prompt_engineering_principles.md)에서는 목표와 완료 기준을 프롬프트에 적었다. 이 문서에서는 Codex가 그 기준을 충족하는 데
필요한 코드, 검증 근거, 작업 상태를
언제 읽고 어디에 남길지 다룬다.

## 1. Andrej Karpathy가 정의한 Context Engineering

Karpathy는 2025년 6월 공개 글에서 Context Engineering을 **다음 단계에 꼭 필요한 정보로 컨텍스트 윈도우를 채우는 기술**로 설명했다. 작업 설명과 예시, 검색 자료, 도구, 상태와 대화
이력을 어떤 형태로 제공하고 언제 압축할지까지 포함한다.

예를 들어 결제 재시도 오류를 고칠 때 처음부터 서비스 전체를 읽힐 필요는 없다. 실패한 테스트와 호출 진입점을 주고, Codex가 구현과 호출부를 따라가며 재시도 규칙이 명시된 설계 문서를 찾게 한다. 원인이
확인되면 실패를 재현하는 테스트와 확인된 제약을 다음 단계로 가져간다.

**공식
문서** [Andrej Karpathy · 원 게시물](https://x.com/karpathy/status/1937902205765607626) · [Simon Willison · 원문 인용](https://simonwillison.net/2025/Jun/27/context-engineering/) · [Anthropic · Effective context engineering for AI agents](https://www.anthropic.com/research/effective-context-engineering-for-ai-agents)

## 2. Context Rot — Chroma의 실험과 Anthropic의 해석

Chroma는 2025년 기술 보고서에서 18개 모델을 평가해 입력이 길어질수록 정보 활용이 불안정해질 수 있음을 보였다. 입력 길이뿐 아니라 찾으려는 정보와 질문의 의미 유사도, 정답과 비슷한 방해 정보도 성능에
영향을 줬다. Anthropic은 이 현상을 **Context Rot**으로 설명하고, 한정된 주의 용량을 중요한 정보에 쓰도록 입력을 선별하라고 권한다.

Codex가 이미 기각한 가설을 다시 꺼내거나 확인한 제약을 빠뜨리면, 먼저 해당 파일과 테스트를 다시 확인할 수 있게 한다. 이전 작업의 내용까지 섞여 있으면 새 스레드에서 현재 목표와 근거만 주고 다시 비교한다.
컨텍스트 사용량은 남은 공간을 보여 주므로, 품질 판단에는 같은 재현 테스트나 검토 기준을 쓴다.

**공식
문서** [Chroma · Context Rot](https://www.trychroma.com/research/context-rot) · [Anthropic · Effective context engineering for AI agents](https://www.anthropic.com/research/effective-context-engineering-for-ai-agents) · [OpenAI · Codex CLI 명령](https://learn.chatgpt.com/docs/developer-commands?surface=cli)

## 3. Anthropic과 LangWatch가 제시한 Clear·Compact 타이밍

Anthropic은 Claude Code에서 **무관한 새 작업을 시작할 때 `/clear`**, **같은 작업을 계속하되 탐색 이력이나 오래된 로그가 많이 쌓였을 때 `/compact <힌트>`**를 권한다. 이전
근거를 계속 참조하고 있다면 같은 세션을 유지한다.

LangWatch는 한 엔지니어의 Claude Code 사용 기록에서 287,748회의 API 호출과 873회의 압축을 분석했다. 연구의 표 2는 PR 진행에 20만~25만 토큰, 조사에 25만~30만, QA에
25만~35만, 구현과 코드 이해에 30만~45만을 제안한다. 압축 직후 세부 정보 손실에 따른 비용도 관찰했다. 이 구간은 해당 사용 기록과 작업 유형에서 도출한 제안이며, Codex의 기본 임계값은 모델과 설정에
따라 결정된다.

- **계속 진행**. 같은 버그를 다루고 앞서 읽은 코드와 테스트가 계속 필요하면 같은 스레드를 유지한다. CLI의 `/status`에서 남은 컨텍스트를 확인한다.
- **압축**. 같은 목표의 다음 단계로 넘어가고 시행착오가 많이 쌓였다면 결정, 파일 위치, 테스트 결과를 먼저 남긴 뒤 CLI에서 `/compact`를 실행한다. 압축 뒤에는 실패 원문이나 정확한 비교값을
  파일에서 다시 읽는다.
- **새 스레드**. 다른 이슈로 전환하거나 이전 가설의 영향을 줄일 때 선택한다. Codex CLI의 `/new`와 `/clear`는 둘 다 새 채팅을 시작하며, `/clear`는 터미널 표시도 비운다. 같은
  변경을 이어 갈 경우 현재 체크아웃과 diff를 확인하고 작업 메모를 전달한다.

Codex는 자동 압축을 지원하며, 설정의 `model_auto_compact_token_limit`을 지정하지 않으면 모델 기본값을 사용한다. 임계값을 조정할 때는 비슷한 작업에서 압축 전후의 재탐색, 수정 반복,
검증 결과를 비교한다. 위 CLI 명령은 OpenAI가 문서화한 터미널 동작을 기준으로 한다. IDE에서는 사용 중인 통합의 명령 메뉴에서 지원 여부를 확인한다.

**공식
문서** [Anthropic · Claude Code 세션 관리](https://claude.com/resources/articles/using-claude-code-session-management-and-1m-context) · [LangWatch · Optimal Context Window, §7–9](https://langwatch.ai/research/finding-the-optimal-context-window) · [OpenAI · Codex CLI 명령](https://learn.chatgpt.com/docs/developer-commands?surface=cli) · [OpenAI · Codex 설정 레퍼런스](https://learn.chatgpt.com/docs/config-file/config-reference)

## 4. Context를 이루는 10가지 요소

다음 목록은 Anthropic과 OpenAI 자료를 바탕으로 Codex에서 점검할 항목을 열 가지로 정리한 것이다. 실제 입력은 모델 호출 시점에 구성된다. 저장소와 외부 시스템의 자료는 에이전트가 읽거나 도구가
반환할 때 필요한 부분이 컨텍스트에 들어온다.

1. **시스템·개발자 지시**. 에이전트의 역할, 작동 방식, 도구와 권한에 관한 기본 지시다.
2. **프로젝트 지시**. `AGENTS.md`에 있는 저장소 규약, 검증 명령, 디렉터리별 예외다.
3. **현재 사용자 요청**. 목표, 변경 범위, 합격 기준, 유지해야 할 동작을 담는다.
4. **대화 이력**. 앞선 질문, 답변, 사용자 정정, 압축된 이전 이력이다.
5. **예시**. 기대하는 분류, 형식, 결과를 보여 주는 대표 입력과 출력이다.
6. **코드베이스 자료**. 현재 코드, 호출부, 테스트, 설정, 스키마, 설계 결정 기록이다.
7. **첨부·검색 자료**. 사용자 첨부 파일, 이미지, 이슈, 버전에 맞는 외부 문서처럼 작업을 보강하는 입력이다.
8. **도구 정의와 스킬**. 도구의 설명과 인수 스키마, 작업에 선택된 스킬의 실행 지침이다.
9. **도구 실행 결과**. 검색 결과, 콘솔 출력, 테스트 실패, 조회 결과다. 다음 판단에 필요한 부분을 선별한다.
10. **실행 환경과 작업 상태**. 작업 디렉터리, 체크아웃, diff, 진행 계획, 남은 검증처럼 현재 시점을 판단하는 정보다.

**공식
문서** [Anthropic · Effective context engineering for AI agents](https://www.anthropic.com/research/effective-context-engineering-for-ai-agents) · [OpenAI · Unrolling the Codex agent loop](https://openai.com/index/unrolling-the-codex-agent-loop/) · [OpenAI · Prompting Codex](https://learn.chatgpt.com/docs/prompting) · [OpenAI · Build skills](https://learn.chatgpt.com/docs/build-skills)

## 5. Uber와 Anthropic의 Context 최적화 사례

**Uber**는 대규모 내부 MCP 도구 집합의 스키마를 세션 시작마다 넣는 비용을 줄이기 위해, 도구 검색으로 필요한 정의만 로드하고 CLI가 호출 시점에 도구를 찾도록 했다. 데이터웨어하우스 조회는 제출·상태
확인·결과 수집을 스크립트 내부에서 처리하고 요약을 모델에 돌려줬다. 같은 Claude Code 세션의 다섯 쿼리 비교에서 20행 집계의 토큰 사용량은 1,600에서 457로 줄었다.

**Anthropic**은 MCP 도구를 코드로 호출해 쓸 인터페이스만 찾아 읽고, 큰 결과는 실행 환경에서 가공해 필요한 값만 모델에 전달하는 예시를 공개했다. 도구 정의를 필요할 때만 읽는 사례에서 15만 토큰이
2천 토큰으로 줄었다. 긴 작업에는 진행 상태를 외부 메모에 남겨 다음 단계에서 필요한 만큼 불러오는 방법도 소개한다.

**Codex 적용**. 문서 조회나 PR 검토처럼 반복하는 절차는 스킬로 두고, 로그와 테스트 출력은 실패한 케이스와 원문 위치를 먼저 전달한다. 예를 들어 CI 로그 전체 대신 실패한 테스트 이름, 첫 유효한
오류, 로그 파일 위치를 남기면 Codex가 판단에 필요한 줄을 나중에 다시 열 수 있다.

**공식
문서** [Uber · Running a Software Factory Efficiently at Uber Scale](https://www.uber.com/us/en/blog/efficient-software-factory/) · [Anthropic · Code execution with MCP](https://www.anthropic.com/research/code-execution-with-mcp) · [Anthropic · 장기 작업의 요약과 메모](https://www.anthropic.com/research/effective-context-engineering-for-ai-agents) · [OpenAI · Build skills](https://learn.chatgpt.com/docs/build-skills)

## 6. Anthropic 가이드에서 짚는 CLAUDE.md 최적화의 착각 3가지

1. **자세한 설명을 초기 지시 파일에 전부 담아야 한다.** 코드에서 쉽게 확인할 수 있는 구조나 의존성 목록보다 팀의 예외 규칙, 정확한 검증 명령, 반복된 실수를 남긴다. Anthropic의 파일당 200줄
   미만 권고는 Claude Code 가이드의 기준이다.
2. **`@파일`로 분리하면 컨텍스트 사용량이 줄어든다.** `CLAUDE.md`가 가져오는 파일은 함께 로드된다. 특정 경로나 작업에만 필요한 내용에는 경로별 규칙이나 필요할 때 로드하는 스킬을 사용한다.
3. **지시 파일에 적으면 규칙이 강제된다.** `CLAUDE.md`는 모델이 참고하는 입력이다. 반드시 적용할 제약은 권한 설정이나 훅으로 제어하고, 코드 규칙은 테스트나 CI로 검증한다.

Codex에서는 공통 작업 규약을 `AGENTS.md`에, 반복 절차를 스킬에, 자동 검증할 수 있는 규칙을 테스트와 CI에 둔다. 긴 설계 설명은 원문 문서에 보관하고 `AGENTS.md`에는 어떤 작업에서 어느
문서를 읽을지 적는다.

**공식
문서** [Anthropic · Write effective instructions](https://code.claude.com/docs/en/memory#write-effective-instructions) · [Anthropic · Best practices for Claude Code](https://code.claude.com/docs/en/best-practices) · [Anthropic · Steering Claude Code](https://claude.com/resources/articles/steering-claude-code-skills-hooks-rules-subagents-and-more) · [OpenAI · Custom instructions with AGENTS.md](https://learn.chatgpt.com/docs/agent-configuration/agents-md) · [OpenAI · Best practices](https://learn.chatgpt.com/guides/best-practices)

## 7. OpenAI의 Codebase as Context

OpenAI의 Harness Engineering 사례에서 팀은 저장소를 지식의 기준으로 삼았다. 약 100줄의 `AGENTS.md`로 읽을 위치를 안내하고, 상세 설계와 작업 계획은 버전 관리되는 `docs/`에
뒀다. Codex가 실제 동작을 검증할 수 있도록 실행 환경과 로그·메트릭을 제공하고, 아키텍처 의존 규칙은 린터와 구조 테스트로 확인했다. 100줄은 그 프로젝트의 사례다.

Codex는 시작 시 전역 지침을 읽고, 프로젝트 루트에서 현재 작업 디렉터리까지의 경로를 따라 지침을 합친다. 각 디렉터리에서는 `AGENTS.override.md`, `AGENTS.md`, 설정된 대체 파일명
순으로 찾고, 현재 작업 디렉터리에 가까운 지침이 뒤에 들어간다. 선택된 프로젝트 지침의 합산 상한 기본값은 `project_doc_max_bytes` 32 KiB다. 적용 범위가 의심되면 대상 디렉터리에서
Codex를 시작해 읽은 지침을 확인한다.

백엔드 저장소에서 루트 `AGENTS.md`에는 공통 빌드·검증 명령과 문서 위치를 남긴다. 결제처럼 자체 불변식이 있는 모듈은 해당 경로에 지침을 두고, 계약과 의사결정은 테스트와 설계 문서에서도 확인할 수 있게
한다. 요청할 때는 관련 문서와 진입점 한두 곳을 알려 주고, Codex가 현재 코드와 테스트를 따라가며 새로 확인한 근거를 남기게 한다.

**공식
문서** [OpenAI · Harness engineering](https://openai.com/index/harness-engineering/) · [OpenAI · Custom instructions with AGENTS.md](https://learn.chatgpt.com/docs/agent-configuration/agents-md) · [OpenAI · Prompting Codex](https://learn.chatgpt.com/docs/prompting)

## 8. 적용 예시 — Codex에서 장애 수정 작업 이어가기

아래 경로와 내용은 가상 예시다. 초기 요청에는 시작점과 검증 기준을 주고, 압축이나 스레드 전환 전에는 이어서 판단하는 데 필요한 상태를 남긴다.

```text
[초기 요청]
결제 재시도 시 같은 요청이 두 번 처리되는 문제를 고쳐.
payments/AGENTS.md와 docs/payments/idempotency.md를 먼저 확인해.
PaymentRetryService와 PaymentRetryServiceTest에서 진입점과 실패 조건을 찾아.
동일 요청의 부작용이 한 번만 발생하고 기존 응답 형식이 유지되면 완료야.
관련 모듈 테스트를 실행하고 확인한 경로와 결과를 알려 줘.

[압축 또는 새 스레드 전 작업 메모]
목표         동일 요청 재시도에서 중복 부작용 방지
확인한 근거   docs/payments/idempotency.md의 재시도 계약과 실패 테스트 위치
결정         기존 요청 식별자를 사용하고 저장 시점은 현재 트랜잭션 경계를 따른다
현재 상태    실패 사례 재현 완료. 현재 체크아웃에서 git diff를 확인할 것
남은 검증    중복 요청 시 부작용 횟수와 기존 응답 형식을 검사하고 모듈 테스트 실행
```

**공식
문서** [OpenAI · Prompting Codex](https://learn.chatgpt.com/docs/prompting) · [OpenAI · Best practices](https://learn.chatgpt.com/guides/best-practices) · [Anthropic · Structured note-taking](https://www.anthropic.com/research/effective-context-engineering-for-ai-agents)
