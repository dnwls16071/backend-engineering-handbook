package io.github.dnwls16071.kubernetes.pod

import org.springframework.beans.factory.annotation.Value
import org.springframework.stereotype.Component

@Component
class PodContext(
    @Value("\${POD_NAME:local}") val name: String,
)
