unit Ride_Settings;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 描画とホストの設定項目で共有する種類、範囲、初期値。

interface

type
  TRideKind = (rkCityBike, rkRoadBike, rkMountainBike, rkScooter, rkSportScooter,
    rkNakedBike, rkKickboard, rkElectricKickboard, rkChildBike, rkRetroBike);
  TRideTrack = (rtHandMotion, rtGripWidth, rtGripHeight, rtGripX, rtArmX,
    rtArmY, rtHandScale, rtLightBrightness, rtRideScale, rtArmZ);

  TRideTrackSpec = record
    Name: PWideChar;
    Initial, MinValue, MaxValue, Step: Double;
  end;

  TRideSettings = record
    Kind: TRideKind;
    ShowArms, LightOn: Boolean;
    Skin, Body, Trim, Grip, Light: Cardinal; // $RRGGBB
    Tracks: array[TRideTrack] of Double;
  end;

const
  RideNames: array[TRideKind] of PWideChar = ('自転車（ママチャリ）', '自転車（ロードバイク）',
    '自転車（マウンテンバイク）', 'スクーター（一般）', 'スクーター（スポーツ）', 'バイク（ネイキッド）',
    'キックボード', '電動キックボード', '自転車（かわいい子供用）', '自転車（スーパーカー風）');
  RideTracks: array[TRideTrack] of TRideTrackSpec = (
    (Name: '手の動作量';     Initial: 0;    MinValue: 0;    MaxValue: 100; Step: 1),
    (Name: 'ハンドル幅';     Initial: 310;  MinValue: 100;  MaxValue: 520; Step: 1),
    (Name: 'ハンドル高さ';   Initial: 0;    MinValue: -210; MaxValue: 210; Step: 1),
    (Name: 'ハンドル相対X';  Initial: 0;    MinValue: -190; MaxValue: 190; Step: 1),
    (Name: '腕の相対X';      Initial: 0;    MinValue: -70;  MaxValue: 160; Step: 1),
    (Name: '腕の相対Y';      Initial: 32;   MinValue: -190; MaxValue: 800; Step: 1),
    (Name: '手の大きさ';     Initial: 100;  MinValue: 50;   MaxValue: 200; Step: 1),
    (Name: 'ライトの明るさ'; Initial: 100;  MinValue: 0;    MaxValue: 200; Step: 1),
    (Name: '乗り物の拡大率'; Initial: 100;  MinValue: 10;   MaxValue: 200; Step: 1),
    (Name: '腕の相対Z';      Initial: 0;    MinValue: -180; MaxValue: 250; Step: 1)
  );

  DefaultSkin = $F3BE9F;
  DefaultBody = $448D83;
  DefaultTrim = $6A8192;
  DefaultGrip = $394453;
  DefaultLight = $FFF1BB;

// 保存値や補間値を項目の範囲に収める。NaN のときはその項目の初期値を返す。
function ClampRideTrack(Track: TRideTrack; Value: Double): Double;

implementation

uses
  System.Math;

function ClampRideTrack(Track: TRideTrack; Value: Double): Double;
begin
  if IsNan(Value) then Exit(RideTracks[Track].Initial);
  Result := EnsureRange(Value, RideTracks[Track].MinValue, RideTracks[Track].MaxValue);
end;

end.
