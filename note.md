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
- `Source/Plugin/Filter/SYNC_Ride_FilterPlugin.pas` はメディアオブジェクトの登録と、インスタンスごとの描画セッションを受け持つ。
- `Source/Plugin/Filter/Ride_Parameters.pas` は設定項目の登録と取得を受け持つ。
- `Source/Common/Ride_Settings.pas` は選択肢・初期値・トラックの範囲を定義する。
- `Source/Common/Ride_Renderer.pas` は車輪、フレーム、グリップ、車体、ライト、腕と手を組み立てる。`Ride_Mesh.pas` は三角形への分割・描画順・ホストへの出力を受け持つ。
- `Source/Common/Ride_Grip.pas` は車種ごとのグリップと同じ軸を使い、指と前腕を組み立てる。
- `Source/Lib` は自作の Delphi 用 SDK とフィルターテーブル登録処理。継承元は [COMPONENT_NOTICES.md](COMPONENT_NOTICES.md) を参照する。

## 座標と動作

- 「乗り物の拡大率」は 10～200% で、設定値の百分率に内部基準倍率 2 を掛けて頂点の X・Y・Z に適用する。以下の値は倍率を適用する前の描画座標で示す。
- X は右、Y は下、Z は奥を正とする。Z=0 を立ち絵の基準面とし、手首を手前のグリップへ固定し、肘の Z は「腕の相対Z」で −180～+250（初期値0）に調整する。
- ハンドル幅はグリップ中心間の距離、高さは車種ごとの初期位置から上向きを正とする。ハンドルの相対Xは右、腕の相対Yはグリップから下向きが正。腕の相対Xは左右対称に広げる方向が正。
- 手の動作量は 0～100 で、周期は 2.8 秒。最大値ではハンドル中心が左右最大3ピクセル、左右のグリップが上下最大4ピクセル動く。肘はグリップの上下動に追従し、車体の基準は固定する。
- 三角形は `DrawPoly` でホストのフレームバッファへ送る。カメラ制御の対象ではホストの深度で立ち絵と合成し、通常描画では標準描画の回転後の Z で面を並べる。標準画像の描画はコールバックの戻り値で抑制する。方式の参照元は SYNC_Hand と MMDAnimationStudio。[AviUtl ExEdit2 Plugin SDK 配布元](https://spring-fragrance.mints.ne.jp/aviutl/)

- 2026-12-03。全車種の腕の相対Yは初期値 +32、範囲 −190～+800。肘の高さは各車種のグリップを基準に、調整値1につき0.45ピクセル変わる。手の大きさは 50～200% で初期値 100%。左右のグリップを拡縮の基準とする。手と手首から肘までの素腕を描き、輪郭を含む前腕の太さに同じ倍率を適用する。

- 2026-12-03。ヘルメット機能を廃止し、描画ユニットと設定項目を削除した。

- 握り手と前腕は、均一な肌色と細い輪郭のアニメ調で描く。4本の指はひと続きの形にして上から手前と下へ回し、親指は奥から下へ回す。車種ごとのグリップ半径に沿って指を配置し、前腕はグリップの奥側で手のひらにつなぐ。

- 自転車（ママチャリ）は前かごの格子、湾曲したハンドル、ブレーキワイヤー、ベルと片側ライトを描く。かごは車体側に固定し、グリップとブレーキレバー、ベルはハンドルの調整に追従する。

- ロードバイクはドロップハンドルと細い前フォークを描く。握り手も縦に近いブラケットの軸へ合わせ、指先を車体側へ回す。
- マウンテンバイクはフラットバーとフロントサスペンション、スクーター（一般）は丸形ライト、ミラー、曲面の前カバーを描く。

- スクーター（スポーツ）は角張った前カバー、左右の異形ライトと小型スクリーンを描く。バイク（ネイキッド）は丸形ライト、2連メーターと露出したフォーク・エンジンを描く。ミラーとブレーキレバーは両車種ともグリップに追従する。

- キックボードと電動キックボードは、前後輪とデッキを備える。ハンドルと伸縮側の支柱は調整に追従し、下側の支柱・フォーク・前輪は車体側に固定する。

- 自転車（かわいい子供用）は編み模様の前かご、リボン、ハンドルパッドを描く。自転車（スーパーカー風）は左右の角形ライトとオレンジの装飾枠、ハンドル中央のメーターを描く。

- 前腕・ハンドル・指・前カバーの前後関係は頂点の Z で表現する。前かごの格子は隙間から奥のパーツが見える。

- 点灯時は灯体の手前に半透明の光を描く。ライトの明るさは 0～200%、初期値 100%。光の半径と不透明度に反映し、0% では周囲への発光を省く。

## Setup

- 乗り物の最新リリースは v1.0.1（2026-12-13）。初回リリースは v1.0.0。カタログは `Setup/SYNC_Ride.catalog.json`。
- `Setup\make_release_zip.bat` で本体・README・ライセンス情報・説明画像を `Setup/SYNC_Ride.zip` にまとめ、ZIP 内の本体の XXH3-128 をカタログへ記録する。
- GitHub リリースには ZIP とカタログ JSON を添付する。作成方法と xxhsum の配置は [Setup/README.md](Setup/README.md) を参照する。

## AviUtl2カタログ登録時の共通ルール

1. **概要は35文字以内。** `Setup/*.catalog.json` の `summary` は、JSONのエスケープ表記ではなく実際の表示文字列を数える。機能の詳細や補足は概要に詰め込まず、説明・READMEに記載する。
2. **既存タグを優先する。** [公開カタログの `index.json`](https://github.com/Neosku/aviutl2-catalog-data/blob/main/index.json) で、同じ製品や近い用途に使われているタグの表記を確認し、用途を表すものだけを選ぶ。同義語を重ねたり、製品ごとに新しいタグを量産したりしない。
3. **配布専用フォルダー単位で導入・削除する。** ZIP内を製品専用フォルダーにまとめ、ダウンロード・展開後の配置はフォルダーの `copy` 1件、アンインストールはその専用フォルダーだけを指定する `delete` 1件を基本とする。共有フォルダーや、ユーザー素材・設定を含むフォルダーは一括削除しない。既存パッケージで変更する際は、配布ZIPの配置とセットアップスクリプトの検証条件も確認し、整合しない場合は既存の手順を維持する。
