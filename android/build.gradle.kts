import java.io.File

fun org.gradle.api.artifacts.ResolutionStrategy.enforcePlayBilling() {
    eachDependency {
        if (requested.group == "com.android.billingclient") {
            useVersion("8.3.0")
            because("Google Play requires Billing Library 8.0.0 or later")
        }
    }
    force("com.android.billingclient:billing:8.3.0")
}

allprojects {
    repositories {
        google()
        mavenCentral()
        mavenLocal()
    }

    configurations.configureEach {
        resolutionStrategy {
            // Force your custom WireGuard AAR to override any other version
            force("com.wireguard.android:tunnel:1.0.20260109-debug")
            enforcePlayBilling()
        }
    }

    subprojects {
        afterEvaluate {
            if (project.extensions.findByName("android") != null) {
                val androidExtension = project.extensions.findByName("android")
                if (androidExtension is com.android.build.gradle.BaseExtension) {
                    val currentNamespace = androidExtension.namespace
                    if (currentNamespace == null) {
                        androidExtension.namespace = project.group.toString()
                    }
                }
            }
        }
    }
}

subprojects {
    configurations.configureEach {
        resolutionStrategy.enforcePlayBilling()
    }
}

val newBuildDir: Directory = rootProject.layout.buildDirectory.dir("../../build").get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

fun patchV2rayAppTraffic() {
    val home = System.getProperty("user.home") ?: return
    val hosted = File(home, ".pub-cache/hosted/pub.dev")
    if (!hosted.isDirectory) return
    hosted.listFiles()?.filter { it.isDirectory && it.name.startsWith("flutter_v2ray_client-") }?.forEach { dir ->
        val source = dir.resolve("android/src/main/java/dev/amirzr/flutter_v2ray_client/v2ray/services/V2rayVPNService.java")
        if (!source.isFile) return@forEach
        val text = source.readText()
        val marker = "// Keep this process outside the VPN so outbound sockets don't loop."
        val start = text.indexOf(marker)
        if (start < 0) return@forEach
        val end = text.indexOf("if (v2rayConfig.BLOCKED_APPS != null)", start)
        if (end < 0) return@forEach
        source.writeText(
            text.replaceRange(
                start,
                end,
                "// This app stays inside the tunnel so the in-app browser uses the VPN.\n        // Core sockets are marked protected and do not loop back into the tun.\n        ",
            ),
        )
    }
}

patchV2rayAppTraffic()

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
