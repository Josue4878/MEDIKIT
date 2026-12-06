param([switch]$InstalacionIndependiente)

$ErrorActionPreference = 'Stop'
$base = Split-Path -Parent $MyInvocation.MyCommand.Path
$previousStandalone = $env:ORG_GRADLE_PROJECT_medikitStandalone
Push-Location $base
try {
  if (-not (Test-Path 'android\app\build.gradle.kts')) {
    throw 'Primero ejecuta INICIAR_MEDIKIT.ps1 para generar Android.'
  }
  & powershell -NoProfile -ExecutionPolicy Bypass -File .\CONFIGURAR_ANDROID_NOTIFICACIONES.ps1
  if ($LASTEXITCODE -ne 0) { throw 'La configuracion de Android fallo.' }
  & flutter pub get
  if ($LASTEXITCODE -ne 0) { throw 'flutter pub get fallo.' }
  & flutter analyze --no-fatal-infos lib test
  if ($LASTEXITCODE -ne 0) { throw 'flutter analyze fallo.' }
  & flutter test
  if ($LASTEXITCODE -ne 0) { throw 'flutter test fallo.' }
  if ($InstalacionIndependiente) {
    $env:ORG_GRADLE_PROJECT_medikitStandalone = 'true'
  }
  & flutter build apk --release
  if ($LASTEXITCODE -ne 0) { throw 'flutter build apk --release fallo.' }
  Write-Host 'APK: build\app\outputs\flutter-apk\app-release.apk' -ForegroundColor Green
  Write-Warning 'Este APK puede usar la firma DEBUG de Flutter; es solo para pruebas, NO Google Play.'
} finally {
  $env:ORG_GRADLE_PROJECT_medikitStandalone = $previousStandalone
  Pop-Location
}
