param(
    [string]$BindAddress = "127.0.0.1",
    [int]$Port = 8765,
    [switch]$OpenBrowser
)

$ErrorActionPreference = "Stop"
$DataDirectory = Join-Path $PSScriptRoot "data"
$Utf8WithoutBom = New-Object System.Text.UTF8Encoding($false)
$HeaderEncoding = [System.Text.Encoding]::ASCII

if ($Port -lt 1 -or $Port -gt 65535) {
    throw "Port must be between 1 and 65535."
}

if (-not (Test-Path -LiteralPath $DataDirectory)) {
    New-Item -ItemType Directory -Path $DataDirectory | Out-Null
}

function Read-RequestContext {
    param([System.Net.Sockets.TcpClient]$Client)

    $stream = $Client.GetStream()
    $headerBuilder = New-Object System.Text.StringBuilder
    while (-not $headerBuilder.ToString().EndsWith("`r`n`r`n")) {
        $nextByte = $stream.ReadByte()
        if ($nextByte -lt 0) {
            return $null
        }
        $null = $headerBuilder.Append([char]$nextByte)
        if ($headerBuilder.Length -gt 16384) {
            throw "HTTP request headers exceed the 16 KB limit."
        }
    }

    $headerText = $headerBuilder.ToString().Substring(0, $headerBuilder.Length - 4)
    $headerLines = $headerText -split "`r`n"
    $requestLine = $headerLines[0] -split " ", 3
    if ($requestLine.Length -ne 3 -or $requestLine[2] -notmatch "^HTTP/1\.[01]$" -or $requestLine[1] -notmatch "^/") {
        throw "The HTTP request line is invalid."
    }

    $headers = @{}
    for ($index = 1; $index -lt $headerLines.Length; $index++) {
        $colon = $headerLines[$index].IndexOf(":")
        if ($colon -le 0) {
            throw "An HTTP request header is invalid."
        }
        $headers[$headerLines[$index].Substring(0, $colon).Trim()] = $headerLines[$index].Substring($colon + 1).Trim()
    }

    $contentLength = 0L
    if ($headers.ContainsKey("Content-Length")) {
        try {
            $contentLength = [long]$headers["Content-Length"]
        }
        catch {
            throw "The HTTP content length is invalid."
        }
        if ($contentLength -lt 0) {
            throw "The HTTP content length is invalid."
        }
    }

    $url = [System.Uri]::new("http://localhost$($requestLine[1])")
    $request = [pscustomobject]@{
        HttpMethod = $requestLine[0].ToUpperInvariant()
        Url = $url
        ContentLength64 = $contentLength
        ContentType = $headers["Content-Type"]
        TransferEncoding = $headers["Transfer-Encoding"]
    }
    return [pscustomobject]@{
        Client = $Client
        Stream = $stream
        Request = $request
        ResponseHeaders = @{}
        ResponseSent = $false
    }
}

function Get-QueryParameters {
    param([string]$Query)

    $values = @{}
    foreach ($part in ($Query.TrimStart("?") -split "&")) {
        if ([string]::IsNullOrEmpty($part)) {
            continue
        }
        $pair = $part -split "=", 2
        $name = [System.Uri]::UnescapeDataString($pair[0].Replace("+", " "))
        $value = if ($pair.Length -gt 1) { [System.Uri]::UnescapeDataString($pair[1].Replace("+", " ")) } else { "" }
        $values[$name] = $value
    }
    return $values
}

function Save-RequestBody {
    param(
        [object]$Context,
        [string]$Path
    )

    $fileStream = [System.IO.File]::Open($Path, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
    try {
        $buffer = New-Object byte[] 65536
        $remaining = $Context.Request.ContentLength64
        while ($remaining -gt 0) {
            $readLength = [int][Math]::Min($buffer.Length, $remaining)
            $bytesRead = $Context.Stream.Read($buffer, 0, $readLength)
            if ($bytesRead -eq 0) {
                throw "The HTTP request body ended unexpectedly."
            }
            $fileStream.Write($buffer, 0, $bytesRead)
            $remaining -= $bytesRead
        }
    }
    finally {
        $fileStream.Dispose()
    }
}

function Set-ResponseHeaders {
    param(
        [object]$Context,
        [int]$StatusCode,
        [string]$ContentType,
        [long]$ContentLength,
        [string]$Disposition
    )

    $reasonPhrases = @{
        200 = "OK"
        201 = "Created"
        400 = "Bad Request"
        404 = "Not Found"
        411 = "Length Required"
        413 = "Payload Too Large"
        415 = "Unsupported Media Type"
        500 = "Internal Server Error"
    }
    $Context.ResponseHeaders["Content-Type"] = $ContentType
    $Context.ResponseHeaders["Content-Length"] = [string]$ContentLength
    $Context.ResponseHeaders["Connection"] = "close"
    $Context.ResponseHeaders["X-Content-Type-Options"] = "nosniff"
    $Context.ResponseHeaders["Cache-Control"] = "no-store"
    if ($Disposition) {
        $Context.ResponseHeaders["Content-Disposition"] = $Disposition
    }

    $headerLines = @("HTTP/1.1 $StatusCode $($reasonPhrases[$StatusCode])")
    foreach ($name in $Context.ResponseHeaders.Keys) {
        $headerLines += "$name`: $($Context.ResponseHeaders[$name])"
    }
    $headerBytes = $HeaderEncoding.GetBytes(($headerLines -join "`r`n") + "`r`n`r`n")
    $Context.ResponseSent = $true
    $Context.Stream.Write($headerBytes, 0, $headerBytes.Length)
}

function Send-Bytes {
    param(
        [object]$Context,
        [int]$StatusCode,
        [string]$ContentType,
        [byte[]]$Bytes,
        [string]$Disposition
    )

    Set-ResponseHeaders -Context $Context -StatusCode $StatusCode -ContentType $ContentType -ContentLength $Bytes.Length -Disposition $Disposition
    if ($Bytes.Length -gt 0) {
        $Context.Stream.Write($Bytes, 0, $Bytes.Length)
    }
    $Context.Stream.Flush()
}

function Send-File {
    param(
        [object]$Context,
        [int]$StatusCode,
        [string]$ContentType,
        [string]$Path,
        [string]$Disposition
    )

    $fileInfo = Get-Item -LiteralPath $Path
    Set-ResponseHeaders -Context $Context -StatusCode $StatusCode -ContentType $ContentType -ContentLength $fileInfo.Length -Disposition $Disposition
    $fileStream = [System.IO.File]::OpenRead($Path)
    try {
        $buffer = New-Object byte[] 65536
        while (($bytesRead = $fileStream.Read($buffer, 0, $buffer.Length)) -gt 0) {
            $Context.Stream.Write($buffer, 0, $bytesRead)
        }
        $Context.Stream.Flush()
    }
    finally {
        $fileStream.Dispose()
    }
}

function Send-Json {
    param(
        [object]$Context,
        [int]$StatusCode,
        [object]$Value
    )

    $json = ConvertTo-Json -InputObject $Value -Depth 8 -Compress
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)
    Send-Bytes -Context $Context -StatusCode $StatusCode -ContentType "application/json; charset=utf-8" -Bytes $bytes
}

function Get-Games {
    $games = @()
    foreach ($metadataFile in (Get-ChildItem -LiteralPath $DataDirectory -Filter "*.json" -File)) {
        $game = [System.IO.File]::ReadAllText($metadataFile.FullName, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
        $games += $game
    }
    return @($games | Sort-Object -Property uploadedAt -Descending)
}

function Get-GameById {
    param([string]$Id)

    if ($Id -notmatch "^[a-f0-9]{32}$") {
        return $null
    }
    $metadataPath = Join-Path $DataDirectory "$Id.json"
    if (-not (Test-Path -LiteralPath $metadataPath -PathType Leaf)) {
        return $null
    }
    return ([System.IO.File]::ReadAllText($metadataPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json)
}

function Send-StaticFile {
    param(
        [object]$Context,
        [string]$RelativePath
    )

    $fullPath = Join-Path $PSScriptRoot $RelativePath
    if (-not (Test-Path -LiteralPath $fullPath -PathType Leaf)) {
        Send-Json -Context $Context -StatusCode 404 -Value @{ error = "Page not found." }
        return
    }

    $contentTypes = @{
        "index.html" = "text/html; charset=utf-8"
        "styles.css" = "text/css; charset=utf-8"
        "app.js" = "text/javascript; charset=utf-8"
    }
    if ($RelativePath -eq "index.html") {
        $Context.ResponseHeaders["Content-Security-Policy"] = "default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self' data:; connect-src 'self'; frame-src 'self' blob:; object-src 'none'; base-uri 'self'; form-action 'self'"
    }
    $bytes = [System.IO.File]::ReadAllBytes($fullPath)
    Send-Bytes -Context $Context -StatusCode 200 -ContentType $contentTypes[$RelativePath] -Bytes $bytes
}

function Handle-Request {
    param([object]$Context)

    $request = $Context.Request
    $path = [System.Uri]::UnescapeDataString($request.Url.AbsolutePath)

    if ($request.HttpMethod -eq "GET" -and $path -eq "/api/games") {
        Send-Json -Context $Context -StatusCode 200 -Value @{ games = @(Get-Games) }
        return
    }

    if ($request.HttpMethod -eq "POST" -and $path -eq "/api/games") {
        if ($request.TransferEncoding) {
            Send-Json -Context $Context -StatusCode 411 -Value @{ error = "The upload request must include its content length." }
            return
        }
        if ($request.ContentType -notlike "application/octet-stream*") {
            Send-Json -Context $Context -StatusCode 415 -Value @{ error = "Expected a binary game file." }
            return
        }
        if ($request.ContentLength64 -le 0) {
            Send-Json -Context $Context -StatusCode 400 -Value @{ error = "Choose a non-empty game file to upload." }
            return
        }

        $metadata = Get-QueryParameters -Query $request.Url.Query
        $extension = [System.IO.Path]::GetExtension([string]$metadata.fileName).ToLowerInvariant()
        if ($extension -notin @(".html", ".exe")) {
            Send-Json -Context $Context -StatusCode 400 -Value @{ error = "Choose a single .html game or .exe game." }
            return
        }
        if ([string]::IsNullOrWhiteSpace([string]$metadata.title)) {
            Send-Json -Context $Context -StatusCode 400 -Value @{ error = "Add a title for the game." }
            return
        }

        $id = [guid]::NewGuid().ToString("N")
        $title = ([string]$metadata.title).Trim()
        $creator = ([string]$metadata.creator).Trim()
        $description = ([string]$metadata.description).Trim()
        if ($title.Length -gt 80 -or $creator.Length -gt 60 -or $description.Length -gt 240) {
            Send-Json -Context $Context -StatusCode 400 -Value @{ error = "Title, creator, or description is too long." }
            return
        }
        if ([string]::IsNullOrWhiteSpace($creator)) {
            $creator = "Anonymous creator"
        }

        $game = [ordered]@{
            id = $id
            title = $title
            creator = $creator
            description = $description
            extension = $extension
            size = $request.ContentLength64
            uploadedAt = [DateTime]::UtcNow.ToString("o")
        }
        $temporaryPath = Join-Path $DataDirectory "$id.upload"
        $gamePath = Join-Path $DataDirectory "$id$extension"
        $metadataPath = Join-Path $DataDirectory "$id.json"
        try {
            Save-RequestBody -Context $Context -Path $temporaryPath
            [System.IO.File]::Move($temporaryPath, $gamePath)
            $metadataJson = ConvertTo-Json -InputObject $game -Depth 4 -Compress
            [System.IO.File]::WriteAllText($metadataPath, $metadataJson, $Utf8WithoutBom)
        }
        catch {
            foreach ($pathToRemove in @($temporaryPath, $gamePath, $metadataPath)) {
                if (Test-Path -LiteralPath $pathToRemove) {
                    Remove-Item -LiteralPath $pathToRemove -Force
                }
            }
            throw
        }
        Send-Json -Context $Context -StatusCode 201 -Value @{ game = $game }
        return
    }

    if ($request.HttpMethod -eq "DELETE" -and $path -match "^/api/games/([a-f0-9]{32})$") {
        $id = $Matches[1]
        $game = Get-GameById -Id $id
        if ($null -eq $game) {
            Send-Json -Context $Context -StatusCode 404 -Value @{ error = "Game not found." }
            return
        }
        $extension = [string]$game.extension
        if ($extension -notin @(".html", ".exe")) {
            Send-Json -Context $Context -StatusCode 500 -Value @{ error = "The game metadata is invalid." }
            return
        }

        $metadataPath = Join-Path $DataDirectory "$id.json"
        $gamePath = Join-Path $DataDirectory "$id$extension"
        if (Test-Path -LiteralPath $gamePath -PathType Leaf) {
            Remove-Item -LiteralPath $gamePath -Force
        }
        Remove-Item -LiteralPath $metadataPath -Force
        Send-Json -Context $Context -StatusCode 200 -Value @{ deleted = $true }
        return
    }

    if ($request.HttpMethod -eq "GET" -and $path -match "^/api/games/([a-f0-9]{32})/(play|download)$") {
        $id = $Matches[1]
        $action = $Matches[2]
        $game = Get-GameById -Id $id
        if ($null -eq $game) {
            Send-Json -Context $Context -StatusCode 404 -Value @{ error = "Game not found." }
            return
        }
        if ($action -eq "play" -and $game.extension -ne ".html") {
            Send-Json -Context $Context -StatusCode 400 -Value @{ error = "Only HTML games can be played in the browser." }
            return
        }
        if ($action -eq "download" -and $game.extension -ne ".exe") {
            Send-Json -Context $Context -StatusCode 400 -Value @{ error = "This game is already playable in the browser." }
            return
        }

        $gamePath = Join-Path $DataDirectory "$id$($game.extension)"
        if (-not (Test-Path -LiteralPath $gamePath -PathType Leaf)) {
            Send-Json -Context $Context -StatusCode 404 -Value @{ error = "The game file is missing." }
            return
        }
        if ($action -eq "play") {
            $Context.ResponseHeaders["Content-Security-Policy"] = "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src data: blob:; media-src data: blob:; font-src data:; connect-src 'none'; object-src 'none'; frame-src 'none'; form-action 'none'; base-uri 'none'"
            Send-File -Context $Context -StatusCode 200 -ContentType "text/html; charset=utf-8" -Path $gamePath
        }
        else {
            $downloadTitle = [regex]::Replace([string]$game.title, '[\\/:*?"<>|\x00-\x1F\x7F]', '_').Trim([char[]]@(" ", "."))
            if ([string]::IsNullOrWhiteSpace($downloadTitle)) {
                $downloadTitle = "game"
            }
            $downloadName = "$downloadTitle.exe"
            $fallbackName = [regex]::Replace($downloadName, '[^\x20-\x7E]', '_')
            $encodedName = [System.Uri]::EscapeDataString($downloadName).Replace("'", "%27").Replace("(", "%28").Replace(")", "%29").Replace("*", "%2A")
            $disposition = "attachment; filename=`"$fallbackName`"; filename*=UTF-8''$encodedName"
            Send-File -Context $Context -StatusCode 200 -ContentType "application/octet-stream" -Path $gamePath -Disposition $disposition
        }
        return
    }

    if ($request.HttpMethod -eq "GET") {
        switch ($path) {
            "/" { Send-StaticFile -Context $Context -RelativePath "index.html"; return }
            "/index.html" { Send-StaticFile -Context $Context -RelativePath "index.html"; return }
            "/styles.css" { Send-StaticFile -Context $Context -RelativePath "styles.css"; return }
            "/app.js" { Send-StaticFile -Context $Context -RelativePath "app.js"; return }
        }
    }

    Send-Json -Context $Context -StatusCode 404 -Value @{ error = "Not found." }
}

try {
    if ($BindAddress -eq "0.0.0.0") {
        $bindIp = [System.Net.IPAddress]::Any
    }
    else {
        $bindIp = [System.Net.IPAddress]::Parse($BindAddress)
    }
}
catch {
    throw "BindAddress must be an IPv4 or IPv6 address. $($_.Exception.Message)"
}

$listener = [System.Net.Sockets.TcpListener]::new($bindIp, $Port)
try {
    $listener.Start()
}
catch {
    throw "Could not listen on $BindAddress port $Port. $($_.Exception.Message)"
}

if ($BindAddress -eq "0.0.0.0") {
    Write-Host "CIT Arcade is listening on all network interfaces on port $Port."
    Write-Host "Open http://127.0.0.1:$Port/ here, or use this computer's local IP from another device."
}
else {
    Write-Host ("CIT Arcade is running at http://{0}:{1}/" -f $BindAddress, $Port)
}
Write-Host "Press Ctrl+C to stop. Uploaded games are stored in: $DataDirectory"
if ($OpenBrowser) {
    try {
        Start-Process -FilePath ("http://127.0.0.1:{0}/" -f $Port) | Out-Null
    }
    catch {
        Write-Warning "Couldn't open a browser automatically. Visit http://127.0.0.1:$Port/ instead."
    }
}

try {
    while ($true) {
        $client = $listener.AcceptTcpClient()
        $context = $null
        try {
            $context = Read-RequestContext -Client $client
            if ($null -ne $context) {
                Handle-Request -Context $context
            }
        }
        catch {
            [Console]::Error.WriteLine($_.ToString())
            if ($null -ne $context -and -not $context.ResponseSent) {
                try {
                    Send-Json -Context $context -StatusCode 500 -Value @{ error = "The server could not complete this request." }
                }
                catch {
                    [Console]::Error.WriteLine($_.ToString())
                }
            }
        }
        finally {
            $client.Close()
        }
    }
}
finally {
    $listener.Stop()
}
