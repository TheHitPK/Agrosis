package com.tuempresa.agro;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.boot.context.properties.ConfigurationPropertiesScan;

@SpringBootApplication
@ConfigurationPropertiesScan
public class AgroBackendApplication {

	public static void main(String[] args) {
		SpringApplication.run(AgroBackendApplication.class, args);
	}

}
