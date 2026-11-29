package com.mcalvaro.mscatering.infrastructure.config;

import org.springdoc.core.customizers.OpenApiCustomizer;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

@Configuration
public class OpenApiConfig {

    @Bean
    OpenApiCustomizer openApiTitleCustomizer() {
        return openApi -> openApi.getInfo().setTitle("BC3 - Catering Subscription API");
    }
}
