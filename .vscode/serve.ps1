$ErrorActionPreference = "Stop"

$root = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot ".."))
$rootPrefix = $root.TrimEnd("\") + "\"
$probe = [System.Net.HttpWebRequest]::Create("http://localhost:5500/health")
$probe.Timeout = 2000
$probe.Proxy = $null
$existingResponse = $null
try {
    $existingResponse = $probe.GetResponse()
} catch [System.Net.WebException] {
    if ($_.Exception.Status -eq [System.Net.WebExceptionStatus]::ProtocolError) {
        throw "El puerto 5500 ya está ocupado por un servidor que no ofrece la base de datos."
    }
    if ($_.Exception.Status -ne [System.Net.WebExceptionStatus]::ConnectFailure -and
        $_.Exception.Status -ne [System.Net.WebExceptionStatus]::Timeout) {
        throw
    }
}

if ($existingResponse) {
    try {
        $reader = [System.IO.StreamReader]::new($existingResponse.GetResponseStream())
        $existingPage = $reader.ReadToEnd()
    } finally {
        $reader.Dispose()
        $existingResponse.Close()
    }

    if ($existingPage -notmatch "Red de Vida SQLite listo") {
        throw "El puerto 5500 ya está ocupado por un servidor que no ofrece la base de datos."
    }

    Write-Output "Red de Vida SQLite listo en http://localhost:5500/"
    exit 0
}

if (-not ("SqliteNative" -as [type])) {
    Add-Type -Path (Join-Path $root "database\SqliteNative.cs")
}

$databaseDirectory = Join-Path $root "data"
New-Item -ItemType Directory -Force -Path $databaseDirectory | Out-Null
$databasePath = Join-Path $databaseDirectory "red-de-vida.db"
$schema = [System.IO.File]::ReadAllText((Join-Path $root "database\schema.sql"))
$existingCheckins = [SqliteNative]::Query($databasePath, "SELECT sql FROM sqlite_master WHERE type = 'table' AND name = 'checkins';")
if ($existingCheckins.Count -gt 0 -and $existingCheckins[0][0] -notmatch "'ansioso'") {
    [SqliteNative]::Execute($databasePath, "ALTER TABLE checkins RENAME TO checkins_legacy;")
    [SqliteNative]::Execute($databasePath, $schema)
    [SqliteNative]::Execute($databasePath, @"
INSERT OR IGNORE INTO checkins(day, mood, updated_at)
SELECT day, CASE mood WHEN 'triste' THEN 'bajon' ELSE mood END, updated_at
FROM checkins_legacy;
DROP TABLE checkins_legacy;
"@)
} else {
    [SqliteNative]::Execute($databasePath, $schema)
}

$listener = [System.Net.HttpListener]::new()
$listener.Prefixes.Add("http://localhost:5500/")
$listener.Start()
Write-Output "Red de Vida SQLite listo en http://localhost:5500/"

$contentTypes = @{
    ".css"  = "text/css; charset=utf-8"
    ".html" = "text/html; charset=utf-8"
    ".js"   = "application/javascript; charset=utf-8"
    ".mp3"  = "audio/mpeg"
    ".png"  = "image/png"
    ".svg"  = "image/svg+xml"
    ".wav"  = "audio/wav"
}

function Send-Text {
    param(
        [System.Net.HttpListenerResponse]$Response,
        [int]$StatusCode,
        [string]$ContentType,
        [string]$Text
    )

    $bytes = [System.Text.Encoding]::UTF8.GetBytes($Text)
    $Response.StatusCode = $StatusCode
    $Response.ContentType = $ContentType
    $Response.ContentLength64 = $bytes.Length
    $Response.OutputStream.Write($bytes, 0, $bytes.Length)
    $Response.Close()
}

function Send-Json {
    param(
        [System.Net.HttpListenerResponse]$Response,
        [int]$StatusCode,
        [object]$Value
    )

    Send-Text $Response $StatusCode "application/json; charset=utf-8" (ConvertTo-Json -InputObject $Value -Depth 6 -Compress)
}

function Read-JsonBody {
    param([System.Net.HttpListenerRequest]$Request)

    if ($Request.ContentLength64 -gt 16384) {
        throw [System.ArgumentException]::new("El formulario es demasiado grande.")
    }
    if ($Request.ContentType -notmatch "^application/json(?:\s*;|$)") {
        throw [System.ArgumentException]::new("El formato del formulario no es válido.")
    }

    $reader = [System.IO.StreamReader]::new($Request.InputStream, [System.Text.Encoding]::UTF8)
    try {
        $body = $reader.ReadToEnd()
    } finally {
        $reader.Dispose()
    }
    try {
        return ConvertFrom-Json -InputObject $body -ErrorAction Stop
    } catch {
        throw [System.ArgumentException]::new("El contenido JSON no es válido.")
    }
}

function Get-StringField {
    param(
        [object]$Object,
        [string]$Name,
        [int]$MaximumLength
    )

    $property = $Object.PSObject.Properties[$Name]
    if (-not $property -or $property.Value -isnot [string]) {
        throw [System.ArgumentException]::new("El campo '$Name' no es válido.")
    }
    $value = $property.Value.Trim()
    if ($value.Length -gt $MaximumLength) {
        throw [System.ArgumentException]::new("El campo '$Name' supera el largo permitido.")
    }
    return $value
}

function Escape-SqlValue {
    param([string]$Value)
    return $Value.Replace("'", "''")
}

function Normalize-Mood {
    param([string]$Mood)
    if ($Mood -eq "triste") {
        $Mood = "bajon"
    }
    $allowed = @("agotado", "bajon", "neutral", "bien", "feliz", "ansioso")
    if ($allowed -notcontains $Mood) {
        throw [System.ArgumentException]::new("El estado de ánimo no es válido.")
    }
    return $Mood
}

function Get-ApplicationState {
    param([string]$DatabasePath)

    $profile = @{ avatar = ""; name = ""; description = "" }
    $profileRows = [SqliteNative]::Query($DatabasePath, "SELECT avatar, name, description FROM profile WHERE id = 1;")
    if ($profileRows.Count -gt 0) {
        $profile.avatar = $profileRows[0][0]
        $profile.name = $profileRows[0][1]
        $profile.description = $profileRows[0][2]
    }

    $checkins = @{}
    foreach ($row in [SqliteNative]::Query($DatabasePath, "SELECT day, mood FROM checkins;")) {
        $checkins[$row[0]] = $row[1]
    }

    $meditation = @{}
    foreach ($row in [SqliteNative]::Query($DatabasePath, "SELECT step_id, completed FROM meditation_steps;")) {
        $meditation[$row[0]] = ($row[1] -eq "1")
    }

    return @{ profile = $profile; checkins = $checkins; meditation = $meditation }
}

function Save-Profile {
    param(
        [string]$DatabasePath,
        [object]$Profile,
        [bool]$OnlyIfMissing = $false
    )

    $avatar = Escape-SqlValue (Get-StringField $Profile "avatar" 4)
    $name = Escape-SqlValue (Get-StringField $Profile "name" 60)
    $description = Escape-SqlValue (Get-StringField $Profile "description" 180)
    $updatedAt = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ssK", [System.Globalization.CultureInfo]::InvariantCulture)
    if ($OnlyIfMissing -and ([SqliteNative]::Query($DatabasePath, "SELECT 1 FROM profile WHERE id = 1;").Count -gt 0)) {
        return
    }
    $sql = "INSERT OR REPLACE INTO profile(id, avatar, name, description, updated_at) VALUES (1, '$avatar', '$name', '$description', '$updatedAt');"
    [SqliteNative]::Execute($DatabasePath, $sql)
}

function Save-Checkin {
    param(
        [string]$DatabasePath,
        [string]$Day,
        [string]$Mood,
        [bool]$OnlyIfMissing = $false
    )

    $parsedDay = [datetime]::MinValue
    $validDay = [datetime]::TryParseExact(
        $Day,
        "yyyy-MM-dd",
        [System.Globalization.CultureInfo]::InvariantCulture,
        [System.Globalization.DateTimeStyles]::None,
        [ref]$parsedDay
    )
    if (-not $validDay) {
        throw [System.ArgumentException]::new("La fecha no es válida.")
    }

    $Mood = Normalize-Mood $Mood
    $updatedAt = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ssK", [System.Globalization.CultureInfo]::InvariantCulture)
    $replace = if ($OnlyIfMissing) { "INSERT OR IGNORE" } else { "INSERT OR REPLACE" }
    $sql = "$replace INTO checkins(day, mood, updated_at) VALUES ('$Day', '$Mood', '$updatedAt');"
    [SqliteNative]::Execute($DatabasePath, $sql)
}

while ($listener.IsListening) {
    $context = $listener.GetContext()
    $response = $context.Response
    $relativePath = [System.Uri]::UnescapeDataString($context.Request.Url.AbsolutePath.TrimStart("/"))
    if ([string]::IsNullOrWhiteSpace($relativePath)) {
        $relativePath = "index.html"
    }

    if ($relativePath -eq "health") {
        if ($context.Request.HttpMethod -ne "GET") {
            Send-Text $response 405 "text/plain; charset=utf-8" "Método no permitido."
            continue
        }
        [SqliteNative]::Query($databasePath, "SELECT 1;") | Out-Null
        Send-Text $response 200 "text/plain; charset=utf-8" "Red de Vida SQLite listo"
        continue
    }

    if ($relativePath -like "api/*") {
        try {
            if ($relativePath -eq "api/state" -and $context.Request.HttpMethod -eq "GET") {
                Send-Json $response 200 (Get-ApplicationState $databasePath)
                continue
            }
            if ($relativePath -eq "api/profile" -and $context.Request.HttpMethod -eq "POST") {
                $payload = Read-JsonBody $context.Request
                Save-Profile $databasePath $payload.profile
                Send-Json $response 200 @{ ok = $true }
                continue
            }
            if ($relativePath -eq "api/checkin" -and $context.Request.HttpMethod -eq "POST") {
                $payload = Read-JsonBody $context.Request
                $day = Get-StringField $payload "day" 10
                $mood = Get-StringField $payload "mood" 20
                Save-Checkin $databasePath $day $mood
                Send-Json $response 200 @{ ok = $true }
                continue
            }
            if ($relativePath -eq "api/meditation" -and $context.Request.HttpMethod -eq "POST") {
                $payload = Read-JsonBody $context.Request
                $stepId = Get-StringField $payload "stepId" 2
                if (@("o1", "o2", "o3") -notcontains $stepId -or $payload.completed -isnot [bool]) {
                    throw [System.ArgumentException]::new("La opción de meditación no es válida.")
                }
                $updatedAt = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ssK", [System.Globalization.CultureInfo]::InvariantCulture)
                $completed = if ($payload.completed) { 1 } else { 0 }
                $sql = "INSERT OR REPLACE INTO meditation_steps(step_id, completed, updated_at) VALUES ('$stepId', $completed, '$updatedAt');"
                [SqliteNative]::Execute($databasePath, $sql)
                Send-Json $response 200 @{ ok = $true }
                continue
            }
            if ($relativePath -eq "api/import-legacy" -and $context.Request.HttpMethod -eq "POST") {
                $payload = Read-JsonBody $context.Request
                if ($payload.profile) {
                    Save-Profile $databasePath $payload.profile -OnlyIfMissing $true
                }
                if ($payload.checkins) {
                    foreach ($property in $payload.checkins.PSObject.Properties) {
                        Save-Checkin $databasePath $property.Name ([string]$property.Value) -OnlyIfMissing $true
                    }
                }
                Send-Json $response 200 @{ ok = $true }
                continue
            }

            Send-Json $response 404 @{ error = "No se encontró la ruta solicitada." }
        } catch [System.ArgumentException] {
            Send-Json $response 400 @{ error = $_.Exception.Message }
        } catch {
            [Console]::Error.WriteLine("Error de base de datos en ${relativePath}: $($_.Exception.Message)")
            Send-Json $response 500 @{ error = "No se pudieron guardar o cargar los datos." }
        }
        continue
    }

    if ($relativePath -eq "preview") {
        $trackId = $context.Request.QueryString["id"]
        $allowedTrackIds = @("1557745322", "2238153377", "2813262722", "3886148671")
        if ($allowedTrackIds -notcontains $trackId) {
            $response.StatusCode = 404
            $response.Close()
            continue
        }

        $client = [System.Net.WebClient]::new()
        try {
            $track = ConvertFrom-Json -InputObject $client.DownloadString("https://api.deezer.com/track/$trackId")
            if ([string]::IsNullOrWhiteSpace($track.preview)) {
                [Console]::Error.WriteLine("Deezer no devolvió una vista previa para la pista $trackId.")
                $response.StatusCode = 502
                $response.Close()
                continue
            }
            $bytes = $client.DownloadData($track.preview)
        } catch [System.Net.WebException] {
            [Console]::Error.WriteLine("No se pudo obtener la vista previa de Deezer: $($_.Exception.Message)")
            $response.StatusCode = 502
            $response.Close()
            continue
        } finally {
            $client.Dispose()
        }

        $contentType = "audio/mpeg"
        $response.Headers.Add("Cache-Control", "no-store")
    } else {
        if ($relativePath -match "(^|[\\/])data([\\/]|$)" -or
            $relativePath -match "(^|[\\/])\.(git|vscode)([\\/]|$)") {
            $response.StatusCode = 404
            $response.Close()
            continue
        }

        $filePath = [System.IO.Path]::GetFullPath((Join-Path $root $relativePath.Replace("/", "\")))
        if (-not $filePath.StartsWith($rootPrefix, [System.StringComparison]::OrdinalIgnoreCase) -or
            -not (Test-Path -LiteralPath $filePath -PathType Leaf)) {
            $response.StatusCode = 404
            $response.Close()
            continue
        }

        $bytes = [System.IO.File]::ReadAllBytes($filePath)
        $extension = [System.IO.Path]::GetExtension($filePath).ToLowerInvariant()
        $contentType = $contentTypes[$extension]
        if (-not $contentType) {
            $contentType = "application/octet-stream"
        }
    }

    $start = 0
    $end = $bytes.Length - 1
    $range = $context.Request.Headers["Range"]
    if ($range) {
        $match = [System.Text.RegularExpressions.Regex]::Match($range, "^bytes=(\d*)-(\d*)$")
        if (-not $match.Success -or $bytes.Length -eq 0) {
            $response.StatusCode = 416
            $response.Close()
            continue
        }

        if ($match.Groups[1].Value) {
            $start = [long]$match.Groups[1].Value
        }
        if ($match.Groups[2].Value) {
            $end = [long]$match.Groups[2].Value
        } elseif (-not $match.Groups[1].Value) {
            $response.StatusCode = 416
            $response.Close()
            continue
        }

        if (-not $match.Groups[1].Value) {
            $suffixLength = [long]$match.Groups[2].Value
            $start = [Math]::Max(0, $bytes.Length - $suffixLength)
        }
        $end = [Math]::Min($end, $bytes.Length - 1)
        if ($start -gt $end -or $start -ge $bytes.Length) {
            $response.StatusCode = 416
            $response.Close()
            continue
        }

        $response.StatusCode = 206
        $response.Headers.Add("Content-Range", "bytes $start-$end/$($bytes.Length)")
    }

    $response.ContentType = $contentType
    $response.Headers.Add("Accept-Ranges", "bytes")
    $response.ContentLength64 = $end - $start + 1
    try {
        if ($context.Request.HttpMethod -ne "HEAD") {
            $response.OutputStream.Write($bytes, [int]$start, [int]($end - $start + 1))
        }
    } catch [System.Net.HttpListenerException] {
        [Console]::Error.WriteLine("El navegador cerró la conexión de la vista previa.")
    } finally {
        $response.Close()
    }
}

$listener.Stop()
Write-Output "Servidor detenido"
