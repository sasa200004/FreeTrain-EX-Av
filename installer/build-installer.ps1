[CmdletBinding()]
param()

$ErrorActionPreference = "Stop"
$installerRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$testRoot = Split-Path -Parent $installerRoot
$payloadSource = Join-Path $testRoot "artifacts\FreeTrain"
$packageRoot = Join-Path $installerRoot "package"
$payloadStaging = Join-Path $installerRoot "payload-staging"
$payloadZip = Join-Path $packageRoot "payload.zip"
$distRoot = Join-Path $testRoot "dist"
$setupPath = Join-Path $distRoot "FreeTrainEXAv-Setup.exe"
$sedPath = Join-Path $installerRoot "FreeTrainEXAv-Setup.sed"
$iexpress = Join-Path $env:WINDIR "System32\iexpress.exe"

if (-not (Test-Path -LiteralPath (Join-Path $payloadSource "FreeTrain.exe"))) {
    throw "Build output was not found. Run test2\build.ps1 first."
}
if (-not (Test-Path -LiteralPath $iexpress)) {
    throw "IExpress was not found at $iexpress"
}

New-Item -ItemType Directory -Path $packageRoot -Force | Out-Null
New-Item -ItemType Directory -Path $distRoot -Force | Out-Null

$resolvedInstallerRoot = [System.IO.Path]::GetFullPath($installerRoot).TrimEnd('\') + '\'
$resolvedPayloadStaging = [System.IO.Path]::GetFullPath($payloadStaging)
if (-not $resolvedPayloadStaging.StartsWith($resolvedInstallerRoot, [System.StringComparison]::OrdinalIgnoreCase)) {
    throw "Refusing to prepare payload outside the installer directory: $resolvedPayloadStaging"
}
if (Test-Path -LiteralPath $resolvedPayloadStaging) {
    Remove-Item -LiteralPath $resolvedPayloadStaging -Recurse -Force
}
New-Item -ItemType Directory -Path $resolvedPayloadStaging -Force | Out-Null
Copy-Item -Path (Join-Path $payloadSource "*") -Destination $resolvedPayloadStaging -Recurse -Force

# Debug symbols and runtime-generated personal state are never distributable
# payload. The clean-build rule above prevents these files at the source, while
# this filter is a second line of defense for direct installer rebuilds.
Get-ChildItem -LiteralPath $resolvedPayloadStaging -File -Recurse -Filter "*.pdb" |
    Remove-Item -Force
foreach ($privateFile in @(
    "startup-error.log",
    "startup-trace.log",
    "main_window_state.xml",
    "FreeTrain.exe.options",
    "FreeTrain.exe.mru.dat"
)) {
    $privatePath = Join-Path $resolvedPayloadStaging $privateFile
    if (Test-Path -LiteralPath $privatePath) {
        Remove-Item -LiteralPath $privatePath -Force
    }
}

if (Test-Path -LiteralPath $payloadZip) {
    Remove-Item -LiteralPath $payloadZip -Force
}
Compress-Archive -Path (Join-Path $resolvedPayloadStaging "*") -DestinationPath $payloadZip -CompressionLevel Optimal
Remove-Item -LiteralPath $resolvedPayloadStaging -Recurse -Force

$utf8Bom = New-Object System.Text.UTF8Encoding($true)
$installerScript = [System.IO.File]::ReadAllText((Join-Path $installerRoot "Install-FreeTrain.ps1"), [System.Text.Encoding]::UTF8)
[System.IO.File]::WriteAllText((Join-Path $packageRoot "Install-FreeTrain.ps1"), $installerScript, $utf8Bom)
Copy-Item -LiteralPath (Join-Path $installerRoot "run-installer.cmd") -Destination $packageRoot -Force

$sourceDirectory = $packageRoot.TrimEnd('\') + '\'
$sed = @"
[Version]
Class=IEXPRESS
SEDVersion=3

[Options]
PackagePurpose=InstallApp
ShowInstallProgramWindow=1
HideExtractAnimation=0
UseLongFileName=1
InsideCompressed=0
CAB_FixedSize=0
CAB_ResvCodeSigning=0
RebootMode=N
InstallPrompt=
DisplayLicense=
FinishMessage=
TargetName=$setupPath
FriendlyName=FreeTrain EX Av Setup
AppLaunched=run-installer.cmd
PostInstallCmd=<None>
AdminQuietInstCmd=run-installer.cmd
UserQuietInstCmd=run-installer.cmd
SourceFiles=SourceFiles

[SourceFiles]
SourceFiles0=$sourceDirectory

[SourceFiles0]
%FILE0%=
%FILE1%=
%FILE2%=

[Strings]
FILE0="run-installer.cmd"
FILE1="Install-FreeTrain.ps1"
FILE2="payload.zip"
"@
[System.IO.File]::WriteAllText($sedPath, $sed, [System.Text.Encoding]::Unicode)

if (Test-Path -LiteralPath $setupPath) {
    Remove-Item -LiteralPath $setupPath -Force
}
$process = Start-Process -FilePath $iexpress -ArgumentList @("/N", "/Q", $sedPath) -Wait -PassThru
if ($process.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $setupPath)) {
    throw "IExpress failed to create the setup package (exit code $($process.ExitCode))."
}

$setup = Get-Item -LiteralPath $setupPath
$hash = Get-FileHash -LiteralPath $setupPath -Algorithm SHA256
Write-Host "Created $($setup.FullName)"
Write-Host "Size: $($setup.Length) bytes"
Write-Host "SHA256: $($hash.Hash)"
