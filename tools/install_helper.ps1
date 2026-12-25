param([string]$SuiteRoot = "")
$ErrorActionPreference = "Stop"

if (-not $SuiteRoot) { $SuiteRoot = Split-Path -Parent $PSScriptRoot }
$SuiteRoot = $SuiteRoot.Trim().Trim('"', "'").TrimEnd('\', '/')
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

$leRoot = ""
while (-not $leRoot) {
    Write-Host "Paste your FC 26 Live Editor folder path (the folder containing launcher.exe and 'lua')," -ForegroundColor Cyan
    Write-Host "or just press [Enter] to open the Windows folder browser:" -ForegroundColor Cyan
    $typed = Read-Host "Live Editor folder"
    if ($typed -and $typed.Trim()) {
        $cand = $typed.Trim().Trim('"', "'").TrimEnd('\', '/')
        if (Test-Path $cand -PathType Leaf) {
            $cand = Split-Path -Parent $cand
        }
        if (Test-Path $cand -PathType Container) {
            $leRoot = $cand.TrimEnd('\', '/')
        } else {
            Write-Host "[!] Folder not found: $cand" -ForegroundColor Yellow
            Write-Host "    Tip: Right-click your Live Editor folder in Explorer -> 'Copy as path', then paste here.`n" -ForegroundColor DarkGray
        }
    } else {
        Add-Type -AssemblyName System.Windows.Forms
        $dlg = New-Object System.Windows.Forms.OpenFileDialog
        $dlg.Title           = "Open your FC 26 Live Editor folder and click 'Open' (contains launcher.exe & lua)"
        $dlg.ValidateNames   = $false
        $dlg.CheckFileExists = $false
        $dlg.CheckPathExists = $true
        $dlg.FileName        = "Select Live Editor Folder"
        if ($dlg.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK -or -not $dlg.FileName) {
            Write-Host "Installation cancelled." -ForegroundColor Yellow
            exit 1
        }
        $leRoot = (Split-Path -Parent $dlg.FileName).TrimEnd('\', '/')
    }
}
Write-Host "  Selected folder: $leRoot" -ForegroundColor Gray
$luaDir = Join-Path $leRoot "lua"
if (-not (Test-Path $luaDir -PathType Container)) {
    Write-Host "[!] Warning: No 'lua' subfolder found in: $leRoot" -ForegroundColor Yellow
    $confirm = Read-Host "Are you sure this is your FC 26 Live Editor folder? Type Y to continue"
    if ($confirm -notmatch '^[Yy]') {
        Write-Host "Installation cancelled. Please re-run Install.bat and pick your Live Editor folder." -ForegroundColor Yellow
        exit 1
    }
}

$autorunDir = Join-Path $leRoot "lua\autorun"
$backupDir  = Join-Path $autorunDir "_backup"
New-Item -ItemType Directory -Force -Path $autorunDir | Out-Null

$luaScripts = @(
    (Join-Path $SuiteRoot "story_engine\fc26_story_bridge.lua"),
    (Join-Path $SuiteRoot "world_evolution\fc26_world_evolution.lua")
)

foreach ($src in $luaScripts) {
    if (-not (Test-Path $src -PathType Leaf)) {
        Write-Host "[ERROR] Missing script: $src" -ForegroundColor Red
        exit 1
    }
    $fname = Split-Path -Leaf $src
    $dst   = Join-Path $autorunDir $fname
    if (Test-Path $dst -PathType Leaf) {
        New-Item -ItemType Directory -Force -Path $backupDir | Out-Null
        Copy-Item $dst (Join-Path $backupDir "$fname.bak") -Force
    }
    Copy-Item $src $dst -Force
    Write-Host "  [OK] Installed $fname -> $autorunDir" -ForegroundColor Green
}

# Save suite root path so fc26_story_bridge.lua can locate dashboard_server.ps1 dynamically
$storyDir = Join-Path $env:USERPROFILE "Documents\FC26_StoryEngine"
New-Item -ItemType Directory -Force -Path $storyDir | Out-Null
[System.IO.File]::WriteAllText((Join-Path $storyDir "suite_root.txt"), $SuiteRoot, $utf8NoBom)
Write-Host "  [OK] Saved install path -> $storyDir\suite_root.txt" -ForegroundColor Green

# Ensure empty custom_assets folders exist
New-Item -ItemType Directory -Force -Path (Join-Path $SuiteRoot "custom_assets\faces")  | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $SuiteRoot "custom_assets\badges") | Out-Null
Write-Host "  [OK] Verified custom_assets\faces and custom_assets\badges" -ForegroundColor Green

# Create Desktop shortcut to Start_Dashboard.bat
try {
    $desktop  = [Environment]::GetFolderPath("Desktop")
    $lnkPath  = Join-Path $desktop "Dugout.lnk"
    $startBat = Join-Path $SuiteRoot "Start_Dashboard.bat"
    $icoPath  = Join-Path $SuiteRoot "tools\dugout.ico"
    $wsh      = New-Object -ComObject WScript.Shell
    $sc       = $wsh.CreateShortcut($lnkPath)
    $sc.TargetPath       = $startBat
    $sc.WorkingDirectory = $SuiteRoot
    $sc.Description      = "Launch Dugout (http://localhost:8726)"
    if (Test-Path $icoPath) { $sc.IconLocation = "$icoPath,0" }
    $sc.Save()
    Write-Host "  [OK] Created Desktop shortcut: Dugout" -ForegroundColor Green
} catch {
    Write-Host "  [!] Could not create Desktop shortcut (you can still run Start_Dashboard.bat directly)." -ForegroundColor Yellow
}

Write-Host "`n=========================================================" -ForegroundColor Green
Write-Host "  INSTALL COMPLETE!" -ForegroundColor Green
Write-Host "  Next steps:" -ForegroundColor White
Write-Host "   1. Launch FC 26 through Live Editor and load your Career Save." -ForegroundColor White
Write-Host "   2. Double-click 'Dugout' on your Desktop (or Start_Dashboard.bat)." -ForegroundColor White
Write-Host "=========================================================" -ForegroundColor Green