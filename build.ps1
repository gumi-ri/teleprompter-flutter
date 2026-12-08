# 一键构建：PC 端 exe + Android APK
# 用法： 右键“使用 PowerShell 运行”，或  .\build.ps1
$ErrorActionPreference = 'Stop'

$env:FLUTTER_STORAGE_BASE_URL = 'https://storage.flutter-io.cn'
$env:PUB_HOSTED_URL = 'https://pub.flutter-io.cn'
$env:JAVA_HOME = 'C:\dev\jdk\jdk-17.0.2'
$env:ANDROID_HOME = 'C:\dev\android-sdk'
$env:ANDROID_SDK_ROOT = 'C:\dev\android-sdk'
$env:Path = "C:\dev\flutter\bin;$($env:JAVA_HOME)\bin;C:\dev\android-sdk\platform-tools;" + $env:Path

Set-Location $PSScriptRoot

Write-Host '[1/3] pub get' -ForegroundColor Cyan
flutter pub get

Write-Host '[2/3] build windows (PC 提词端)' -ForegroundColor Cyan
flutter build windows --release

$pcOut = Join-Path $PSScriptRoot 'dist\pc'
if (Test-Path $pcOut) { Remove-Item $pcOut -Recurse -Force }
New-Item -ItemType Directory -Force $pcOut | Out-Null
Copy-Item -Recurse -Force (Join-Path $PSScriptRoot 'build\windows\x64\runner\Release\*') $pcOut
Copy-Item -Force (Join-Path $PSScriptRoot 'README.md') (Join-Path $pcOut 'README.md')

$verLine = (Select-String -Path (Join-Path $PSScriptRoot 'pubspec.yaml') -Pattern '^version:').Line
$ver = $verLine.Split(':')[1].Trim().Split('+')[0]

Write-Host '[3/3] build apk (手机控制端)' -ForegroundColor Cyan
flutter build apk --release --target lib/controller/main_controller.dart --target-platform android-arm64,android-arm

$apk = Join-Path $PSScriptRoot 'build\app\outputs\flutter-apk\app-release.apk'
$apkDir = Join-Path $PSScriptRoot 'dist\apk'
New-Item -ItemType Directory -Force $apkDir | Out-Null
Copy-Item -Force $apk (Join-Path $apkDir "提词器控制端-$ver.apk")

# 打包分发
$packDir = Join-Path $PSScriptRoot "dist\pack\提词器-PC端-$ver"
if (Test-Path $packDir) { Remove-Item $packDir -Recurse -Force }
New-Item -ItemType Directory -Force $packDir | Out-Null
Copy-Item -Recurse -Force (Join-Path $pcOut '*') $packDir
$zip = Join-Path $PSScriptRoot "dist\提词器-PC端-$ver.zip"
if (Test-Path $zip) { Remove-Item $zip -Force }
Compress-Archive -Path $packDir -DestinationPath $zip -CompressionLevel Optimal

Write-Host ''
Write-Host '完成：' -ForegroundColor Green
Write-Host "  PC   -> $pcOut\teleprompter.exe"
Write-Host "  ZIP  -> $zip"
Write-Host "  APK  -> $apkDir\提词器控制端-$ver.apk"
