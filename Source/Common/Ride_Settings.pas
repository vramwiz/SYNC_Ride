unit Ride_Settings;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 描画とホストの設定項目で共有する種類、範囲、初期値。

interface

type
  TRideKind = (rkCityBike, rkSportBike, rkAssistBike, rkScooter, rkKickboard,
    rkElectricKickboard);
  TSleeveKind = (skBare, skShort, skLong);
  THelmetKind = (hkNone, hkCity, hkSport, hkHalf, hkJet, hkFullFace);
  TRideTrack = (rtHandMotion, rtGripWidth, rtGripHeight, rtGripX, rtArmX,
    rtArmY, rtHelmetX, rtHelmetY, rtHelmetScale);

  TRideTrackSpec = record
    Name: PWideChar;
    Initial, MinValue, MaxValue, Step: Double;
  end;

  TRideSettings = record
    Kind: TRideKind;
    Sleeve: TSleeveKind;
    Helmet: THelmetKind;
    ShowArms, LightOn: Boolean;
    Skin, SleeveColor, Body, Trim, Grip, Light: Cardinal; // $RRGGBB
    Tracks: array[TRideTrack] of Double;
  end;

const
  RideNames: array[TRideKind] of PWideChar = ('自転車（一般）', '自転車（スポーツ）',
    '自転車（電動アシスト）', 'スクーター', 'キックボード', '電動キックボード');
  SleeveNames: array[TSleeveKind] of PWideChar = ('素腕', '半袖', '長袖');
  HelmetNames: array[THelmetKind] of PWideChar = ('なし', '自転車用一般',
    '自転車用スポーツ', '半帽型', 'ジェット型', 'フルフェイス型');
  RideTracks: array[TRideTrack] of TRideTrackSpec = (
    (Name: '手の動作量';     Initial: 0;    MinValue: 0;    MaxValue: 100; Step: 1),
    (Name: 'ハンドル幅';     Initial: 310;  MinValue: 100;  MaxValue: 520; Step: 1),
    (Name: 'ハンドル高さ';   Initial: 0;    MinValue: -210; MaxValue: 210; Step: 1),
    (Name: 'ハンドル相対X';  Initial: 0;    MinValue: -190; MaxValue: 190; Step: 1),
    (Name: '腕の相対X';      Initial: 0;    MinValue: -70;  MaxValue: 160; Step: 1),
    (Name: '腕の相対Y';      Initial: 0;    MinValue: -190; MaxValue: 190; Step: 1),
    (Name: 'ヘルメット相対X'; Initial: 0;   MinValue: -240; MaxValue: 240; Step: 1),
    (Name: 'ヘルメット相対Y'; Initial: -226; MinValue: -390; MaxValue: 130; Step: 1),
    (Name: 'ヘルメット拡大率'; Initial: 100; MinValue: 25;   MaxValue: 250; Step: 1)
  );

  DefaultSkin = $F3BE9F;
  DefaultSleeve = $E7EBF1;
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
