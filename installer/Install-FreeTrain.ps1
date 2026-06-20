param(
    [switch]$ValidateOnly,
    [string]$SmokeTestDestination
)

$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$installerEngineSource = @'
using System;
using System.IO;
using System.IO.Compression;
using System.Net;
using System.Security.Cryptography;
using System.Threading;

public sealed class FreeTrainPayloadInstaller
{
    private readonly object stateLock = new object();
    private int progress;
    private string currentFile = "";
    private string errorMessage = "";
    private bool completed;
    private bool succeeded;
    private bool cancelled;
    private bool cancelRequested;

    public int Progress { get { lock (stateLock) { return progress; } } }
    public string CurrentFile { get { lock (stateLock) { return currentFile; } } }
    public string ErrorMessage { get { lock (stateLock) { return errorMessage; } } }
    public bool Completed { get { lock (stateLock) { return completed; } } }
    public bool Succeeded { get { lock (stateLock) { return succeeded; } } }
    public bool Cancelled { get { lock (stateLock) { return cancelled; } } }

    public void Start(string zipPath, string destination)
    {
        Thread worker = new Thread(delegate() { Extract(zipPath, destination); });
        worker.IsBackground = true;
        worker.Name = "FreeTrain installer extraction";
        worker.Start();
    }

    public void RequestCancel()
    {
        lock (stateLock) { cancelRequested = true; }
    }

    private bool IsCancellationRequested()
    {
        lock (stateLock) { return cancelRequested; }
    }

    private void UpdateProgress(int value, string fileName)
    {
        lock (stateLock)
        {
            progress = Math.Max(0, Math.Min(100, value));
            currentFile = fileName ?? "";
        }
    }

    private void Extract(string zipPath, string destination)
    {
        try
        {
            string destinationRoot = Path.GetFullPath(destination)
                .TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar)
                + Path.DirectorySeparatorChar;
            Directory.CreateDirectory(destinationRoot);

            using (ZipArchive archive = ZipFile.OpenRead(zipPath))
            {
                long totalBytes = 0;
                foreach (ZipArchiveEntry item in archive.Entries)
                {
                    if (!item.FullName.EndsWith("/", StringComparison.Ordinal))
                        totalBytes += Math.Max(1L, item.Length);
                }

                long extractedBytes = 0;
                byte[] buffer = new byte[128 * 1024];
                foreach (ZipArchiveEntry item in archive.Entries)
                {
                    if (IsCancellationRequested())
                        throw new OperationCanceledException();

                    string relativeName = item.FullName.Replace('/', Path.DirectorySeparatorChar);
                    string targetPath = Path.GetFullPath(Path.Combine(destinationRoot, relativeName));
                    if (!targetPath.StartsWith(destinationRoot, StringComparison.OrdinalIgnoreCase))
                        throw new InvalidDataException("Invalid path in payload: " + item.FullName);

                    if (item.FullName.EndsWith("/", StringComparison.Ordinal))
                    {
                        Directory.CreateDirectory(targetPath);
                        continue;
                    }

                    string parent = Path.GetDirectoryName(targetPath);
                    if (!String.IsNullOrEmpty(parent))
                        Directory.CreateDirectory(parent);

                    int beforeFile = totalBytes == 0 ? 0 : (int)(extractedBytes * 100L / totalBytes);
                    UpdateProgress(Math.Min(99, beforeFile), item.FullName);

                    try
                    {
                        using (Stream input = item.Open())
                        using (FileStream output = new FileStream(targetPath, FileMode.Create, FileAccess.Write, FileShare.None))
                        {
                            int count;
                            while ((count = input.Read(buffer, 0, buffer.Length)) > 0)
                            {
                                if (IsCancellationRequested())
                                    throw new OperationCanceledException();
                                output.Write(buffer, 0, count);
                                extractedBytes += count;
                                int percent = totalBytes == 0 ? 99 : (int)(extractedBytes * 100L / totalBytes);
                                UpdateProgress(Math.Min(99, percent), item.FullName);
                            }
                        }
                    }
                    catch
                    {
                        try { if (File.Exists(targetPath)) File.Delete(targetPath); } catch { }
                        throw;
                    }
                }
            }

            lock (stateLock)
            {
                progress = 100;
                currentFile = "完了";
                succeeded = true;
            }
        }
        catch (OperationCanceledException)
        {
            lock (stateLock) { cancelled = true; }
        }
        catch (Exception exception)
        {
            lock (stateLock) { errorMessage = exception.ToString(); }
        }
        finally
        {
            lock (stateLock) { completed = true; }
        }
    }
}

public sealed class FreeTrainPrerequisiteDownloader
{
    private readonly object stateLock = new object();
    private int progress;
    private string errorMessage = "";
    private bool completed;
    private bool succeeded;
    private bool cancelRequested;

    public int Progress { get { lock (stateLock) { return progress; } } }
    public string ErrorMessage { get { lock (stateLock) { return errorMessage; } } }
    public bool Completed { get { lock (stateLock) { return completed; } } }
    public bool Succeeded { get { lock (stateLock) { return succeeded; } } }

    public void Start(string url, string destination, string expectedSha256)
    {
        Thread worker = new Thread(delegate() { Download(url, destination, expectedSha256); });
        worker.IsBackground = true;
        worker.Name = "FreeTrain prerequisite download";
        worker.Start();
    }

    public void RequestCancel()
    {
        lock (stateLock) { cancelRequested = true; }
    }

    private bool IsCancellationRequested()
    {
        lock (stateLock) { return cancelRequested; }
    }

    private void Download(string url, string destination, string expectedSha256)
    {
        try
        {
            ServicePointManager.SecurityProtocol =
                ServicePointManager.SecurityProtocol | (SecurityProtocolType)3072;
            string parent = Path.GetDirectoryName(destination);
            if (!String.IsNullOrEmpty(parent)) Directory.CreateDirectory(parent);

            HttpWebRequest request = (HttpWebRequest)WebRequest.Create(url);
            request.UserAgent = "FreeTrain-EX-Av-Setup/1.0";
            request.AllowAutoRedirect = true;
            using (HttpWebResponse response = (HttpWebResponse)request.GetResponse())
            using (Stream input = response.GetResponseStream())
            using (FileStream output = new FileStream(destination, FileMode.Create, FileAccess.Write, FileShare.None))
            {
                long total = response.ContentLength;
                long received = 0;
                byte[] buffer = new byte[128 * 1024];
                int count;
                while ((count = input.Read(buffer, 0, buffer.Length)) > 0)
                {
                    if (IsCancellationRequested()) throw new OperationCanceledException();
                    output.Write(buffer, 0, count);
                    received += count;
                    int value = total <= 0 ? 0 : (int)(received * 100L / total);
                    lock (stateLock) { progress = Math.Max(0, Math.Min(99, value)); }
                }
            }

            string actualHash;
            using (SHA256 sha = SHA256.Create())
            using (FileStream file = File.OpenRead(destination))
            {
                actualHash = BitConverter.ToString(sha.ComputeHash(file)).Replace("-", "");
            }
            if (!String.Equals(actualHash, expectedSha256, StringComparison.OrdinalIgnoreCase))
                throw new InvalidDataException("Downloaded file hash did not match the Microsoft package.");

            lock (stateLock)
            {
                progress = 100;
                succeeded = true;
            }
        }
        catch (Exception exception)
        {
            try { if (File.Exists(destination)) File.Delete(destination); } catch { }
            lock (stateLock) { errorMessage = exception.ToString(); }
        }
        finally
        {
            lock (stateLock) { completed = true; }
        }
    }
}
'@

Add-Type -TypeDefinition $installerEngineSource -ReferencedAssemblies @(
    "System.IO.Compression",
    "System.IO.Compression.FileSystem"
)

if ($ValidateOnly) {
    Write-Output "Installer validation: PASS"
    exit 0
}

if (-not [string]::IsNullOrWhiteSpace($SmokeTestDestination)) {
    $smokeEngine = New-Object FreeTrainPayloadInstaller
    $smokeEngine.Start((Join-Path $PSScriptRoot "payload.zip"), $SmokeTestDestination)
    while (-not $smokeEngine.Completed) {
        Start-Sleep -Milliseconds 20
    }
    if (-not $smokeEngine.Succeeded) {
        throw "Installer smoke test failed: $($smokeEngine.ErrorMessage)"
    }
    Write-Output "Installer extraction smoke test: PASS"
    exit 0
}

[System.Windows.Forms.Application]::EnableVisualStyles()

$productName = "FreeTrain EX Av"
$payloadPath = Join-Path $PSScriptRoot "payload.zip"
$defaultDestination = Join-Path $env:LOCALAPPDATA "Programs\FreeTrain EX Av"
$vcRedistPageUrl = "https://www.microsoft.com/en-us/download/details.aspx?id=26368"
$vcRedistDownloadUrl = "https://download.microsoft.com/download/5/d/8/5d8c65cb-c849-4025-8e95-c3966cafd8ae/vcredist_x86.exe"
$vcRedistSha256 = "8742BCBF24EF328A72D2A27B693CC7071E38D3BB4B9B44DEC42AA3D2C8D61D92"
$vcRedistDownloadPath = Join-Path ([System.IO.Path]::GetTempPath()) "FreeTrainEXAv\vcredist_x86.exe"
$accentColor = [System.Drawing.Color]::FromArgb(35, 108, 154)
$lightAccent = [System.Drawing.Color]::FromArgb(232, 243, 249)
$script:installerEngine = $null
$script:prerequisiteDownloader = $null
$script:prerequisiteProcess = $null
$script:prerequisiteInstalled = $false
$script:destination = ""
$script:lastLoggedFile = ""
$script:closeWhenCancelled = $false

function Show-Error([string]$message) {
    [System.Windows.Forms.MessageBox]::Show(
        $message,
        "$productName セットアップ",
        [System.Windows.Forms.MessageBoxButtons]::OK,
        [System.Windows.Forms.MessageBoxIcon]::Error) | Out-Null
}

function Test-Vc90Runtime {
    try {
        $winSxs = Join-Path $env:WINDIR "WinSxS"
        $matches = [System.IO.Directory]::EnumerateDirectories(
            $winSxs,
            "x86_microsoft.vc90.crt_*",
            [System.IO.SearchOption]::TopDirectoryOnly)
        return $matches.GetEnumerator().MoveNext()
    }
    catch {
        return $false
    }
}

function Test-InstallDestination([string]$path) {
    if ([string]::IsNullOrWhiteSpace($path)) {
        throw "インストール先を指定してください。"
    }

    $fullPath = [System.IO.Path]::GetFullPath($path.Trim())
    $root = [System.IO.Path]::GetPathRoot($fullPath)
    if ($fullPath.TrimEnd('\') -eq $root.TrimEnd('\')) {
        throw "ドライブの直下は選択できません。専用のフォルダを指定してください。"
    }

    [System.IO.Directory]::CreateDirectory($fullPath) | Out-Null
    $probe = Join-Path $fullPath (".freetrain-write-test-{0}.tmp" -f [guid]::NewGuid().ToString("N"))
    try {
        [System.IO.File]::WriteAllText($probe, "write test", [System.Text.Encoding]::UTF8)
    }
    finally {
        if ([System.IO.File]::Exists($probe)) {
            [System.IO.File]::Delete($probe)
        }
    }
    return $fullPath
}

function New-Shortcut([string]$shortcutPath, [string]$targetPath, [string]$workingDirectory) {
    $parent = Split-Path -Parent $shortcutPath
    [System.IO.Directory]::CreateDirectory($parent) | Out-Null
    $shell = New-Object -ComObject WScript.Shell
    $shortcut = $shell.CreateShortcut($shortcutPath)
    $shortcut.TargetPath = $targetPath
    $shortcut.WorkingDirectory = $workingDirectory
    $shortcut.IconLocation = "$targetPath,0"
    $shortcut.Save()
}

$form = New-Object System.Windows.Forms.Form
$form.Text = "$productName セットアップ"
$form.StartPosition = "CenterScreen"
$form.FormBorderStyle = "FixedDialog"
$form.MaximizeBox = $false
$form.MinimizeBox = $true
$form.ClientSize = New-Object System.Drawing.Size(680, 470)
$form.Font = New-Object System.Drawing.Font("Yu Gothic UI", 9)
$form.BackColor = [System.Drawing.Color]::White

$banner = New-Object System.Windows.Forms.Panel
$banner.Location = New-Object System.Drawing.Point(0, 0)
$banner.Size = New-Object System.Drawing.Size(680, 78)
$banner.BackColor = $accentColor
$form.Controls.Add($banner)

$bannerTitle = New-Object System.Windows.Forms.Label
$bannerTitle.Text = $productName
$bannerTitle.ForeColor = [System.Drawing.Color]::White
$bannerTitle.Font = New-Object System.Drawing.Font("Yu Gothic UI", 18, [System.Drawing.FontStyle]::Bold)
$bannerTitle.AutoSize = $true
$bannerTitle.Location = New-Object System.Drawing.Point(25, 13)
$banner.Controls.Add($bannerTitle)

$bannerSubtitle = New-Object System.Windows.Forms.Label
$bannerSubtitle.Text = "標準同梱セット・セットアップ"
$bannerSubtitle.ForeColor = [System.Drawing.Color]::FromArgb(220, 238, 248)
$bannerSubtitle.AutoSize = $true
$bannerSubtitle.Location = New-Object System.Drawing.Point(28, 49)
$banner.Controls.Add($bannerSubtitle)

$prerequisitePanel = New-Object System.Windows.Forms.Panel
$prerequisitePanel.Location = New-Object System.Drawing.Point(0, 78)
$prerequisitePanel.Size = New-Object System.Drawing.Size(680, 392)
$prerequisitePanel.BackColor = [System.Drawing.Color]::White
$prerequisitePanel.Visible = $false
$form.Controls.Add($prerequisitePanel)

$prerequisiteTitle = New-Object System.Windows.Forms.Label
$prerequisiteTitle.Text = "必要なコンポーネント"
$prerequisiteTitle.Font = New-Object System.Drawing.Font("Yu Gothic UI", 14, [System.Drawing.FontStyle]::Bold)
$prerequisiteTitle.AutoSize = $true
$prerequisiteTitle.Location = New-Object System.Drawing.Point(27, 22)
$prerequisitePanel.Controls.Add($prerequisiteTitle)

$prerequisiteDescription = New-Object System.Windows.Forms.Label
$prerequisiteDescription.Text = "FreeTrain EX Av の描画ライブラリには、次のMicrosoftランタイムが必要です。"
$prerequisiteDescription.AutoSize = $true
$prerequisiteDescription.Location = New-Object System.Drawing.Point(30, 59)
$prerequisitePanel.Controls.Add($prerequisiteDescription)

$prerequisiteCard = New-Object System.Windows.Forms.Panel
$prerequisiteCard.Location = New-Object System.Drawing.Point(33, 92)
$prerequisiteCard.Size = New-Object System.Drawing.Size(614, 148)
$prerequisiteCard.BackColor = $lightAccent
$prerequisitePanel.Controls.Add($prerequisiteCard)

$prerequisiteName = New-Object System.Windows.Forms.Label
$prerequisiteName.Text = "Microsoft Visual C++ 2008 SP1 Redistributable (x86)"
$prerequisiteName.Font = New-Object System.Drawing.Font("Yu Gothic UI", 11, [System.Drawing.FontStyle]::Bold)
$prerequisiteName.AutoSize = $true
$prerequisiteName.Location = New-Object System.Drawing.Point(16, 14)
$prerequisiteCard.Controls.Add($prerequisiteName)

$prerequisiteStatus = New-Object System.Windows.Forms.Label
$prerequisiteStatus.Text = "確認しています..."
$prerequisiteStatus.AutoSize = $true
$prerequisiteStatus.Location = New-Object System.Drawing.Point(18, 48)
$prerequisiteCard.Controls.Add($prerequisiteStatus)

$prerequisiteProgress = New-Object System.Windows.Forms.ProgressBar
$prerequisiteProgress.Location = New-Object System.Drawing.Point(20, 76)
$prerequisiteProgress.Size = New-Object System.Drawing.Size(574, 20)
$prerequisiteProgress.Style = [System.Windows.Forms.ProgressBarStyle]::Continuous
$prerequisiteCard.Controls.Add($prerequisiteProgress)

$prerequisiteSourceLink = New-Object System.Windows.Forms.LinkLabel
$prerequisiteSourceLink.Text = "Microsoft公式ダウンロードページを表示"
$prerequisiteSourceLink.AutoSize = $true
$prerequisiteSourceLink.Location = New-Object System.Drawing.Point(18, 112)
$prerequisiteSourceLink.Add_LinkClicked({ Start-Process $vcRedistPageUrl })
$prerequisiteCard.Controls.Add($prerequisiteSourceLink)

$downloadPrerequisiteButton = New-Object System.Windows.Forms.Button
$downloadPrerequisiteButton.Text = "Microsoftからダウンロードしてインストール"
$downloadPrerequisiteButton.Location = New-Object System.Drawing.Point(33, 258)
$downloadPrerequisiteButton.Size = New-Object System.Drawing.Size(290, 37)
$prerequisitePanel.Controls.Add($downloadPrerequisiteButton)

$prerequisiteSecurity = New-Object System.Windows.Forms.Label
$prerequisiteSecurity.Text = "HTTPSで取得し、Microsoft配布ファイルのSHA-256を照合します。"
$prerequisiteSecurity.AutoSize = $true
$prerequisiteSecurity.ForeColor = [System.Drawing.Color]::DimGray
$prerequisiteSecurity.Location = New-Object System.Drawing.Point(34, 305)
$prerequisitePanel.Controls.Add($prerequisiteSecurity)

$skipPrerequisiteButton = New-Object System.Windows.Forms.Button
$skipPrerequisiteButton.Text = "スキップ"
$skipPrerequisiteButton.Location = New-Object System.Drawing.Point(428, 332)
$skipPrerequisiteButton.Size = New-Object System.Drawing.Size(105, 35)
$prerequisitePanel.Controls.Add($skipPrerequisiteButton)

$nextPrerequisiteButton = New-Object System.Windows.Forms.Button
$nextPrerequisiteButton.Text = "次へ"
$nextPrerequisiteButton.Location = New-Object System.Drawing.Point(542, 332)
$nextPrerequisiteButton.Size = New-Object System.Drawing.Size(105, 35)
$prerequisitePanel.Controls.Add($nextPrerequisiteButton)

$configPanel = New-Object System.Windows.Forms.Panel
$configPanel.Location = New-Object System.Drawing.Point(0, 78)
$configPanel.Size = New-Object System.Drawing.Size(680, 392)
$configPanel.BackColor = [System.Drawing.Color]::White
$form.Controls.Add($configPanel)

$configTitle = New-Object System.Windows.Forms.Label
$configTitle.Text = "インストール先を選択"
$configTitle.Font = New-Object System.Drawing.Font("Yu Gothic UI", 14, [System.Drawing.FontStyle]::Bold)
$configTitle.AutoSize = $true
$configTitle.Location = New-Object System.Drawing.Point(27, 22)
$configPanel.Controls.Add($configTitle)

$configDescription = New-Object System.Windows.Forms.Label
$configDescription.Text = "歴史的な core.ftprofile.xml に基づく標準プラグイン88フォルダをインストールします。"
$configDescription.AutoSize = $true
$configDescription.Location = New-Object System.Drawing.Point(30, 59)
$configPanel.Controls.Add($configDescription)

$destinationLabel = New-Object System.Windows.Forms.Label
$destinationLabel.Text = "インストール先フォルダ"
$destinationLabel.AutoSize = $true
$destinationLabel.Location = New-Object System.Drawing.Point(30, 102)
$configPanel.Controls.Add($destinationLabel)

$destinationBox = New-Object System.Windows.Forms.TextBox
$destinationBox.Text = $defaultDestination
$destinationBox.Location = New-Object System.Drawing.Point(33, 128)
$destinationBox.Size = New-Object System.Drawing.Size(510, 25)
$configPanel.Controls.Add($destinationBox)

$browseButton = New-Object System.Windows.Forms.Button
$browseButton.Text = "参照..."
$browseButton.Location = New-Object System.Drawing.Point(555, 126)
$browseButton.Size = New-Object System.Drawing.Size(92, 29)
$browseButton.Add_Click({
    $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
    $dialog.Description = "$productName のインストール先を選択してください"
    $dialog.ShowNewFolderButton = $true
    if ([System.IO.Directory]::Exists($destinationBox.Text)) {
        $dialog.SelectedPath = $destinationBox.Text
    }
    if ($dialog.ShowDialog($form) -eq [System.Windows.Forms.DialogResult]::OK) {
        $destinationBox.Text = $dialog.SelectedPath
    }
})
$configPanel.Controls.Add($browseButton)

$infoPanel = New-Object System.Windows.Forms.Panel
$infoPanel.Location = New-Object System.Drawing.Point(33, 172)
$infoPanel.Size = New-Object System.Drawing.Size(614, 82)
$infoPanel.BackColor = $lightAccent
$configPanel.Controls.Add($infoPanel)

$infoLabel = New-Object System.Windows.Forms.Label
$payloadSizeMb = if (Test-Path -LiteralPath $payloadPath) { [Math]::Round((Get-Item -LiteralPath $payloadPath).Length / 1MB, 1) } else { 0 }
$infoLabel.Text = "パッケージ: 約 $payloadSizeMb MB`r`n設定・画面位置・最近使ったファイルは %LOCALAPPDATA%\FreeTrainEXAv に保存されます。"
$infoLabel.AutoSize = $true
$infoLabel.Location = New-Object System.Drawing.Point(13, 13)
$infoPanel.Controls.Add($infoLabel)

$shortcutCheck = New-Object System.Windows.Forms.CheckBox
$shortcutCheck.Text = "スタートメニューにショートカットを作成する"
$shortcutCheck.Checked = $true
$shortcutCheck.AutoSize = $true
$shortcutCheck.Location = New-Object System.Drawing.Point(34, 272)
$configPanel.Controls.Add($shortcutCheck)

$installButton = New-Object System.Windows.Forms.Button
$installButton.Text = "インストール"
$installButton.Location = New-Object System.Drawing.Point(428, 332)
$installButton.Size = New-Object System.Drawing.Size(105, 35)
$configPanel.Controls.Add($installButton)

$cancelConfigButton = New-Object System.Windows.Forms.Button
$cancelConfigButton.Text = "キャンセル"
$cancelConfigButton.Location = New-Object System.Drawing.Point(542, 332)
$cancelConfigButton.Size = New-Object System.Drawing.Size(105, 35)
$cancelConfigButton.Add_Click({ $form.Close() })
$configPanel.Controls.Add($cancelConfigButton)

$progressPanel = New-Object System.Windows.Forms.Panel
$progressPanel.Location = New-Object System.Drawing.Point(0, 78)
$progressPanel.Size = New-Object System.Drawing.Size(680, 392)
$progressPanel.BackColor = [System.Drawing.Color]::White
$progressPanel.Visible = $false
$form.Controls.Add($progressPanel)

$progressTitle = New-Object System.Windows.Forms.Label
$progressTitle.Text = "インストールしています"
$progressTitle.Font = New-Object System.Drawing.Font("Yu Gothic UI", 14, [System.Drawing.FontStyle]::Bold)
$progressTitle.AutoSize = $true
$progressTitle.Location = New-Object System.Drawing.Point(27, 22)
$progressPanel.Controls.Add($progressTitle)

$statusLabel = New-Object System.Windows.Forms.Label
$statusLabel.Text = "準備しています..."
$statusLabel.AutoSize = $true
$statusLabel.Location = New-Object System.Drawing.Point(30, 70)
$progressPanel.Controls.Add($statusLabel)

$progressBar = New-Object System.Windows.Forms.ProgressBar
$progressBar.Location = New-Object System.Drawing.Point(33, 100)
$progressBar.Size = New-Object System.Drawing.Size(614, 26)
$progressBar.Style = [System.Windows.Forms.ProgressBarStyle]::Continuous
$progressPanel.Controls.Add($progressBar)

$percentLabel = New-Object System.Windows.Forms.Label
$percentLabel.Text = "0%"
$percentLabel.AutoSize = $true
$percentLabel.Location = New-Object System.Drawing.Point(610, 73)
$progressPanel.Controls.Add($percentLabel)

$currentFileLabel = New-Object System.Windows.Forms.Label
$currentFileLabel.Text = ""
$currentFileLabel.AutoEllipsis = $true
$currentFileLabel.Location = New-Object System.Drawing.Point(33, 139)
$currentFileLabel.Size = New-Object System.Drawing.Size(614, 23)
$progressPanel.Controls.Add($currentFileLabel)

$logBox = New-Object System.Windows.Forms.TextBox
$logBox.Location = New-Object System.Drawing.Point(33, 171)
$logBox.Size = New-Object System.Drawing.Size(614, 142)
$logBox.Multiline = $true
$logBox.ReadOnly = $true
$logBox.ScrollBars = "Vertical"
$logBox.BackColor = [System.Drawing.Color]::FromArgb(248, 248, 248)
$logBox.Font = New-Object System.Drawing.Font("Consolas", 8)
$progressPanel.Controls.Add($logBox)

$cancelProgressButton = New-Object System.Windows.Forms.Button
$cancelProgressButton.Text = "キャンセル"
$cancelProgressButton.Location = New-Object System.Drawing.Point(542, 332)
$cancelProgressButton.Size = New-Object System.Drawing.Size(105, 35)
$progressPanel.Controls.Add($cancelProgressButton)

$completePanel = New-Object System.Windows.Forms.Panel
$completePanel.Location = New-Object System.Drawing.Point(0, 78)
$completePanel.Size = New-Object System.Drawing.Size(680, 392)
$completePanel.BackColor = [System.Drawing.Color]::White
$completePanel.Visible = $false
$form.Controls.Add($completePanel)

$completeMark = New-Object System.Windows.Forms.Label
$completeMark.Text = [char]0x2713
$completeMark.ForeColor = [System.Drawing.Color]::FromArgb(35, 145, 80)
$completeMark.Font = New-Object System.Drawing.Font("Segoe UI Symbol", 38, [System.Drawing.FontStyle]::Bold)
$completeMark.AutoSize = $true
$completeMark.Location = New-Object System.Drawing.Point(28, 20)
$completePanel.Controls.Add($completeMark)

$completeTitle = New-Object System.Windows.Forms.Label
$completeTitle.Text = "インストールが完了しました"
$completeTitle.Font = New-Object System.Drawing.Font("Yu Gothic UI", 16, [System.Drawing.FontStyle]::Bold)
$completeTitle.AutoSize = $true
$completeTitle.Location = New-Object System.Drawing.Point(90, 35)
$completePanel.Controls.Add($completeTitle)

$completeDescription = New-Object System.Windows.Forms.Label
$completeDescription.Text = "$productName を使用する準備ができました。"
$completeDescription.AutoSize = $true
$completeDescription.Location = New-Object System.Drawing.Point(35, 102)
$completePanel.Controls.Add($completeDescription)

$installedPathBox = New-Object System.Windows.Forms.TextBox
$installedPathBox.ReadOnly = $true
$installedPathBox.Location = New-Object System.Drawing.Point(38, 136)
$installedPathBox.Size = New-Object System.Drawing.Size(609, 25)
$completePanel.Controls.Add($installedPathBox)

$openFolderButton = New-Object System.Windows.Forms.Button
$openFolderButton.Text = "インストール先を開く"
$openFolderButton.Location = New-Object System.Drawing.Point(38, 176)
$openFolderButton.Size = New-Object System.Drawing.Size(150, 32)
$openFolderButton.Add_Click({ Start-Process -FilePath $script:destination })
$completePanel.Controls.Add($openFolderButton)

$launchCheck = New-Object System.Windows.Forms.CheckBox
$launchCheck.Text = "完了後に FreeTrain EX Av を起動する"
$launchCheck.Checked = $false
$launchCheck.AutoSize = $true
$launchCheck.Location = New-Object System.Drawing.Point(39, 260)
$completePanel.Controls.Add($launchCheck)

$finishButton = New-Object System.Windows.Forms.Button
$finishButton.Text = "完了"
$finishButton.Location = New-Object System.Drawing.Point(542, 332)
$finishButton.Size = New-Object System.Drawing.Size(105, 35)
$finishButton.Add_Click({
    if ($launchCheck.Checked) {
        $executable = Join-Path $script:destination "FreeTrain.exe"
        Start-Process -FilePath $executable -WorkingDirectory $script:destination
    }
    $form.Close()
})
$completePanel.Controls.Add($finishButton)

function Show-InstallerPage([System.Windows.Forms.Panel]$page) {
    $prerequisitePanel.Visible = ($page -eq $prerequisitePanel)
    $configPanel.Visible = ($page -eq $configPanel)
    $progressPanel.Visible = ($page -eq $progressPanel)
    $completePanel.Visible = ($page -eq $completePanel)
    $page.BringToFront()
}

function Update-PrerequisiteView {
    if ($script:prerequisiteInstalled) {
        $prerequisiteStatus.Text = "インストール済みです。次へ進めます。"
        $prerequisiteStatus.ForeColor = [System.Drawing.Color]::FromArgb(25, 125, 68)
        $prerequisiteProgress.Style = [System.Windows.Forms.ProgressBarStyle]::Continuous
        $prerequisiteProgress.Value = 100
        $downloadPrerequisiteButton.Enabled = $false
        $downloadPrerequisiteButton.Text = "インストール済み"
        $nextPrerequisiteButton.Enabled = $true
        $skipPrerequisiteButton.Visible = $false
    }
    else {
        $prerequisiteStatus.Text = "このPCではランタイムを確認できませんでした。"
        $prerequisiteStatus.ForeColor = [System.Drawing.Color]::FromArgb(180, 75, 20)
        $prerequisiteProgress.Style = [System.Windows.Forms.ProgressBarStyle]::Continuous
        $prerequisiteProgress.Value = 0
        $downloadPrerequisiteButton.Enabled = $true
        $downloadPrerequisiteButton.Text = "Microsoftからダウンロードしてインストール"
        $nextPrerequisiteButton.Enabled = $false
        $skipPrerequisiteButton.Visible = $true
        $skipPrerequisiteButton.Enabled = $true
    }
}

$nextPrerequisiteButton.Add_Click({ Show-InstallerPage $configPanel })
$skipPrerequisiteButton.Add_Click({
    $answer = [System.Windows.Forms.MessageBox]::Show(
        "ランタイムなしで続行すると、ゲームが起動しない可能性があります。`r`nそれでも続行しますか？",
        "$productName セットアップ",
        [System.Windows.Forms.MessageBoxButtons]::YesNo,
        [System.Windows.Forms.MessageBoxIcon]::Warning)
    if ($answer -eq [System.Windows.Forms.DialogResult]::Yes) {
        Show-InstallerPage $configPanel
    }
})

$prerequisiteTimer = New-Object System.Windows.Forms.Timer
$prerequisiteTimer.Interval = 100
$prerequisiteTimer.Add_Tick({
    if ($null -ne $script:prerequisiteDownloader) {
        $value = $script:prerequisiteDownloader.Progress
        $prerequisiteProgress.Value = [Math]::Max(0, [Math]::Min(100, $value))
        $prerequisiteStatus.Text = "Microsoftからダウンロードしています... $value%"

        if ($script:prerequisiteDownloader.Completed) {
            if (-not $script:prerequisiteDownloader.Succeeded) {
                $message = $script:prerequisiteDownloader.ErrorMessage
                $script:prerequisiteDownloader = $null
                $prerequisiteTimer.Stop()
                Show-Error "ランタイムをダウンロードできませんでした。`r`nインターネット接続を確認してください。`r`n`r`n$message"
                Update-PrerequisiteView
                return
            }

            $script:prerequisiteDownloader = $null
            try {
                $signature = Get-AuthenticodeSignature -LiteralPath $vcRedistDownloadPath
                if ($signature.Status -ne [System.Management.Automation.SignatureStatus]::Valid -or
                    $signature.SignerCertificate.Subject -notmatch "Microsoft Corporation") {
                    throw "Microsoftの有効なデジタル署名を確認できませんでした。"
                }

                $prerequisiteStatus.Text = "Windowsの確認画面で［はい］を選択してください..."
                $prerequisiteProgress.Style = [System.Windows.Forms.ProgressBarStyle]::Marquee
                $processInfo = New-Object System.Diagnostics.ProcessStartInfo
                $processInfo.FileName = $vcRedistDownloadPath
                $processInfo.Arguments = "/q"
                $processInfo.Verb = "runas"
                $processInfo.UseShellExecute = $true
                $script:prerequisiteProcess = [System.Diagnostics.Process]::Start($processInfo)
            }
            catch {
                $prerequisiteTimer.Stop()
                Show-Error "ランタイムのインストールを開始できませんでした。`r`n`r`n$($_.Exception.Message)"
                Update-PrerequisiteView
            }
        }
        return
    }

    if ($null -ne $script:prerequisiteProcess) {
        if (-not $script:prerequisiteProcess.HasExited) {
            $prerequisiteStatus.Text = "Visual C++ランタイムをインストールしています..."
            return
        }

        $exitCode = $script:prerequisiteProcess.ExitCode
        $script:prerequisiteProcess.Dispose()
        $script:prerequisiteProcess = $null
        $prerequisiteTimer.Stop()
        try { Remove-Item -LiteralPath $vcRedistDownloadPath -Force -ErrorAction SilentlyContinue } catch { }

        if ($exitCode -in @(0, 1638, 3010)) {
            $script:prerequisiteInstalled = $true
            Update-PrerequisiteView
            if ($exitCode -eq 3010) {
                [System.Windows.Forms.MessageBox]::Show(
                    "ランタイムのインストールが完了しました。PCの再起動が必要になる場合があります。",
                    "$productName セットアップ",
                    [System.Windows.Forms.MessageBoxButtons]::OK,
                    [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
            }
        }
        else {
            Show-Error "Visual C++ランタイムのインストールが完了しませんでした。終了コード: $exitCode"
            Update-PrerequisiteView
        }
    }
})

$downloadPrerequisiteButton.Add_Click({
    try {
        $downloadPrerequisiteButton.Enabled = $false
        $skipPrerequisiteButton.Enabled = $false
        $nextPrerequisiteButton.Enabled = $false
        $prerequisiteProgress.Style = [System.Windows.Forms.ProgressBarStyle]::Continuous
        $prerequisiteProgress.Value = 0
        $prerequisiteStatus.ForeColor = [System.Drawing.Color]::FromArgb(35, 108, 154)
        $prerequisiteStatus.Text = "ダウンロードを開始しています..."
        $script:prerequisiteDownloader = New-Object FreeTrainPrerequisiteDownloader
        $script:prerequisiteDownloader.Start($vcRedistDownloadUrl, $vcRedistDownloadPath, $vcRedistSha256)
        $prerequisiteTimer.Start()
    }
    catch {
        $script:prerequisiteDownloader = $null
        $prerequisiteTimer.Stop()
        Show-Error "ダウンロードを開始できませんでした。`r`n`r`n$($_.Exception.Message)"
        $skipPrerequisiteButton.Enabled = $true
        Update-PrerequisiteView
    }
})

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 100
$timer.Add_Tick({
    if ($null -eq $script:installerEngine) { return }

    $percent = $script:installerEngine.Progress
    $progressBar.Value = [Math]::Max(0, [Math]::Min(100, $percent))
    $percentLabel.Text = "$percent%"
    $current = $script:installerEngine.CurrentFile
    $currentFileLabel.Text = $current

    if (-not [string]::IsNullOrEmpty($current) -and $current -ne $script:lastLoggedFile) {
        $logBox.AppendText("$current`r`n")
        $script:lastLoggedFile = $current
    }

    if (-not $script:installerEngine.Completed) { return }

    $timer.Stop()
    if ($script:installerEngine.Cancelled) {
        if ($script:closeWhenCancelled) {
            $script:installerEngine = $null
            $form.Close()
            return
        }
        [System.Windows.Forms.MessageBox]::Show("インストールをキャンセルしました。", "$productName セットアップ") | Out-Null
        $script:installerEngine = $null
        $installButton.Enabled = $true
        Show-InstallerPage $configPanel
        return
    }

    if (-not $script:installerEngine.Succeeded) {
        $message = $script:installerEngine.ErrorMessage
        $script:installerEngine = $null
        Show-Error "インストールできませんでした。`r`n`r`n$message"
        $installButton.Enabled = $true
        Show-InstallerPage $configPanel
        return
    }

    $statusLabel.Text = "完了しました"
    try {
        if ($shortcutCheck.Checked) {
            $shortcutPath = Join-Path $env:APPDATA "Microsoft\Windows\Start Menu\Programs\FreeTrain EX Av\FreeTrain EX Av.lnk"
            New-Shortcut $shortcutPath (Join-Path $script:destination "FreeTrain.exe") $script:destination
        }
    }
    catch {
        [System.Windows.Forms.MessageBox]::Show(
            "ゲーム本体のインストールは完了しましたが、ショートカットを作成できませんでした。`r`n`r`n$($_.Exception.Message)",
            "$productName セットアップ",
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
    }

    $installedPathBox.Text = $script:destination
    $script:installerEngine = $null
    Show-InstallerPage $completePanel
})

$installButton.Add_Click({
    $installButton.Enabled = $false
    try {
        if (-not [System.IO.File]::Exists($payloadPath)) {
            throw "インストールデータ payload.zip が見つかりません。"
        }

        $script:destination = Test-InstallDestination $destinationBox.Text
        $destinationBox.Text = $script:destination
        $script:lastLoggedFile = ""
        $script:closeWhenCancelled = $false
        $logBox.Clear()
        $progressBar.Value = 0
        $percentLabel.Text = "0%"
        $currentFileLabel.Text = ""
        $statusLabel.Text = "ファイルを展開しています..."
        $cancelProgressButton.Enabled = $true
        Show-InstallerPage $progressPanel

        $script:installerEngine = New-Object FreeTrainPayloadInstaller
        $script:installerEngine.Start($payloadPath, $script:destination)
        $timer.Start()
    }
    catch [System.UnauthorizedAccessException] {
        Show-Error "選択したフォルダへ書き込めません。`r`n`r`nProgram Files などの保護された場所ではなく、既定のユーザー用フォルダか、書き込み可能な別の場所を選んでください。`r`n`r`n$($_.Exception.Message)"
        $installButton.Enabled = $true
        Show-InstallerPage $configPanel
    }
    catch {
        Show-Error "インストールを開始できませんでした。`r`n`r`n$($_.Exception.Message)"
        $installButton.Enabled = $true
        Show-InstallerPage $configPanel
    }
})

$cancelProgressButton.Add_Click({
    $answer = [System.Windows.Forms.MessageBox]::Show(
        "インストールをキャンセルしますか？",
        "$productName セットアップ",
        [System.Windows.Forms.MessageBoxButtons]::YesNo,
        [System.Windows.Forms.MessageBoxIcon]::Question)
    if ($answer -eq [System.Windows.Forms.DialogResult]::Yes) {
        $statusLabel.Text = "キャンセルしています..."
        $cancelProgressButton.Enabled = $false
        $script:installerEngine.RequestCancel()
    }
})

$form.Add_FormClosing({
    param($sender, $eventArgs)
    if ($null -ne $script:prerequisiteDownloader -and -not $script:prerequisiteDownloader.Completed) {
        $script:prerequisiteDownloader.RequestCancel()
    }
    if ($null -ne $script:installerEngine -and -not $script:installerEngine.Completed) {
        $answer = [System.Windows.Forms.MessageBox]::Show(
            "インストール中です。キャンセルして閉じますか？",
            "$productName セットアップ",
            [System.Windows.Forms.MessageBoxButtons]::YesNo,
            [System.Windows.Forms.MessageBoxIcon]::Question)
        $eventArgs.Cancel = $true
        if ($answer -eq [System.Windows.Forms.DialogResult]::Yes) {
            $script:closeWhenCancelled = $true
            $statusLabel.Text = "キャンセルしています..."
            $cancelProgressButton.Enabled = $false
            $script:installerEngine.RequestCancel()
        }
    }
})

if (-not [System.IO.File]::Exists($payloadPath)) {
    Show-Error "セットアップの内容が壊れています。payload.zip が見つかりません。"
}
else {
    $script:prerequisiteInstalled = Test-Vc90Runtime
    Update-PrerequisiteView
    if ($script:prerequisiteInstalled) {
        Show-InstallerPage $configPanel
    }
    else {
        Show-InstallerPage $prerequisitePanel
    }
    $form.ShowDialog() | Out-Null
}
