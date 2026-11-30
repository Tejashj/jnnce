# Safely generate native Android, iOS, Web, and Windows runners without losing custom PharmaLead code.
$ErrorActionPreference = "Stop"

$BackupDir = Join-Path $env:TEMP "pharmalead_mobile_backup"
New-Item -ItemType Directory -Force -Path $BackupDir | Out-Null

$ProtectedFiles = @(
    @{ Src = "pubspec.yaml"; Name = "pubspec.yaml" },
    @{ Src = "lib\main.dart"; Name = "main.dart" },
    @{ Src = "test\widget_test.dart"; Name = "widget_test.dart" },
    @{ Src = "android\app\src\main\AndroidManifest.xml"; Name = "AndroidManifest.xml" },
    @{ Src = "ios\Runner\Info.plist"; Name = "Info.plist" }
)

foreach ($item in $ProtectedFiles) {
    if (Test-Path $item.Src) {
        Copy-Item $item.Src (Join-Path $BackupDir $item.Name) -Force
    }
}

Write-Host "Generating Flutter v2 platform runners (android, ios, web, windows)..." -ForegroundColor Cyan
flutter create . --project-name pharmalead_mobile --platforms=android,ios,web,windows

foreach ($item in $ProtectedFiles) {
    $bak = Join-Path $BackupDir $item.Name
    if (Test-Path $bak) {
        Copy-Item $bak $item.Src -Force
    }
}

Write-Host "Fetching dependencies and running Flutter tests..." -ForegroundColor Cyan
flutter pub get
flutter analyze
flutter test
Write-Host "Done! Launch with: flutter run (mobile), flutter run -d chrome (web), or flutter run -d windows (desktop)." -ForegroundColor Green
