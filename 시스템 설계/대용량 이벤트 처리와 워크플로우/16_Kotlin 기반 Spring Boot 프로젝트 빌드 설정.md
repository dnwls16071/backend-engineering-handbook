# Kotlin 기반 Spring Boot 프로젝트 빌드 설정

실습 앱은 한 프로세스 안에서 Kafka 레코드를 받는 리스너와 Temporal 작업을 가져오는 Worker를 함께 실행한다. 빌드 단계에서는 필요한 클래스와 설정 파일이 실행 JAR에 들어가는지 확인하고, 외부
시스템 연결은 인프라를 준비한 뒤 확인한다.

## 1. Gradle과 Kotlin 버전을 정렬한다

![Gradle로 Kotlin 소스와 설정을 실행 JAR에 묶는다. JAR 안에는 리스너와 Worker가 들어가고 Kafka, Temporal 서버, MySQL은 프로세스 밖에 있다.](image/16_workflow_app_build.png)

### 버전을 어디에서 결정하는가

프로젝트에서 사용하는 프로그램을 먼저 구분해 보자. `./gradlew`는 어떤 버전의 Gradle로 빌드할지 고른다. Gradle은 Kotlin 플러그인을 실행해 소스를 JVM에서 읽을 수 있는 클래스로
컴파일한다. 그 클래스를 실행할 때 필요한 라이브러리는 별도의 의존성 그래프로 결정한다. 마지막으로 `bootJar`가 클래스와 라이브러리를 실행 파일에 묶는다. 빌드에 성공했는데 실행할 때 클래스를 못 찾는
경우에는 이 중 어느 단계에서 해당 파일이 필요했는지부터 살펴야 한다.

예를 들어 `OrderActivitiesImpl`은 `JdbcTemplate`을 직접 참조한다. 이 타입은 컴파일할 때도 필요하다. 반면 애플리케이션 코드 어디에도 MySQL 드라이버 클래스를 직접 생성하는 부분은
없다. 앱이 실제 DB 연결을 만들 때 드라이버가 필요하므로 이 예제에서는 드라이버를 `runtimeOnly`로 넣는다. 드라이버가 빠져도 소스 컴파일은 통과할 수 있다.

프로젝트 루트에 Gradle 8.13 Wrapper와 JDK 21을 준비한다. 루트의 `settings.gradle.kts`에는 `rootProject.name = "workflow-lab"`을 적고, 다음 내용을
`build.gradle.kts`에 저장한다. Kotlin JVM 플러그인과 Spring 플러그인, 런타임 Kotlin 라이브러리에 같은 2.1.21을 사용한다.

```kotlin
// build.gradle.kts
plugins {
    id("org.springframework.boot") version "3.5.8"
    id("io.spring.dependency-management") version "1.1.7"
    kotlin("jvm") version "2.1.21"
    kotlin("plugin.spring") version "2.1.21"
}

repositories { mavenCentral() }
extra["kotlin.version"] = "2.1.21"
kotlin { jvmToolchain(21) }

dependencies {
    implementation("org.springframework.boot:spring-boot-starter")
    implementation("org.springframework.boot:spring-boot-starter-jdbc")
    implementation("org.springframework.kafka:spring-kafka")
    implementation("org.jetbrains.kotlin:kotlin-reflect")
    implementation("com.fasterxml.jackson.module:jackson-module-kotlin")
    implementation("io.temporal:temporal-sdk:1.31.0")
    runtimeOnly("com.mysql:mysql-connector-j")
}

tasks.bootJar { archiveFileName.set("workflow-app.jar") }
```

`spring-kafka` 옆에는 버전이 없는데 `temporal-sdk` 옆에는 버전이 있다. 이 구성에서 Spring Boot 플러그인은 의존성 관리 플러그인과 함께 Spring Boot의 의존성 버전 목록
(BOM)을 가져온다. 목록이 관리하는 항목은 버전을 생략해도 정해진 버전을 사용한다. 실습에서는 Temporal SDK 버전을 직접 적어 SDK 예제와 맞췄다.

`kotlin("jvm")` 옆의 버전은 Kotlin JVM 플러그인에 적용되고, `extra["kotlin.version"]`은 Spring Boot가 관리하는 Kotlin 라이브러리의 버전을 지정한다. 두 위치의
버전을 같은 값으로 둔 이유다. `kotlin("plugin.spring")`은 기본적으로 상속이 제한되는 Kotlin 클래스 중 Spring 애너테이션이 붙은 대상 등을 열어 준다. 18번의
`@Configuration`처럼 Spring이 하위 클래스를 만들어야 하는 경우에 필요하다.

| 의존성                       | 사용하는 위치                                       | 연결 대상              |
|------------------------------|-----------------------------------------------------|------------------------|
| `spring-kafka`               | `OrderEventListener`가 주문 이벤트를 수신한다.      | Kafka 브로커           |
| `temporal-sdk`               | 리스너가 실행을 시작하고 Worker가 작업을 가져온다.  | Temporal 서버          |
| JDBC 스타터와 MySQL 드라이버 | `OrderActivitiesImpl`이 처리 결과를 기록한다.       | MySQL의 `workflow_lab` |
| Jackson Kotlin 모듈          | 리스너가 JSON 문자열을 `OrderRequested`로 변환한다. | 애플리케이션 내부      |

브로커 이미지 태그와 애플리케이션에 포함된 Kafka 클라이언트 버전은 별도로 확인한다. 위 조합을 빌드하면 Spring Kafka 3.3.11과 Kafka 클라이언트 3.9.1이 선택된다. 21번 실습에서 실행하는
브로커 이미지는 4.3.2다.

> [!NOTE]
> **공식
문서** [Spring Boot 3.5 · Kotlin Support](https://docs.spring.io/spring-boot/3.5/reference/features/kotlin.html) · [Spring Boot 3.5 · System Requirements](https://docs.spring.io/spring-boot/3.5/system-requirements.html) · [Kotlin · Configure a Gradle Project](https://kotlinlang.org/docs/gradle-configure-project.html) · [Gradle 8.13 · 의존성 확인](https://docs.gradle.org/8.13/userguide/viewing_debugging_dependencies.html) · [Spring Boot 3.5 · 의존성 버전 관리](https://docs.spring.io/spring-boot/3.5/gradle-plugin/managing-dependencies.html) · [Kotlin · Spring 컴파일러 플러그인](https://kotlinlang.org/docs/all-open-plugin.html)

## 2. Spring Boot 진입점을 추가한다

`src/main/kotlin/workflowlab/WorkflowApp.kt`에 진입점을 둔다. 18~20번에서 추가하는 설정과 구현 클래스도 이 패키지에 두어 컴포넌트 탐색 범위에 포함시킨다.

```kotlin
// WorkflowApp.kt
package workflowlab

import org.springframework.boot.autoconfigure.SpringBootApplication
import org.springframework.boot.runApplication

@SpringBootApplication
class WorkflowApp

fun main(args: Array<String>) {
    runApplication<WorkflowApp>(*args)
}
```

### 앱이 클래스를 찾는 두 단계

실행 JAR에 클래스가 있어야 JVM이 읽을 수 있다. 그다음에는 Spring이 해당 클래스를 찾아 빈으로 등록해야 한다. `WorkflowApp`을 `workflowlab`에 두면 기본 컴포넌트 탐색은 그 패키지와
하위 패키지에서 시작한다. 예를 들어 리스너를 `example.consumer`로 옮기면 클래스가 JAR 안에 있어도 기본 탐색 범위 밖이 된다. 이 경우 브로커 주소를 바꾸기 전에 리스너 빈이 만들어졌는지
확인한다.

또한 `OrderWorkflowImpl`은 Spring이 직접 만드는 빈으로 표시하지 않는다. 18번에서 Worker에 구현 클래스를 등록한다. 반면 JDBC를 주입받는 `OrderActivitiesImpl`은
Spring이 만든 인스턴스를 Worker에 넘긴다. 실행 파일 안에 두 클래스가 나란히 들어 있어도 생성과 등록을 담당하는 주체가 다르다.

17번의 설정 파일과 18~20번의 Kotlin 소스를 모두 추가한 뒤 프로젝트 루트에서 다음 명령을 실행한다.

```bash
./gradlew --version
./gradlew dependencyInsight --dependency kafka-clients --configuration runtimeClasspath
./gradlew bootJar
jar tf build/libs/workflow-app.jar | grep -E 'WorkflowAppKt|OrderEventListener|OrderWorkflowImpl|OrderActivitiesImpl|application.yml|temporal-sdk|kafka-clients'
```

`BOOT-INF/classes/workflowlab/`에 구현 클래스가, `BOOT-INF/classes/application.yml`에 설정이, `BOOT-INF/lib/`에 SDK와 클라이언트가 있어야 한다.
클래스가 빠졌다면 소스 경로와 패키지를 확인한다. 실행 JAR을 만들 때는 브로커나 DB가 없어도 된다. 앱을 실행할 때 필요한 주소와 비밀번호는 17번과 18번에서 지정한다.

> [!NOTE]
> **공식
문서** [Spring Boot 3.5 · 실행 JAR 구성](https://docs.spring.io/spring-boot/3.5/gradle-plugin/packaging.html) · [Gradle 8.13 · 의존성 확인](https://docs.gradle.org/8.13/userguide/viewing_debugging_dependencies.html) · [Temporal SDK 1.31.0 · WorkerFactory](https://github.com/temporalio/sdk-java/blob/v1.31.0/temporal-sdk/src/main/java/io/temporal/worker/WorkerFactory.java) · [Spring Boot 3.5 · 기본 패키지와 컴포넌트 탐색](https://docs.spring.io/spring-boot/3.5/reference/using/structuring-your-code.html)
