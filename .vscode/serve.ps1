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
        throw "El puerto 5500 ya está ocupado por un servidor que no ofrece la base SQLite. Detén ese servidor y vuelve a iniciar F5."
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
[SqliteNative]::Execute($databasePath, $schema)

$listener = [System.Net.HttpListener]::new()
$listener.Prefixes.Add("http://localhost:5500/")
$listener.Start()
Write-Output "Red de Vida SQLite listo en http://localhost:5500/"

$contentTypes = @{
    ".css"  = "text/css; charset=utf-8"
    ".html" = "text/html; charset=utf-8"
    ".mp3"  = "audio/mpeg"
    ".png"  = "image/png"
    ".svg"  = "image/svg+xml"
    ".wav"  = "audio/wav"
}

function Send-Bytes {
    param(
        [System.Net.HttpListenerResponse]$Response,
        [int]$StatusCode,
        [string]$ContentType,
        [byte[]]$Bytes
    )

    $Response.StatusCode = $StatusCode
    $Response.ContentType = $ContentType
    $Response.ContentLength64 = $Bytes.Length
    $Response.OutputStream.Write($Bytes, 0, $Bytes.Length)
    $Response.Close()
}

function Send-Text {
    param(
        [System.Net.HttpListenerResponse]$Response,
        [int]$StatusCode,
        [string]$ContentType,
        [string]$Text
    )

    Send-Bytes $Response $StatusCode $ContentType ([System.Text.Encoding]::UTF8.GetBytes($Text))
}

function Get-ProfilePage {
    param(
        [string]$DatabasePath,
        [string]$Root
    )

    $culture = [System.Globalization.CultureInfo]::InvariantCulture
    $today = (Get-Date).Date
    $daysSinceMonday = (([int]$today.DayOfWeek + 6) % 7)
    $monday = $today.AddDays(-$daysSinceMonday)
    $nextMonday = $monday.AddDays(7)
    $start = $monday.ToString("yyyy-MM-dd", $culture)
    $end = $nextMonday.ToString("yyyy-MM-dd", $culture)
    $sql = "SELECT day, mood FROM checkins WHERE day >= '$start' AND day < '$end';"
    $rows = [SqliteNative]::Query($DatabasePath, $sql)
    $entries = @{}
    foreach ($row in $rows) {
        $entries[$row[0]] = $row[1]
    }

    $days = @("Domingo", "Lunes", "Martes", "Mi&eacute;rcoles", "Jueves", "Viernes", "Sabado")
    $moods = @{
        "agotado" = @{ Emoji = "&#128557;"; Label = "Hecho/a pelota" }
        "bajon"   = @{ Emoji = "&#128532;"; Label = "Medio bajon" }
        "neutral" = @{ Emoji = "&#128528;"; Label = "Ni fu ni fa" }
        "bien"    = @{ Emoji = "&#128578;"; Label = "Todo bien" }
        "feliz"   = @{ Emoji = "&#128516;"; Label = "De diez" }
    }
    $cards = New-Object System.Collections.Generic.List[string]

    for ($index = 0; $index -lt 7; $index++) {
        $date = $monday.AddDays($index)
        $dayKey = $date.ToString("yyyy-MM-dd", $culture)
        $dayName = $days[[int]$date.DayOfWeek]
        if ($entries.ContainsKey($dayKey)) {
            $mood = $moods[$entries[$dayKey]]
            if (-not $mood) {
                throw "La base contiene un estado de animo desconocido."
            }
            $emoji = $mood.Emoji
            $status = $mood.Label
        } else {
            $emoji = "&#183;"
            $status = "Sin registro"
        }

        $cards.Add("<article class=`"tarjeta-dia`"><h2 class=`"tarjeta-dia__dia`">$dayName</h2><span class=`"tarjeta-dia__emoji`" aria-hidden=`"true`">$emoji</span><p class=`"tarjeta-dia__estado`">$status</p></article>")
    }

    $profilePath = Join-Path $Root "perfil-usuario.html"
    $html = [System.IO.File]::ReadAllText($profilePath)
    $marker = "<!-- CHECKIN_HISTORY -->"
    if (-not $html.Contains($marker)) {
        throw "No se encontro el marcador de registros en perfil-usuario.html."
    }
    return $html.Replace($marker, [string]::Join([Environment]::NewLine, $cards))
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
            Send-Text $response 405 "text/plain; charset=utf-8" "Metodo no permitido."
            continue
        }

        [SqliteNative]::Query($databasePath, "SELECT 1;") | Out-Null
        Send-Text $response 200 "text/plain; charset=utf-8" "Red de Vida SQLite listo"
        continue
    }

    if ($relativePath -eq "checkin") {
        if ($context.Request.HttpMethod -ne "POST") {
            Send-Text $response 405 "text/plain; charset=utf-8" "Metodo no permitido."
            continue
        }
        if ($context.Request.ContentLength64 -gt 4096) {
            Send-Text $response 413 "text/plain; charset=utf-8" "Formulario demasiado grande."
            continue
        }
        if ($context.Request.ContentType -notmatch "^application/x-www-form-urlencoded(?:\s*;|$)") {
            Send-Text $response 415 "text/plain; charset=utf-8" "Formato de formulario no permitido."
            continue
        }

        $reader = [System.IO.StreamReader]::new($context.Request.InputStream, $context.Request.ContentEncoding)
        try {
            $formBody = $reader.ReadToEnd()
        } finally {
            $reader.Dispose()
        }

        $form = @{}
        $duplicateField = $false
        foreach ($pair in $formBody.Split([char]"&")) {
            $separator = $pair.IndexOf("=")
            if ($separator -lt 0) {
                continue
            }
            $name = [System.Uri]::UnescapeDataString($pair.Substring(0, $separator).Replace("+", " "))
            $value = [System.Uri]::UnescapeDataString($pair.Substring($separator + 1).Replace("+", " "))
            if ($form.ContainsKey($name)) {
                $duplicateField = $true
                break
            }
            $form[$name] = $value
        }
        if ($duplicateField) {
            Send-Text $response 400 "text/plain; charset=utf-8" "El formulario contiene campos duplicados."
            continue
        }

        $allowedMoods = @("agotado", "bajon", "neutral", "bien", "feliz")
        if (-not $form.ContainsKey("animo") -or $allowedMoods -notcontains $form["animo"]) {
            Send-Text $response 400 "text/plain; charset=utf-8" "Elige un estado de animo valido."
            continue
        }

        $today = (Get-Date).ToString("yyyy-MM-dd", [System.Globalization.CultureInfo]::InvariantCulture)
        $updatedAt = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ssK", [System.Globalization.CultureInfo]::InvariantCulture)
        $moodValue = $form["animo"]
        $sql = "INSERT OR REPLACE INTO checkins(day, mood, updated_at) VALUES ('$today', '$moodValue', '$updatedAt');"
        try {
            [SqliteNative]::Execute($databasePath, $sql)
        } catch [System.InvalidOperationException] {
            [Console]::Error.WriteLine("No se pudo guardar el check-in: $($_.Exception.Message)")
            Send-Text $response 500 "text/plain; charset=utf-8" "No se pudo guardar el check-in."
            continue
        }

        $response.StatusCode = 303
        $response.RedirectLocation = "/perfil-usuario.html"
        $response.Close()
        continue
    }

    if ($relativePath -eq "perfil-usuario.html") {
        if ($context.Request.HttpMethod -ne "GET") {
            Send-Text $response 405 "text/plain; charset=utf-8" "Metodo no permitido."
            continue
        }

        try {
            $profile = Get-ProfilePage $databasePath $root
            Send-Text $response 200 "text/html; charset=utf-8" $profile
        } catch [System.InvalidOperationException] {
            [Console]::Error.WriteLine("No se pudo cargar el perfil desde SQLite: $($_.Exception.Message)")
            Send-Text $response 500 "text/plain; charset=utf-8" "No se pudo cargar el perfil."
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
        if ($relativePath -match "(^|[\\/])data([\\/]|$)" -or $relativePath -match "(^|[\\/])\.(git|vscode)([\\/]|$)") {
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
