param([string]$Dispositivo = '12630404B4001526')
$ErrorActionPreference = 'Stop'
$base = Split-Path -Parent $MyInvocation.MyCommand.Path
Push-Location $base
try {
  Write-Host '====================================' -ForegroundColor Cyan
  Write-Host ' MEDIKIT v7 - Notificaciones Android' -ForegroundColor Cyan
  Write-Host '====================================' -ForegroundColor Cyan
  if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
    throw 'No se encuentra Flutter en PATH.'
  }
  foreach ($required in @('lib\main.dart','lib\services\scan_batch.dart', 'lib\services\ocr_service.dart', 'lib\services\spanish_validation.dart',
      'assets\models\medikit_ner.tflite', 'assets\models\medikit_fecha_detector.tflite',
      'assets\catalog\catalog_index.json.gz')) {
    if (-not (Test-Path -LiteralPath (Join-Path $base $required))) {
      throw "Falta el archivo $required"
    }
  }
  $main = Get-Content -Raw -LiteralPath 'lib\main.dart'
  if (-not $main.Contains('class MediKitApp') -or
      -not $main.Contains('class ScanTab') -or
      -not $main.Contains('_analyzePhotos')) {
    throw 'Falta el codigo multifoto de MEDIKIT: no se generara la demo.'
  }
  if (-not (Test-Path 'android\app\build.gradle.kts')) {
    Write-Host '[1/5] Generando Android FUERA del proyecto...' -ForegroundColor Yellow
    $temp = Join-Path $env:TEMP ('MEDIKIT_ANDROID_' + [guid]::NewGuid().ToString('N'))
    & flutter create --platforms=android --project-name medikit $temp
    if ($LASTEXITCODE -ne 0) { throw 'Flutter no pudo crear el proyecto Android temporal.' }
    if (Test-Path 'android') { throw 'La carpeta android existe pero esta incompleta. Haz respaldo y renombrala.' }
    Move-Item -LiteralPath (Join-Path $temp 'android') -Destination (Join-Path $base 'android')
    try { Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction Stop }
    catch { Write-Host 'Carpeta temporal en uso; no afecta la compilacion.' -ForegroundColor Yellow }
  } else {
    Write-Host '[1/5] Reutilizando Android existente.' -ForegroundColor Green
  }

  Write-Host '[2/5] Configurando Android y JVM 17...' -ForegroundColor Cyan
  $gradleFile = Join-Path $base 'android\app\build.gradle.kts'
  $gradle = [System.IO.File]::ReadAllText($gradleFile)
  $gradle = $gradle.Replace('minSdk = flutter.minSdkVersion', 'minSdk = 26')
  [System.IO.File]::WriteAllText($gradleFile, $gradle, (New-Object System.Text.UTF8Encoding($false)))

  $rootGradle = Join-Path $base 'android\build.gradle.kts'
  $root = [System.IO.File]::ReadAllText($rootGradle)
  $marker = '// MEDIKIT_TFLITE_JVM17_FIX'
  if (-not $root.Contains($marker)) {
    $patch = @'

// MEDIKIT_TFLITE_JVM17_FIX
// Java y Kotlin del plugin TFLite deben usar el mismo destino JVM.
gradle.projectsEvaluated {
    rootProject.subprojects
        .filter { it.name == "tflite_flutter" }
        .forEach { plugin ->
            plugin.tasks
                .withType(org.gradle.api.tasks.compile.JavaCompile::class.java)
                .configureEach {
                    sourceCompatibility = "17"
                    targetCompatibility = "17"
                }
        }
}
'@
    [System.IO.File]::WriteAllText($rootGradle,
      $root.TrimEnd() + [Environment]::NewLine + $patch + [Environment]::NewLine,
      (New-Object System.Text.UTF8Encoding($false)))
  }
  $manifestFile = Join-Path $base 'android\app\src\main\AndroidManifest.xml'
  $manifest = [System.IO.File]::ReadAllText($manifestFile)
  $manifest = [regex]::Replace($manifest, 'android:label="[^"]*"', 'android:label="MEDIKIT"')
  # El usuario pidio comenzar sin restaurar datos antiguos tras reinstalar.
  if (-not $manifest.Contains('android:allowBackup=')) {
    $manifest = $manifest.Replace('<application', '<application android:allowBackup="false"')
  }
  if (-not $manifest.Contains('android.permission.CAMERA')) {
    $manifest = $manifest.Replace('<application',
      '<uses-permission android:name="android.permission.CAMERA"/>' + [Environment]::NewLine + '    <application')
  }
  [System.IO.File]::WriteAllText($manifestFile, $manifest,
    (New-Object System.Text.UTF8Encoding($false)))
  foreach ($dpi in @('mdpi', 'hdpi', 'xhdpi', 'xxhdpi', 'xxxhdpi')) {
    $src = Join-Path $base "assets\branding\mipmap-$dpi\ic_launcher.png"
    $dst = Join-Path $base "android\app\src\main\res\mipmap-$dpi\ic_launcher.png"
    if ((Test-Path $src) -and (Test-Path (Split-Path $dst -Parent))) {
      Copy-Item -LiteralPath $src -Destination $dst -Force
    }
  }
  # Agregar permisos, receptores de reinicio, desugaring y reglas de release.
  & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $base 'CONFIGURAR_ANDROID_NOTIFICACIONES.ps1')
  if ($LASTEXITCODE -ne 0) { throw 'No se pudo configurar las notificaciones de Android.' }
  & flutter pub get
  if ($LASTEXITCODE -ne 0) { throw 'flutter pub get fallo.' }

  Write-Host '[3/5] Analisis estatico...' -ForegroundColor Cyan
  & flutter analyze lib test
  if ($LASTEXITCODE -ne 0) { throw 'flutter analyze fallo. Revisa los errores anteriores.' }
  Write-Host '[4/5] Pruebas unitarias...' -ForegroundColor Cyan
  & flutter test
  if ($LASTEXITCODE -ne 0) { throw 'flutter test fallo.' }
  Write-Host '[5/5] Instalando MEDIKIT en el celular...' -ForegroundColor Cyan
  & flutter run -d $Dispositivo
  if ($LASTEXITCODE -ne 0) { throw 'La compilacion Android fallo; revisa el error de Gradle.' }
} finally { Pop-Location }
