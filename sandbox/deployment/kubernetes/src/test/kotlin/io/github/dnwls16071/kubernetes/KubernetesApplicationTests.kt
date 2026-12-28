package io.github.dnwls16071.kubernetes

import org.junit.jupiter.api.Test
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.boot.test.web.server.LocalServerPort
import java.net.URI
import java.net.http.HttpClient
import java.net.http.HttpRequest
import java.net.http.HttpResponse
import kotlin.test.assertContains
import kotlin.test.assertEquals
import kotlin.test.assertFalse

@SpringBootTest(
    webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT,
    properties = ["POD_NAME=demo-pod", "APP_MESSAGE=Welcome", "LAB_TOKEN=test-only-value"],
)
class KubernetesApplicationTests {
    @LocalServerPort
    private var port = 0

    private fun get(path: String): String {
        val request = HttpRequest.newBuilder(URI.create("http://127.0.0.1:$port$path")).build()
        val response = HttpClient.newHttpClient().use { it.send(request, HttpResponse.BodyHandlers.ofString()) }
        assertEquals(200, response.statusCode())
        return response.body()
    }

    @Test
    fun returnsPodInfoWithoutLeakingToken() {
        val response = get("/pod")
        assertContains(response, "\"name\":\"demo-pod\"")
        assertContains(response, "\"message\":\"Welcome\"")
        assertContains(response, "\"secretConfigured\":true")
        assertFalse(response.contains("test-only-value"))
    }

    @Test
    fun probesAreUpAfterStartup() {
        for (probe in listOf("liveness", "readiness")) {
            assertContains(get("/actuator/health/$probe"), "\"status\":\"UP\"")
        }
    }
}
