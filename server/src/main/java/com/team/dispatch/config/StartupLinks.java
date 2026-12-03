package com.team.dispatch.config;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.boot.context.event.ApplicationReadyEvent;
import org.springframework.context.event.EventListener;
import org.springframework.core.env.Environment;
import org.springframework.stereotype.Component;

@Component
public class StartupLinks {

    private static final Logger log = LoggerFactory.getLogger(StartupLinks.class);
    private final Environment env;

    public StartupLinks(Environment env) {
        this.env = env;
    }

    @EventListener(ApplicationReadyEvent.class)
    public void printLinks() {
        String port = env.getProperty("local.server.port", env.getProperty("server.port", "8080"));
        String swaggerPath = env.getProperty("springdoc.swagger-ui.path", "/swagger-ui.html");
        String base = "http://localhost:" + port;

        log.info("\n----------------------------------------------------------\n"
                        + "  Dispatch server is running\n"
                        + "  Swagger UI : {}{}\n"
                        + "  OpenAPI    : {}/v3/api-docs\n"
                        + "----------------------------------------------------------",
                base, swaggerPath, base);
    }
}