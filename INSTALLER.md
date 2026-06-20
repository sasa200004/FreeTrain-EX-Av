# FreeTrain EX Av installer

The selectable-destination installer is generated at:

`dist/FreeTrainEXAv-Setup.exe`

It contains the standard core bundle only: 88 plugin directories selected from
the historical `core.ftprofile.xml` distribution profile.

## Behavior

- Default installation directory: `%LOCALAPPDATA%\Programs\FreeTrain EX Av`
- A different writable directory can be selected with the Browse button.
- The destination is write-tested before any files are extracted.
- The UI has destination, live progress, and completion pages.
- Payload extraction runs on a background thread so the window remains responsive.
- Progress percentage, the current file, an activity log, and cancellation are provided.
- A per-user Start Menu shortcut is optional.
- The game stores settings, window state, MRU data, and startup logs under
  `%LOCALAPPDATA%\FreeTrainEXAv`, not beside the executable.
- Existing legacy options and MRU files beside the executable can still be read
  for migration, but all subsequent saves go to the per-user directory.

## Rebuild

From the `test2` directory:

```powershell
.\build.ps1 -Configuration Release
.\installer\build-installer.ps1
```

The package is built with the Windows IExpress component and is not digitally
signed. Windows may therefore show an unknown-publisher warning until a code
signing certificate is used.

## External-machine prerequisites

The current package is intended for modern Windows installations with Windows
PowerShell 5.1 and .NET Framework 4.x. The legacy `DirectXWrapper.dll` also has
an x86 Microsoft Visual C++ 2008 CRT dependency (`MSVCR90.dll`, `MSVCP90.dll`,
and `MSVCM90.dll`). If it is missing, setup offers to download the official
Microsoft x86 redistributable, verifies both its fixed SHA-256 digest and its
Microsoft Authenticode signature, and starts its elevated installer. An internet
connection is therefore required on a clean machine unless the runtime was
installed beforehand.
