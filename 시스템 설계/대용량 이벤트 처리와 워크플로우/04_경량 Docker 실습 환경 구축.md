# 경량 Docker 실습 환경 구축

실습 환경에서 MySQL, Kafka, Kafka Connect는 Compose 네트워크 안에 있고 Spring Boot 앱과 Temporal 개발 서버는 호스트에서 실행한다. 앱까지 컨테이너로 옮긴다면 실행
이미지에 어떤 파일을 담을지, 컨테이너에서 어떤 주소로 접속할지 정해야 한다.

## 1. 빌드와 런타임 의존성을 분리한다

Kotlin 앱의 Gradle Wrapper와 JDK는 실행 JAR를 만드는 데 쓰인다. 완성한 JAR를 실행할 때는 JRE와 앱이 필요한 런타임 파일만 남긴다. 다음 Dockerfile은 `bootJar`의 출력
이름을 `workflow-app.jar`로 고정한 프로젝트를 가정한다.

```dockerfile
FROM eclipse-temurin:21-jdk AS build
WORKDIR /src
COPY . .
RUN ./gradlew --no-daemon bootJar

FROM eclipse-temurin:21-jre
WORKDIR /app
COPY --from=build --chown=10001:10001 /src/build/libs/workflow-app.jar /app/app.jar
USER 10001:10001
ENTRYPOINT ["java", "-jar", "/app/app.jar"]
```

### 두 번째 FROM에서 무엇이 달라지는가

처음 `FROM`으로 시작한 파일 시스템에는 JDK와 소스, Wrapper가 있다. `RUN`이 끝나면 빌드 캐시와 실행 JAR도 생긴다. 다음 `FROM`을 만나면 JRE 이미지를 바탕으로 별도의 파일 시스템을
만든다. 이때 `/src`에서 보이던 소스나 빌드 결과는 실행 단계에 자동으로 나타나지 않는다.

`COPY --from=build`의 왼쪽 경로는 빌드 단계 안에서, 오른쪽 경로는 실행 단계 안에서 해석한다. 그래서 호스트에서 미리 `bootJar`를 실행해 둬도 빌드 단계에서 생성한 파일명이 다르면 복사에
실패한다. 반대로 빌드가 성공했다면 실행 단계에는 `/app/app.jar`만 복사해도 된다. JAR가 외부 설정이나 별도 인증서 파일을 요구한다면 그 파일은 실행 단계에서 접근할 수 있도록 따로 제공해야 한다.

| 확인할 위치 | 기대하는 값                        | 어긋났을 때 확인할 것                                |
|-------------|------------------------------------|------------------------------------------------------|
| 빌드 단계   | `/src/build/libs/workflow-app.jar` | `gradlew` 실행 권한과 `tasks.bootJar`의 출력 이름    |
| 실행 단계   | `/app/app.jar`                     | `COPY --from=build`의 원본 경로와 실행 명령의 파일명 |
| 실행 사용자 | `10001:10001`                      | 앱이 로그나 임시 파일을 쓰는 경로의 권한             |

`COPY . .`에 불필요한 파일이 들어가지 않도록 `.dockerignore`에 `.git`, `.gradle`, `build`, `.env` 등 로컬 파일을 넣는다. `gradle/wrapper` 디렉터리는
빌드에 필요하므로 제외하지 않는다.

이 예제에서는 `COPY . .` 직후에 빌드 명령을 실행한다. 소스에 영향을 주지 않는 로컬 파일이 바뀌어도 복사 범위 안에 있으면 Docker는 해당 단계의 캐시를 다시 쓸 수 없고 뒤따르는 빌드 명령도 다시
실행한다. 복사 대상에서 로컬 파일을 제외하면 불필요한 재빌드도 줄어든다. 운영용으로 이미지를 다시 만들 때는 검증한 베이스 이미지의 다이제스트도 기록해 둔다.

> [!NOTE]
> **공식
문서** [Docker · 다단계 빌드](https://docs.docker.com/build/building/multi-stage/) · [Docker · 이미지 빌드 지침](https://docs.docker.com/build/building/best-practices/) · [Docker · 빌드 컨텍스트](https://docs.docker.com/build/concepts/context/) · [Spring Boot 3.5 · 실행 환경](https://docs.spring.io/spring-boot/3.5/system-requirements.html) · [Docker · 빌드 캐시 무효화](https://docs.docker.com/build/cache/invalidation/)

## 2. 이름·포트와 준비 상태를 확인한다

![호스트 앱은 게시된 19092와 13306 포트를 사용한다. Compose 안의 커넥터는 kafka와 mysql-source라는 서비스 이름으로 접속한다.](image/04_compose_access.png)

같은 포트 번호가 모든 위치에서 통하지는 않는다. 예를 들어 `connect-cdc` 컨테이너 안의 `127.0.0.1`은 그 컨테이너 자신이다.

| 대상         | 호스트에서 접근   | 같은 Compose 네트워크에서 접근 |
|--------------|-------------------|--------------------------------|
| MySQL        | `127.0.0.1:13306` | `mysql-source:3306`            |
| Kafka        | `127.0.0.1:19092` | `kafka:29092`                  |
| Connect REST | `127.0.0.1:18083` | `connect-cdc:8083`             |

### 브로커를 찾은 뒤 연결이 다시 실패하는 이유

MySQL에 `127.0.0.1:13306`으로 접속하면 Docker가 호스트의 해당 포트를 컨테이너의 3306으로 전달한다. 같은 네트워크 안에 있는 커넥터는 서비스 이름으로 대상 주소를 찾고 내부 포트
3306으로 바로 접속한다. 두 연결이 만나는 지점은 같다.

Kafka 클라이언트는 첫 접속 뒤에 한 단계가 더 있다. 처음 지정한 브로커에서 클러스터와 파티션의 메타데이터를 얻고, 이후 작업에 필요한 브로커의 주소로 연결한다. 브로커가 한 대여도 이 과정은 남아 있다. 포트
연결 시험이 성공했는데 토픽을 읽지 못할 때 최초 접속과 메타데이터 조회 이후의 접속을 나눠 보는 이유다.

Kafka에는 내부·외부 리스너를 따로 설정한다. 호스트에서 최초 접속에 성공해도 브로커가 다음 연결 주소로 `kafka:29092`를 알려 주면 호스트에서 서비스 이름을 해석하지 못할 수 있다. 연결 오류가 나면
게시 포트와 `KAFKA_ADVERTISED_LISTENERS`에 등록한 주소를 함께 본다.

`docker compose port mysql-source 3306`으로 확인할 값은 `127.0.0.1:13306`이다. 포트가 맞으면 DB와 브로커가 각각 상태 검사를 통과했는지 확인한다. 실습에서
`service_healthy`는 두 서비스의 검사를 통과한 뒤 Connect를 시작하도록 한다. 이어서 커넥터가 등록됐는지, 초기 스냅샷이 끝났는지는 별도로 확인한다.

> [!NOTE]
> **공식
문서** [Docker Compose · 네트워크](https://docs.docker.com/compose/how-tos/networking/) · [Docker Compose · 게시 포트 확인](https://docs.docker.com/reference/cli/docker/compose/port/) · [Kafka 4.3 · advertised.listeners](https://kafka.apache.org/43/configuration/broker-configs/) · [Docker Compose · 시작 순서](https://docs.docker.com/compose/how-tos/startup-order/) · [Kafka 4.3 · Connect 운영](https://kafka.apache.org/43/kafka-connect/user-guide/) · [Debezium 3.6 · MySQL 커넥터](https://debezium.io/documentation/reference/3.6/connectors/mysql.html) · [Kafka 4.3 · 소비 위치와 커밋](https://kafka.apache.org/43/javadoc/org/apache/kafka/clients/consumer/KafkaConsumer.html)
