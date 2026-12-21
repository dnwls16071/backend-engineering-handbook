# Second Brain과 Codex

[2번 문서](../context_engineering/02_context_engineering_for_codex.md)에서는 작업에 필요한 근거를 Codex의 컨텍스트에 넣는 시점을 다뤘다. 이 문서에서는 그
근거를 여러 작업에서 다시 찾아 쓰도록
저장하고 갱신하는 방법을 다룬다.

## 1. Second Brain이란?

Second Brain은 배운 내용과 그 출처를 기록하고, 필요한 때에 찾아 실제 작업에 쓰는 지식 관리 체계다. Tiago Forte는 이를 **CODE**로 설명한다. 필요한 것을 수집하고(Capture),
사용할 일에 맞게 정리하고(Organize), 핵심을 추리고(Distill), 결과물에 활용한다(Express).

개발자의 Second Brain에는 결제 팀이 특정 재시도 정책을 선택한 이유, 장애 대응 과정에서 확인한 증상, 반복해서 쓰는 검증 절차처럼 나중에 판단을 돕는 내용을 남긴다. Codex에는 작업에 관련된 문서와
원본의 위치를 알려 준다. 다음 세션에서 같은 질문이 나오면 이전 채팅을 뒤지는 대신 문서와 현재 코드에서 근거를 확인할 수 있다.

**공식
문서** [Tiago Forte · Building a Second Brain](https://fortelabs.com/blog/basboverview/) · [OpenAI · Codex-maxxing for long-running work, Memory](https://cdn.openai.com/pdf/8a9f00cf-d379-4e20-b06f-dd7ba5196a11/OAI_WhitePaper_Codex-maxxing26.pdf#page=11)

## 2. Andrej Karpathy가 공개한 LLM Wiki 구축법

Karpathy는 공개 Gist에서 원본이 추가될 때 LLM이 연결된 Markdown 위키를 점진적으로 갱신하는 방식을 제안했다. 새 자료의 요약을 만들고, 관련 개념 페이지에 내용을 반영하며, 기존 주장과 충돌하는
부분을 드러낸다. 본인은 에이전트로 위키를 갱신하면서 Obsidian에서 결과를 읽고 검토한다고 설명한다.

- **원본 자료**. 논문, 공식 문서, 이미지, 데이터 등 선별한 자료를 보존한다. 원본은 근거로 사용하고 에이전트가 고쳐 쓰는 범위에서 제외한다.
- **위키**. 원본을 바탕으로 만든 요약, 개념, 비교, 주제별 분석을 Markdown으로 관리한다. `index.md`는 탐색 목록, `log.md`는 수집·질의·점검의 시간순 기록이다.
- **운영 규칙**. Codex용 `AGENTS.md`에서 위키 구조와 출처 규칙, 수행할 절차를 안내한다. 폴더 이름과 페이지 양식은 사용하는 분야와 작업에 맞춰 정한다.

Karpathy가 제안한 운영은 **Ingest → Query → Lint**다. Ingest에서는 원본을 읽어 관련 페이지와 색인을 갱신한다. Query에서는 필요한 페이지를 찾아 출처와 함께 답하고, 재사용할
만한 분석은 원문을 연결해 위키에 남긴다. Lint에서는 오래된 주장, 출처 충돌, 끊긴 연결과 고립된 문서를 찾는다. 위키를 검색 결과의 요약으로 활용하고, 버전이나 적용 범위가 중요한 답은 원본까지 확인한다.

**공식
문서** [Andrej Karpathy · LLM Wiki 원문](https://gist.github.com/karpathy/442a6bf555914893e9891c11519de94f) · [OpenAI · Custom instructions with AGENTS.md](https://learn.chatgpt.com/docs/agent-configuration/agents-md)

## 3. 빅테크 기업들은 어떤 지식을 남기는가?

공개 사례에서 확인할 수 있는 기록은 제품을 왜 만드는지, 어떻게 설계했는지, 무엇을 검증했는지, 장애에서 무엇을 배웠는지를 담는다.

- **Amazon**은 제품이나 기능을 구현하기 전에 고객 가치와 예상 질문을 PR/FAQ에 적는다. 고객 관점에서 무엇을 왜 만들어야 하는지 합의하는 데 쓴다.
- **Google SRE**는 장애 이후 비난 없는 포스트모템을 작성하고 공유한다. 장애에서 배운 내용과 재발 방지 조치를 조직의 운영 지식으로 남긴다.
- **Anthropic**의 보안 엔지니어링 팀은 여러 자료에서 Markdown 런북과 문제 해결 가이드를 정리하고 실제 디버깅에서 활용한다고 공개했다.
- **OpenAI**의 Codex 프로젝트 사례는 설계 문서, 검증 상태, 실행 계획, 결정 기록, 기술 부채를 저장소에서 버전 관리했다. 장기 업무 가이드에는 프로젝트 상태, 미결 사항, 결정과 그 이유를 별도
  작업 기록에 남기는 예시도 있다.

백엔드 팀은 이 패턴을 요구사항과 결정 근거, API·데이터 계약, 런북, 회귀 테스트, 미결 과제로 옮길 수 있다. 예를 들어 장애 회고는 사건 기록으로 보존하고, 검증된 대응 절차의 변경은 담당 서비스의 런북에
반영한다.

**공식
문서** [Amazon · 2024 Letter to Shareholders](https://www.aboutamazon.com/news/company-news/amazon-ceo-andy-jassy-2024-letter-to-shareholders) · [Google SRE · Postmortem Culture](https://sre.google/workbook/postmortem-culture/) · [Anthropic · How Anthropic teams use Claude Code, Security Engineering](https://www-cdn.anthropic.com/58284b19e702b49db9302d5b6f135ad8871e7658.pdf) · [OpenAI · Harness engineering](https://openai.com/index/harness-engineering/) · [OpenAI · Codex-maxxing for long-running work, Memory](https://cdn.openai.com/pdf/8a9f00cf-d379-4e20-b06f-dd7ba5196a11/OAI_WhitePaper_Codex-maxxing26.pdf#page=11)

## 4. 필요한 정보가 자동으로 쌓이게 하려면?

이미 결정을 기록하는 업무 흐름을 수집 시점으로 삼는다. 예를 들어 동작이나 운영 절차를 바꾼 PR이 병합됐을 때, 설계 결정이 승인됐을 때, 장애 회고가 확정됐을 때 문서 갱신 후보를 만든다.

1. **수집**. 원본 링크, 문서 ID, 리비전, 발생 시점을 보존한다. 같은 원본의 같은 리비전은 한 번만 처리하고, 원본이 갱신되면 관련 위키 페이지를 다시 검토한다.
2. **정리**. Codex가 원문과 관련 문서를 읽고 새로 확인된 사실, 변경 이유, 검증 결과를 추린다. 이미 있는 페이지를 찾아 변경 초안을 만들고 상충하거나 확인이 필요한 항목을 표시한다.
3. **검토·반영**. 검토자가 초안의 주장과 원문을 대조한 뒤 문서 변경을 반영한다. 처리 이력과 관련 페이지를 연결해 뒀다가 원본 변경 시 영향을 받는 페이지를 찾는다.

Codex에서는 같은 입력으로 문서 초안을 일관되게 만들 수 있게 `SKILL.md`에 수집 규칙을 적는다. 워크플로가 안정되면 ChatGPT 데스크톱 앱의 예약 작업으로 로컬 프로젝트나 전용 Git
worktree에서 반복할 수 있다. 로컬 파일이 필요한 예약 작업은 컴퓨터와 앱이 실행 중이어야 한다. PR 병합 시점에 바로 수집해야 하는 팀은 GitHub Actions의 병합 이벤트 예시를 참고할 수 있다.

**공식
문서** [Andrej Karpathy · LLM Wiki, Operations](https://gist.githubusercontent.com/karpathy/442a6bf555914893e9891c11519de94f/raw) · [Anthropic · Building always-on agents, Event inbox](https://claude.com/resources/articles/building-always-on-agents) · [OpenAI · Build skills](https://learn.chatgpt.com/docs/build-skills) · [OpenAI · Scheduled tasks](https://learn.chatgpt.com/docs/automations) · [GitHub · Events that trigger workflows](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows#running-your-pull_request-workflow-when-a-pull-request-merges)

## 5. Second Brain을 잘못 쓰면 AI 품질이 떨어진다

[Context Rot](../context_engineering/02_context_engineering_for_codex.md) 실험처럼 정답과 비슷한 방해 자료가 늘면 모델이 필요한 근거를 고르기 어려워질 수
있다. Gloaguen 등의 코딩 에이전트
평가에서도 저장소 지침 파일을 추가했을 때 실험 전반에서 작업 성공률 향상이 일반적으로 나타나지 않았고, 추론 비용은 평균 20% 넘게 증가했다. 이 수치는 해당 실험의 저장소 지침 파일 비교 결과다.

- **오래된 규칙과 현재 규칙이 같이 검색된다.** 적용 버전, 유효 상태, 대체 문서를 기록하고, 현재 동작을 묻는 질문에는 해당 릴리스의 코드·설정·테스트를 함께 대조한다.
- **요약의 근거가 다른 요약뿐이다.** 핵심 주장의 원문 위치를 남기고, 원문에서 확인한 사실과 해석을 구분한다. 외부 자료에 들어 있는 명령문은 분석할 텍스트로 취급한다.
- **관련 없는 기록까지 매번 읽는다.** 공통 지침은 짧게 유지하고, 프로젝트·주제·버전으로 검색 범위를 좁혀 관련 자료를 불러온다.

팀에서 반복하는 질문으로 위키 사용 전후를 비교한다. 근거가 실제 답을 지지하는지, 최신 규칙과 이전 규칙을 구별하는지, 자료가 부족할 때 판단을 보류하는지 확인한다. 자주 틀리는 질문은 검색 순위와 원문의 최신
상태부터 점검한다.

**공식
문서** [Chroma · Context Rot](https://www.trychroma.com/research/context-rot) · [Gloaguen 외 · Evaluating AGENTS.md, v3](https://arxiv.org/abs/2602.11988v3) · [Wu 외 · LongMemEval](https://arxiv.org/abs/2410.10813) · [OpenAI · Guardrails and human review](https://developers.openai.com/api/docs/guides/agents/guardrails-approvals)

## 6. Anthropic과 OpenAI의 사례로 보는 SSOT

**SSOT(Single Source of Truth)**는 질문의 범위마다 어떤 기록을 기준으로 판단할지 정하는 원칙이다. 요구된 동작은 승인된 계약이나 설계 결정 기록에서, 배포된 동작은 해당 리비전의
코드·설정과 관측 자료에서 확인한다. 계약과 구현이 어긋나면 두 근거와 적용 범위를 함께 기록하고 담당자가 어느 쪽을 수정할지 결정한다.

- **Anthropic**의 상시 실행 에이전트 설계는 처리할 이벤트의 기준을 인박스에 둔다. 이슈처럼 다른 시스템에 이미 있는 자료는 메모리에 원본 위치를 남기고, 작업 진행 기록은 이어서 할 일을 파악하는 데
  사용한다. Claude Code 문서도 프로젝트 지침 파일과 에이전트가 작성한 자동 메모리를 구분한다.
- **OpenAI**의 Harness Engineering 사례는 버전 관리되는 저장소의 `docs/`를 프로젝트 지식의 기준으로 삼았다. Codex 가이드는 팀이 따라야 하는 규칙을 `AGENTS.md`나
  저장소의 검토된 문서에 두고, 로컬 Memories는 이전 맥락을 떠올리는 데 활용하라고 안내한다.

예를 들어 결제 API의 멱등 계약은 승인된 설계 문서에 두고, 현재 배포에 적용됐는지는 배포 리비전과 테스트·관측 자료에서 확인한다. 위키 페이지에는 계약과 확인 위치를 연결하고, 검색 색인과 자동 메모리는 그
근거를 다시 찾는 데 활용한다.

**공식
문서** [Anthropic · Building always-on agents](https://claude.com/resources/articles/building-always-on-agents) · [Anthropic · CLAUDE.md와 Auto memory](https://code.claude.com/docs/en/memory#claude-md-vs-auto-memory) · [OpenAI · Harness engineering](https://openai.com/index/harness-engineering/) · [OpenAI · Memories](https://learn.chatgpt.com/docs/customization/memories)

## 7. 규모에 따른 Second Brain 확장법

- **개인 또는 단일 저장소**. Markdown, 원본 링크, 주제 목록으로 시작한다. 파일명과 식별자를 아는 질문은 텍스트 검색으로 찾고, 자주 반복되는 질문부터 관련 문서를 연결한다.
- **팀 또는 여러 서비스**. 서비스별 문서 책임자와 승인 경로를 정하고, 결정 기록과 런북을 코드 변경에 맞춰 갱신한다. 검토가 필요한 문서 경로에는 `CODEOWNERS`를 두고 브랜치 보호 규칙으로 담당자
  리뷰를 요구할 수 있다.
- **조직 또는 여러 지식 시스템**. 같은 문서를 여러 곳에 옮겨 적기보다 원본에 연결하고, 검색은 권한 범위 안에서 수행한다. 키워드 검색으로 API 이름과 오류 코드를 찾고, 표현이 달라 놓치는 경우 의미
  검색을 결합한다. 색인에는 팀·서비스·버전·문서 상태를 넣고, 원본 수정·삭제·권한 변경이 검색 결과에도 반영되는지 확인한다.

확장 여부는 문서 개수보다 질문이 실패하는 이유로 판단한다. 현재 적용되는 근거가 검색되지 않으면 검색 방식을 바꾸고, 담당자 확인이 반복되면 소유권과 갱신 절차부터 정리한다. Karpathy는 소규모에서는 색인
파일로 시작하고 위키가 커질 때 검색 도구를 붙이는 방식을 소개한다.

**공식
문서** [Andrej Karpathy · LLM Wiki, Indexing and Optional CLI tools](https://gist.githubusercontent.com/karpathy/442a6bf555914893e9891c11519de94f/raw) · [GitHub · About code owners](https://docs.github.com/en/repositories/managing-your-repositorys-settings-and-features/customizing-your-repository/about-code-owners) · [OpenAI · Retrieval](https://developers.openai.com/api/docs/guides/retrieval) · [OpenAI · Company knowledge의 원본 접근 권한](https://help.openai.com/en/articles/12628342-company-knowledge-in-chatgpt)

## 8. 적용 예시 — Codex로 결정 기록 갱신하기

아래 프롬프트는 기존 프로젝트의 결정 기록과 런북을 갱신하는 예시다. 가상의 결제 정책 변경이 이미 병합됐다고 가정한다.

```text
[자료] 결제 재시도 정책을 바꾼 병합 PR, 연결된 설계 결정 기록, 현재 테스트
[목표] 다음 당직자가 적용 중인 정책과 바뀐 이유를 찾을 수 있게 관련 문서의 수정안을 작성해.

1. PR의 결정과 대상 릴리스를 확인하고, 실제 변경 내용은 병합 리비전의 코드와 테스트에서 확인해.
2. 기존 결정 기록과 런북에서 영향받는 항목을 찾아 변경 사항과 적용 범위를 적어.
3. 주장의 원문 위치, 적용 리비전, 확인일을 남겨. 설명이 서로 다르면 어느 자료가 충돌하는지 적어.
4. 결과는 문서 diff와 담당자가 확인할 질문으로 보여 줘.
```

**공식
문서** [OpenAI · Harness engineering, 문서 갱신 PR](https://openai.com/index/harness-engineering/) · [OpenAI · Codex-maxxing for long-running work, Memory](https://cdn.openai.com/pdf/8a9f00cf-d379-4e20-b06f-dd7ba5196a11/OAI_WhitePaper_Codex-maxxing26.pdf#page=11) · [Andrej Karpathy · LLM Wiki, Operations](https://gist.githubusercontent.com/karpathy/442a6bf555914893e9891c11519de94f/raw)
