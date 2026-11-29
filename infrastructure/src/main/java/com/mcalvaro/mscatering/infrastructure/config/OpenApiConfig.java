package com.mcalvaro.mscatering.infrastructure.config;

import org.springdoc.core.customizers.OpenApiCustomizer;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

@Configuration
public class OpenApiConfig {

    @Bean
    OpenApiCustomizer openApiInfoCustomizer() {
        return openApi -> openApi.getInfo()
                .title("BC3 - Catering Subscription API")
                .description("Manages catering subscriptions and consolidated delivery calendars. "
                        + "Deployed automatically with GitHub Actions.");
    }
}
