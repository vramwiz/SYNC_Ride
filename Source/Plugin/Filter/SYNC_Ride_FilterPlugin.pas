unit SYNC_Ride_FilterPlugin;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// メディアオブジェクト「乗り物」の登録とフレーム画像の出力。

interface

uses
  AviUtl2FilterTypes;

const
  RIDE_REQUIRED_VERSION = 2011600;

// 最初の呼び出しでオブジェクトと設定を登録し、DLL 所有のテーブルを返す。
function GetRideFilterTable: PFILTER_PLUGIN_TABLE;

implementation

uses
  System.SysUtils, System.SyncObjs, Winapi.Windows, PluginFilterTable,
  Ride_Parameters, Ride_Raster, Ride_Renderer, Ride_Settings;

const
  PluginInformation = '乗り物 / SYNC_Ride v1.0.0'#13#10
    + 'Copyright (c) 2026 VRAMの魔術師'#13#10
    + 'GNU General Public License v3.0 only (GPL-3.0-only)';

type
  TRideSession = class
  private
    FLock: TCriticalSection;
    FRenderer: TRideRenderer;
  public
    constructor Create;
    destructor Destroy; override;
    // Video をコールバック中だけ借用し、インスタンスの RGBA をホスト画像へ転送する。
    procedure Render(Video: PFILTER_PROC_VIDEO);
  end;

var
  TableRegistered: Boolean;

constructor TRideSession.Create;
begin
  inherited;
  FLock := TCriticalSection.Create;
  FRenderer := TRideRenderer.Create;
end;

destructor TRideSession.Destroy;
begin
  FRenderer.Free;
  FLock.Free;
  inherited;
end;

procedure TRideSession.Render(Video: PFILTER_PROC_VIDEO);
var
  Settings: TRideSettings;
begin
  FLock.Acquire;
  try
    ReadRideSettings(Settings);
    Video^.SetImageData(FRenderer.Render(Settings, Video^.Object_^.Time),
      RIDE_IMAGE_WIDTH, RIDE_IMAGE_HEIGHT);
  finally
    FLock.Release;
  end;
end;

// 戻り値はホストが userdata として受け取り、同じインスタンスを RideDestroy へ渡す。
function RideCreate(EffectID: Int64): Pointer; cdecl;
begin
  Result := nil;
  try
    Result := TRideSession.Create;
  except
    // ホストへ生成失敗を知らせる。
  end;
end;

procedure RideDestroy(EffectID: Int64; UserData: Pointer); cdecl;
begin
  try
    TRideSession(UserData).Free;
  except
    // ホストへ Delphi 例外を伝播させない。
  end;
end;

// 初期画像の転送成功時は 1。呼び出しが無効な場合や描画に失敗した場合は 0。
function RideProcVideo(Video: PFILTER_PROC_VIDEO): Byte; cdecl;
begin
  Result := 0;
  if (Video = nil) or (Video^.Object_ = nil) or (Video^.UserData = nil) or
    not Assigned(Video^.SetImageData) then Exit;
  try
    TRideSession(Video^.UserData).Render(Video);
    Result := 1;
  except
    on E: Exception do OutputDebugString(PWideChar('SYNC_Ride render: ' + E.Message));
  end;
end;

function GetRideFilterTable: PFILTER_PLUGIN_TABLE;
begin
  Result := GetPluginTable;
  if TableRegistered then Exit;
  SetupPluginTable(FILTER_FLAG_VIDEO or FILTER_FLAG_INPUT or FILTER_FLAG_USERDATA,
    '乗り物', 'SYNC', PluginInformation, RideProcVideo, nil);
  RegisterRideParameters;
  Result^.Func_Create := RideCreate;
  Result^.Func_Destroy := RideDestroy;
  TableRegistered := True;
end;

end.
