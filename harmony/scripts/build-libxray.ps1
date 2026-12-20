# Cross-compiles libXray (https://github.com/XTLS/libXray, tag v26.7.28) into
# entry/src/main/cpp/prebuilt/arm64-v8a/libxray.so with an ohos-go toolchain.
#
# Prerequisites (see harmony/README.md):
#   - $Toolchain\ohos-go is an ohos-go Go distribution (GOOS=openharmony, GOARCH=arm64)
#   - $Toolchain\ohos-clang.bat / ohos-clangxx.bat wrap the OpenHarmony NDK clang
#   - $LibXrayDir holds the libXray source tree (./cgo_bridge package)
param(
  [string]$Toolchain = 'D:\HarmonyOS\toolchains',
  [string]$LibXrayDir = ''
)
$ErrorActionPreference = 'Continue'
if (-not $LibXrayDir) { $LibXrayDir = Join-Path $Toolchain 'libXray' }

$tool = $Toolchain
$env:GOROOT = "$tool\ohos-go"
$env:GOTOOLCHAIN = 'local'
$env:GOOS = 'openharmony'
$env:GOARCH = 'arm64'
$env:CGO_ENABLED = '1'
$env:CC = "$tool\ohos-clang.bat"
$env:CXX = "$tool\ohos-clangxx.bat"
$env:CGO_CFLAGS = '-O2 -ftls-model=global-dynamic'
$env:GOPROXY = 'https://proxy.golang.org,direct'
$env:GOMODCACHE = "$tool\gomodcache"
$env:GOCACHE = "$tool\gocache"
$env:GOPATH = "$tool\gopath"
$env:GOFLAGS = '-mod=mod'

$repoRoot = Split-Path -Parent $PSScriptRoot
$outDir = Join-Path $repoRoot 'entry\src\main\cpp\prebuilt\arm64-v8a'
New-Item -ItemType Directory -Force $outDir | Out-Null
$outFile = Join-Path $outDir 'libxray.so'

Push-Location $LibXrayDir
try {
  & "$tool\ohos-go\bin\go.exe" build -buildvcs=false -trimpath -buildmode=c-shared '-ldflags=-s -w -checklinkname=0' -o $outFile ./cgo_bridge 2>&1 | Select-Object -Last 30
  "exit=$LASTEXITCODE"
} finally {
  Pop-Location
}
# c-shared also emits a Go-generated header next to the library; only the .so is packaged.
Remove-Item (Join-Path $outDir 'libxray.h') -ErrorAction SilentlyContinue
if (Test-Path $outFile) { "size {0:N1}MB" -f ((Get-Item $outFile).Length / 1MB) }
