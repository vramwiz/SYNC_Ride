unit Ride_Helmet;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// キャラクターの頭部の手前に描くヘルメットの輪郭。

interface

uses
  Ride_Raster, Ride_Settings;

// 初期化済み Raster に、乗り物中心からの相対位置と専用倍率で重ねる。種類「なし」は画像を変更しない。
procedure DrawHelmet(Raster: TRideRaster; const Settings: TRideSettings);

implementation

uses
  System.Types;

procedure DrawHelmet(Raster: TRideRaster; const Settings: TRideSettings);
var
  X, Y, Scale: Single;
  Shell, Highlight, Shade, Rim: Cardinal;

  function V(DX, DY: Single): TPointF;
  begin
    Result := PointF(X + DX * Scale, Y + DY * Scale);
  end;

  procedure Cap(RX, RY, Cut: Single);
  begin
    Raster.Oval(V(0, 0), RX * Scale, RY * Scale, Rim, Cut);
    Raster.Oval(V(0, -1), (RX - 3) * Scale, (RY - 3) * Scale, Shell, Cut);
    Raster.Oval(V(-10, -RY * 0.65), RX * 0.59 * Scale, RY * 0.17 * Scale, Highlight);
  end;

  procedure Stroke(X1, Y1, X2, Y2, Radius: Single; Color: Cardinal);
  begin
    Raster.Capsule(V(X1, Y1), V(X2, Y2), Radius * Scale, Color);
  end;

  procedure Cheek(Side: Single);
  begin
    Raster.Convex([V(57 * Side, -19), V(85 * Side, -9), V(82 * Side, 48),
      V(69 * Side, 61), V(54 * Side, 49), V(52 * Side, 18)], Rim);
    Raster.Convex([V(60 * Side, -16), V(81 * Side, -7), V(78 * Side, 46),
      V(69 * Side, 55), V(58 * Side, 47), V(56 * Side, 16)], Shell);
  end;

begin
  if Settings.Helmet = hkNone then Exit;
  X := Settings.Tracks[rtHelmetX];
  Y := Settings.Tracks[rtHelmetY];
  Scale := Settings.Tracks[rtHelmetScale] / 100;
  Shell := Settings.Body;
  Highlight := MixColor(Shell, $FFFFFF, 0.25);
  Shade := MixColor(Shell, Settings.Grip, 0.46);
  Rim := MixColor(Settings.Grip, $182331, 0.54);

  case Settings.Helmet of
    hkCity:
      begin
        Cap(83, 55, 0.03);
        Stroke(-75, -4, 75, -4, 6, Shade);
        Stroke(-39, -31, -46, -21, 4, Rim);
        Stroke(-5, -35, 5, -35, 4, Rim);
        Stroke(39, -31, 46, -21, 4, Rim);
      end;
    hkSport:
      begin
        Cap(91, 50, 0);
        Raster.Convex([V(-90, -1), V(-73, -15), V(73, -15), V(90, -1),
          V(61, 9), V(-61, 9)], Shade);
        Stroke(-63, -17, -43, -26, 4, Rim);
        Stroke(-29, -20, -17, -32, 4, Rim);
        Stroke(29, -20, 17, -32, 4, Rim);
        Stroke(63, -17, 43, -26, 4, Rim);
      end;
    hkHalf:
      begin
        Cap(85, 63, 0.02);
        Stroke(-77, -2, 77, -2, 6, Rim);
        Stroke(-77, 3, -70, 25, 3, Settings.Grip);
        Stroke(77, 3, 70, 25, 3, Settings.Grip);
      end;
    hkJet:
      begin
        Cheek(-1);
        Cheek(1);
        Cap(88, 66, -0.06);
        Stroke(-73, -8, 73, -8, 6, Shade);
        Raster.Oval(V(-70, 15), 5 * Scale, 5 * Scale, Settings.Trim);
        Raster.Oval(V(70, 15), 5 * Scale, 5 * Scale, Settings.Trim);
      end;
    hkFullFace:
      begin
        Cheek(-1);
        Cheek(1);
        Cap(88, 67, -0.16);
        Stroke(-70, -12, 70, -12, 6, Shade);
        // 目元は透明に残して立ち絵の表情を見せる。
        Raster.Convex([V(-80, 36), V(-58, 28), V(58, 28), V(80, 36),
          V(69, 64), V(47, 74), V(-47, 74), V(-69, 64)], Rim);
        Raster.Convex([V(-75, 38), V(-57, 32), V(57, 32), V(75, 38),
          V(65, 61), V(46, 70), V(-46, 70), V(-65, 61)], Shell);
        Stroke(-26, 54, 26, 54, 4, Rim);
      end;
  end;
end;

end.
