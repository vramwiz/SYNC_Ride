library SYNC_Ride;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// AviUtl2 への公開関数。ホストへ Delphi 例外を伝播させない。

{$ALIGN 8}

uses
  AviUtl2FilterTypes in 'Source\Lib\AviUtl2FilterTypes.pas',
  PluginFilterTable in 'Source\Lib\FilterTable\PluginFilterTable.pas',
  Ride_Settings in 'Source\Common\Ride_Settings.pas',
  Ride_Raster in 'Source\Common\Ride_Raster.pas',
  Ride_Helmet in 'Source\Common\Ride_Helmet.pas',
  Ride_Renderer in 'Source\Common\Ride_Renderer.pas',
  Ride_Parameters in 'Source\Plugin\Filter\Ride_Parameters.pas',
  SYNC_Ride_FilterPlugin in 'Source\Plugin\Filter\SYNC_Ride_FilterPlugin.pas';

{$R *.res}

// Version はホストの SDK 形式のバージョン。登録成功時に 1、非対応または失敗時に 0。
function InitializePlugin(Version: Cardinal): Byte; cdecl;
begin
  Result := 0;
  try
    if Version < RIDE_REQUIRED_VERSION then Exit;
    GetRideFilterTable;
    Result := 1;
  except
    // 初期化要求を失敗値で返す。
  end;
end;

// インスタンスの描画バッファはホストの func_destroy で解放する。
procedure UninitializePlugin; cdecl;
begin
end;

// SDK 形式の最低対応バージョンを返す。
function RequiredVersion: Cardinal; cdecl;
begin
  Result := RIDE_REQUIRED_VERSION;
end;

// ホストに DLL 所有の登録テーブルを渡す。登録失敗時は nil。
function GetFilterPluginTable: PFILTER_PLUGIN_TABLE; cdecl;
begin
  Result := nil;
  try
    Result := GetRideFilterTable;
  except
    // 登録失敗は nil で返す。
  end;
end;

exports
  RequiredVersion name 'RequiredVersion',
  InitializePlugin name 'InitializePlugin',
  UninitializePlugin name 'UninitializePlugin',
  GetFilterPluginTable name 'GetFilterPluginTable';

begin
end.
