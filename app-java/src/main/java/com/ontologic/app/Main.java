package com.ontologic.app;

import com.hivemq.generated.*;
import jakarta.validation.*;
import java.util.Set;

public class Main {
    public static void main(String[] args) {
        ValidatorFactory factory = Validation.buildDefaultValidatorFactory();
        Validator validator = factory.getValidator();

        System.out.println("Running OntoLogic JVM validation tests...");
        // Test compilation
        Asset asset = new Asset();
        System.out.println("Java POJO Classes loaded successfully.");
    }
}
