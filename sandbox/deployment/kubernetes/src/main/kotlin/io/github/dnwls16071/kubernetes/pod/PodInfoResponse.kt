package io.github.dnwls16071.kubernetes.pod

data class PodInfoResponse(
    val name: String,
    val message: String,
    val secretConfigured: Boolean,
)
