$ErrorActionPreference = "Stop"

$root = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot ".."))
$healthUrl = "http://127.0.0.1:5500/health"
$existingResponse = $null
try {
    $existingResponse = Invoke-WebRequest -UseBasicParsing -Uri $healthUrl -TimeoutSec 2
} catch [System.Net.WebException] {
    if ($_.Exception.Response) {
        throw "El puerto 5500 ya está ocupado por un servidor que no responde al health check de Red de Vida."
    }
    if ($_.Exception.Status -ne [System.Net.WebExceptionStatus]::ConnectFailure -and
        $_.Exception.Status -ne [System.Net.WebExceptionStatus]::Timeout) {
        throw
    }
}

if ($existingResponse) {
    if ($existingResponse.StatusCode -ne 200 -or
        $existingResponse.Content -notmatch "Red de Vida Flask \+ MySQL listo \(cuentas separadas\)") {
        throw "Hay un servidor anterior en el puerto 5500. Pulsa Ctrl+C en la terminal anterior y luego F5."
    }
    Write-Output " * Running on http://127.0.0.1:5500"
    exit 0
}

$venvPython = Join-Path $root ".venv\Scripts\python.exe"
if (Test-Path -LiteralPath $venvPython -PathType Leaf) {
    $pythonPath = $venvPython
} else {
    $pythonPath = (Get-Command python -ErrorAction Stop).Source
}
Push-Location $root
try {
    & $pythonPath "app_flask\app.py"
    if ($LASTEXITCODE -ne 0) {
        throw "El servidor Flask terminó con un error."
    }
} finally {
    Pop-Location
}
