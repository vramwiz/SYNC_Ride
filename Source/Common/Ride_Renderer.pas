unit Ride_Renderer;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 正面の車体と立ち絵に合わせる可動パーツを、前景1枚の画像に組み立てる。

interface

uses
  AviUtl2FilterTypes, Ride_Settings, Ride_Raster;

type
  TRideRenderer = class
  private
    FRaster: TRideRaster;
  public
    // フレームを再利用する描画バッファの所有者を作る。破棄時にバッファも解放する。
    constructor Create;
    destructor Destroy; override;
    // 設定とオブジェクト内時刻（秒）から1フレームを生成する。RGBA は次の Render または破棄まで有効。
    function Render(const Settings: TRideSettings; Time: Double): PPIXEL_RGBA;
  end;

implementation

uses
  System.Math, System.Types, Ride_Helmet;

type
  TVehicleProfile = record
    GripY, Rise, MountY: Single;
  end;

  THandlebar = record
    Center, Mount: TPointF;
    Bend, GripEnd, GripCenter: array[0..1] of TPointF;
  end;

  TBodyPalette = record
    Main, Trim, Rim, Highlight, Grip, GripHighlight: Cardinal;
  end;

const
  Profiles: array[TRideKind] of TVehicleProfile = (
    (GripY: 4;   Rise: 18;  MountY: 105),
    (GripY: 20;  Rise: -14; MountY: 90),
    (GripY: 1;   Rise: 24;  MountY: 107),
    (GripY: -19; Rise: 24;  MountY: 83),
    (GripY: -22; Rise: 2;   MountY: 107),
    (GripY: -11; Rise: 8;   MountY: 99)
  );

function Along(const A, B: TPointF; Ratio: Single): TPointF;
begin
  Result := PointF(A.X + (B.X - A.X) * Ratio, A.Y + (B.Y - A.Y) * Ratio);
end;

function MakeHandlebar(const Settings: TRideSettings; Time: Double): THandlebar;
var
  Profile: TVehicleProfile;
  X, Y, HalfWidth, Amount, Phase, Tilt, Side: Single;
  I: Integer;
begin
  Profile := Profiles[Settings.Kind];
  X := Settings.Tracks[rtGripX];
  Y := Profile.GripY - Settings.Tracks[rtGripHeight];
  HalfWidth := Settings.Tracks[rtGripWidth] * 0.5;
  Amount := Settings.Tracks[rtHandMotion] / 100;
  Tilt := 0;
  if (Amount > 0) and not IsNan(Time) and not IsInfinite(Time) and (Abs(Time) < 1E9) then
  begin
    Phase := 2 * Pi * Frac(Time / 2.8);
    X := X + 3 * Amount * Sin(Phase);
    Tilt := 4 * Amount * Sin(Phase);
  end;

  // グリップと中央は同時に動かし、車体側の支柱の取付点を固定する。
  Result.Center := PointF(X, Y + Profile.Rise);
  Result.Mount := PointF(0, Profile.MountY);
  for I := 0 to 1 do
  begin
    Side := 2 * I - 1;
    Result.Bend[I] := PointF(X + Side * (HalfWidth - 36), Y + Side * Tilt * 0.65);
    Result.GripCenter[I] := PointF(X + Side * HalfWidth, Y + Side * Tilt);
    Result.GripEnd[I] := PointF(X + Side * (HalfWidth + 20), Y + Side * Tilt);
  end;
end;

procedure DrawLight(Raster: TRideRaster; X, Y, RX, RY: Single;
  const Palette: TBodyPalette; const Settings: TRideSettings; RoundLens: Boolean);
var
  Lens, GlassHighlight: Cardinal;
begin
  Lens := $455665;
  if Settings.LightOn then Lens := Settings.Light;
  GlassHighlight := MixColor(Lens, $FFFFFF, 0.34);
  if RoundLens then
  begin
    Raster.Oval(PointF(X, Y), RX, RY, Palette.Rim);
    Raster.Oval(PointF(X, Y), RX - 4, RY - 4, Lens);
  end
  else
  begin
    Raster.Convex([PointF(X - RX, Y - RY), PointF(X + RX, Y - RY),
      PointF(X + RX * 0.75, Y + RY), PointF(X - RX * 0.75, Y + RY)], Palette.Rim);
    RX := RX - 5;
    RY := RY - 4;
    Raster.Convex([PointF(X - RX, Y - RY), PointF(X + RX, Y - RY),
      PointF(X + RX * 0.75, Y + RY), PointF(X - RX * 0.75, Y + RY)], Lens);
  end;
  Raster.Capsule(PointF(X - 0.40 * RX, Y - 0.25 * RY),
    PointF(X + 0.40 * RX, Y - 0.25 * RY), 1.8, GlassHighlight);
end;

procedure DrawBody(Raster: TRideRaster; const Palette: TBodyPalette;
  const Settings: TRideSettings);
begin
  with Raster do
    case Settings.Kind of
      rkCityBike:
        begin
          Capsule(PointF(0, 83), PointF(0, 221), 29, Palette.Rim);
          Capsule(PointF(0, 87), PointF(0, 219), 24, Palette.Main);
          Capsule(PointF(-10, 136), PointF(-10, 207), 3, Palette.Highlight);
          Capsule(PointF(-30, 224), PointF(30, 224), 8, Palette.Trim);
          DrawLight(Raster, 0, 96, 26, 22, Palette, Settings, True);
        end;
      rkSportBike:
        begin
          Convex([PointF(-49, 70), PointF(49, 70), PointF(44, 104),
            PointF(22, 224), PointF(-22, 224), PointF(-44, 104)], Palette.Rim);
          Convex([PointF(-43, 75), PointF(43, 75), PointF(37, 103),
            PointF(18, 219), PointF(-18, 219), PointF(-37, 103)], Palette.Main);
          Capsule(PointF(-12, 135), PointF(-6, 208), 4, Palette.Highlight);
          Capsule(PointF(12, 135), PointF(6, 208), 4, Palette.Highlight);
          DrawLight(Raster, 0, 103, 27, 12, Palette, Settings, False);
        end;
      rkAssistBike:
        begin
          Convex([PointF(-37, 75), PointF(37, 75), PointF(50, 170),
            PointF(28, 253), PointF(-28, 253), PointF(-50, 170)], Palette.Rim);
          Convex([PointF(-32, 80), PointF(32, 80), PointF(44, 169),
            PointF(24, 248), PointF(-24, 248), PointF(-44, 169)], Palette.Main);
          Capsule(PointF(0, 155), PointF(0, 217), 14, Palette.Trim);
          Capsule(PointF(0, 155), PointF(0, 176), 2.5, Palette.Highlight);
          DrawLight(Raster, 0, 115, 34, 15, Palette, Settings, True);
        end;
      rkScooter:
        begin
          Convex([PointF(-42, 57), PointF(42, 57), PointF(81, 86),
            PointF(97, 136), PointF(83, 208), PointF(45, 260),
            PointF(-45, 260), PointF(-83, 208), PointF(-97, 136), PointF(-81, 86)],
            Palette.Rim);
          Convex([PointF(-40, 62), PointF(40, 62), PointF(76, 88),
            PointF(91, 136), PointF(77, 205), PointF(41, 254),
            PointF(-41, 254), PointF(-77, 205), PointF(-91, 136), PointF(-76, 88)],
            Palette.Main);
          Convex([PointF(-65, 150), PointF(65, 150), PointF(43, 201),
            PointF(22, 223), PointF(-22, 223), PointF(-43, 201)], Palette.Trim);
          Capsule(PointF(-73, 125), PointF(-62, 98), 3, Palette.Highlight);
          Capsule(PointF(73, 125), PointF(62, 98), 3, Palette.Highlight);
          DrawLight(Raster, 0, 107, 58, 23, Palette, Settings, False);
        end;
      rkKickboard:
        begin
          Capsule(PointF(0, 86), PointF(0, 246), 18, Palette.Rim);
          Capsule(PointF(0, 86), PointF(0, 246), 13, Palette.Main);
          Capsule(PointF(-5, 124), PointF(-5, 233), 2, Palette.Highlight);
          Capsule(PointF(-16, 200), PointF(16, 200), 7, Palette.Trim);
          DrawLight(Raster, 0, 98, 18, 17, Palette, Settings, True);
        end;
      rkElectricKickboard:
        begin
          Convex([PointF(-27, 73), PointF(27, 73), PointF(36, 113),
            PointF(24, 239), PointF(15, 262), PointF(-15, 262),
            PointF(-24, 239), PointF(-36, 113)], Palette.Rim);
          Convex([PointF(-23, 78), PointF(23, 78), PointF(31, 113),
            PointF(19, 238), PointF(12, 257), PointF(-12, 257),
            PointF(-19, 238), PointF(-31, 113)], Palette.Main);
          Capsule(PointF(0, 161), PointF(0, 230), 7, Palette.Trim);
          Capsule(PointF(0, 152), PointF(0, 182), 2.5, Palette.Highlight);
          DrawLight(Raster, 0, 91, 29, 12, Palette, Settings, False);
        end;
    end;
end;

procedure DrawBar(Raster: TRideRaster; const Bar: THandlebar; const Palette: TBodyPalette);
var
  I: Integer;
  Inner, Outer: TPointF;
begin
  for I := 0 to 1 do
  begin
    Inner := Along(Bar.GripCenter[I], Bar.Bend[I], 0.6);
    Outer := Bar.GripEnd[I];
    Raster.Capsule(Bar.Center, Bar.Bend[I], 10, Palette.Rim);
    Raster.Capsule(Bar.Bend[I], Outer, 10, Palette.Rim);
    Raster.Capsule(Bar.Center, Bar.Bend[I], 6, Palette.Trim);
    Raster.Capsule(Bar.Bend[I], Outer, 6, Palette.Trim);
    Raster.Capsule(Inner, Outer, 13, Palette.Rim);
    Raster.Capsule(Inner, Outer, 10, Palette.Grip);
    Raster.Capsule(PointF(Inner.X, Inner.Y - 5), PointF(Outer.X, Outer.Y - 5),
      2, Palette.GripHighlight);
  end;
  Raster.Oval(Bar.Center, 20, 13, Palette.Rim);
  Raster.Oval(Bar.Center, 14, 8, Palette.Trim);
end;

procedure Taper(Raster: TRideRaster; const A, B: TPointF; RA, RB: Single; Color: Cardinal);
var
  Length, NX, NY: Single;
begin
  Length := Sqrt(Sqr(B.X - A.X) + Sqr(B.Y - A.Y));
  if Length < 0.01 then Exit;
  NX := (A.Y - B.Y) / Length;
  NY := (B.X - A.X) / Length;
  Raster.Convex([PointF(A.X + RA * NX, A.Y + RA * NY),
    PointF(B.X + RB * NX, B.Y + RB * NY), PointF(B.X - RB * NX, B.Y - RB * NY),
    PointF(A.X - RA * NX, A.Y - RA * NY)], Color);
end;

procedure DrawArm(Raster: TRideRaster; const Grip: TPointF; Side: Integer;
  const Settings: TRideSettings);
var
  Start, Elbow, Cuff: TPointF;
  SkinEdge, SleeveEdge: Cardinal;

  procedure SkinArm(const A, B, C: TPointF; Color: Cardinal; Extra: Single);
  begin
    Taper(Raster, A, B, 17 + Extra, 14 + Extra, Color);
    Raster.Oval(B, 14 + Extra, 14 + Extra, Color);
    Taper(Raster, B, C, 14 + Extra, 9 + Extra, Color);
  end;

begin
  Start := PointF(Side * (114 + Settings.Tracks[rtArmX]), -112 + Settings.Tracks[rtArmY]);
  Elbow := Along(Start, Grip, 0.55);
  Elbow.X := Elbow.X + Side * 22;
  Elbow.Y := Elbow.Y + 12;
  SkinEdge := MixColor(Settings.Skin, $583F43, 0.38);
  SleeveEdge := MixColor(Settings.SleeveColor, $233442, 0.52);
  SkinArm(Start, Elbow, Grip, SkinEdge, 2);
  SkinArm(Start, Elbow, Grip, Settings.Skin, 0);

  case Settings.Sleeve of
    skShort:
      begin
        Cuff := Along(Start, Elbow, 0.53);
        Taper(Raster, Start, Cuff, 21, 18, SleeveEdge);
        Taper(Raster, Start, Along(Start, Cuff, 0.89), 19, 16, Settings.SleeveColor);
      end;
    skLong:
      begin
        Cuff := Along(Elbow, Grip, 0.81);
        Taper(Raster, Start, Elbow, 22, 18, SleeveEdge);
        Raster.Oval(Elbow, 18, 18, SleeveEdge);
        Taper(Raster, Elbow, Cuff, 18, 13, SleeveEdge);
        Taper(Raster, Start, Elbow, 20, 16, Settings.SleeveColor);
        Raster.Oval(Elbow, 16, 16, Settings.SleeveColor);
        Taper(Raster, Elbow, Along(Elbow, Cuff, 0.92), 16, 11, Settings.SleeveColor);
      end;
  end;
end;

procedure DrawHand(Raster: TRideRaster; const Grip: TPointF; Side: Integer; Skin: Cardinal);
var
  Shadow, Highlight: Cardinal;
begin
  Shadow := MixColor(Skin, $604344, 0.52);
  Highlight := MixColor(Skin, $FFFFFF, 0.28);
  Raster.Oval(PointF(Grip.X - Side * 8, Grip.Y - 3), 8, 10, Shadow);
  Raster.Oval(PointF(Grip.X - Side * 8, Grip.Y - 4), 6, 8, Skin);
  Raster.Oval(Grip, 15, 13, Shadow);
  Raster.Oval(PointF(Grip.X, Grip.Y - 1), 13, 11, Skin);
  Raster.Capsule(PointF(Grip.X - 7, Grip.Y - 5), PointF(Grip.X + 7, Grip.Y - 5),
    1.8, Highlight);
  Raster.Capsule(PointF(Grip.X - 2, Grip.Y + 4), PointF(Grip.X - 2, Grip.Y + 8),
    1.1, MixColor(Skin, Shadow, 0.55));
  Raster.Capsule(PointF(Grip.X + 4, Grip.Y + 3), PointF(Grip.X + 4, Grip.Y + 7),
    1.1, MixColor(Skin, Shadow, 0.55));
end;

constructor TRideRenderer.Create;
begin
  inherited;
  FRaster := TRideRaster.Create;
end;

destructor TRideRenderer.Destroy;
begin
  FRaster.Free;
  inherited;
end;

function TRideRenderer.Render(const Settings: TRideSettings; Time: Double): PPIXEL_RGBA;
var
  Bar: THandlebar;
  Palette: TBodyPalette;
  I: Integer;
begin
  FRaster.Clear;
  Bar := MakeHandlebar(Settings, Time);
  Palette.Main := Settings.Body;
  Palette.Trim := Settings.Trim;
  Palette.Rim := MixColor(Settings.Trim, $16202A, 0.72);
  Palette.Highlight := MixColor(Settings.Body, $FFFFFF, 0.38);
  Palette.Grip := Settings.Grip;
  Palette.GripHighlight := MixColor(Settings.Grip, $FFFFFF, 0.28);

  // 腕はバーの背面、指はグリップの前面に置く。どちらも同じグリップ座標を使う。
  if Settings.ShowArms then
    for I := 0 to 1 do DrawArm(FRaster, Bar.GripCenter[I], 2 * I - 1, Settings);
  FRaster.Capsule(Bar.Mount, Bar.Center, 13, Palette.Rim);
  FRaster.Capsule(Bar.Mount, Bar.Center, 8, Palette.Trim);
  DrawBody(FRaster, Palette, Settings);
  DrawBar(FRaster, Bar, Palette);
  if Settings.ShowArms then
    for I := 0 to 1 do DrawHand(FRaster, Bar.GripCenter[I], 2 * I - 1, Settings.Skin);
  DrawHelmet(FRaster, Settings);
  Result := FRaster.Data;
end;

end.
