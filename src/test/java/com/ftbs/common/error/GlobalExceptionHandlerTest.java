package com.ftbs.common.error;

import com.ftbs.common.web.RequestIdFilter;
import jakarta.validation.Valid;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.webmvc.test.autoconfigure.WebMvcTest;
import org.springframework.context.annotation.Import;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import static org.hamcrest.Matchers.matchesPattern;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.header;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@WebMvcTest(controllers = GlobalExceptionHandlerTest.ErrorController.class)
@Import({GlobalExceptionHandlerTest.ErrorController.class, RequestIdFilter.class})
class GlobalExceptionHandlerTest {

    private static final String UUID = "[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}";

    @Autowired
    MockMvc mvc;

    @Test
    void validationFailedIs400WithFieldErrors() throws Exception {
        mvc.perform(post("/test/body").contentType(MediaType.APPLICATION_JSON).content("{\"name\":\"\"}"))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.code").value("VALIDATION_FAILED"))
                .andExpect(jsonPath("$.errors.name").exists())
                .andExpect(jsonPath("$.instance").value("/test/body"));
    }

    @Test
    void parameterValidationIs400() throws Exception {
        mvc.perform(get("/test/param").param("size", "0"))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.code").value("VALIDATION_FAILED"))
                .andExpect(jsonPath("$.errors.size").exists());
    }

    @Test
    void malformedJsonIs400() throws Exception {
        mvc.perform(post("/test/body").contentType(MediaType.APPLICATION_JSON).content("{oops"))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.code").value("BAD_REQUEST"));
    }

    @Test
    void notFoundIs404() throws Exception {
        mvc.perform(get("/test/not-found"))
                .andExpect(status().isNotFound())
                .andExpect(jsonPath("$.code").value("NOT_FOUND"))
                .andExpect(jsonPath("$.detail").value("Thing not found: 42"));
    }

    @Test
    void conflictIs409() throws Exception {
        mvc.perform(get("/test/conflict"))
                .andExpect(status().isConflict())
                .andExpect(jsonPath("$.code").value("CONFLICT"));
    }

    @Test
    void databaseConflictIs409WithoutLeakingSql() throws Exception {
        mvc.perform(get("/test/duplicate"))
                .andExpect(status().isConflict())
                .andExpect(jsonPath("$.code").value("CONFLICT"))
                .andExpect(jsonPath("$.detail").value("The request conflicts with the current state of the resource"));
    }

    @Test
    void businessRuleIs422() throws Exception {
        mvc.perform(get("/test/rule"))
                .andExpect(status().isUnprocessableContent())
                .andExpect(jsonPath("$.code").value("BUSINESS_RULE_VIOLATION"));
    }

    @Test
    void unexpectedErrorIs500WithoutLeakingMessage() throws Exception {
        mvc.perform(get("/test/boom"))
                .andExpect(status().isInternalServerError())
                .andExpect(jsonPath("$.code").value("INTERNAL_ERROR"))
                .andExpect(jsonPath("$.detail").value("An unexpected error occurred"));
    }

    @Test
    void generatesRequestIdInHeaderAndBody() throws Exception {
        mvc.perform(get("/test/not-found"))
                .andExpect(header().string(RequestIdFilter.HEADER, matchesPattern(UUID)))
                .andExpect(jsonPath("$.requestId").value(matchesPattern(UUID)));
    }

    @Test
    void reusesCallerRequestId() throws Exception {
        mvc.perform(get("/test/not-found").header(RequestIdFilter.HEADER, "abc-123"))
                .andExpect(header().string(RequestIdFilter.HEADER, "abc-123"))
                .andExpect(jsonPath("$.requestId").value("abc-123"));
    }

    @Test
    void acceptsCorrelationIdHeader() throws Exception {
        mvc.perform(get("/test/not-found").header(RequestIdFilter.CORRELATION_HEADER, "corr-9"))
                .andExpect(header().string(RequestIdFilter.HEADER, "corr-9"))
                .andExpect(jsonPath("$.requestId").value("corr-9"));
    }

    @Test
    void replacesUnsafeCallerRequestId() throws Exception {
        mvc.perform(get("/test/not-found").header(RequestIdFilter.HEADER, "bad id\nFAKE LOG LINE"))
                .andExpect(header().string(RequestIdFilter.HEADER, matchesPattern(UUID)));
    }

    record Body(@NotBlank String name) {
    }

    @RestController
    @RequestMapping("/test")
    static class ErrorController {

        @PostMapping("/body")
        void body(@Valid @RequestBody Body body) {
        }

        @GetMapping("/param")
        void param(@RequestParam @Min(1) int size) {
        }

        @GetMapping("/not-found")
        void notFound() {
            throw BusinessException.notFound("Thing", 42);
        }

        @GetMapping("/conflict")
        void conflict() {
            throw BusinessException.conflict("Already exists");
        }

        @GetMapping("/duplicate")
        void duplicate() {
            throw new DataIntegrityViolationException("duplicate key value violates unique constraint \"users_email_key\"");
        }

        @GetMapping("/rule")
        void rule() {
            throw BusinessException.ruleViolation("Hold has expired");
        }

        @GetMapping("/boom")
        void boom() {
            throw new IllegalStateException("secret internal detail");
        }
    }
}
