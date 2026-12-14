# tools/package_release.ps1
# 打发行包：把项目压成 .love（排除开发工具），可选再拼成 exe。
#
# 用法：
#   pwsh -File tools/package_release.ps1                 # 只出 .love
#   pwsh -File tools/package_release.ps1 -Exe            # .love + 拼接 exe
#
# 为什么这么做：core/dev_gate.lua 用「包内有没有 dev/selftest.lua」判断开发/发行状态，
# 所以发行包里必须不含 dev/。DebugOverlay / AssetViewer / F3 / F4 / --smoke 都会因此自动消失。

param(
    [string]$ProjectRoot = (Split-Path $PSScriptRoot -Parent),
    [string]$OutDir = "",
    [switch]$Exe,
    [string]$LoveExe = "E:\Programs\LOVE\love.exe"
)

$ErrorActionPreference = "Stop"

if (-not $OutDir) { $OutDir = Join-Path $ProjectRoot "build" }

# 版本号来自项目根的 VERSION 文件，产物命名沿用老习惯：firstgame_verX.Y.Z.exe
$versionFile = Join-Path $ProjectRoot "VERSION"
if (-not (Test-Path $versionFile)) { throw "缺 VERSION 文件（里面写版本号，例如 0.2.0）" }
$version = (Get-Content $versionFile -Raw).Trim().Split("`n")[0].Trim()
if (-not $version) { throw "VERSION 文件是空的" }
$artifactName = "firstgame_ver$version"

# 不进发行包的东西：开发工具、文档、构建产物、版本库
$excludeNames = @(
    ".git", ".gitignore", ".vscode", ".idea",
    "dev",
    "tools",
    "build",
    "Project_Code_Dump.txt",
    "REFACTOR_PLAN.md",
    "context.py"
)
$excludePatterns = @("*.zip", "*.love", "*.exe", "*.tmp", "*.bak", "*.new")

function Should-Exclude([string]$relPath) {
    $parts = $relPath -split '[\\/]'
    foreach ($p in $parts) {
        if ($excludeNames -contains $p) { return $true }
        foreach ($pat in $excludePatterns) {
            if ($p -like $pat) { return $true }
        }
    }
    return $false
}

Write-Host "[package] 项目: $ProjectRoot"
if (-not (Test-Path (Join-Path $ProjectRoot "main.lua"))) {
    throw "没找到 main.lua，`$ProjectRoot 指错了？"
}

New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$stage = Join-Path $env:TEMP ("pkg_" + [guid]::NewGuid().ToString("N").Substring(0, 8))
New-Item -ItemType Directory -Force -Path $stage | Out-Null

# 1. 拷进临时目录（按排除清单过滤）
$copied = 0
Get-ChildItem -LiteralPath $ProjectRoot -Recurse -File -Force | ForEach-Object {
    $rel = $_.FullName.Substring($ProjectRoot.Length + 1)
    if (Should-Exclude $rel) { return }
    $dest = Join-Path $stage $rel
    New-Item -ItemType Directory -Force -Path (Split-Path $dest -Parent) | Out-Null
    Copy-Item -LiteralPath $_.FullName -Destination $dest
    $copied++
}
Write-Host "[package] 已收集 $copied 个文件"

# 2. 安检：绝对不能带 dev/
$devInStage = Get-ChildItem -Path $stage -Recurse -Directory -Filter "dev" -ErrorAction SilentlyContinue
if ($devInStage) { throw "发行包里混进了 dev/ 目录：$($devInStage.FullName -join ', ')" }
if (-not (Test-Path (Join-Path $stage "core\dev_gate.lua"))) {
    throw "发行包缺 core/dev_gate.lua（这个文件必须留在包里）"
}

# 3. 压成 .love（.love 就是 zip，根目录直接是 main.lua）
$lovePath = Join-Path $OutDir "$artifactName.love"
if (Test-Path $lovePath) { Remove-Item $lovePath -Force }
$zipPath = $lovePath + ".zip"
Add-Type -AssemblyName System.IO.Compression.FileSystem
[System.IO.Compression.ZipFile]::CreateFromDirectory(
    $stage, $zipPath,
    [System.IO.Compression.CompressionLevel]::Optimal,
    $false)
Move-Item $zipPath $lovePath -Force
Remove-Item $stage -Recurse -Force

$sizeMb = [math]::Round((Get-Item $lovePath).Length / 1MB, 1)
Write-Host "[package] 生成 $lovePath ($sizeMb MB)"

# 4. 可选：拼成独立 exe（沿用 E:\Programs\LOVE\build.bat 的老做法）
if ($Exe) {
    if (-not (Test-Path $LoveExe)) { throw "love.exe 不在：$LoveExe" }
    $exePath = Join-Path $OutDir "$artifactName.exe"
    if (Test-Path $exePath) { Remove-Item $exePath -Force }
    $fs = [System.IO.File]::Create($exePath)
    foreach ($part in @($LoveExe, $lovePath)) {
        $bytes = [System.IO.File]::ReadAllBytes($part)
        $fs.Write($bytes, 0, $bytes.Length)
    }
    $fs.Close()
    Write-Host "[package] 生成 $exePath"
}

Write-Host "[package] 完成。验证方式："
Write-Host "  & '$LoveExe' '$lovePath' --smoke   # 应打印「包内无开发工具」并正常进标题"
