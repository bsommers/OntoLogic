plugins {
    java
    id("org.jetbrains.kotlin.jvm") version "1.9.0"
}

tasks.register<Exec>("lintOntology") {
    inputs.file("${rootDir}/logic/fleet.logic")
    commandLine("ontologic-exe", "--input", inputs.files.singleFile.absolutePath, "--lint")
}

tasks.register<Exec>("generateJavaModels") {
    dependsOn("lintOntology")
    inputs.file("${rootDir}/logic/fleet.logic")
    outputs.dir("${projectDir}/src/generated/java")
    commandLine("ontologic-exe", "-i", inputs.files.singleFile.absolutePath, "-t", "java", "-o", outputs.files.singleFile.absolutePath)
}

tasks.withType<JavaCompile> {
    dependsOn("generateJavaModels")
}
