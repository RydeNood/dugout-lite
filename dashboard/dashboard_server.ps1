param([switch]$ForceRestart)
$ErrorActionPreference = "SilentlyContinue"
$port      = 8726
$ver       = "5.3.1"
$dashPath        = Join-Path $PSScriptRoot "dashboard.html"
$suiteRoot       = Split-Path -Parent $PSScriptRoot
$customFacesDir  = Join-Path $suiteRoot "custom_assets\faces"
$customBadgesDir = Join-Path $suiteRoot "custom_assets\badges"
$customLabelsF   = Join-Path $suiteRoot "custom_assets\custom_labels.json"
$localImgExts    = @(".png", ".jpg", ".jpeg", ".webp")
New-Item -ItemType Directory -Force -Path $customFacesDir  | Out-Null
New-Item -ItemType Directory -Force -Path $customBadgesDir | Out-Null

function Normalize-AssetKey([string]$raw) {
    if ([string]::IsNullOrWhiteSpace($raw)) { return "" }
    $s = $raw.Trim().ToLowerInvariant()
    $s = $s.Replace("..", "").Replace("/", "_").Replace("\", "_")
    $d = $s.Normalize([Text.NormalizationForm]::FormD)
    $s = [regex]::Replace($d, "\p{Mn}", "")
    $s = ($s -replace "[^a-z0-9]+", "_").Trim("_")
    return $s
}

function Find-LocalAsset([string]$dir, [string[]]$baseNames) {
    foreach ($bn in $baseNames) {
        if ([string]::IsNullOrWhiteSpace($bn)) { continue }
        $safe = $bn.Replace("..", "").Replace("/", "").Replace("\", "")
        if (-not $safe) { continue }
        foreach ($ext in $localImgExts) {
            $cand = Join-Path $dir "$safe$ext"
            if (Test-Path $cand -PathType Leaf) { return $cand }
        }
    }
    return $null
}

function Strip-ClubAffixes([string]$norm) {
    if ([string]::IsNullOrWhiteSpace($norm)) { return "" }
    $toks = $norm.Split("_", [System.StringSplitOptions]::RemoveEmptyEntries)
    if ($toks.Count -le 1) { return $norm }
    $affixes = @("fc","cf","sc","ac","afc","ssc","as","rc","rcd","ud","cd","sd","ca","sv","vfl","vfb","tsg","rb","fk","sk","nk","bk","ik","if","ogc","osc","losc","sl","fsv","bsc","bv","spvgg")
    $kept = @($toks | Where-Object { $affixes -notcontains $_ })
    if ($kept.Count -eq 0) { return $norm }
    return ($kept -join "_")
}

$script:badgeIndex = $null
$script:badgeIndexTime = [DateTime]::MinValue
function Get-BadgeIndex([bool]$force = $false) {
    if (-not $force -and $null -ne $script:badgeIndex) { return $script:badgeIndex }
    $exact = @{}; $loose = @{}
    if (Test-Path $customBadgesDir -PathType Container) {
        $rootNorm = $customBadgesDir.TrimEnd("\").ToLowerInvariant()
        $files = Get-ChildItem -Path $customBadgesDir -Recurse -File -ErrorAction SilentlyContinue | Where-Object {
            ($localImgExts -contains $_.Extension.ToLowerInvariant()) -and ($_.FullName -notmatch "(?i)\\history\\")
        } | Sort-Object @{ Expression = { if ($_.DirectoryName.TrimEnd("\").ToLowerInvariant() -eq $rootNorm) { 0 } elseif ($_.FullName -match "(?i)\\logos\\") { 1 } else { 2 } } }, FullName
        foreach ($f in $files) {
            $base = [System.IO.Path]::GetFileNameWithoutExtension($f.Name)
            $baseNoHash = $base -replace "\.[0-9a-fA-F]{6,12}$", ""
            foreach ($candName in @($base, $baseNoHash)) {
                $k = Normalize-AssetKey $candName
                if ($k -and -not $exact.ContainsKey($k)) { $exact[$k] = $f.FullName }
                $lk = Strip-ClubAffixes $k
                if ($lk -and -not $loose.ContainsKey($lk)) { $loose[$lk] = $f.FullName }
            }
        }
    }
    $script:badgeIndex = @{ exact = $exact; loose = $loose }
    $script:badgeIndexTime = [DateTime]::UtcNow
    return $script:badgeIndex
}

function Find-LocalBadge([string]$rawClubId, [string]$rawName) {
    $keys = @()
    if ($rawClubId -match '^\d+$') { $keys += $rawClubId; $keys += "l$rawClubId" }
    $normClub = Normalize-AssetKey $rawName
    if ($normClub) { $keys += $normClub }
    $direct = Find-LocalAsset $customBadgesDir $keys
    if ($direct) { return $direct }
    $looseClub = Strip-ClubAffixes $normClub
    for ($attempt = 0; $attempt -lt 2; $attempt++) {
        $idx = Get-BadgeIndex ($attempt -eq 1)
        foreach ($k in $keys) { if ($k -and $idx.exact.ContainsKey($k)) { return $idx.exact[$k] } }
        if ($looseClub -and $idx.exact.ContainsKey($looseClub)) { return $idx.exact[$looseClub] }
        if ($looseClub -and $idx.loose.ContainsKey($looseClub)) { return $idx.loose[$looseClub] }
        if (([DateTime]::UtcNow - $script:badgeIndexTime).TotalSeconds -lt 10) { break }
    }
    return $null
}

function Get-ImageContentType([string]$path) {
    switch ([System.IO.Path]::GetExtension($path).ToLowerInvariant()) {
        ".jpg"  { return "image/jpeg" }
        ".jpeg" { return "image/jpeg" }
        ".webp" { return "image/webp" }
        default { return "image/png" }
    }
}
$dashDir   = Split-Path -Parent $dashPath
$storyDir  = Join-Path $env:USERPROFILE "Documents\FC26_StoryEngine"
$worldDir   = Join-Path $env:USERPROFILE "Documents\FC26_WorldEvo"
$archiveDir = Join-Path $worldDir "archive"
$savesDir   = Join-Path $worldDir "saves"
$activeFile = Join-Path $worldDir "active_save.txt"
$utf8NoBom  = New-Object System.Text.UTF8Encoding($false)

New-Item -ItemType Directory -Force -Path $storyDir | Out-Null
New-Item -ItemType Directory -Force -Path $worldDir | Out-Null
New-Item -ItemType Directory -Force -Path $archiveDir | Out-Null
New-Item -ItemType Directory -Force -Path $savesDir | Out-Null

function Sanitize-ProfileName([string]$raw) {
    $clean = ($raw -replace '[^a-zA-Z0-9_\-]', '_').Trim('_')
    if (-not $clean) { return "default" }
    return $clean.ToLower()
}

function Get-ActiveProfile {
    if (Test-Path $activeFile) {
        try {
            $t = ([System.IO.File]::ReadAllText($activeFile, $utf8NoBom)).Trim()
            if ($t) { return (Sanitize-ProfileName $t) }
        } catch {}
    }
    return "default"
}

function Get-ActiveSaveDir {
    $prof = Get-ActiveProfile
    $dir  = Join-Path $savesDir $prof
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    return $dir
}

function Get-AllProfiles {
    $active = Get-ActiveProfile
    $list = @()
    Get-ChildItem -Path $savesDir -Directory -ErrorAction SilentlyContinue | ForEach-Object {
        $list += (Sanitize-ProfileName $_.Name)
    }
    if ($list -notcontains $active) { $list += $active }
    return ,@($list | Select-Object -Unique | Sort-Object)
}

# One-time auto-migration: if root has active save .txt files and saves\default is empty, move them to saves\default
$defaultSaveDir = Join-Path $savesDir "default"
New-Item -ItemType Directory -Force -Path $defaultSaveDir | Out-Null
$rootSaveTxts = Get-ChildItem -Path $worldDir -Filter "*.txt" -File -ErrorAction SilentlyContinue | Where-Object {
    @("legends_peak.txt", "active_save.txt") -notcontains $_.Name.ToLower()
}
if ($rootSaveTxts -and $rootSaveTxts.Count -gt 0 -and -not (Test-Path (Join-Path $defaultSaveDir "global_wiki_index.txt")) -and -not (Test-Path (Join-Path $defaultSaveDir "career_ledger.txt"))) {
    foreach ($f in $rootSaveTxts) {
        try { Move-Item -Path $f.FullName -Destination (Join-Path $defaultSaveDir $f.Name) -Force -ErrorAction SilentlyContinue } catch {}
    }
}
if (-not (Test-Path $activeFile)) {
    [System.IO.File]::WriteAllText($activeFile, "default", $utf8NoBom)
}

if (-not $ForceRestart) {
    try {
        $existing = Invoke-RestMethod -Uri "http://localhost:$port/api/health" -TimeoutSec 1
        if ($existing -and $existing.ok -and $existing.version -eq $ver) { exit 0 }
    } catch {}
}

try {
    Get-CimInstance Win32_Process -Filter "Name='powershell.exe' OR Name='pwsh.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -like '*dashboard_server.ps1*' } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    Start-Sleep -Milliseconds 500
} catch {}

$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add("http://localhost:$port/")
$listener.Start()

$script:wikiCache = @{ stamp = ""; len = -1; count = 0 }

function Send-Response($ctx, [string]$body, [string]$contentType = "application/json; charset=utf-8", [int]$code = 200) {
    try {
        $ctx.Response.StatusCode  = $code
        $ctx.Response.ContentType = $contentType
        $ctx.Response.Headers.Add("Cache-Control", "no-store")
        $bytes = $utf8NoBom.GetBytes($body)
        $ctx.Response.ContentLength64 = $bytes.Length
        $ctx.Response.OutputStream.Write($bytes, 0, $bytes.Length)
    } finally {
        try { $ctx.Response.OutputStream.Close() } catch {}
    }
}

function Read-SafeText($path, $fallback = "") {
    if (-not (Test-Path $path)) { return $fallback }
    $fs = $null; $sr = $null
    try {
        $fs = [System.IO.File]::Open($path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
        $sr = New-Object System.IO.StreamReader($fs, $utf8NoBom, $true)
        return $sr.ReadToEnd()
    } catch { return $fallback }
    finally {
        if ($sr) { try { $sr.Close() } catch {} }
        if ($fs) { try { $fs.Close() } catch {} }
    }
}

function Read-SafeJson($path) {
    $raw = (Read-SafeText $path "").TrimStart([char]0xFEFF).Trim()
    if ($raw.Length -ge 2 -and ($raw.StartsWith("{") -or $raw.StartsWith("["))) { return $raw }
    return "null"
}

function Write-AtomicText($path, [string]$content) {
    $tmp = "$path.tmp"
    [System.IO.File]::WriteAllText($tmp, $content, $utf8NoBom)
    if (Test-Path $path) { Remove-Item $path -Force -ErrorAction SilentlyContinue }
    Move-Item $tmp $path -Force
}

function Read-TailLines($path, [int]$maxLines = 120) {
    if (-not (Test-Path $path)) { return ,@() }
    try {
        $txt = Read-SafeText $path ""
        $all = @(($txt -split "`r?`n") | Where-Object { $_ -and $_.Trim() -ne "" })
        if ($all.Count -gt $maxLines) { return ,@($all[($all.Count - $maxLines)..($all.Count - 1)]) }
        return ,$all
    } catch { return ,@() }
}

function Convert-LinesToJsonArray($lines) {
    $arr = @($lines | Where-Object { $_ -ne $null -and $_.Trim() -ne "" })
    if ($arr.Count -eq 0) { return "[]" }
    $j = ConvertTo-Json -InputObject $arr -Compress
    if (-not $j.StartsWith("[")) { return "[$j]" }
    return $j
}

function Get-CachedWikiCount($wikiPath) {
    if (-not (Test-Path $wikiPath)) { return 0 }
    $fi = Get-Item $wikiPath -ErrorAction SilentlyContinue
    if (-not $fi) { return 0 }
    $stamp = $fi.LastWriteTimeUtc.Ticks.ToString()
    if ($script:wikiCache.stamp -eq $stamp -and $script:wikiCache.len -eq $fi.Length) {
        return $script:wikiCache.count
    }
    $cnt = 0
    $fs = $null; $sr = $null
    try {
        $fs = [System.IO.File]::Open($wikiPath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
        $sr = New-Object System.IO.StreamReader($fs, $utf8NoBom, $true)
        while ($null -ne ($ln = $sr.ReadLine())) { if ($ln.Length -gt 0) { $cnt++ } }
    } finally {
        if ($sr) { try { $sr.Close() } catch {} }
        if ($fs) { try { $fs.Close() } catch {} }
    }
    $script:wikiCache = @{ stamp = $stamp; len = $fi.Length; count = $cnt }
    return $cnt
}

while ($listener.IsListening) {
    try {
        $ctx  = $listener.GetContext()
        $req  = $ctx.Request
        $path = $req.Url.AbsolutePath.ToLower()

        if ($path -eq "/test_suite.html") { Send-Response $ctx (Read-SafeText "$dashDir\test_suite.html" "<h1>test_suite.html missing</h1>") "text/html; charset=utf-8" }
        elseif ($path -eq "/" -or $path -eq "/index.html") {
            Send-Response $ctx (Read-SafeText $dashPath "<h1>Waiting for Part 3 of 3 to finalize dashboard.html</h1>") "text/html; charset=utf-8"
        }
        elseif ($path -eq "/api/health") {
            $activeProf = Get-ActiveProfile
            $saveDir    = Get-ActiveSaveDir
            $wikiCount  = Get-CachedWikiCount "$saveDir\global_wiki_index.txt"
            $rkCount    = (Read-TailLines "$saveDir\ballon_dor_ranking.txt" 20).Count
            $maCount    = (Read-TailLines "$saveDir\manager_awards.txt" 200).Count
            $res = @{
                ok = $true; version = $ver; profile = $activeProf
                live = (Test-Path "$storyDir\live_state.json")
                wiki = ($wikiCount -gt 0); wiki_rows = $wikiCount
                ranking = ($rkCount -gt 0); rk_rows = $rkCount
                mgr_awards = $maCount
            } | ConvertTo-Json -Compress
            Send-Response $ctx $res
        }
        elseif ($path -eq "/api/profiles" -and $req.HttpMethod -eq "GET") {
            $activeProf = Get-ActiveProfile
            $profiles   = Get-AllProfiles
            $res = @{ ok = $true; active = $activeProf; profiles = $profiles } | ConvertTo-Json -Compress
            Send-Response $ctx $res
        }
        elseif ($path -eq "/api/profiles" -and $req.HttpMethod -eq "POST") {
            $reader = New-Object System.IO.StreamReader($req.InputStream, $utf8NoBom)
            $raw    = $reader.ReadToEnd()
            $reader.Close()
            $body   = $null
            try { $body = $raw | ConvertFrom-Json } catch {}
            if (-not $body -or -not $body.name) {
                Send-Response $ctx '{"ok":false,"error":"missing_name"}' "application/json; charset=utf-8" 400
            } else {
                $prevProf = Get-ActiveProfile
                $prevDir  = Join-Path $savesDir $prevProf
                $profName = Sanitize-ProfileName ([string]$body.name)
                $profDir  = Join-Path $savesDir $profName
                New-Item -ItemType Directory -Force -Path $prevDir | Out-Null
                New-Item -ItemType Directory -Force -Path $profDir | Out-Null

                # Snapshot outgoing profile's live_state & campaign_state before switching
                if ($prevProf -ne $profName) {
                    $liveSrc = Join-Path $storyDir "live_state.json"
                    if (Test-Path $liveSrc) {
                        $prevLive = Join-Path $prevDir "live_state.json"
                        $shouldSnap = $true
                        if (-not (Test-Path $prevLive) -and (Test-Path $activeFile)) {
                            if ((Get-Item $liveSrc).LastWriteTimeUtc -lt (Get-Item $activeFile).LastWriteTimeUtc) {
                                $shouldSnap = $false
                            }
                        }
                        if ($shouldSnap) {
                            try { Copy-Item -Path $liveSrc -Destination $prevLive -Force -ErrorAction SilentlyContinue } catch {}
                        }
                    }
                    $campSrc = Join-Path $storyDir "campaign_state.json"
                    $prevCamp = Join-Path $prevDir "campaign_state.json"
                    if ((Test-Path $campSrc) -and -not (Test-Path $prevCamp)) {
                        try { Copy-Item -Path $campSrc -Destination $prevCamp -Force -ErrorAction SilentlyContinue } catch {}
                    }
                }

                Write-AtomicText $activeFile $profName

                # Restore target profile's cached live_state & campaign_state if present
                $targetLive = Join-Path $profDir "live_state.json"
                if (Test-Path $targetLive) {
                    try { Copy-Item -Path $targetLive -Destination (Join-Path $storyDir "live_state.json") -Force -ErrorAction SilentlyContinue } catch {}
                }
                $targetCamp = Join-Path $profDir "campaign_state.json"
                if (Test-Path $targetCamp) {
                    try { Copy-Item -Path $targetCamp -Destination (Join-Path $storyDir "campaign_state.json") -Force -ErrorAction SilentlyContinue } catch {}
                }

                $script:wikiCache = @{ stamp = ""; len = -1; count = 0 }
                $profiles = Get-AllProfiles
                $res = @{ ok = $true; active = $profName; previous = $prevProf; profiles = $profiles } | ConvertTo-Json -Compress
                Send-Response $ctx $res
            }
        }
        elseif ($path -eq "/api/state") {
            $activeProf = Get-ActiveProfile
            $saveDir    = Get-ActiveSaveDir

            # Per-profile live_state: use live_state.json if written after switch or already cached for this profile
            $livePath     = Join-Path $storyDir "live_state.json"
            $profLivePath = Join-Path $saveDir "live_state.json"
            $liveRaw      = "null"
            if (Test-Path $livePath) {
                $liveFresh = $true
                if (-not (Test-Path $profLivePath) -and (Test-Path $activeFile)) {
                    if ((Get-Item $livePath).LastWriteTimeUtc -lt (Get-Item $activeFile).LastWriteTimeUtc) {
                        $liveFresh = $false
                    }
                }
                if ($liveFresh) {
                    $liveRaw = Read-SafeJson $livePath
                    if ($liveRaw -and $liveRaw -ne "null") {
                        if (-not (Test-Path $profLivePath) -or ((Get-Item $livePath).LastWriteTimeUtc -gt (Get-Item $profLivePath).LastWriteTimeUtc)) {
                            try { Copy-Item -Path $livePath -Destination $profLivePath -Force -ErrorAction SilentlyContinue } catch {}
                        }
                    }
                }
            } elseif (Test-Path $profLivePath) {
                $liveRaw = Read-SafeJson $profLivePath
            }

            # Per-profile campaign_state (one-time migration from legacy storyDir for default)
            $profCampPath = Join-Path $saveDir "campaign_state.json"
            $legacyCamp   = Join-Path $storyDir "campaign_state.json"
            if (-not (Test-Path $profCampPath) -and $activeProf -eq "default" -and (Test-Path $legacyCamp)) {
                try { Copy-Item -Path $legacyCamp -Destination $profCampPath -Force -ErrorAction SilentlyContinue } catch {}
            }
            $campRaw    = Read-SafeJson $profCampPath

            $evJson     = Convert-LinesToJsonArray (Read-TailLines "$saveDir\auto_events.txt" 140)
            $rkJson     = "[]"
            $maJson     = "[]"
            $rmJson     = Convert-LinesToJsonArray (Read-TailLines "$saveDir\retired_managers.txt" 120)
            $xiJson     = "[]"
            $ctJson     = "[]"
            $erJson     = Convert-LinesToJsonArray (Read-TailLines "$saveDir\era_rosters.txt" 8000)
            $lhJson     = Convert-LinesToJsonArray (Read-TailLines "$saveDir\legacy_heirs.txt" 500)
            $cerJson    = Convert-LinesToJsonArray (Read-TailLines "$saveDir\ceremony_history.txt" 300)
            $achRaw     = Read-SafeJson "$saveDir\achievements.json"
            if (-not $achRaw -or $achRaw -eq "null") { $achRaw = "{}" }
            $crossSet   = New-Object 'System.Collections.Generic.HashSet[string]'
            try {
                if (Test-Path $savesDir) {
                    Get-ChildItem -Path $savesDir -Directory -ErrorAction SilentlyContinue | ForEach-Object {
                        $af = Join-Path $_.FullName "achievements.json"
                        if (Test-Path $af) {
                            try {
                                $aj = (Get-Content -Raw -Path $af -Encoding UTF8) | ConvertFrom-Json
                                if ($aj -and $aj.unlocked) {
                                    $aj.unlocked.PSObject.Properties | ForEach-Object { [void]$crossSet.Add($_.Name) }
                                }
                            } catch {}
                        }
                    }
                }
            } catch {}
            $crossCnt   = $crossSet.Count
            $payload    = "{`"version`":`"$ver`",`"profile`":`"$activeProf`",`"live`":$liveRaw,`"campaign`":$campRaw,`"auto_events`":$evJson,`"ranking`":$rkJson,`"manager_awards`":$maJson,`"retired_managers`":$rmJson,`"world_xi_history`":$xiJson,`"ceremony_history`":$cerJson,`"club_trophies`":$ctJson,`"era_rosters`":$erJson,`"legacy_heirs`":$lhJson,`"achievements`":$achRaw,`"cross_save_achievements`":$crossCnt}"
            Send-Response $ctx $payload
        }
        elseif ($path -eq "/api/wiki") {
            $saveDir = Get-ActiveSaveDir
            Send-Response $ctx (Read-SafeText "$saveDir\global_wiki_index.txt" "") "text/plain; charset=utf-8"
        }
        elseif ($path -eq "/api/clear-events" -and $req.HttpMethod -eq "POST") {
            $saveDir = Get-ActiveSaveDir
            Write-AtomicText "$saveDir\auto_events.txt" ""
            Send-Response $ctx '{"ok":true}'
        }
        elseif ($path -eq "/api/save" -and $req.HttpMethod -eq "POST") {
            $saveDir = Get-ActiveSaveDir
            $reader = New-Object System.IO.StreamReader($req.InputStream, $utf8NoBom)
            $body   = $reader.ReadToEnd().Trim()
            $reader.Close()
            if ($body.StartsWith("{")) {
                Write-AtomicText "$saveDir\campaign_state.json" $body
                Write-AtomicText "$storyDir\campaign_state.json" $body
                Send-Response $ctx '{"ok":true}'
            } else {
                Send-Response $ctx '{"error":"invalid_json"}' "application/json" 400
            }
        }
        elseif ($path -eq "/api/achievements" -and $req.HttpMethod -eq "POST") {
            $saveDir = Get-ActiveSaveDir
            $reader  = New-Object System.IO.StreamReader($req.InputStream, $utf8NoBom)
            $body    = $reader.ReadToEnd().Trim()
            $reader.Close()
            if ($body.StartsWith("{")) {
                Write-AtomicText "$saveDir\achievements.json" $body
                Send-Response $ctx '{"ok":true}'
            } else {
                Send-Response $ctx '{"error":"invalid_json"}' "application/json" 400
            }
        }
        elseif ($path -eq "/api/action" -and $req.HttpMethod -eq "POST") {
            $reader = New-Object System.IO.StreamReader($req.InputStream, $utf8NoBom)
            $raw    = $reader.ReadToEnd()
            $reader.Close()
            $body   = $raw | ConvertFrom-Json
            if ($body.cmd) {
                [System.IO.File]::AppendAllText("$storyDir\pending_actions.txt", "$($body.cmd)|$($body.a1)|$($body.a2)`n", $utf8NoBom)
            }
            Send-Response $ctx '{"ok":true}'
        }
        elseif ($path -eq "/api/archives" -and $req.HttpMethod -eq "GET") {
            New-Item -ItemType Directory -Force -Path $archiveDir | Out-Null
            $files = Get-ChildItem -Path $archiveDir -Filter "*.json" -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending
            $items = @()
            foreach ($f in $files) {
                $raw = Read-SafeJson $f.FullName
                if ($raw -and $raw.StartsWith("{")) { $items += $raw }
            }
            $arrJson = "[" + ($items -join ",") + "]"
            Send-Response $ctx $arrJson
        }
        elseif ($path -eq "/api/archive" -and $req.HttpMethod -eq "POST") {
            New-Item -ItemType Directory -Force -Path $archiveDir | Out-Null
            $reader = New-Object System.IO.StreamReader($req.InputStream, $utf8NoBom)
            $raw    = $reader.ReadToEnd()
            $reader.Close()
            $parsed = $null
            try { $parsed = $raw | ConvertFrom-Json } catch {}
            if (-not $parsed -or -not $parsed.capsule) {
                Send-Response $ctx '{"ok":false,"error":"invalid_payload"}' "application/json; charset=utf-8" 400
            } else {
                $slug = ([string]$parsed.id) -replace '[^a-zA-Z0-9_\-]', '_'
                if (-not $slug -or $slug.Length -lt 3) { $slug = "career_" + (Get-Date -Format "yyyyMMdd_HHmmss") }
                $outFile = Join-Path $archiveDir "$slug.json"
                if ($parsed.auto -eq $true -and (Test-Path $outFile)) {
                    try {
                        $existing = (Get-Content -Raw -Path $outFile -Encoding UTF8) | ConvertFrom-Json
                        if ($existing) {
                            if ($existing.title) { $parsed.capsule.title = $existing.title }
                            if ($existing.notes) { $parsed.capsule.notes = $existing.notes }
                            if ($existing.memories) {
                                if ($parsed.capsule.PSObject.Properties["memories"]) { $parsed.capsule.memories = $existing.memories }
                                else { $parsed.capsule | Add-Member -NotePropertyName "memories" -NotePropertyValue $existing.memories }
                            }
                        }
                    } catch {}
                }
                $capJson = $parsed.capsule | ConvertTo-Json -Depth 12 -Compress
                Write-AtomicText $outFile $capJson

                $backupName = ""
                if ($parsed.reset -eq $true) {
                    $activeProf = Get-ActiveProfile
                    $saveDir    = Get-ActiveSaveDir
                    $backupName = "raw_backup_" + $activeProf + "_" + (Get-Date -Format "yyyyMMdd_HHmmss")
                    $backupDir  = Join-Path $archiveDir $backupName
                    New-Item -ItemType Directory -Force -Path $backupDir | Out-Null
                    $txts = Get-ChildItem -Path $saveDir -Filter "*.txt" -File -ErrorAction SilentlyContinue
                    foreach ($t in $txts) {
                        try { Move-Item -Path $t.FullName -Destination (Join-Path $backupDir $t.Name) -Force -ErrorAction SilentlyContinue } catch {}
                    }
                    $achFile = Join-Path $saveDir "achievements.json"
                    if (Test-Path $achFile) {
                        try { Move-Item -Path $achFile -Destination (Join-Path $backupDir "achievements.json") -Force -ErrorAction SilentlyContinue } catch {}
                    }
                    $script:wikiCache = @{ stamp = ""; len = -1; count = 0 }
                }
                $resp = @{ ok = $true; file = "$slug.json"; backup = $backupName } | ConvertTo-Json -Compress
                Send-Response $ctx $resp
            }
        }
        elseif ($path -eq "/api/archive/update" -and $req.HttpMethod -eq "POST") {
            $reader = New-Object System.IO.StreamReader($req.InputStream, $utf8NoBom)
            $raw    = $reader.ReadToEnd()
            $reader.Close()
            $parsed = $null
            try { $parsed = $raw | ConvertFrom-Json } catch {}
            $rawId  = if ($parsed -and $parsed.id) { [string]$parsed.id } else { "" }
            $slug   = if ($rawId) { $rawId -replace '[^a-zA-Z0-9_\-]', '_' } else { "" }
            $target = if ($slug) { Join-Path $archiveDir "$slug.json" } else { "" }
            if ($rawId -and (-not $target -or -not (Test-Path $target))) {
                $cand = Get-ChildItem -Path $archiveDir -Filter "*.json" -File -ErrorAction SilentlyContinue
                foreach ($cf in $cand) {
                    try {
                        $co = (Get-Content -Raw -Path $cf.FullName -Encoding UTF8) | ConvertFrom-Json
                        if ($co -and ([string]$co.id -eq $rawId)) { $target = $cf.FullName; break }
                    } catch {}
                }
            }
            if (-not $target -or -not (Test-Path $target)) {
                Send-Response $ctx '{"ok":false,"error":"not_found"}' "application/json; charset=utf-8" 404
            } else {
                try {
                    $cur = (Get-Content -Raw -Path $target -Encoding UTF8) | ConvertFrom-Json
                    if ($null -ne $parsed.title) { $cur.title = [string]$parsed.title }
                    if ($null -ne $parsed.notes) { $cur.notes = [string]$parsed.notes }
                    if ($null -ne $parsed.memories) {
                        if ($cur.PSObject.Properties["memories"]) { $cur.memories = $parsed.memories }
                        else { $cur | Add-Member -NotePropertyName "memories" -NotePropertyValue $parsed.memories }
                    }
                    $capJson = $cur | ConvertTo-Json -Depth 12 -Compress
                    Write-AtomicText $target $capJson
                    Send-Response $ctx '{"ok":true}'
                } catch {
                    Send-Response $ctx '{"ok":false,"error":"update_failed"}' "application/json; charset=utf-8" 500
                }
            }
        }
        elseif ($path -eq "/api/archive/delete" -and $req.HttpMethod -eq "POST") {
            $reader = New-Object System.IO.StreamReader($req.InputStream, $utf8NoBom)
            $raw    = $reader.ReadToEnd()
            $reader.Close()
            $parsed = $null
            try { $parsed = $raw | ConvertFrom-Json } catch {}
            $rawId  = if ($parsed -and $parsed.id) { [string]$parsed.id } else { "" }
            $slug   = if ($rawId) { $rawId -replace '[^a-zA-Z0-9_\-]', '_' } else { "" }
            $target = if ($slug) { Join-Path $archiveDir "$slug.json" } else { "" }
            if ($rawId -and (-not $target -or -not (Test-Path $target))) {
                $cand = Get-ChildItem -Path $archiveDir -Filter "*.json" -File -ErrorAction SilentlyContinue
                foreach ($cf in $cand) {
                    try {
                        $co = (Get-Content -Raw -Path $cf.FullName -Encoding UTF8) | ConvertFrom-Json
                        if ($co -and ([string]$co.id -eq $rawId)) { $target = $cf.FullName; break }
                    } catch {}
                }
            }
            if (-not $target -or -not (Test-Path $target)) {
                Send-Response $ctx '{"ok":false,"error":"not_found"}' "application/json; charset=utf-8" 404
            } else {
                try {
                    Remove-Item -Path $target -Force -ErrorAction Stop
                    Send-Response $ctx '{"ok":true}'
                } catch {
                    Send-Response $ctx '{"ok":false,"error":"delete_failed"}' "application/json; charset=utf-8" 500
                }
            }
        }
        elseif ($req.Url.LocalPath -eq "/api/player-photo") {
            $rawName = ""; $rawPid = ""; $rawClub = ""; $rawPos = ""; $rawByr = ""; $localOnly = $false
            if ($req.Url.Query) {
                foreach ($pair in $req.Url.Query.TrimStart('?').Split('&')) {
                    $kv = $pair -split '=', 2
                    if ($kv.Count -eq 2) {
                        $val = [Uri]::UnescapeDataString($kv[1].Replace('+', ' '))
                        switch ($kv[0]) {
                            "name"       { $rawName   = $val }
                            "pid"        { $rawPid    = $val }
                            "club"       { $rawClub   = $val }
                            "pos"        { $rawPos    = $val }
                            "byr"        { $rawByr    = $val }
                            "local_only" { $localOnly = ($val -eq "1" -or $val -eq "true") }
                        }
                    }
                }
            }
            $isHistorical = ($rawPid -match '^-\d+$')
            $hasPosPid    = ($rawPid -match '^\d+$' -and [int]$rawPid -lt 900000)
            $norm  = $rawName.Trim().Normalize([Text.NormalizationForm]::FormD)
            $ascii = [regex]::Replace($norm, '\p{Mn}', '')
            $slug  = ($ascii.ToLower() -replace '[^a-z0-9]+', '_').Trim('_')
            $key   = ($ascii.ToLower() -replace '\s+', ' ').Trim()
            $isMononym = (-not $key.Contains(' '))

            New-Item -ItemType Directory -Force -Path $customFacesDir | Out-Null
            $normName = Normalize-AssetKey $rawName
            $faceKeys = @()
            if ($rawPid -match '^\d+$') {
                $faceKeys += $rawPid
                $faceKeys += "p$rawPid"
                $faceKeys += "pid_$rawPid"
            }
            if ($normName) { $faceKeys += $normName }
            $serveFile = Find-LocalAsset $customFacesDir $faceKeys
            if ($serveFile) {
                $bytes = [System.IO.File]::ReadAllBytes($serveFile)
                $ctx.Response.StatusCode = 200; $ctx.Response.ContentType = (Get-ImageContentType $serveFile)
                $ctx.Response.Headers.Add("Cache-Control", "public, max-age=86400")
                $ctx.Response.ContentLength64 = $bytes.Length
                $ctx.Response.OutputStream.Write($bytes, 0, $bytes.Length); $ctx.Response.OutputStream.Close()
            } else {
                Send-Response $ctx '{"error":"photo_not_found"}' "application/json" 404
            }
        }
        elseif ($req.Url.LocalPath -eq "/api/upload-photo" -and $req.HttpMethod -eq "POST") {
            try {
                $reader = New-Object System.IO.StreamReader($req.InputStream, $utf8NoBom)
                $bodyText = $reader.ReadToEnd()
                $reader.Close()
                $payload  = $bodyText | ConvertFrom-Json
                $rawTarget = if ($payload.target) { ([string]$payload.target).Trim().ToLower() } else { "" }
                $safeTarget = ($rawTarget -replace '[^a-z0-9_]+', '_').Trim('_')
                if (-not $safeTarget -or $safeTarget.Length -gt 80) {
                    Send-Response $ctx '{"ok":false,"error":"invalid_target"}' "application/json" 400
                    continue
                }
                $playersDir = $customFacesDir
                New-Item -ItemType Directory -Force -Path $playersDir | Out-Null
                $destFile = Join-Path $playersDir "$safeTarget.png"
                $missFile = Join-Path $playersDir "$safeTarget.miss"
                if (Test-Path $missFile) { Remove-Item $missFile -Force -ErrorAction SilentlyContinue }

                if ($payload.clear) {
                    if (Test-Path $destFile) { Remove-Item $destFile -Force -ErrorAction SilentlyContinue }
                    Send-Response $ctx '{"ok":true,"cleared":true}' "application/json" 200
                    continue
                }

                $dataUrl = if ($payload.dataUrl) { [string]$payload.dataUrl } else { "" }
                if (-not ($dataUrl -match '^data:image/[a-zA-Z0-9.+-]+;base64,(.+)$')) {
                    Send-Response $ctx '{"ok":false,"error":"invalid_image_data"}' "application/json" 400
                    continue
                }
                $b64 = $matches[1]
                $imgBytes = [Convert]::FromBase64String($b64)
                if ($imgBytes.Length -lt 64 -or $imgBytes.Length -gt 6291456) {
                    Send-Response $ctx '{"ok":false,"error":"invalid_image_size"}' "application/json" 400
                    continue
                }
                [System.IO.File]::WriteAllBytes($destFile, $imgBytes)
                $ts = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
                Send-Response $ctx (@{ ok = $true; target = $safeTarget; url = "/api/player-photo?name=$safeTarget&v=$ts" } | ConvertTo-Json -Compress) "application/json" 200
            } catch {
                Send-Response $ctx '{"ok":false,"error":"upload_failed"}' "application/json" 500
            }
        }
        elseif ($req.Url.LocalPath -eq "/api/player-stats") {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            $qp = @{}
            $rawQ = $req.Url.Query
            if ($rawQ -and $rawQ.StartsWith("?")) {
                foreach ($pair in ($rawQ.Substring(1) -split "&")) {
                    $kv = $pair -split "=", 2
                    if ($kv.Count -ge 1 -and $kv[0]) {
                        $k = [Uri]::UnescapeDataString($kv[0].Replace("+", " "))
                        $v = ""
                        if ($kv.Count -eq 2) { $v = [Uri]::UnescapeDataString($kv[1].Replace("+", " ")) }
                        $qp[$k] = $v
                    }
                }
            }
            $pName = ""; if ($qp.ContainsKey("name")) { $pName = $qp["name"].Trim() }
            $pPid  = ""; if ($qp.ContainsKey("pid"))  { $pPid  = $qp["pid"].Trim() }
            $pClub = ""; if ($qp.ContainsKey("club")) { $pClub = $qp["club"].Trim() }
            $pPos  = ""; if ($qp.ContainsKey("pos"))  { $pPos  = $qp["pos"].Trim() }
            $pByr  = 0
            if ($qp.ContainsKey("byr") -and $qp["byr"]) { [void][int]::TryParse($qp["byr"], [ref]$pByr) }

            $cacheDir  = Join-Path $dashDir "assets\players"
            New-Item -ItemType Directory -Force -Path $cacheDir | Out-Null
            $cacheFile = Join-Path $cacheDir "stats_cache.json"
            $cacheKey  = if ($pPid -match '^\d+$') { "pid_$pPid" } else { ($pName.ToLower() -replace '[^a-z0-9]', '_') }

            $statsMap = @{}
            if (Test-Path $cacheFile) {
                try {
                    $rawCache = [System.IO.File]::ReadAllText($cacheFile, $utf8NoBom)
                    if ($rawCache -and $rawCache.Trim().StartsWith("{")) {
                        $parsedObj = $rawCache | ConvertFrom-Json
                        foreach ($prop in $parsedObj.PSObject.Properties) {
                            $statsMap[$prop.Name] = $prop.Value
                        }
                    }
                } catch {}
            }

            if ($cacheKey -and $statsMap.ContainsKey($cacheKey)) {
                Send-Response $ctx ($statsMap[$cacheKey] | ConvertTo-Json -Compress) "application/json; charset=utf-8" 200
                continue
            }

            $result = @{ ok = $false }
            Send-Response $ctx ($result | ConvertTo-Json -Compress) "application/json; charset=utf-8" 200
        }
        elseif ($req.Url.LocalPath -eq "/api/club-honours") {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            $qp = @{}
            $rawQ = $req.Url.Query
            if ($rawQ -and $rawQ.StartsWith("?")) {
                foreach ($pair in ($rawQ.Substring(1) -split "&")) {
                    $kv = $pair -split "=", 2
                    if ($kv.Count -ge 1 -and $kv[0]) {
                        $k = [Uri]::UnescapeDataString($kv[0].Replace("+", " "))
                        $v = ""
                        if ($kv.Count -eq 2) { $v = [Uri]::UnescapeDataString($kv[1].Replace("+", " ")) }
                        $qp[$k] = $v
                    }
                }
            }
            $cName   = ""; if ($qp.ContainsKey("name"))   { $cName   = $qp["name"].Trim() }
            $cLeague = ""; if ($qp.ContainsKey("league")) { $cLeague = $qp["league"].Trim() }
            $slug    = ($cName.ToLower() -replace '[^a-z0-9]+', '_').Trim('_')

            $clubsDir  = Join-Path $dashDir "assets\clubs"
            New-Item -ItemType Directory -Force -Path $clubsDir | Out-Null
            $cacheFile = Join-Path $clubsDir "honours_cache.json"

            $honoursMap = @{}
            if (Test-Path $cacheFile) {
                try {
                    $rawCache = [System.IO.File]::ReadAllText($cacheFile, $utf8NoBom)
                    if ($rawCache -and $rawCache.Trim().StartsWith("{")) {
                        $parsedObj = $rawCache | ConvertFrom-Json
                        foreach ($prop in $parsedObj.PSObject.Properties) {
                            $honoursMap[$prop.Name] = $prop.Value
                        }
                    }
                } catch {}
            }

            if ($slug -and $honoursMap.ContainsKey($slug)) {
                Send-Response $ctx ($honoursMap[$slug] | ConvertTo-Json -Depth 5 -Compress) "application/json; charset=utf-8" 200
                continue
            }

            $result = @{ ok = $false; lgName = $cLeague; lg = 0; ucl = 0; uel = 0; uecl = 0; cups = @(); source = "Local" }
            Send-Response $ctx ($result | ConvertTo-Json -Depth 5 -Compress) "application/json; charset=utf-8" 200
        }
        elseif ($req.Url.LocalPath -eq "/api/club-badge") {
            $rawName = ""
            $rawClubId = ""
            if ($req.Url.Query) {
                foreach ($pair in $req.Url.Query.TrimStart("?").Split("&")) {
                    $kv = $pair -split "=", 2
                    if ($kv.Count -eq 2) {
                        $val = [Uri]::UnescapeDataString($kv[1].Replace("+", " "))
                        switch ($kv[0]) {
                            "name"    { $rawName   = $val }
                            "id"      { $rawClubId = $val }
                            "club_id" { $rawClubId = $val }
                            "tid"     { $rawClubId = $val }
                        }
                    }
                }
            }
            New-Item -ItemType Directory -Force -Path $customBadgesDir | Out-Null
            $cacheFile = Find-LocalBadge $rawClubId $rawName
            if ($cacheFile) {
                $bytes = [System.IO.File]::ReadAllBytes($cacheFile)
                $ctx.Response.StatusCode = 200; $ctx.Response.ContentType = (Get-ImageContentType $cacheFile)
                $ctx.Response.Headers.Add("Cache-Control", "public, max-age=86400")
                $ctx.Response.ContentLength64 = $bytes.Length
                $ctx.Response.OutputStream.Write($bytes, 0, $bytes.Length); $ctx.Response.OutputStream.Close()
            } else {
                Send-Response $ctx '{"error":"badge_not_found"}' "application/json" 404
            }
        }
        elseif ($req.Url.LocalPath -eq "/api/custom-labels") {
            if (Test-Path $customLabelsF -PathType Leaf) {
                try {
                    $rawLbl = [System.IO.File]::ReadAllText($customLabelsF, $utf8NoBom)
                    $null = $rawLbl | ConvertFrom-Json
                    Send-Response $ctx $rawLbl "application/json; charset=utf-8" 200
                } catch {
                    Send-Response $ctx '{}' "application/json; charset=utf-8" 200
                }
            } else {
                Send-Response $ctx '{}' "application/json; charset=utf-8" 200
            }
        }
        elseif ($req.Url.LocalPath -eq "/favicon.ico") {
            $favPath = Join-Path $dashDir "favicon.ico"
            if (Test-Path $favPath -PathType Leaf) {
                $bytes = [System.IO.File]::ReadAllBytes($favPath)
                $ctx.Response.StatusCode = 200
                $ctx.Response.ContentType = "image/x-icon"
                $ctx.Response.ContentLength64 = $bytes.Length
                $ctx.Response.OutputStream.Write($bytes, 0, $bytes.Length)
                $ctx.Response.OutputStream.Close()
            } else {
                Send-Response $ctx "" "text/plain" 404
            }
        }
        elseif ($req.Url.LocalPath -match '(?i)^/([a-z0-9_\-\./]+\.(js|css|json|svg|png|webp|jpg|jpeg|ico|html))$') {
            $rel  = $matches[1] -replace '/', '\'
            $full = if (-not $rel.Contains("..")) { Join-Path $dashDir $rel } else { "" }
            if ($full -and (Test-Path $full -PathType Leaf)) {
                $ext = [System.IO.Path]::GetExtension($full).ToLower()
                $ct  = switch ($ext) {
                    ".html" { "text/html; charset=utf-8" }
                    ".js"   { "application/javascript; charset=utf-8" }
                    ".css"  { "text/css; charset=utf-8" }
                    ".json" { "application/json; charset=utf-8" }
                    ".svg"  { "image/svg+xml" }
                    ".png"  { "image/png" }
                    ".webp" { "image/webp" }
                    ".jpg"  { "image/jpeg" }
                    ".jpeg" { "image/jpeg" }
                    ".ico"  { "image/x-icon" }
                    default { "application/octet-stream" }
                }
                if ($ext -in ".png",".webp",".jpg",".jpeg",".ico") {
                    $bytes = [System.IO.File]::ReadAllBytes($full)
                    $ctx.Response.StatusCode  = 200
                    $ctx.Response.ContentType = $ct
                    $ctx.Response.Headers.Add("Cache-Control", "public, max-age=86400")
                    $ctx.Response.ContentLength64 = $bytes.Length
                    $ctx.Response.OutputStream.Write($bytes, 0, $bytes.Length)
                    $ctx.Response.OutputStream.Close()
                } else {
                    Send-Response $ctx (Read-SafeText $full "") $ct
                }
            } else {
                Send-Response $ctx '{"error":"not_found"}' "application/json" 404
            }
        }
        else {
            Send-Response $ctx '{"error":"not_found"}' "application/json" 404
        }
    } catch {}
}


