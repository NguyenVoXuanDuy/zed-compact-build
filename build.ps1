$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true

$builderRoot = $PSScriptRoot
$workspaceRoot = Split-Path -Parent $builderRoot
$sourceRoot = Join-Path $workspaceRoot 'source'
$bundleRoot = Join-Path $workspaceRoot 'bundle'
$manifestPath = Join-Path $builderRoot 'manifest.json'
$manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
$patchPath = Join-Path $builderRoot 'compact-tool-activity.patch'

if ((Get-FileHash -LiteralPath $patchPath -Algorithm SHA256).Hash -ne $manifest.patch_sha256) {
    throw 'The patch checksum does not match the reviewed patch.'
}
if ((Get-PSDrive C).Free -lt 30GB) {
    throw 'The build runner has less than 30 GB free; no build was started.'
}

$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
$vsRoot = & $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (-not $vsRoot) { throw 'The Windows C++ build tools are unavailable.' }
$originalLocation = Get-Location
& (Join-Path $vsRoot 'Common7/Tools/Launch-VsDevShell.ps1') -Arch amd64 -HostArch amd64 -SkipAutomaticLocation
Set-Location -LiteralPath $originalLocation
rustup toolchain install $env:RUSTUP_TOOLCHAIN --profile minimal --component rustfmt

Push-Location -LiteralPath $sourceRoot
try {
    if ((git rev-parse HEAD).Trim() -ne $manifest.base_sha) {
        throw 'The source revision is different from the reviewed official revision.'
    }
    git apply --check $patchPath
    git apply $patchPath
    git diff --check
    if (git diff --name-only -- Cargo.toml Cargo.lock rust-toolchain.toml .cargo script .github) {
        throw 'The feature patch unexpectedly changes dependencies or build scripts.'
    }
    $changedRust = @(git diff --name-only -- '*.rs')
    rustfmt --edition 2024 --config skip_children=true --check @changedRust

    cargo build --locked --profile release-fast --package zed --bin zed --target x86_64-pc-windows-msvc
    New-Item -ItemType Directory -Path $bundleRoot -Force | Out-Null
    $binaryRoot = Join-Path $env:CARGO_TARGET_DIR 'x86_64-pc-windows-msvc/release-fast'
    Copy-Item -LiteralPath (Join-Path $binaryRoot 'zed.exe') -Destination (Join-Path $bundleRoot 'Zed.exe')
    foreach ($supportFile in @('conpty.dll', 'OpenConsole.exe')) {
        $supportPath = Join-Path $binaryRoot $supportFile
        if (Test-Path -LiteralPath $supportPath) {
            Copy-Item -LiteralPath $supportPath -Destination $bundleRoot
        }
    }

    cargo test --locked --profile release-fast --package agent_ui --lib test_collapse_tool_activity --target x86_64-pc-windows-msvc -- --nocapture 2>&1 | Tee-Object -FilePath (Join-Path $bundleRoot 'tests.txt')
    Copy-Item -LiteralPath $manifestPath -Destination $bundleRoot
    Copy-Item -LiteralPath $patchPath -Destination $bundleRoot
    Copy-Item -LiteralPath (Join-Path $builderRoot 'README.md') -Destination $bundleRoot
    Copy-Item -LiteralPath (Join-Path $sourceRoot 'LICENSE-GPL') -Destination $bundleRoot
}
finally {
    Pop-Location
}

# Scan on the disposable build runner. This does not change the user's security settings.
$defenderService = Get-Service WinDefend -ErrorAction Stop
if ($defenderService.Status -ne 'Running') {
    Set-Service -Name WinDefend -StartupType Manual
    Start-Service -Name WinDefend
}
Update-MpSignature
$scanStarted = Get-Date
Start-MpScan -ScanType CustomScan -ScanPath $bundleRoot
$detections = @(Get-MpThreatDetection | Where-Object { $_.InitialDetectionTime -ge $scanStarted })
if ($detections.Count -gt 0) {
    throw 'Microsoft Defender detected a threat in the generated bundle.'
}
$scannerStatus = Get-MpComputerStatus
if (-not $scannerStatus.AntivirusEnabled) {
    throw 'Microsoft Defender did not report an enabled antivirus engine.'
}
@{
    scanned_at_utc = (Get-Date).ToUniversalTime().ToString('o')
    scanner = 'Microsoft Defender'
    engine_version = $scannerStatus.AMEngineVersion
    signature_version = $scannerStatus.AntivirusSignatureVersion
    detections = $detections.Count
    note = 'A scan and source review reduce risk; neither proves the absence of malware.'
} | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $bundleRoot 'scan.json') -Encoding utf8
Get-ChildItem -LiteralPath $bundleRoot -File |
    Get-FileHash -Algorithm SHA256 |
    Select-Object @{Name='file';Expression={Split-Path -Leaf $_.Path}}, Hash |
    ConvertTo-Json |
    Set-Content -LiteralPath (Join-Path $bundleRoot 'sha256.json') -Encoding utf8
