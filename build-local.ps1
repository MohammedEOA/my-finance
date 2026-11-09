# Builds the app on this Windows PC with the same permanent key as GitHub,
# so the APK installs over any version already on the phone.
# Usage (PowerShell, inside the project folder):   .\build-local.ps1
$ErrorActionPreference = "Stop"
$keys = "C:\dev\keys"
$jks = Join-Path $keys "release.jks"
$passFile = Join-Path $keys "password.txt"
if (-not (Test-Path $jks) -or -not (Test-Path $passFile)) {
  Write-Host "Signing key not found in $keys. See docs/local-build.md, step 6." -ForegroundColor Red
  exit 1
}
$env:ANDROID_KEYSTORE_PATH = $jks
$env:ANDROID_KEYSTORE_PASSWORD = (Get-Content $passFile -Raw).Trim()
$env:ANDROID_KEY_ALIAS = "myfinance"

# Same version number as the newest GitHub build: the phone accepts it,
# and the next GitHub build (one higher) still installs over it.
git fetch --tags --quiet
$n = (git tag --list "build-*" | ForEach-Object { [int]($_ -replace "build-", "") } | Measure-Object -Maximum).Maximum
if (-not $n) { $n = 1 }

flutter pub get
flutter build apk --release --build-number=$n
$out = Join-Path ([Environment]::GetFolderPath("Desktop")) "my-finance-local.apk"
Copy-Item "build\app\outputs\flutter-apk\app-release.apk" $out -Force
Write-Host "Done: $out" -ForegroundColor Green
