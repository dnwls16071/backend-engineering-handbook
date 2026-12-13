# Prompt Engineering의 다섯 가지 원칙

## 1. Anthropic, OpenAI, Google이 직접 권하는 프롬프트 작성법

- **Anthropic · Claude** 원하는 출력과 제약을 명시한다. 중요한 지시에는 이유를 덧붙이고, 예시는 실제 작업과 비슷한 입력과 경계 사례를 고른다.
- **OpenAI · 추론 모델** 지시를 간결하게 쓰고 완료 조건을 구체적으로 정의한다. 내부 추론을 단계별로 쓰라는 지시는 피하고, 예시 없이 시작한 뒤 필요한 경우 예시를 추가한다.
- **Google · Gemini** Gemini 3 가이드는 목표와 제약을 직접 적고 프롬프트의 구조를 일관되게 유지하라고 권한다. Gemini 일반 가이드는 다양한 입출력 예시를 포함하고 형식을 통일하라고
  권한다.

**공식
문서** [Claude · Prompting best practices](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/claude-prompting-best-practices#general-principles) · [OpenAI · Reasoning best practices](https://developers.openai.com/api/docs/guides/reasoning-best-practices#how-to-prompt-reasoning-models-effectively) · [Google · Prompt design strategies](https://aistudio.google.com/docs/prompting-strategies)

## 2. Prompt Engineering의 시대는 끝났다?

프롬프트 설계는 여전히 필요하다. OpenAI의 추론 모델 가이드는 모델이 내부적으로 추론한다는 점을 전제로, 중간 사고 과정을 지정하는 지시를 줄이고 최종 결과의 성공 조건을 구체화하라고 권한다.

개선하려는 작업의 성공 기준과 평가 방법을 먼저 정하고 초안을 만든다. 배포 환경에서는 같은 평가 사례로 프롬프트 변경 전후와 모델 버전 변경 전후를 확인한다. 예를 들어 장애 요약은 형식 준수, 원문에 없는 수치
추가, 근거가 부족할 때의 보류를 각각 평가할 수 있다.

**공식
문서** [OpenAI · Reasoning best practices](https://developers.openai.com/api/docs/guides/reasoning-best-practices#how-to-prompt-reasoning-models-effectively) · [Anthropic · Before prompt engineering](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/overview#before-prompt-engineering) · [OpenAI · Prompt engineering](https://developers.openai.com/api/docs/guides/prompt-engineering)

## 3. 원칙 1 — Specific, Not Abstract

목표, 독자, 입력 범위, 산출물의 형식과 제약을 구체적으로 적는다. ‘간결하게’처럼 해석이 갈릴 수 있는 표현은 줄 수나 필수 항목처럼 결과에서 확인할 수 있는 기준으로 바꾼다.

```text
초안     장애 상황을 깔끔하게 정리해 줘.
수정     당직 엔지니어가 읽을 장애 인수인계 메모를 한국어 4줄로 작성해.
         관측, 고객 영향, 다음 확인, 근거를 각 한 줄에 써.
         고객 영향을 확인할 수 없으면 ‘미확인’으로 표시해.
```

**공식
문서** [Anthropic · Be clear and direct](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/claude-prompting-best-practices#be-clear-and-direct) · [Google · Core prompting principles](https://aistudio.google.com/docs/prompting-strategies#core-prompting-principles)

## 4. 원칙 2 — Only Destination, Not Every Step

추론 모델에는 결과와 합격 기준을 주고, 그 안에서 자료를 검토하는 순서는 맡긴다. 예를 들어 ‘관측 사실마다 근거 ID를 붙이고 원인 가설에는 확인 방법을 적어라’는 완료 조건이다. 내부 사고의 기록을 요청하는
것과 결론을 뒷받침하는 근거를 요청하는 것은 목적이 다르다.

순서나 중간 승인 자체가 업무 요건이면 절차를 명시한다. 예를 들어 배포 변경안은 검토를 마친 뒤 승인 요청 단계로 넘어가도록 정한다. Anthropic도 단계의 순서나 누락 여부가 중요하면 순차 지시를 쓰라고
안내한다.

**공식
문서** [OpenAI · Advice on prompting](https://developers.openai.com/api/docs/guides/reasoning#advice-on-prompting) · [OpenAI · Reasoning best practices](https://developers.openai.com/api/docs/guides/reasoning-best-practices#how-to-prompt-reasoning-models-effectively) · [Anthropic · Be clear and direct](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/claude-prompting-best-practices#be-clear-and-direct)

## 5. 원칙 3 — Use Few-Shot

Few-shot은 입력과 기대 출력의 짝을 프롬프트에 몇 개 넣어 분류 경계, 형식, 문체를 보여주는 방식이다. 실사용과 닮은 정상 사례와 경계 사례를 골라 같은 형식으로 적고, 예시가 본문 지시와 일치하는지
확인한다.

OpenAI의 추론 모델 가이드는 예시가 없는 zero-shot으로 시작하고 복잡한 출력 요구에 예시를 추가하라고 권한다. Google의 Gemini 일반 가이드는 few-shot을 기본으로 권하면서도 예시 개수는
실험으로 정하라고 안내한다. 사용 모델에서 동일한 평가 사례로 두 방식을 비교한다.

**공식
문서** [Anthropic · Use examples effectively](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/claude-prompting-best-practices#use-examples-effectively) · [OpenAI · Few-shot learning](https://developers.openai.com/api/docs/guides/prompt-engineering#few-shot-learning) · [Google · Consistent formatting](https://aistudio.google.com/docs/prompting-strategies#consistent-formatting) · [OpenAI · Reasoning best practices](https://developers.openai.com/api/docs/guides/reasoning-best-practices#how-to-prompt-reasoning-models-effectively) · [Google · Zero-shot vs few-shot prompts](https://aistudio.google.com/docs/prompting-strategies#few-shot)

## 6. 원칙 4 — Why, Not Just What

중요한 지시에는 독자가 그 결과로 무엇을 결정하는지, 제약이 필요한 이유가 무엇인지 함께 적는다. Anthropic은 이런 배경이 모델에 목표를 알려 주고 상황에 맞는 답을 만드는 데 도움이 된다고 설명한다.

```text
지시     관측 사실과 원인 가설을 분리해 써.
이유     다음 당직자가 원인 가설을 확정된 사실로 읽으면 조사 범위를 너무 일찍 좁힐 수 있어.
```

**공식
문서** [Anthropic · Add context to improve performance](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/claude-prompting-best-practices#add-context-to-improve-performance)

## 7. 원칙 5 — Research First

버전, 현재 상태, 정책처럼 근거가 필요한 내용은 답을 쓰기 전에 자료를 확보한다. 공개 제품 동작은 해당 버전의 공식 문서와 릴리스 노트에서, 장애 사실은 해당 시간대의 로그·지표·변경 이력에서 확인한다. 검색
도구를 쓰는 환경에서는 확인할 출처 범위를 지정하고, 검색 도구가 없는 환경에서는 검토한 원문을 입력에 첨부한다.

최종 답변의 핵심 주장에는 출처 ID와 위치를 붙이고, 해당 출처가 주장과 적용 범위를 실제로 뒷받침하는지 대조한다. 자료로 결론을 내릴 수 없으면 ‘미확인’으로 표시하고 필요한 자료를 적는다.

**공식
문서** [Anthropic · Research and information gathering](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/claude-prompting-best-practices#research-and-information-gathering) · [OpenAI · Include relevant context information](https://developers.openai.com/api/docs/guides/prompt-engineering#include-relevant-context-information) · [Google · Grounding with Google Search](https://aistudio.google.com/docs/google-search) · [Anthropic · Long context prompting](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/claude-prompting-best-practices#long-context-prompting) · [Google · Gemini 3 Flash의 자료 기반 응답 예시](https://aistudio.google.com/docs/prompting-strategies#gemini-3-flash-strategies)

## 8. 적용 예시 — 장애 인수인계 프롬프트

```text
[목표]
제공된 자료로 당직 엔지니어가 바로 사용할 한국어 인수인계 메모를 작성해.
다음 당직자가 첫 조사 대상을 고르는 데 쓰므로 확인된 관측과 다음 확인을 분리해.

[완료 기준]
관측, 고객 영향, 다음 확인, 근거를 각 한 줄에 써.
관측은 시각과 수치를 포함하고 고객 영향은 자료에 명시된 범위만 써.
고객 영향을 확인할 수 없으면 ‘미확인’으로 표시해.
다음 확인에는 확인할 자료와 항목을 한 가지 제안해.
근거 줄에는 관측과 고객 영향을 뒷받침하는 자료 ID와 위치를 적어.

[예시 1]
입력 [E1] 장애 기록 1행 · 10:00~10:04 주문 API에서 요청 80건이 HTTP 503을 받아 접수에 실패했다.
출력
관측 10:00~10:04 주문 API에서 HTTP 503 응답 80건이 발생했다.
고객 영향 주문 요청 80건이 접수에 실패했다.
다음 확인 배포 이력에서 10:00 직전의 주문 API 변경을 확인한다.
근거 [E1] 1행

[예시 2]
입력 [E2] 지표 2행 · 10:20 DB 연결 대기열이 0건에서 25건으로 증가했다.
출력
관측 10:20 DB 연결 대기열이 0건에서 25건으로 증가했다.
고객 영향 미확인
다음 확인 10:20 전후 API 요청 지연과 타임아웃 건수를 확인한다.
근거 [E2] 2행

[이번 요청의 자료 · 가상 입력]
[M1] 주문 API 지표 3행 · 14:05 응답 지연 p95가 180ms에서 920ms로 증가했다.
[D1] 배포 이력 7행 · 14:02 주문 API 버전 v1.42 배포가 완료됐다.
```

**공식
문서** [Anthropic · Use examples effectively](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/claude-prompting-best-practices#use-examples-effectively) · [OpenAI · Advice on prompting](https://developers.openai.com/api/docs/guides/reasoning#advice-on-prompting) · [Google · Core prompting principles](https://aistudio.google.com/docs/prompting-strategies#core-prompting-principles)
