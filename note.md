# SYNC_Ride 作業ノート

## プロジェクトの前提

- 作業フォルダーは `D:\DelphiProg\MyApp\SYNC_Ride`。プロジェクト名は `SYNC_Ride`、グループは `SYNC`、日本語プラグイン名は「乗り物」。
- `D:\DelphiProg\MyApp\SYNC_WeatherFX` のプロジェクト設定、SDK 型定義、項目登録処理、リソース、ライセンスと、このノートの共通手順を継承した。
- 本番は `SYNC_Ride.dproj` / `SYNC_Ride.auf2` の1つ。対応する機能と使い方は [README.md](README.md) を参照する。

## ビルド

- Delphi 37.0 / Win64。IDE では `SYNC_Ride.dproj` を直接開く。
- プロジェクトルートで `rsvars.bat` を呼び、MSBuild で Debug / Release の両方を実行する。警告0・エラー0と AUF2 の更新を確認し、最後に Release を配置する。

```powershell
cmd /c 'call "C:\Program Files (x86)\Embarcadero\Studio\37.0\bin\rsvars.bat" && msbuild SYNC_Ride.dproj /t:Build /p:Config=Debug /p:Platform=Win64'
cmd /c 'call "C:\Program Files (x86)\Embarcadero\Studio\37.0\bin\rsvars.bat" && msbuild SYNC_Ride.dproj /t:Build /p:Config=Release /p:Platform=Win64'
```

全体を再ビルドし、ログを残す場合:

```powershell
New-Item -ItemType Directory -Path Win64\BuildLogs -Force | Out-Null
cmd /c 'call "C:\Program Files (x86)\Embarcadero\Studio\37.0\bin\rsvars.bat" && msbuild SYNC_Ride.dproj /t:Rebuild /p:Config=Debug /p:Platform=Win64 /fl /flp:"logfile=Win64\BuildLogs\Debug.log;verbosity=normal;encoding=UTF-8"'
cmd /c 'call "C:\Program Files (x86)\Embarcadero\Studio\37.0\bin\rsvars.bat" && msbuild SYNC_Ride.dproj /t:Rebuild /p:Config=Release /p:Platform=Win64 /fl /flp:"logfile=Win64\BuildLogs\Release.log;verbosity=normal;encoding=UTF-8"'
```

## ビルド後イベントとプロジェクト登録

- 出力先は Debug / Release 共通で `C:\ProgramData\aviutl2\Plugin\SYNC_Ride\`。DLL を `SYNC_Ride.auf2` へコピーし、成功後に DLL を削除する。Release では RSM も削除する。
- イベントはコピー元の一行の `copy ... && del ...` を維持する。後続コマンドが `if` の条件内へ取り込まれる `&&if errorlevel ...` の連結へ戻さない。
- DCU は `Win64\Debug\DCU` / `Win64\Release\DCU`。AUF2 の更新時刻・サイズと、DLL / Release RSM が残っていないことを確認する。
- デバッガーホストは両構成とも D:\aviutl2_v2.1.16\aviutl2.exe。
- ユニット追加時は `.dpr` の `in` と `.dproj` の `DCCReference` を両方更新する。現在の検索パスは `Source\Common`、`Source\Lib`、`Source\Lib\FilterTable`、`Source\Plugin\Filter`。
- 開いている `.dpr` / `.dproj` を外部更新した場合は、IDE で開き直して参照を読み込む。古い内容で保存して追加ユニットの参照を失わないようにする。
- MSBuild 成功と IDE の Code Insight・メッセージ表示は区別する。IDE 内のビルドを未確認なら、確認済みと報告しない。

## コメント・分割・文字コード

- ユニット先頭に目的と責務を書く。
- 公開処理には入力、出力、重要な副作用を記載する。必要に応じて値の単位、状態の有効範囲、所有権、保存対象も明記する。
- ホストの画像・テーブル・項目ポインター、描画バッファ、キャッシュは、誰が保持・解放するかを書く。コードをそのまま言い換えるコメントは避ける。
- 日本語を含む `.pas` / `.dpr` / Windows PowerShell 用 `.ps1` は UTF-8 BOM 付きとし、改行は CRLF にする。
- 1ユニットは約1,500行を目安に責務で分割する。UI・描画・データ処理を分け、フォームの `.pas` と `.dfm` は同じフォルダーへ置く。
- SDK 型の順序・サイズ・配置を変更する場合は公式定義と照合する。ホスト所有ポインターをコールバックの外へ保存せず、DLL 境界へ例外を漏らさない。

## 検査とアプリ操作

- 通常のビルド・検査では AviUtl2 と IDE を起動・操作しない。画面操作はユーザーから明示依頼がある場合に行う。
- 本体を検査する場合は同じ本番 AUF2 を読み込む。検査用の別プラグインは追加しない。
- コピー元プロジェクト、ユーザーの AUP2、他のプラグインは変更しない。

## ソース配置

- `SYNC_Ride.dpr` は入口の4関数を公開する。
- `Source/Plugin/Filter/SYNC_Ride_FilterPlugin.pas` はメディアオブジェクトの登録と、インスタンスごとの描画バッファの管理を受け持つ。
- `Source/Plugin/Filter/Ride_Parameters.pas` は設定項目の登録と取得を受け持つ。
- `Source/Common/Ride_Settings.pas` は選択肢・初期値・トラックの範囲を定義する。
- `Source/Common/Ride_Renderer.pas` はグリップ、支柱、車体、ライト、腕と手を組み立てる。`Ride_Helmet.pas` は頭部に重ねる形状を描く。`Ride_Raster.pas` は透明 RGBA 画像に図形を合成する。
- `Source/Lib` は自作の Delphi 用 SDK とフィルターテーブル登録処理。継承元は [COMPONENT_NOTICES.md](COMPONENT_NOTICES.md) を参照する。

## 座標と動作

- 1024 × 1200 の透明画像の中心を原点にする。ハンドル幅はグリップ中心間の距離、高さは車種ごとの初期位置から上向きを正とする。ハンドルの相対X、ヘルメットの相対X・Y、腕の相対Yは右・下が正。腕の相対Xは左右対称に広げる方向が正。
- 手の動作量は 0～100 で、周期は 2.8 秒。最大値ではハンドル中心が左右最大3ピクセル、左右のグリップが上下最大4ピクセル動く。腕の付け根と車体の基準は固定する。
- ヘルメットはなしと5種類。外装は本体色に連動する。目元や顔に当たる範囲は、各種類の前面形状に合わせて透明にする。
- 透過画像はメディアオブジェクトの初期画像としてホストへ渡す。[AviUtl ExEdit2 Plugin SDK 配布元](https://spring-fragrance.mints.ne.jp/aviutl/)

## Setup

- 乗り物用の配布設定と初回リリースは v1.0.0。2026-12-02 のカタログは `Setup/SYNC_Ride.catalog.json`。
- `Setup\make_release_zip.bat` で本体・README・ライセンス情報を `Setup/SYNC_Ride.zip` にまとめ、ZIP 内の本体の XXH3-128 をカタログへ記録する。画像はリリースタグの `Sample` を参照する。
- GitHub リリースには ZIP とカタログ JSON を添付する。作成方法と xxhsum の配置は [Setup/README.md](Setup/README.md) を参照する。

## 2026-12-02 第1段階の実装と検査

- Delphi 37.0 の MSBuild で Win64 Debug / Release とも警告0・エラー0。専用のプラグインフォルダーに Release の AUF2 を配置した。DLL と RSM の残留なし。
- Debug / Release の AUF2 を検査用 EXE で直接読み込み、各74フレームを検査した。登録・初期値・各種類と色・ハンドルと手の追従・腕位置・ヘルメット位置と倍率・点灯・周期動作・描画端・複数インスタンスを確認した。比較した描画 PNG 16枚は両構成で一致した。
- ビルドは `Win64/BuildLogs`、検査ログと [描画一覧](Win64/Verification/Preview.png) は `Win64/Verification`。AviUtl2 上で立ち絵に重ねた表示は未検証。
- 配置した Release AUF2 は 1,680,384 バイト。SHA-256 は `CCE6343452F6CC088623C31F3BD5ED90D5201EB44CB3019A5D787110071137D6`。

## AviUtl2カタログ登録時の共通ルール

1. **概要は35文字以内。** `Setup/*.catalog.json` の `summary` は、JSONのエスケープ表記ではなく実際の表示文字列を数える。機能の詳細や補足は概要に詰め込まず、説明・READMEに記載する。
2. **既存タグを優先する。** [公開カタログの `index.json`](https://github.com/Neosku/aviutl2-catalog-data/blob/main/index.json) で、同じ製品や近い用途に使われているタグの表記を確認し、用途を表すものだけを選ぶ。同義語を重ねたり、製品ごとに新しいタグを量産したりしない。
3. **配布専用フォルダー単位で導入・削除する。** ZIP内を製品専用フォルダーにまとめ、ダウンロード・展開後の配置はフォルダーの `copy` 1件、アンインストールはその専用フォルダーだけを指定する `delete` 1件を基本とする。共有フォルダーや、ユーザー素材・設定を含むフォルダーは一括削除しない。既存パッケージで変更する際は、配布ZIPの配置とセットアップスクリプトの検証条件も確認し、整合しない場合は既存の手順を維持する。
