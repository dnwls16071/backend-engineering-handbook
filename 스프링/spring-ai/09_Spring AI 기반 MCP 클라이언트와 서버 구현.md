# Building Spring AI MCP Clients and Servers

Model Context Protocol(MCP)은 애플리케이션이 다른 프로세스의 도구, 리소스, 프롬프트를 발견하고 사용하는 프로토콜이다. 이 예제의 Spring AI 호스트는 도구가 필요한 모델 응답을 받은 뒤
MCP 클라이언트로 날씨 서버를 호출한다.

## 1. 모델과 도구 서버의 경계

| 경계                    | 역할                                                                                    |
|-------------------------|-----------------------------------------------------------------------------------------|
| 모델과 Spring AI 호스트 | 호스트가 도구 스키마를 모델에 전달한다. 모델은 도구 이름과 인자를 골라 호출을 요청한다. |
| 호스트와 MCP 서버       | 호스트 안의 MCP 클라이언트가 연결을 초기화하고 `tools/list`와 `tools/call`을 사용한다.  |
| MCP 서버와 날씨 API     | 서버가 요청을 검증하고 날씨 API에 접근한 뒤 결과를 반환한다.                            |

Java 메서드로 만든 날씨 도구와 모델이 상호작용하는 방식은 동일하다. MCP를 추가하면 도구 발견과 실행이 별도
서버와의 프로토콜 호출을 거친다. 실습에서는 별도 프로세스를 HTTP로 연결하는 Streamable HTTP 전송을 사용한다.

![Spring AI 호스트는 모델에 도구 정의를 공개한다. 별도 프로세스의 MCP 날씨 서버에는 Streamable HTTP 클라이언트로 tools/list와 tools/call을 보내며 서버가 날씨 API를 호출한다.](image/09_mcp_streamable_http_tool_boundaries.png)

## 2. MCP 서버

별도 Gradle 프로젝트에서 Java 17과 Spring Boot 4.1.0, Spring AI 2.0.2 BOM을 사용하고 다음 의존성을 추가한다. 날씨 도구는
`src/main/java/demo/ai/WeatherTools.java`에 저장한다. 나머지 서버 코드는 `src/main/java/demo/mcp/`에 둔다.

<details markdown="1">
<summary>WeatherTools.java 구현</summary>

```java
package demo.ai;

import java.net.http.HttpClient;
import java.time.Duration;
import java.util.Locale;
import java.util.Map;

import com.fasterxml.jackson.annotation.JsonProperty;
import org.springframework.ai.tool.annotation.Tool;
import org.springframework.ai.tool.annotation.ToolParam;
import org.springframework.http.client.JdkClientHttpRequestFactory;
import org.springframework.web.client.RestClient;

public class WeatherTools {

    private static final Map<String, Location> LOCATIONS = Map.of(
            "seoul", new Location(37.5665, 126.9780),
            "busan", new Location(35.1796, 129.0756));

    private final RestClient client;

    WeatherTools(RestClient client) {
        this.client = client;
    }

    public static WeatherTools openMeteo() {
        var httpClient = HttpClient.newBuilder().connectTimeout(Duration.ofSeconds(3)).build();
        var requestFactory = new JdkClientHttpRequestFactory(httpClient);
        requestFactory.setReadTimeout(Duration.ofSeconds(5));

        return new WeatherTools(RestClient.builder()
                .requestFactory(requestFactory)
                .baseUrl("https://api.open-meteo.com")
                .build());
    }

    @Tool(name = "currentWeather", description = "Get the current temperature for Seoul or Busan")
    public Weather currentWeather(@ToolParam(description = "City name: seoul or busan") String city) {
        String key = city == null ? "" : city.strip().toLowerCase(Locale.ROOT);
        Location location = LOCATIONS.get(key);
        if (location == null) {
            throw new IllegalArgumentException("Supported cities: seoul, busan");
        }

        Forecast forecast = client.get()
                .uri(builder -> builder.path("/v1/forecast")
                        .queryParam("latitude", location.latitude())
                        .queryParam("longitude", location.longitude())
                        .queryParam("current", "temperature_2m")
                        .queryParam("temperature_unit", "celsius")
                        .build())
                .retrieve()
                .body(Forecast.class);

        if (forecast == null || forecast.current() == null || forecast.current().temperature() == null) {
            throw new IllegalStateException("Weather response has no current temperature");
        }
        return new Weather(key, forecast.current().temperature(), "celsius");
    }

    public record Weather(String city, double temperature, String unit) {}
    record Location(double latitude, double longitude) {}
    record Forecast(Current current) {}
    record Current(@JsonProperty("temperature_2m") Double temperature) {}
}
```

</details>

```groovy
dependencies {
    implementation platform('org.springframework.boot:spring-boot-dependencies:4.1.0')
    implementation platform('org.springframework.ai:spring-ai-bom:2.0.2')
    implementation 'org.springframework.boot:spring-boot-starter-webmvc'
    implementation 'org.springframework.ai:spring-ai-starter-mcp-server-webmvc'
}

tasks.withType(JavaCompile).configureEach {
    options.compilerArgs += ['-parameters']
}
```

```properties
server.address=127.0.0.1
server.port=8091
spring.ai.mcp.server.name=weather-mcp
spring.ai.mcp.server.protocol=STREAMABLE
spring.ai.mcp.server.type=SYNC
spring.ai.mcp.server.streamable-http.mcp-endpoint=/mcp
```

```java
package demo.mcp;

import demo.ai.WeatherTools;
import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.context.annotation.Bean;

@SpringBootApplication
public class WeatherMcpApplication {

    static void main(String[] args) {
        SpringApplication.run(WeatherMcpApplication.class, args);
    }

    @Bean
    McpWeatherTools mcpWeatherTools() {
        return new McpWeatherTools(WeatherTools.openMeteo());
    }
}
```

```java
package demo.mcp;

import demo.ai.WeatherTools;
import org.springframework.ai.mcp.annotation.McpTool;
import org.springframework.ai.mcp.annotation.McpToolParam;

public class McpWeatherTools {

    private final WeatherTools weather;

    public McpWeatherTools(WeatherTools weather) {
        this.weather = weather;
    }

    @McpTool(name = "currentWeather", description = "Get the current temperature for Seoul or Busan")
    public WeatherTools.Weather currentWeather(
            @McpToolParam(description = "City name: seoul or busan", required = true) String city) {
        return weather.currentWeather(city);
    }
}
```

서버는 모델에 연결하지 않으므로 OpenAI API 키가 필요하지 않다. 서버 디렉터리에서 `./gradlew bootRun`을 실행한다.

![별도 Spring Boot MCP 서버가 날씨 도구를 등록하고 클라이언트의 Streamable HTTP 도구 호출을 실제 날씨 조회로 연결하는 흐름](image/09_mcp_weather_server_registered_tools.png)

## 3. MCP 클라이언트와 ChatClient

기존 채팅 프로젝트에 클라이언트 스타터를 추가한다. 접속이 필요한 프로파일에서만 클라이언트를 초기화하도록 공통 `application.properties`에
`spring.ai.mcp.client.enabled=false`를 추가한다. `src/main/resources/application-mcp-client.properties`에 다음 접속 설정을 두고 서버를 먼저
실행한다.

```groovy
implementation 'org.springframework.ai:spring-ai-starter-mcp-client'
```

```properties
spring.ai.mcp.client.enabled=true
spring.ai.mcp.client.type=SYNC
spring.ai.mcp.client.request-timeout=10s
spring.ai.mcp.client.streamable-http.connections.weather.url=http://127.0.0.1:8091
spring.ai.mcp.client.streamable-http.connections.weather.endpoint=/mcp
```

스타터가 등록한 `SyncMcpToolCallbackProvider`를 `ChatClient`에 연결한다. 외부 서버를 연결할 때는 그 서버의 전송 방식과 정확한 엔드포인트, 인증 조건을 확인한다. 모델에 공개할
도구에는 필요한 권한만 부여한다.

```java
package demo.ai;

import org.springframework.ai.chat.client.ChatClient;
import org.springframework.ai.chat.model.ChatModel;
import org.springframework.ai.mcp.SyncMcpToolCallbackProvider;
import org.springframework.boot.ApplicationRunner;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.context.annotation.Profile;
import org.springframework.stereotype.Service;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

@Service
@Profile("mcp-client")
class McpWeatherChat {

    private final ChatClient client;

    McpWeatherChat(ChatModel model, SyncMcpToolCallbackProvider tools) {
        client = ChatClient.builder(model)
                .defaultSystem("For current weather, use the MCP weather tool. Report tool failures clearly.")
                .defaultTools(tools)
                .build();
    }

    String answer(String question) {
        return client.prompt().user(question).call().content();
    }
}

@RestController
@Profile("mcp-client")
class McpWeatherController {

    private final McpWeatherChat chat;

    McpWeatherController(McpWeatherChat chat) {
        this.chat = chat;
    }

    @GetMapping("/api/mcp/weather")
    Answer answer(@RequestParam("question") String question) {
        return new Answer(chat.answer(question));
    }

    record Answer(String answer) {}
}

@Configuration
@Profile("mcp-client & mcp-cli")
class McpWeatherCliConfiguration {

    @Bean
    ApplicationRunner askMcpWeather(McpWeatherChat chat) {
        return args -> {
            var questions = args.getOptionValues("weather.question");
            if (questions == null || questions.size() != 1) {
                throw new IllegalArgumentException("Use --weather.question=<question>");
            }
            System.out.println(chat.answer(questions.get(0)));
        };
    }
}
```

![MCP 클라이언트 프로파일에서 서버에 연결해 가져온 도구 정의를 ChatClient의 허용 콜백으로 등록하는 흐름](image/09_mcp_tool_callbacks_to_chatclient.png)

## 4. CLI와 REST로 확인

```bash
# 채팅 프로젝트에서 실행한다. 사용할 모델에 맞게 환경 변수를 설정한다.
./gradlew bootRun --args='--spring.profiles.active=openai,mcp-client,mcp-cli --spring.main.web-application-type=none --weather.question="서울의 현재 기온은?"'

./gradlew bootRun --args='--spring.profiles.active=openai,mcp-client'
curl -G http://localhost:8080/api/mcp/weather \
  --data-urlencode 'question=서울의 현재 기온은?'
```

연동이 실패하면 서버 연결, 도구 목록, 도구 호출, 모델 답변 순서로 확인한다. 같은 질문을 CLI와 REST로 보내고 둘 다 MCP 도구를 통해 기온과 단위를 응답하는지 확인한다.

![MCP 연결과 도구 목록과 도구 실행과 모델 응답을 순서대로 확인하고 CLI와 REST 응답에서 기온 단위를 대조하는 흐름](image/09_mcp_cli_and_rest_smoke_test.png)

> **공식
>
> 문서** [MCP Architecture](https://modelcontextprotocol.io/docs/learn/architecture) · [Spring AI MCP Client](https://docs.spring.io/spring-ai/reference/2.0/api/mcp/mcp-client-boot-starter-docs.html) · [MCP 도구](https://modelcontextprotocol.io/specification/2025-11-25/server/tools) · [MCP Streamable HTTP](https://modelcontextprotocol.io/specification/2025-11-25/basic/transports) · [Spring AI MCP Server Boot Starters](https://docs.spring.io/spring-ai/reference/2.0/api/mcp/mcp-server-boot-starter-docs.html) · [MCP Server Annotations](https://docs.spring.io/spring-ai/reference/2.0/api/mcp/mcp-annotations-server.html) · [Spring AI MCP Client Boot Starters](https://docs.spring.io/spring-ai/reference/2.0/api/mcp/mcp-client-boot-starter-docs.html) · [Spring AI · Tool Calling](https://github.com/spring-projects/spring-ai/blob/v2.0.2/spring-ai-docs/src/main/antora/modules/ROOT/pages/api/tools.adoc) · [MCP · 초기 연결](https://modelcontextprotocol.io/specification/2025-11-25/basic/lifecycle) · [MCP · Tools](https://modelcontextprotocol.io/specification/2025-11-25/server/tools)
