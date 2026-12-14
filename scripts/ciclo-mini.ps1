# ciclo-mini.ps1 - colector epay en un servidor propio (Mini IT13 o el servidor fisico), sin GitHub Actions.
# Lo corre una tarea programada cada 10 min. Una sola corrida a la vez (candado) y las tareas una tras otra,
# asi el freno de src/epay.js (1 llamada a la vez, >= 1 s entre llamadas) vale para todo el colector.
# Frecuencias: estatus cada vez; ventas cada 2 h; cierres cada 1 h y clientes cada 6 h (solo con token de API);
# fichas 1 vez al dia. Cambiarlas con las variables CICLO_*_MIN del .env.
# Mantener este archivo en ASCII (PowerShell 5.1 lee UTF-8 sin BOM como ANSI).
$ErrorActionPreference = 'Continue'
$dir    = Split-Path -Parent $PSScriptRoot
$estado = Join-Path $dir 'estado'
$log    = Join-Path $estado 'ciclo.log'
New-Item -ItemType Directory -Force $estado | Out-Null
function L($m) { Add-Content -Path $log -Value ("[{0}] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m) -Encoding UTF8 }

# Candado: si otra corrida sigue viva (menos de 60 min), salir sin hacer nada.
$candado = Join-Path $estado 'ciclo.lock'
if (Test-Path $candado) {
  if (((Get-Date) - (Get-Item $candado).LastWriteTime).TotalMinutes -lt 60) { L 'otra corrida en curso; salgo'; exit 0 }
  L 'candado viejo (>60 min); lo reemplazo'
}
Set-Content -Path $candado -Value $PID

try {
  $envFile = Join-Path $dir '.env'
  if (-not (Test-Path $envFile)) { L 'falta .env'; exit 1 }
  $cfg = @{}
  Get-Content $envFile | Where-Object { $_ -match '^\s*[A-Z_][A-Z0-9_]*\s*=' } | ForEach-Object {
    $k, $v = $_ -split '=', 2
    $cfg[$k.Trim()] = $v.Trim().Trim('"')
  }
  if (-not $cfg['DATABASE_URL']) { L 'DATABASE_URL vacio en .env; el colector queda en pausa'; exit 0 }

  $cada = @{
    estatus  = [int]($(if ($cfg['CICLO_ESTATUS_MIN'])  { $cfg['CICLO_ESTATUS_MIN'] }  else { 10 }))
    ventas   = [int]($(if ($cfg['CICLO_VENTAS_MIN'])   { $cfg['CICLO_VENTAS_MIN'] }   else { 120 }))
    cierres  = [int]($(if ($cfg['CICLO_CIERRES_MIN'])  { $cfg['CICLO_CIERRES_MIN'] }  else { 60 }))
    clientes = [int]($(if ($cfg['CICLO_CLIENTES_MIN']) { $cfg['CICLO_CLIENTES_MIN'] } else { 360 }))
    fichas   = [int]($(if ($cfg['CICLO_FICHAS_MIN'])   { $cfg['CICLO_FICHAS_MIN'] }   else { 1440 }))
  }
  $node = 'C:\Program Files\nodejs\node.exe'
  foreach ($t in 'estatus', 'ventas', 'cierres', 'clientes', 'fichas') {
    $marca = Join-Path $estado "ultima-$t.txt"
    if (Test-Path $marca) {
      $hace = ((Get-Date) - (Get-Item $marca).LastWriteTime).TotalMinutes
      if ($hace -lt ($cada[$t] - 2)) { continue }
    }
    $salida = & $node --env-file=$envFile (Join-Path $dir 'src\index.js') $t 2>&1 | Out-String
    $codigo = $LASTEXITCODE
    Set-Content -Path $marca -Value (Get-Date -Format o)
    L ("{0} exit {1}: {2}" -f $t, $codigo, ($salida -replace '\s+', ' ').Trim())
    # Si una tarea termino cortada (fallos seguidos), no seguir con las demas en esta vuelta.
    if ($salida -match '"cortada":true') { L 'corte por fallos: se suspende el resto de la vuelta'; break }
  }
  # El log no crece sin limite: se conservan las ultimas 5000 lineas.
  $lineas = Get-Content $log -Tail 5000
  Set-Content -Path $log -Value $lineas -Encoding UTF8
} finally {
  Remove-Item $candado -ErrorAction SilentlyContinue
}
