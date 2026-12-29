package com.ftbs;

import org.junit.jupiter.api.Test;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.annotation.Import;

/** Starts the full context against a real PostgreSQL: runs Flyway and validates entities against the schema. */
@SpringBootTest
@Import(TestcontainersConfiguration.class)
class FtbsApplicationTests {

    @Test
    void contextLoads() {
    }
}
