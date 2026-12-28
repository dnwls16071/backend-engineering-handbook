package io.github.dnwls16071.kubernetes

import org.springframework.boot.autoconfigure.SpringBootApplication
import org.springframework.boot.runApplication

@SpringBootApplication
class KubernetesApplication

fun main(args: Array<String>) {
    runApplication<KubernetesApplication>(*args)
}
