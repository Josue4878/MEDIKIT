# Configura componentes nativos de Android de forma idempotente.
# Ejecutar despues de crear android/, nunca ejecuta flutter create sobre lib/.
$ErrorActionPreference = 'Stop'
$base = Split-Path -Parent $MyInvocation.MyCommand.Path
$gradlePath = Join-Path $base 'android\app\build.gradle.kts'
$manifestPath = Join-Path $base 'android\app\src\main\AndroidManifest.xml'
if (-not (Test-Path -LiteralPath $gradlePath)) { throw 'Primero crea android con INICIAR_MEDIKIT.ps1.' }
if (-not (Test-Path -LiteralPath $manifestPath)) { throw 'Falta AndroidManifest.xml.' }

$gradle = [System.IO.File]::ReadAllText($gradlePath)
if (-not $gradle.Contains('isCoreLibraryDesugaringEnabled')) {
    $gradle = $gradle.Replace('compileOptions {', "compileOptions {`n        isCoreLibraryDesugaringEnabled = true")
}
if (-not $gradle.Contains('coreLibraryDesugaring(')) {
    $gradle += @'

// Required by flutter_local_notifications 19.5.0 (scheduled notifications).
dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    // Avoid known Android 12L+ desugaring/WindowManager crashes on some devices.
    implementation("androidx.window:window:1.0.0")
    implementation("androidx.window:window-java:1.0.0")
}
'@
}
# Google Play requires target API 36 for new apps since August 2026.
$gradle = $gradle.Replace('targetSdk = flutter.targetSdkVersion', 'targetSdk = 36')
$gradle = $gradle.Replace('compileSdk = flutter.compileSdkVersion', 'compileSdk = 36')
# Preserve the JVM target matching the existing TFLite plugin workaround.
$gradle = $gradle.Replace('sourceCompatibility = JavaVersion.VERSION_11', 'sourceCompatibility = JavaVersion.VERSION_17')
$gradle = $gradle.Replace('targetCompatibility = JavaVersion.VERSION_11', 'targetCompatibility = JavaVersion.VERSION_17')
if (-not $gradle.Contains('MEDIKIT_R8_RULES')) {
    # New Flutter projects use a debug key for release initially (TESTING ONLY).
    $insert = "release {`n            // MEDIKIT_R8_RULES`n            proguardFiles(getDefaultProguardFile(`"proguard-android-optimize.txt`"), `"proguard-rules.pro`")"
    if (-not $gradle.Contains('release {')) {
        throw 'No se encontro el bloque release de Gradle; revisa manualmente Android/app/build.gradle.kts.'
    }
    $gradle = $gradle.Replace('release {', $insert)
}
[System.IO.File]::WriteAllText($gradlePath, $gradle, (New-Object System.Text.UTF8Encoding($false)))

$manifest = [System.IO.File]::ReadAllText($manifestPath)
$permissions = @(
    'android.permission.CAMERA',
    'android.permission.POST_NOTIFICATIONS',
    'android.permission.RECEIVE_BOOT_COMPLETED'
)
foreach ($permission in $permissions) {
    if (-not $manifest.Contains('android:name="' + $permission + '"')) {
        $line = '    <uses-permission android:name="' + $permission + '"/>'
        $manifest = $manifest.Replace('<application', $line + "`n    <application")
    }
}
if (-not $manifest.Contains('android:allowBackup=')) {
    $manifest = $manifest.Replace('<application', '<application android:allowBackup="false"')
}
if (-not $manifest.Contains('com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver')) {
    $receivers = @'
        <!-- flutter_local_notifications; restore scheduled alerts after reboot/update. -->
        <receiver android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver"
                  android:exported="false" />
        <receiver android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver"
                  android:exported="false">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED" />
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED" />
                <action android:name="android.intent.action.QUICKBOOT_POWERON" />
                <action android:name="com.htc.intent.action.QUICKBOOT_POWERON" />
            </intent-filter>
        </receiver>
'@
    $manifest = $manifest.Replace('</application>', $receivers + "`n    </application>")
}
if (-not $manifest.Contains('com.dexterous.flutterlocalnotifications.ActionBroadcastReceiver')) {
    $actionReceiver = '        <receiver android:name="com.dexterous.flutterlocalnotifications.ActionBroadcastReceiver" android:exported="false" />'
    $manifest = $manifest.Replace('</application>', $actionReceiver + "`n    </application>")
}
[System.IO.File]::WriteAllText($manifestPath, $manifest, (New-Object System.Text.UTF8Encoding($false)))

$drawable = Join-Path $base 'android\app\src\main\res\drawable'
New-Item -ItemType Directory -Force -Path $drawable | Out-Null
@'
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="24dp" android:height="24dp"
    android:viewportWidth="24" android:viewportHeight="24">
    <path android:fillColor="#FFFFFFFF"
        android:pathData="M10,3 L14,3 L14,10 L21,10 L21,14 L14,14 L14,21 L10,21 L10,14 L3,14 L3,10 L10,10 Z" />
</vector>
'@ | Set-Content -LiteralPath (Join-Path $drawable 'ic_stat_medikit.xml') -Encoding UTF8

$raw = Join-Path $base 'android\app\src\main\res\raw'
New-Item -ItemType Directory -Force -Path $raw | Out-Null
@'
<resources xmlns:tools="http://schemas.android.com/tools"
    tools:keep="@drawable/ic_stat_medikit" />
'@ | Set-Content -LiteralPath (Join-Path $raw 'keep.xml') -Encoding UTF8

@'
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**
'@ | Set-Content -LiteralPath (Join-Path $base 'android\app\proguard-rules.pro') -Encoding ASCII

Write-Host 'Android: POST_NOTIFICATIONS + reboot receiver + icon + desugaring + R8 configurados.' -ForegroundColor Green
