package io.github.dnwls16071.kubernetes.pod

import org.springframework.beans.factory.annotation.Value
import org.springframework.web.bind.annotation.GetMapping
import org.springframework.web.bind.annotation.RestController

@RestController
class PodInfoController(
    private val podContext: PodContext,
    @Value("\${APP_MESSAGE:Hello}") private val message: String,
    @Value("\${LAB_TOKEN:}") token: String,
) {
    private val secretConfigured = token.isNotBlank()

    @GetMapping("/pod")
    fun getPodInfo() = PodInfoResponse(
        name = podContext.name,
        message = message,
        secretConfigured = secretConfigured,
    )
}
