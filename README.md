<div class="handbook-hero" markdown="1">

# Backend Engineering Handbook

백엔드 시스템의 설계·구현·운영을 정리한 학습·실무 위키입니다.

Java·Spring부터 데이터베이스, 분산 시스템, 클라우드 운영, LLM 애플리케이션까지 다룹니다.

<div class="handbook-hero__actions" markdown="1">

[주제별로 시작하기](#handbook-topics) [문제별로 찾아보기](#handbook-problems)

</div>

<div class="handbook-hero__art" aria-hidden="true"><span></span><span></span><span></span></div>

</div>

<div class="handbook-topics" id="handbook-topics" markdown="1">

<h2 id="handbook-topics-title">주제별로 시작하기</h2>

- [시스템 설계](system-design⭐/03_applying_a_system_design_framework.md) 요구사항, 설계 선택과 실패 시나리오
- [Java·Spring](spring-core/01_object_oriented_design_and_spring.md) 객체지향 설계와 스프링의 역할
- [데이터베이스](database-performance/01_database_performance_and_query_execution_architecture.md) 쿼리 실행 구조와 병목 분석
- [메시징·분산 처리](kafka/01_apache_kafka_cluster_and_log_fundamentals.md) Kafka의 로그, 복제, 컨슈머
- [배포·운영](kubernetes/02_why_kubernetes_makes_production_easier.md) Kubernetes로 애플리케이션 운영하기
- [LLM 애플리케이션](llm-rag/01_understanding_semantic_search_and_embeddings.md) 의미 기반 검색과 임베딩

</div>

<div id="handbook-problems"></div>

## 문제별로 찾아보기

| 지금 해결하려는 문제 | 먼저 읽을 문서 |
| --- | --- |
| 시스템 설계를 어디서 시작할까? | [요구사항에서 실패 시나리오까지](system-design⭐/03_applying_a_system_design_framework.md) · [문제와 트레이드오프로 패턴 선택하기](architecture-pattern⭐/01_design_solutions_through_problems_and_tradeoffs.md) |
| Spring에서 트랜잭션이 기대대로 동작하지 않는다 | [Spring 트랜잭션 프록시와 롤백 규칙](spring-db/14_spring_transaction_proxies_and_rollback_rules.md) · [트랜잭션 전파 모드](spring-db/15_spring_transaction_propagation_modes.md) |
| API가 느려졌는데 병목을 어디서 찾을까? | [관측 데이터로 장애 조사하기](observability/09_investigating_incidents_with_observability_data_and_ai.md) · [Span 워터폴 읽기](distributed-tracing/03_trace_data_model_and_waterfall_visualization.md) · [부하 테스트에서 병목 찾기](load-testing-guideline/02_bottleneck_identification.md) |
| 느린 SQL의 원인을 찾고 싶다 | [MySQL 슬로우 쿼리와 기준선](database-performance/15_mysql_slow_query_logging_and_workload_baselines.md) · [MySQL 실행 계획과 쿼리 튜닝](database-performance/16_mysql_execution_plans_indexes_and_query_tuning.md) · [PostgreSQL 실행 계획과 쿼리 진단](postgresql/11_postgresql_execution_plans_and_query_diagnostics.md) |
| 캐시의 오래된 값을 어떻게 관리할까? | [캐시 무효화와 버전 키](cache/12_cache_invalidation_versioned_keys_and_consistency_windows.md) · [Valkey의 TTL과 무효화](valkey/02_valkey_caching_ttl_and_invalidation.md) |
| 타임아웃 뒤 중복 결제나 이벤트 유실을 막고 싶다 | [결제 승인 멱등성과 재시도](payment-system/03_confirming_payments_with_idempotency_retries_and_timeouts.md) · [Transactional Outbox로 이벤트 발행하기](distributed-transaction/40_publishing_order_events_with_a_transactional_outbox.md) |
| DB에 접수한 송금을 외부 시스템의 결과와 어떻게 대조할까? | [일관성을 갖춘 시스템 설계](payment-consistency/README.md) |
| 서비스와 DB를 안전하게 배포하고 싶다 | [서비스와 DB의 무중단 배포](architecture-design-for-operations⭐/05_designing_zero_downtime_deployments_for_services_and_databases.md) · [Blue-Green과 Canary 배포](microservice-architecture⭐/17_container_deployment_and_progressive_delivery.md) |
| 변경을 검증하려면 어떤 테스트를 써야 할까? | [TDD의 피드백 루프](test-driven-development/01_tdd_fundamentals_and_feedback_loops.md) · [분산 시스템의 테스트 전략](distributed-environment/03_choosing_testing_strategies_for_distributed_systems.md) · [Pact로 서비스 계약 검증하기](distributed-environment/06_verifying_service_contracts_with_pact.md) |
| RAG 검색 품질과 응답 회귀를 어떻게 확인할까? | [의미 기반 검색과 임베딩](llm-rag/01_understanding_semantic_search_and_embeddings.md) · [2단계 검색의 품질과 비용 평가](llm-rag/28_evaluating_two_stage_retrieval_and_cost.md) · [CI에서 LLM 회귀 검사하기](llm-evaluation-harness/11_gating_regressions_in_ci.md) |

## 공식 문서

위키 문서가 근거로 인용한 공식 문서의 시작 페이지입니다. 기준 버전은 위키에서 가장 많이 인용한 버전이며, 각 문서에 적힌 버전과 링크가 이 표보다 우선합니다.

### 언어와 빌드

| 기술 | 기준 버전 | 공식 문서 |
| --- | --- | --- |
| Java SE | 21 | [API와 가이드](https://docs.oracle.com/en/java/javase/21/) · [JLS·JVMS](https://docs.oracle.com/javase/specs/) |
| Kotlin | 최신 | [Kotlin Docs](https://kotlinlang.org/docs/home.html) · [Coroutines](https://kotlinlang.org/docs/coroutines-overview.html) |
| Gradle | 최신 | [Gradle User Manual](https://docs.gradle.org/current/userguide/userguide.html) |

### Spring과 JVM 라이브러리

| 기술 | 기준 버전 | 공식 문서 |
| --- | --- | --- |
| Spring Framework | 6.2 | [Reference](https://docs.spring.io/spring-framework/reference/6.2/) |
| Spring Boot | 3.5 | [Reference](https://docs.spring.io/spring-boot/3.5/index.html) |
| Spring Security | 6.5 | [Reference](https://docs.spring.io/spring-security/reference/6.5/) |
| Spring Data | 3.5 | [JPA](https://docs.spring.io/spring-data/jpa/reference/3.5/) · [Relational·R2DBC](https://docs.spring.io/spring-data/relational/reference/3.5/) · [Redis](https://docs.spring.io/spring-data/redis/reference/3.5/) |
| Spring Batch | 5.2 | [Reference](https://docs.spring.io/spring-batch/reference/5.2/) |
| Spring for Apache Kafka | 3.3 | [Reference](https://docs.spring.io/spring-kafka/reference/3.3/) |
| Spring AI | 2.0 | [Reference](https://docs.spring.io/spring-ai/reference/2.0/) |
| Spring Cloud | 최신 | [Gateway](https://docs.spring.io/spring-cloud-gateway/reference/) · [Config](https://docs.spring.io/spring-cloud-config/reference/) |
| Spring Session | 3.5 | [Reference](https://docs.spring.io/spring-session/reference/3.5/) |
| Project Reactor | 최신 | [Reference Guide](https://projectreactor.io/docs/core/release/reference/) |
| Hibernate ORM | 6.6 | [User Guide](https://docs.hibernate.org/orm/6.6/userguide/html_single/Hibernate_User_Guide.html) |
| Jakarta EE | Persistence 3.1 · Servlet 6.0 | [Persistence](https://jakarta.ee/specifications/persistence/3.1/) · [Servlet](https://jakarta.ee/specifications/servlet/6.0/) |
| Querydsl | 5.0.0 | [Release](https://github.com/querydsl/querydsl/releases/tag/QUERYDSL_5_0_0) |
| JUnit | 5.12.2 | [User Guide](https://docs.junit.org/5.12.2/user-guide/) |
| Testcontainers for Java | 최신 | [Docs](https://java.testcontainers.org/) |
| Resilience4j | 최신 | [Docs](https://resilience4j.readme.io/docs) |

### 데이터베이스, 캐시, 검색

| 기술 | 기준 버전 | 공식 문서 |
| --- | --- | --- |
| MySQL | 8.4 | [Reference Manual](https://dev.mysql.com/doc/refman/8.4/en/) |
| PostgreSQL | 18 | [Documentation](https://www.postgresql.org/docs/18/) · [PostGIS](https://postgis.net/docs/) |
| Amazon Aurora | 최신 | [Aurora User Guide](https://docs.aws.amazon.com/AmazonRDS/latest/AuroraUserGuide/) |
| Redis | 최신 | [Docs](https://redis.io/docs/latest/) |
| Valkey | 최신 | [Topics](https://valkey.io/topics/) |
| Elasticsearch | 최신 | [Reference](https://www.elastic.co/docs/reference/elasticsearch) |

### 메시징, 스트림, 분산 트랜잭션

| 기술 | 기준 버전 | 공식 문서 |
| --- | --- | --- |
| Apache Kafka | 4.3 | [Documentation](https://kafka.apache.org/43/) |
| Confluent Platform | 7.9 | [ksqlDB·Schema Registry·Connect](https://docs.confluent.io/platform/7.9/) |
| Debezium | 3.7 | [Reference](https://debezium.io/documentation/reference/3.7/) |
| Apache Flink | 2.2 | [Documentation](https://nightlies.apache.org/flink/flink-docs-release-2.2/) |
| Temporal | 최신 | [Docs](https://docs.temporal.io/) |
| Apache Seata | 2.4 | [Docs](https://seata.apache.org/docs/v2.4/overview/what-is-seata/) |
| TigerBeetle | 최신 | [Docs](https://docs.tigerbeetle.com/) |

### 네트워크와 API

| 기술 | 기준 버전 | 공식 문서 |
| --- | --- | --- |
| HTTP | RFC 9110 | [HTTP Semantics](https://www.rfc-editor.org/rfc/rfc9110.html) |
| TCP | RFC 9293 | [Transmission Control Protocol](https://www.rfc-editor.org/rfc/rfc9293.html) |
| TLS | 1.3 (RFC 8446) | [TLS 1.3](https://www.rfc-editor.org/rfc/rfc8446.html) |
| gRPC | 최신 | [Docs](https://grpc.io/docs/) |
| GraphQL | 최신 | [Learn](https://graphql.org/learn/) · [Apollo Server](https://www.apollographql.com/docs/apollo-server) |
| NGINX | 최신 | [Documentation](https://nginx.org/en/docs/) |

### 컨테이너, 배포, 인프라

| 기술 | 기준 버전 | 공식 문서 |
| --- | --- | --- |
| Docker | 최신 | [Docs](https://docs.docker.com/) |
| Kubernetes | 최신 | [Documentation](https://kubernetes.io/docs/home/) · [Amazon EKS](https://docs.aws.amazon.com/eks/latest/userguide/) · [Helm](https://helm.sh/docs/) |
| Istio | 최신 | [Documentation](https://istio.io/latest/docs/) |
| Argo | stable | [Argo CD](https://argo-cd.readthedocs.io/en/stable/) · [Argo Rollouts](https://argo-rollouts.readthedocs.io/en/stable/) |
| CI | 최신 | [Jenkins](https://www.jenkins.io/doc/) · [GitHub Actions](https://docs.github.com/en/actions) |
| IaC | 최신 | [Terraform](https://developer.hashicorp.com/terraform/docs) · [Ansible](https://docs.ansible.com/) |
| AWS | 최신 | [AWS Documentation](https://docs.aws.amazon.com/) |

### 관측성, 부하 테스트, 운영체제

| 기술 | 기준 버전 | 공식 문서 |
| --- | --- | --- |
| OpenTelemetry | 최신 | [Documentation](https://opentelemetry.io/docs/) |
| Prometheus | 최신 | [Documentation](https://prometheus.io/docs/) |
| Grafana | Grafana·Loki 최신, Tempo 2.10 | [Grafana](https://grafana.com/docs/grafana/latest/) · [Loki](https://grafana.com/docs/loki/latest/) · [Tempo](https://grafana.com/docs/tempo/v2.10.x/) |
| 부하 테스트 | 최신 | [k6](https://grafana.com/docs/k6/latest/) · [JMeter](https://jmeter.apache.org/usermanual/) |
| Linux | 최신 | [man-pages](https://man7.org/linux/man-pages/) · [Kernel Docs](https://docs.kernel.org/) |

### 아키텍처와 운영 지침

| 출처 | 공식 문서 |
| --- | --- |
| AWS | [Cloud Design Patterns](https://docs.aws.amazon.com/prescriptive-guidance/latest/cloud-design-patterns/introduction.html) · [Amazon Builders' Library](https://aws.amazon.com/builders-library/) |
| Microsoft | [Azure Architecture Center](https://learn.microsoft.com/en-us/azure/architecture/) |
| Google | [SRE Books](https://sre.google/books/) |
| OWASP | [Cheat Sheet Series](https://cheatsheetseries.owasp.org/) |

### LLM, 결제

| 기술 | 기준 버전 | 공식 문서 |
| --- | --- | --- |
| 로컬 LLM | 최신 | [Ollama](https://docs.ollama.com/) · [LM Studio](https://lmstudio.ai/docs) |
| 벡터 DB·프레임워크 | 최신 | [Chroma](https://docs.trychroma.com/) · [LangChain](https://docs.langchain.com/) |
| 결제 | 최신 | [Toss Payments](https://docs.tosspayments.com/) · [Ethereum](https://ethereum.org/developers/docs/) |
