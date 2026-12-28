package io.github.dnwls16071.observability

import org.springframework.boot.autoconfigure.SpringBootApplication
import org.springframework.boot.runApplication

@SpringBootApplication
class ObservabilityApplication

fun main(args: Array<String>) {
    runApplication<ObservabilityApplication>(*args)
}
