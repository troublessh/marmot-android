import java.awt.RenderingHints
import java.awt.image.BufferedImage
import java.io.ByteArrayInputStream
import java.util.Base64
import javax.imageio.ImageIO

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "dev.yamabiko.yamabiko_trial"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = "28.2.13676358"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "dev.yamabiko.yamabiko_trial"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        // Fixed release keystore, supplied by CI through environment
        // variables (GitHub Secrets). Only create the config when the
        // keystore path is present: AGP validates every signing config
        // that exists, so an empty storeFile fails the build even when
        // the release build type falls back to debug signing below.
        val keystorePath = System.getenv("KEYSTORE_PATH")
        if (!keystorePath.isNullOrEmpty()) {
            create("release") {
                storeFile = file(keystorePath)
                storePassword = System.getenv("KEYSTORE_PASSWORD")
                keyAlias = System.getenv("KEY_ALIAS") ?: "marmot"
                keyPassword = System.getenv("KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            // Use the fixed release keystore when CI provides one, so
            // every build shares one signature and installs over the
            // previous version; otherwise fall back to debug keys so
            // `flutter run --release` still works locally.
            signingConfig = if (System.getenv("KEYSTORE_PATH").isNullOrEmpty()) {
                signingConfigs.getByName("debug")
            } else {
                signingConfigs.getByName("release")
            }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

// Launcher icon: the marmot artwork lives in icon.b64 (base64 of a
// 512px PNG) so it can travel through text-only tooling. Decode and
// scale it into every mipmap density before resources are merged,
// overwriting the stock ic_launcher.png files. Gradle's input/output
// tracking keeps this incremental: it only reruns when icon.b64
// changes or an output is missing/altered.
val launcherIconSizes = mapOf(
    "mipmap-mdpi" to 48,
    "mipmap-hdpi" to 72,
    "mipmap-xhdpi" to 96,
    "mipmap-xxhdpi" to 144,
    "mipmap-xxxhdpi" to 192,
)
val generateLauncherIcons by tasks.registering {
    val iconB64 = layout.projectDirectory.file("icon.b64")
    val resDir = layout.projectDirectory.dir("src/main/res")
    inputs.file(iconB64)
    outputs.files(launcherIconSizes.keys.map { resDir.file("$it/ic_launcher.png") })
    doLast {
        val pngBytes = Base64.getMimeDecoder()
            .decode(iconB64.asFile.readText())
        val source = ImageIO.read(ByteArrayInputStream(pngBytes))
            ?: throw GradleException("icon.b64 does not decode to a readable image")
        for ((density, size) in launcherIconSizes) {
            val scaled = BufferedImage(
                size, size, BufferedImage.TYPE_INT_RGB,
            )
            val g = scaled.createGraphics()
            g.setRenderingHint(
                RenderingHints.KEY_INTERPOLATION,
                RenderingHints.VALUE_INTERPOLATION_BILINEAR,
            )
            g.drawImage(source, 0, 0, size, size, null)
            g.dispose()
            val outFile = resDir.file("$density/ic_launcher.png").asFile
            outFile.parentFile.mkdirs()
            ImageIO.write(scaled, "png", outFile)
        }
    }
}
tasks.named("preBuild") {
    dependsOn(generateLauncherIcons)
}

dependencies {
    // The Go core AAR. The yamabiko_core plugin compiles against it with
    // compileOnly (a library module cannot package a local .aar into itself),
    // so the application module carries the same file into the final APK.
    implementation(files("../../packages/yamabiko_core/android/libs/yamabiko.aar"))
}
