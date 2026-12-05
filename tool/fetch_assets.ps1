# 拉取编译所需的大二进制（模型 + sherpa-onnx AAR）
#
# 这两个文件太大，不放进 Git 仓库：
#   android/app/libs/sherpa-onnx.aar            约 50 MB
#   android/app/src/main/assets/sherpa-zh/*.onnx 约 160 MB
#
# 用法：pwsh -File tool\fetch_assets.ps1
$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$cache = Join-Path $root '.cache'
$libs = Join-Path $root 'android\app\libs'
$assets = Join-Path $root 'android\app\src\main\assets\sherpa-zh'
New-Item -ItemType Directory -Force $cache, $libs, $assets | Out-Null

$modelUrl = 'https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/sherpa-onnx-streaming-zipformer-zh-int8-2025-06-30.tar.bz2'
$aarUrl = 'https://github.com/k2-fsa/sherpa-onnx/releases/download/v2.0.3/sherpa-onnx-2.0.3.aar'
$modelTar = Join-Path $cache 'sherpa-zh-int8.tar.bz2'
$aarPath = Join-Path $libs 'sherpa-onnx.aar'

function Get-Remote([string]$url, [string]$path) {
    if (Test-Path $path) {
        Write-Host "已存在，跳过下载：$path"
        return
    }
    Write-Host "下载 $url"
    & curl.exe -L --fail --retry 3 --retry-delay 2 -o $path $url
    if ($LASTEXITCODE -ne 0) { throw "下载失败：$url" }
}

Get-Remote $aarUrl $aarPath

$files = @('encoder.int8.onnx', 'decoder.onnx', 'joiner.int8.onnx', 'tokens.txt')
$modelReady = $true
foreach ($f in $files) {
    if (-not (Test-Path (Join-Path $assets $f))) { $modelReady = $false }
}
if (-not $modelReady) {
    Get-Remote $modelUrl $modelTar
    $tmp = Join-Path $cache 'sherpa-zh-extract'
    if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
    New-Item -ItemType Directory -Force $tmp | Out-Null
    Write-Host '解包模型…'
    & tar.exe -xjf $modelTar -C $tmp
    if ($LASTEXITCODE -ne 0) { throw '解包失败，确认 Windows 自带 tar 可用' }
    $src = Get-ChildItem $tmp -Directory | Select-Object -First 1
    foreach ($f in $files) {
        Copy-Item -Force (Join-Path $src.FullName $f) (Join-Path $assets $f)
    }
    Remove-Item $tmp -Recurse -Force
} else {
    Write-Host '模型文件已存在，跳过'
}

Write-Host ''
Write-Host '资产就绪：'
Get-Item $aarPath, (Join-Path $assets 'encoder.int8.onnx') |
    Select-Object Name, @{n = 'MB'; e = { [math]::Round($_.Length / 1MB, 1) } } |
    Format-Table -AutoSize
