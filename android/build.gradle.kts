allprojects {
    // A3: isolate security overrides to the Android Lint tool.
    // Do not change settings classpath or application dependencies.
    // Revisit these pins when AGP supplies fixed dependencies upstream.
    configurations.configureEach {
        if (name == "androidLintTool") {
            resolutionStrategy.force(
                "com.google.guava:guava:33.7.2-jre",
                "org.apache.commons:commons-lang3:3.20.0",
                "org.apache.httpcomponents:httpclient:4.5.14",
                "org.bouncycastle:bcpkix-jdk18on:1.86",
                "org.bouncycastle:bcprov-jdk18on:1.86",
                "org.bouncycastle:bcutil-jdk18on:1.86"
            )
        }
    }

    repositories {
        google()
        mavenCentral {
            content {
                // Android SDK and AndroidX coordinates belong to Google Maven.
                excludeGroupByRegex("androidx(\\..*)?")
                excludeGroupByRegex("com\\.android(\\..*)?")
            }
        }
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
