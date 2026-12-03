# SYNC_Ride の配布 ZIP

`make_release_zip.bat` は `SYNC_Ride.zip` を作成し、同梱した AUF2 の XXH3-128 を `SYNC_Ride.catalog.json` に反映します。

本体のバージョン、カタログの最終バージョン、公開タグを揃え、実際の公開日をカタログへ設定します。標準の本体参照先は `C:\ProgramData\aviutl2\Plugin\SYNC_Ride` です。[xxHash 公式の Windows 版](https://github.com/Cyan4973/xxHash/releases/download/v0.8.4/xxhsum_win64_v0_8_4.zip)の `xxhsum.exe` を `Win64\Dependencies\xxHash-0.8.4\` または PATH に置きます。

```bat
Setup\make_release_zip.bat
Setup\make_release_zip.bat -ReleaseDirectory "D:\Release\SYNC_Ride" -XxhsumPath "D:\Tools\xxhsum.exe"
```

ZIP には `SYNC_Ride` 専用フォルダーと、AUF2、利用者向け README、ライセンス全文、共通基盤の由来を収録します。Sample フォルダーには README の画像と、合成用の透過 PNG 3枚を収録します。公開時は GitHub リリースに ZIP とカタログ JSON を添付します。
