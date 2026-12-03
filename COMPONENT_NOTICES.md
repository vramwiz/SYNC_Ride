# ライセンスと共通基盤の由来

乗り物（SYNC_Ride） Copyright (c) 2026 VRAMの魔術師

本体と自作の Delphi 用 SDK は GNU General Public License v3.0（GPL-3.0-only）です。[LICENSE](LICENSE) にライセンスの全文を掲載しています。

- SYNC_WeatherFX は Delphi プロジェクト、Win64 Debug / Release の設定、公開関数、自作 SDK 型定義、項目登録処理の直接の継承元です。
- SYNC_AquaFX、SYNC_ParticleFX、SYNC_Mine、SYNC_PhotoShot、SYNC_Nicomea は SYNC_WeatherFX のプロジェクトまたは共通基盤の継承元です。
- Syncroh2、SYNC_Lyrics はフィルターテーブル登録処理の元となったプロジェクトです。

本体は Delphi RTL を使用し、輪郭やパーツはコードで描画します。正面に向いた光の表現の参考に SYNC_WarningLight を参照しました。配布 ZIP の文書と Sample フォルダーの画像にも GPL-3.0-only を適用します。

配布物に対応するソースコードは [v1.0.0 のソース](https://github.com/vramwiz/SYNC_Ride/tree/v1.0.0) から取得できます。
