[CmdletBinding()]
param(
    [ValidateSet("Debug", "Release")]
    [string]$Configuration = "Release"
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$source = Join-Path $root "src"
$output = Join-Path $root "artifacts\FreeTrain"
$msbuild = Join-Path $env:WINDIR "Microsoft.NET\Framework\v4.0.30319\MSBuild.exe"
$framework = Join-Path $env:WINDIR "Microsoft.NET\Framework\v4.0.30319"
$wrapperTarget = Join-Path $source "lib\DirectXWraper\Release\DirectXWrapper.dll"

if (-not (Test-Path -LiteralPath $msbuild)) {
    throw ".NET Framework 4 MSBuild was not found at $msbuild"
}

New-Item -ItemType Directory -Path (Split-Path -Parent $wrapperTarget) -Force | Out-Null
Copy-Item -LiteralPath (Join-Path $root "DirectXWrapper.dll") -Destination $wrapperTarget -Force

# Always build into a clean runtime directory. This prevents logs, personal
# settings, saves, or files from a previous test run from entering a release.
$resolvedRoot = [System.IO.Path]::GetFullPath($root).TrimEnd('\') + '\'
$resolvedOutput = [System.IO.Path]::GetFullPath($output)
if (-not $resolvedOutput.StartsWith($resolvedRoot, [System.StringComparison]::OrdinalIgnoreCase)) {
    throw "Refusing to clean an output directory outside test2: $resolvedOutput"
}
if (Test-Path -LiteralPath $resolvedOutput) {
    Remove-Item -LiteralPath $resolvedOutput -Recurse -Force
}
New-Item -ItemType Directory -Path $resolvedOutput -Force | Out-Null

& $msbuild (Join-Path $source "tools\Driver\Driver.2008.csproj") `
    /t:Rebuild `
    /tv:4.0 `
    "/p:Configuration=$Configuration" `
    /p:Platform=x86 `
    /p:TargetFrameworkVersion=v4.0 `
    "/p:TargetPlatformSdkPath=$framework\" `
    "/p:FrameworkPathOverride=$framework" `
    "/p:OutDir=$output\" `
    /v:minimal

if ($LASTEXITCODE -ne 0) {
    throw "MSBuild failed with exit code $LASTEXITCODE"
}

Copy-Item -LiteralPath (Join-Path $root "plugins") -Destination $output -Recurse -Force
Copy-Item -LiteralPath (Join-Path $root "res") -Destination $output -Recurse -Force

$runtimeFiles = @(
    "COPYING.txt",
    "layout.config",
    "plugin.rnc",
    "readme.txt",
    "readme_ftexav.txt",
    "release.txt"
)

foreach ($file in $runtimeFiles) {
    $path = Join-Path $root $file
    if (Test-Path -LiteralPath $path) {
        Copy-Item -LiteralPath $path -Destination $output -Force
    }
}

Write-Host "Built FreeTrain EX Av to $output"
