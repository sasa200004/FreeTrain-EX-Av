# FreeTrain EX Av modernization

This tree combines the surviving FreeTrain EX Av 2.1.1.12 source snapshot
(`trunk-r115`) with the matching released game and plugin assets.

## Current compatibility target

- Windows 10/11
- .NET Framework 4 runtime
- x86 process, required by the existing mixed-mode `DirectXWrapper.dll`
- Original save-data and plugin format retained

The first modernization milestone deliberately keeps the original rendering and
plugin ABI. This makes the game buildable with the .NET Framework tools included
with Windows without forcing a flag-day rewrite of DirectDraw, serialization, and
all binary plugins.

## Build

Run from Windows PowerShell:

```powershell
.\build.ps1
```

The runnable package is produced in `artifacts\FreeTrain`.

The build script uses the installed 32-bit .NET Framework 4 MSBuild, builds the
managed executable and core libraries as x86, enables CLR 2 mixed-mode activation
for the historical DirectX wrapper, then combines the output with the preserved
runtime resources and plugins.

## Next migration boundary

A future move to modern .NET (8 or later) requires replacing the C++/CLI
DirectDraw wrapper and auditing BinaryFormatter-based saves. Keeping that work
separate prevents breaking existing saves and plugins during source recovery.
