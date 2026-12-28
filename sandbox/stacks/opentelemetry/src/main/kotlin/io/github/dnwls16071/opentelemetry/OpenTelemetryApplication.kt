package io.github.dnwls16071.opentelemetry

import org.springframework.boot.autoconfigure.SpringBootApplication
import org.springframework.boot.runApplication

@SpringBootApplication
class OpenTelemetryApplication

fun main(args: Array<String>) {
    runApplication<OpenTelemetryApplication>(*args)
}
