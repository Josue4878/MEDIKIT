param(
  [Parameter(Mandatory=$true)][string]$ZipPath,
  [ValidateSet('todos','ner','fechas')][string]$Modo = 'todos'
)
$ErrorActionPreference = 'Stop'
$base = Split-Path -Parent $MyInvocation.MyCommand.Path
$zip = (Resolve-Path -LiteralPath $ZipPath).Path
$temp = Join-Path $env:TEMP ('MEDIKIT_MODELO_' + [guid]::NewGuid().ToString('N'))
$nerFiles = @('medikit_ner.tflite','vocab_chars.json','etiquetas_bio.json','ner_config.json')
$dateFiles = @('medikit_fecha_detector.tflite','detector_fechas_config.json')
$needed = @()
if ($Modo -eq 'todos' -or $Modo -eq 'ner') { $needed += $nerFiles }
if ($Modo -eq 'todos' -or $Modo -eq 'fechas') { $needed += $dateFiles }
try {
  Expand-Archive -LiteralPath $zip -DestinationPath $temp -Force
  $staged = @{}
  foreach ($name in $needed) {
    $f = Get-ChildItem -LiteralPath $temp -Recurse -File -Filter $name | Select-Object -First 1
    if ($null -eq $f) { throw "Falta en el ZIP: $name" }
    $staged[$name] = $f.FullName
  }
  if ($Modo -eq 'todos' -or $Modo -eq 'ner') {
    $oldConfig = Get-Content -Raw (Join-Path $base 'assets\models\ner_config.json') | ConvertFrom-Json
    $newConfig = Get-Content -Raw $staged['ner_config.json'] | ConvertFrom-Json
    if ($oldConfig.input -ne $newConfig.input -or $oldConfig.output -ne $newConfig.output -or
        $oldConfig.max_chars -ne $newConfig.max_chars -or
        (($oldConfig.fields -join '|') -ne ($newConfig.fields -join '|'))) {
      throw 'Modelo NER incompatible. No se reemplazo nada. Adapta ai_service.dart.'
    }
    $newLabels = @(Get-Content -Raw $staged['etiquetas_bio.json'] | ConvertFrom-Json)
    if ($newLabels.Count -ne 13 -or -not ($newLabels -contains 'O')) {
      throw 'Se requieren 13 etiquetas BIO incluyendo O.'
    }
    $null = Get-Content -Raw $staged['vocab_chars.json'] | ConvertFrom-Json
  }
  if ($Modo -eq 'todos' -or $Modo -eq 'fechas') {
    $oldDate = Get-Content -Raw (Join-Path $base 'assets\models\detector_fechas_config.json') | ConvertFrom-Json
    $newDate = Get-Content -Raw $staged['detector_fechas_config.json'] | ConvertFrom-Json
    if ($oldDate.size -ne $newDate.size -or $oldDate.mask_size -ne $newDate.mask_size -or
        (($oldDate.classes -join '|') -ne ($newDate.classes -join '|'))) {
      throw 'Detector visual incompatible. No se reemplazo nada. Adapta ai_service.dart.'
    }
  }
  $backup = Join-Path (Split-Path $base -Parent) ('MEDIKIT_MODELOS_RESPALDO_' + (Get-Date -Format 'yyyyMMdd_HHmmss'))
  New-Item -ItemType Directory -Path $backup -Force | Out-Null
  foreach ($name in $needed) {
    $existing = Join-Path $base "assets\models\$name"
    if (Test-Path -LiteralPath $existing) {
      Copy-Item -LiteralPath $existing -Destination $backup -Force
    }
  }
  foreach ($name in $needed) {
    Copy-Item -LiteralPath $staged[$name] -Destination (Join-Path $base "assets\models\$name") -Force
  }
  Write-Host "Modelos actualizados ($Modo). Respaldo: $backup" -ForegroundColor Green
  Write-Host 'Vuelve a compilar la aplicacion ejecutando INICIAR_MEDIKIT.ps1.'
} finally {
  if (Test-Path -LiteralPath $temp) {
    try { Remove-Item -LiteralPath $temp -Force -Recurse -ErrorAction Stop } catch {}
  }
}
