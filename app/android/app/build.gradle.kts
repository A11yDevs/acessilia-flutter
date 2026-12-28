import java.io.File
import java.util.Properties
import org.gradle.api.GradleException

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Assinatura release com chave própria fixa (ver docs/ANDROID_RELEASE_SIGNING.md).
//
// Fontes, nesta ordem:
//   1. Variáveis de ambiente (CI: secrets do GitHub decodificados para
//      arquivo temporário fora do repositório):
//        ANDROID_KEYSTORE_PATH, ANDROID_KEYSTORE_PASSWORD,
//        ANDROID_KEY_ALIAS, ANDROID_KEY_PASSWORD
//   2. app/android/key.properties (local, ignorado pelo git):
//        storeFile, storePassword, keyAlias, keyPassword
//      storeFile relativo é resolvido a partir de app/android/.
//
// Regras:
//   - Configuração parcial (algum valor presente, outro faltando) falha
//     sempre: nunca cai silenciosamente para a chave debug por engano.
//   - Sem nenhuma configuração e com ANDROID_RELEASE_SIGNING_REQUIRED=true
//     (o job release do CI define isso), falha: release de CI nunca é
//     assinada com a chave debug. Como defesa extra, CI=true executando
//     task release (assembleRelease/bundleRelease) também exige — mas
//     build debug no CI (ex.: CodeQL assembleDebug, sem secrets) não.
//   - Sem nenhuma configuração fora disso, usa a chave debug só para
//     desenvolvimento local (`flutter run --release`); esse APK não deve
//     ser distribuído.
// Nenhum valor de senha é impresso em log ou mensagem de erro.
val releaseSigningEnvNames = listOf(
    "ANDROID_KEYSTORE_PATH",
    "ANDROID_KEYSTORE_PASSWORD",
    "ANDROID_KEY_ALIAS",
    "ANDROID_KEY_PASSWORD",
)
val releaseSigningEnv = releaseSigningEnvNames.associateWith { name ->
    System.getenv(name)?.trim()?.takeIf { value -> value.isNotEmpty() }
}

val keyPropertiesFile = rootProject.file("key.properties")
val keyProperties = Properties().apply {
    if (keyPropertiesFile.isFile) {
        keyPropertiesFile.inputStream().use { input -> load(input) }
    }
}

fun keyProperty(name: String): String? =
    keyProperties.getProperty(name)?.trim()?.takeIf { value -> value.isNotEmpty() }

// (rótulo para erro, valor) — rótulos são nomes de env/propriedade, nunca valores.
val releaseSigningValues = listOf(
    "ANDROID_KEYSTORE_PATH/storeFile" to
        (releaseSigningEnv["ANDROID_KEYSTORE_PATH"] ?: keyProperty("storeFile")),
    "ANDROID_KEYSTORE_PASSWORD/storePassword" to
        (releaseSigningEnv["ANDROID_KEYSTORE_PASSWORD"] ?: keyProperty("storePassword")),
    "ANDROID_KEY_ALIAS/keyAlias" to
        (releaseSigningEnv["ANDROID_KEY_ALIAS"] ?: keyProperty("keyAlias")),
    "ANDROID_KEY_PASSWORD/keyPassword" to
        (releaseSigningEnv["ANDROID_KEY_PASSWORD"] ?: keyProperty("keyPassword")),
)
val hasReleaseSigning = releaseSigningValues.all { (_, value) -> value != null }
val hasPartialReleaseSigning =
    !hasReleaseSigning && releaseSigningValues.any { (_, value) -> value != null }
val ciReleaseBuild =
    System.getenv("CI")?.trim()?.equals("true", ignoreCase = true) == true &&
        gradle.startParameter.taskNames.any { task -> task.contains("Release") }
val releaseSigningRequired =
    System.getenv("ANDROID_RELEASE_SIGNING_REQUIRED")?.trim()
        ?.equals("true", ignoreCase = true) == true || ciReleaseBuild

if (hasPartialReleaseSigning) {
    val missing = releaseSigningValues
        .filter { (_, value) -> value == null }
        .joinToString(", ") { (label, _) -> label }
    throw GradleException(
        "Assinatura release Android incompleta: faltando $missing. " +
            "Defina todos os valores (env ou app/android/key.properties) " +
            "ou nenhum; configuração parcial não usa a chave debug. " +
            "Ver docs/ANDROID_RELEASE_SIGNING.md.",
    )
}
if (!hasReleaseSigning && releaseSigningRequired) {
    throw GradleException(
        "Assinatura release Android obrigatória neste ambiente " +
            "(ANDROID_RELEASE_SIGNING_REQUIRED/CI), mas nenhum valor foi " +
            "fornecido via ANDROID_KEYSTORE_PATH, ANDROID_KEYSTORE_PASSWORD, " +
            "ANDROID_KEY_ALIAS e ANDROID_KEY_PASSWORD. Release de CI não " +
            "usa a chave debug. Ver docs/ANDROID_RELEASE_SIGNING.md.",
    )
}
if (!hasReleaseSigning) {
    logger.warn(
        "Assinatura release Android não configurada: usando a chave debug " +
            "apenas para desenvolvimento local. Não distribua este APK.",
    )
}

val releaseStoreFile: File? = releaseSigningValues[0].second?.let { path ->
    val candidate = File(path)
    if (candidate.isAbsolute) candidate else rootProject.file(path)
}
if (hasReleaseSigning && releaseStoreFile?.isFile != true) {
    throw GradleException(
        "Keystore release Android não encontrado no caminho de " +
            "ANDROID_KEYSTORE_PATH/storeFile. Confira o arquivo temporário " +
            "decodificado no CI ou o caminho em app/android/key.properties.",
    )
}

android {
    namespace = "com.acessilia.acessilia_app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.acessilia.acessilia_app"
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
        if (hasReleaseSigning) {
            create("release") {
                // Valores validados acima (hasReleaseSigning); !! é seguro.
                storeFile = releaseStoreFile!!
                storePassword = releaseSigningValues[1].second!!
                keyAlias = releaseSigningValues[2].second!!
                keyPassword = releaseSigningValues[3].second!!
            }
        }
    }

    buildTypes {
        release {
            // Chave própria fixa quando configurada (CI/local com
            // key.properties); chave debug só no fallback local sem
            // nenhuma configuração, fora do CI (ver topo deste arquivo).
            signingConfig = if (hasReleaseSigning) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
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
