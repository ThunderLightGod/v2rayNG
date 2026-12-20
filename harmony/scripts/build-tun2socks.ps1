# Cross-compiles entry/src/main/cpp/tun2socks_adapter into
# entry/src/main/cpp/prebuilt/<Abi>/libtun2socks.so with an ohos-go toolchain.
#
# The go module cache is read-only, so gVisor is copied to $Toolchain\work and
# patched there: HarmonyOS VPN file descriptors reject Fstat, which makes
# gVisor's fdbased endpoint misdetect the TUN fd as a socket. The patch forces
# the generic non-socket Readv dispatcher. The temporary `replace` directive in
# the adapter's go.mod is removed again in the finally block.
param(
  [string]$Toolchain = 'D:\HarmonyOS\toolchains',
  [ValidateSet('arm64-v8a', 'x86_64')]
  [string]$Abi = 'arm64-v8a'
)
$ErrorActionPreference = 'Continue'
$tool = $Toolchain
$goarch = if ($Abi -eq 'x86_64') { 'amd64' } else { 'arm64' }
$ccSuffix = if ($Abi -eq 'x86_64') { "ohos-clang-$Abi.bat" } else { 'ohos-clang.bat' }
$cxxSuffix = if ($Abi -eq 'x86_64') { "ohos-clangxx-$Abi.bat" } else { 'ohos-clangxx.bat' }
$repoRoot = Split-Path -Parent $PSScriptRoot
$adapter = Join-Path $repoRoot 'entry\src\main\cpp\tun2socks_adapter'
$outDir = Join-Path $repoRoot "entry\src\main\cpp\prebuilt\$Abi"
$work = "$tool\work"
New-Item -ItemType Directory -Force $outDir, $work | Out-Null

$env:GOROOT = "$tool\ohos-go"
$env:GOTOOLCHAIN = 'local'
$env:GOOS = 'openharmony'
$env:GOARCH = $goarch
$env:CGO_ENABLED = '1'
$env:CC = "$tool\$ccSuffix"
$env:CXX = "$tool\$cxxSuffix"
$env:CGO_CFLAGS = '-O2 -ftls-model=global-dynamic'
$env:GOPROXY = 'https://goproxy.cn,direct'
$env:GOMODCACHE = "$tool\gomodcache"
$env:GOCACHE = "$tool\gocache"
$env:GOPATH = "$tool\gopath"
$env:GOFLAGS = '-mod=mod'
$go = "$tool\ohos-go\bin\go.exe"

Push-Location $adapter
try {
  & $go mod download gvisor.dev/gvisor 2>&1 | Select-Object -Last 3
  $ver = (& $go list -m -f '{{.Version}}' gvisor.dev/gvisor).Trim()
  "gvisor version: $ver"
  $modDir = "$env:GOMODCACHE\gvisor.dev\gvisor@$ver"
  $patched = "$work\gvisor-patched"
  if (Test-Path $patched) { attrib -R "$patched\*" /S /D | Out-Null; Remove-Item $patched -Recurse -Force }
  Copy-Item $modDir $patched -Recurse
  & attrib.exe -R "$patched\*" /S /D | Out-Null
  $endpoint = "$patched\pkg\tcpip\link\fdbased\endpoint.go"
  $text = [IO.File]::ReadAllText($endpoint)
  $pattern = '(?s)func isSocketFD\(fd int\) \(bool, error\) \{.*?\n\}'
  $replacement = @"
func isSocketFD(fd int) (bool, error) {
	// HarmonyOS VPN fds reject Fstat while readv/writev works. Force the
	// generic non-socket Readv dispatcher used by gVisor's fdbased endpoint.
	return false, nil
}
"@
  if ($text -notmatch $pattern) { throw 'isSocketFD not found in gvisor endpoint.go' }
  $newText = [regex]::Replace($text, $pattern, $replacement)
  [IO.File]::WriteAllText($endpoint, $newText)
  "patched gvisor isSocketFD"
  $patchedFwd = $patched -replace '\\', '/'
  & $go mod edit "-replace=gvisor.dev/gvisor=$patchedFwd"
  & $go build -buildvcs=false -trimpath -buildmode=c-shared '-ldflags=-s -w -checklinkname=0' -o "$outDir\libtun2socks.so" . 2>&1 | Select-Object -Last 25
  "build exit=$LASTEXITCODE"
} finally {
  & $go mod edit '-dropreplace=gvisor.dev/gvisor' | Out-Null
  Pop-Location
}
# c-shared also emits a Go-generated header next to the library; only the .so is packaged.
Remove-Item (Join-Path $outDir 'libtun2socks.h') -ErrorAction SilentlyContinue
if (Test-Path "$outDir\libtun2socks.so") { "size {0:N1}MB" -f ((Get-Item "$outDir\libtun2socks.so").Length / 1MB) }
