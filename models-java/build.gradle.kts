plugins {
    java
}

sourceSets {
    main {
        java {
            srcDir("src/generated/java")
        }
    }
}

dependencies {
    // Jakarta Validation API (The Annotations)
    implementation("jakarta.validation:jakarta.validation-api:3.1.1")
    
    // Reference implementation for runtime checking
    runtimeOnly("org.hibernate.validator:hibernate-validator:9.2.0.Final")
    runtimeOnly("org.glassfish:jakarta.el:4.0.2")

    testImplementation("org.junit.jupiter:junit-jupiter:6.1.3")
    testRuntimeOnly("org.junit.platform:junit-platform-launcher")
}

tasks.test {
    useJUnitPlatform()
}

