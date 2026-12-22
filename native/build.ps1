# Windows x64. All downloaded build dependencies stay inside the workspace.
param([string] $Output = 'FastMOTE.exe', [switch] $March)
$ErrorActionPreference = 'Stop'
if ($March -and !$PSBoundParameters.ContainsKey('Output')) { $Output = 'scratch/FastMOTE-march.exe' }
Set-Location (Split-Path -Parent $PSScriptRoot)
function Assert-LastBuildStep([string] $name) {
    if ($LASTEXITCODE -ne 0) { throw "$name failed with code $LASTEXITCODE" }
}
if (!(Test-Path node_modules/vite)) { npm.cmd ci; Assert-LastBuildStep 'npm ci' }
New-Item -ItemType Directory -Force scratch/sdk, scratch/spv | Out-Null
$qjs = 'scratch/sdk/qjs.tgz'
if (!(Test-Path $qjs)) {
    curl.exe -fLsS --retry 3 -o $qjs 'https://codeload.github.com/quickjs-ng/quickjs/tar.gz/refs/tags/v0.11.0'
    Assert-LastBuildStep 'QuickJS download'
}
$hash = [System.Security.Cryptography.SHA256]::Create()
$stream = [System.IO.File]::OpenRead((Resolve-Path $qjs).Path)
try { $digest = [BitConverter]::ToString($hash.ComputeHash($stream)).Replace('-', '') }
finally { $stream.Dispose(); $hash.Dispose() }
if ($digest -ne 'B456E6AA05522EED9CBF9DEC1E947BA1BA6578FD09386391E581339DDABAA641') {
    throw 'Unexpected QuickJS archive'
}
if (!(Test-Path scratch/sdk/quickjs-0.11.0/quickjs.c)) {
    tar.exe -xf $qjs -C scratch/sdk
    Assert-LastBuildStep 'QuickJS extraction'
}
$env:RUSTUP_HOME = "$pwd\scratch\rustup"
$env:CARGO_TARGET_DIR = "$pwd\scratch\compiler"
$env:RUSTUP_TOOLCHAIN = '1.95.0'
if (!(Test-Path "$env:RUSTUP_HOME\toolchains\1.95.0-x86_64-pc-windows-msvc\bin\rustc.exe")) {
    rustup toolchain install 1.95.0 --profile minimal --no-self-update
    Assert-LastBuildStep 'Rust toolchain'
}
cargo build --manifest-path native/shaders/Cargo.toml --locked
Assert-LastBuildStep 'Offline shader compiler'
$variants = @()
if ($March) { $variants += '--march' }
& .\scratch\compiler\debug\mote-spirv.exe scratch/spv @variants
Assert-LastBuildStep 'SPIR-V generation'
foreach ($stage in (Get-ChildItem scratch/spv/*.spv)) {
    spirv-val --target-env vulkan1.3 $stage.FullName
    Assert-LastBuildStep $stage.Name
}
Copy-Item -LiteralPath scratch/sdk/quickjs-0.11.0/LICENSE -Destination scratch/spv/LICENSE-QuickJS.txt
Copy-Item -LiteralPath src/gpu/LICENSE-pmndrs-upscaler.txt -Destination scratch/spv/LICENSE-pmndrs-upscaler.txt
Copy-Item -LiteralPath LICENSE -Destination scratch/spv/LICENSE-FastMOTE.txt
Copy-Item -LiteralPath public/earth-v1.bin -Destination scratch/spv/earth-v1.bin
Copy-Item -LiteralPath public/earth-data.txt -Destination scratch/spv/earth-data.txt
node native/bundle.mjs
Assert-LastBuildStep 'Render graph'
cmake -S native -B scratch/build -G 'Visual Studio 17 2022' -A x64
Assert-LastBuildStep 'CMake'
# Force MSBuild to relink the embedded render graph and SPIR-V after changes.
(Get-Item native/assets.rc).LastWriteTime = Get-Date
cmake --build scratch/build --config Release --target FastMOTE --parallel 8
Assert-LastBuildStep 'Native Vulkan application'
Copy-Item -LiteralPath scratch/build/Release/FastMOTE.exe -Destination $Output -Force
Write-Output "Ready: $(Resolve-Path -LiteralPath $Output)"
