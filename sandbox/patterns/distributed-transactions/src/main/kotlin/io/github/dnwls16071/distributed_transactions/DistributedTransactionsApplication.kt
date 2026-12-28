package io.github.dnwls16071.distributed_transactions

import org.springframework.boot.autoconfigure.SpringBootApplication
import org.springframework.boot.runApplication

@SpringBootApplication
class DistributedTransactionsApplication

fun main(args: Array<String>) {
    runApplication<DistributedTransactionsApplication>(*args)
}
