val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

// ⚠️ 项目级仓库必须在这里声明完整集合。
// Gradle 的 dependencyResolutionManagement 三种模式都不会"合并"settings 与
// project 两级仓库（PREFER_SETTINGS 会忽略 project 仓、PREFER_PROJECT 会忽略
// settings 仓），而 Flutter 插件又必须在 project 级注入本地 engine 产物仓
// （提供 io.flutter:flutter_embedding_release）。因此唯一同时满足两者的方案：
// 使用 PREFER_PROJECT（见 settings.gradle.kts），并在这里把所有需要的远程仓库
// 声明到项目级，与 Flutter 注入的 engine 仓共存。
//  - google/mavenCentral：AndroidX、Kotlin 等常规依赖
//  - jitpack.io（主站 + www 镜像）：SuperLyricApi (com.github.HChenX:SuperLyricApi:3.4)
//    注意 JitPack 首次请求是懒构建（可能 404 后等 60~120s），workflow 已做自动重试。
allprojects {
    repositories {
        google()
        mavenCentral()
        maven { url = uri("https://jitpack.io") }
        maven { url = uri("https://www.jitpack.io") }
    }
}

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}

// audio_service 0.18.19 moves rewind/forward exclusively to PlaybackState
// on Android 13+. Some OEM lock screens still render Notification.actions.
// Keep the two transport actions on both surfaces without editing the pub cache.
project(":audio_service") {
    plugins.withId("com.android.library") {
        val sources = layout.projectDirectory.dir("src/main/java")
        val generated = layout.buildDirectory.dir("generated/kaMedia/java")
        val service = "com/ryanheise/audioservice/AudioService.java"
        val prepareMediaSources = tasks.register<Sync>("prepareKaMediaSources") {
            from(sources)
            into(generated)
            filteringCharset = "UTF-8"
            filesMatching(service) {
                filter { line: String ->
                    when (line.trim()) {
                        "customActions.add(customAction);" -> """
                            customActions.add(customAction);
                            if (control.actionCode == PlaybackStateCompat.ACTION_REWIND ||
                                control.actionCode == PlaybackStateCompat.ACTION_FAST_FORWARD) {
                                nativeActions.add(createAction(control.icon, control.label, control.actionCode));
                            }
                        """.trimIndent()
                        "if (Build.VERSION.SDK_INT < 33) {" ->
                            "if (Build.VERSION.SDK_INT < 33 || nativeActions.size() == 5) {"
                        else -> line
                    }
                }
            }
            doLast {
                val patched = destinationDir.resolve(service).readText()
                check("control.actionCode == PlaybackStateCompat.ACTION_REWIND" in patched &&
                    "nativeActions.size() == 5" in patched) {
                    "Review KA Music media controls after updating audio_service."
                }
            }
        }
        extensions.configure<com.android.build.api.dsl.LibraryExtension> {
            sourceSets.getByName("main").java.setSrcDirs(listOf(generated))
        }
        tasks.named("preBuild") { dependsOn(prepareMediaSources) }
    }
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
