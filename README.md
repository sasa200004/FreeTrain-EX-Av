# FreeTrain EX Av — restored and modernized build

FreeTrain EX Av 2.1.1.12 の保存ソースと配布物から復元し、現行Windows上で
再ビルド・インストールできる形に整理したプロジェクトです。

## 内容

- 復元・現代化したC#ソースコード
- 歴史的な `core.ftprofile.xml` に基づく標準同梱プラグイン88フォルダ
- .NET Framework 4.0 / x86向け再現ビルドスクリプト
- インストール先を選択できるGUIインストーラー
- 設定・画面位置・MRU・ログのユーザー領域保存対応
- Visual C++ 2008 SP1 x86ランタイムの検出・公式取得・検証UI

## インストール

完成済みセットアップは `dist/FreeTrainEXAv-Setup.exe` です。

インストーラーは次を行います。

1. 必要なVisual C++ 2008 x86 CRTを検出
2. 未導入ならMicrosoft公式配布物をダウンロードし、SHA-256と署名を検証
3. インストール先を選択
4. 進捗表示付きで標準同梱セットを展開

Windows SmartScreenが警告する場合があります。このリポジトリで生成する
セットアップEXE自体には、現時点でコード署名を付与していません。

## ビルド

Windows PowerShellで実行します。

```powershell
.\build.ps1 -Configuration Release
.\installer\build-installer.ps1
```

出力先:

- ゲーム本体: `artifacts/FreeTrain/`
- セットアップ: `dist/FreeTrainEXAv-Setup.exe`

詳細は [MODERNIZATION.md](MODERNIZATION.md)、[CORE-BUNDLE.md](CORE-BUNDLE.md)、
[INSTALLER.md](INSTALLER.md) を参照してください。

## ランタイムデータ

書き込み権限のないインストール先でも終了時エラーを起こさないよう、設定類は
実行ファイル横ではなく次へ保存します。

```text
%LOCALAPPDATA%\FreeTrainEXAv
```

## 出典とライセンス

FreeTrain EX AvのSubversionソースアーカイブおよび保存されていた配布物を基に
復元しています。ライセンス本文は [COPYING.txt](COPYING.txt) を参照してください。
同梱プラグインや素材には各作者の著作物が含まれるため、それぞれの記載も確認
してください。

