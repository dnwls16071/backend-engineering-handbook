# 핸드북 테마 수정 안내

공통 레이아웃은 [main.html](templates/main.html)에서 관리합니다. 모든 페이지가 Material의 [기본 레이아웃](https://github.com/squidfunk/mkdocs-material/blob/9.6.23/src/templates/base.html)을 상속합니다.

## 수정할 파일 찾기

| 영역 | 템플릿 | 스타일 |
| --- | --- | --- |
| 공통 헤더·푸터 | Material의 `header`·`footer` 블록, 저장소 링크는 [source.html](templates/partials/source.html) | [handbook.css](styles/handbook.css) |
| 홈 | [home.html](templates/home.html)에서 [소개](templates/partials/home/hero.html), [설계 기준](templates/partials/home/principles.html), [주제 탐색](templates/partials/home/topics.html)을 조합 | [home.css](styles/home.css) |
| 주제·하위 주제 | [topic.html](templates/topic.html)과 [재귀 목차](templates/partials/topic/documents.html) | [topic.css](styles/topic.css) |
| 개별 문서 | 기본 본문에 [경로](templates/partials/article/breadcrumbs.html)와 [읽기 도구](templates/partials/article/reader.html)를 추가 | [article.css](styles/article.css) |

헤더나 푸터에 공통 요소를 덧붙일 때는 `main.html`에서 해당 블록을 확장하고 `{{ super() }}`로 기존 내용을 유지합니다. [Material 테마 확장 안내](https://squidfunk.github.io/mkdocs-material/customization/#overriding-blocks)를 참고하세요.

## 변경할 때 함께 확인할 곳

- 아이콘과 문서 수 표시는 [ui.html](templates/partials/ui.html)의 매크로를 사용합니다.
- 홈 소개 문단은 [루트 README](../README.md)의 `handbook-home-search` 표시 앞에서 가져옵니다. 설계 기준 문구를 바꿀 때는 README와 홈 카드의 문구도 맞춥니다.
- [handbook.js](templates/handbook.js) 하단에서 화면 요소와 초기화 함수를 연결합니다. HTML 클래스나 속성을 바꿀 때 해당 선택자와 CSS를 함께 확인합니다.
- [배포 워크플로](../.github/workflows/docs-pages.yml)가 `theme/styles/*.css`를 복사합니다. [mkdocs.yml](../mkdocs.yml)은 공통 스타일을, `main.html`은 현재 화면의 스타일을 불러옵니다.
