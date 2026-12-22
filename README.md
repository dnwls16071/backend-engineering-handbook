# Backend Engineering Handbook

“여기서 처리가 멈추면 어디서부터 다시 시작할 수 있을까?”<br>
시스템을 설계하고 운영하며 던진 질문과 판단의 근거를 기록합니다.

<!-- handbook-home-search -->

## 설계할 때 지키는 기준

- **변경 범위를 좁힙니다.** 함께 바뀌는 규칙과 따로 바뀌는 규칙을 구분합니다. 공통 인터페이스에는 호출자가 꼭 알아야 하는 약속만 담습니다.
- **복구 경로를 먼저 그립니다.** 각 단계에서 처리가 멈췄을 때 어떤 기록이 남는지 살핍니다. 그 기록을 바탕으로 누락과 중복 없이 다시 시작할 지점을 정합니다.
- **규모에 맞게 확장합니다.** 사용자가 기다리는 구간부터 찾습니다. 새 인프라로 줄일 수 있는 지연과 도입 후 감당할 운영 비용을 함께 따집니다.

## 다루는 기술

- 언어 · 프레임워크 : Java/Kotlin, Spring
- 데이터베이스 : Aurora, PostgreSQL, MySQL, Redis, OpenSearch
- 메시징 : Kafka
- IaC · 배포 : Terraform, AWS CDK, Github Actions
- 컨테이너 · 오케스트레이션 : EKS, kustomize
- 관측 · 운영 : Datadog, CloudWatch
