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
  System.Math, System.Types;

type
  TVehicleProfile = record
    GripY, Rise, MountY: Single;
    DefaultElbowY: Single; // ハンドル調整に追従する、グリップから肘までの初期の上下差。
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
    (GripY: 4;   Rise: 62;  MountY: 110; DefaultElbowY: -25.8),
    (GripY: 20;  Rise: 23;  MountY: 92; DefaultElbowY: -33),
    (GripY: 1;   Rise: 15;  MountY: 84; DefaultElbowY: -24.45),
    (GripY: -19; Rise: 24;  MountY: 83; DefaultElbowY: -15.45),
    (GripY: -22; Rise: 15;  MountY: 81; DefaultElbowY: -14.1),
    (GripY: -11;  Rise: 12; MountY: 87; DefaultElbowY: -19.05),
    (GripY: -145; Rise: 0;  MountY: -30; DefaultElbowY: -71.25),
    (GripY: -116; Rise: 0;  MountY: -28; DefaultElbowY: -73.05),
    (GripY: 6;    Rise: 54; MountY: 111; DefaultElbowY: -26.7),
    (GripY: 3;    Rise: 36; MountY: 94; DefaultElbowY: -25.35)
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
  // キックボードは低く調整したときも、伸縮部の継ぎ目がハンドルより下に来る。
  if Settings.Kind in [rkKickboard, rkElectricKickboard] then
    Result.Mount.Y := Max(Result.Mount.Y, Result.Center.Y + 20);
  for I := 0 to 1 do
  begin
    Side := 2 * I - 1;
    Result.Bend[I] := PointF(X + Side * (HalfWidth - 36), Y + Side * Tilt * 0.65);
    Result.GripCenter[I] := PointF(X + Side * HalfWidth, Y + Side * Tilt);
    Result.GripEnd[I] := PointF(X + Side * (HalfWidth + 20), Y + Side * Tilt);
  end;
end;

// 画素座標の3次曲線を丸端の線分でつなぐ。金属の反射は同じ曲線に重ねる。
procedure StrokeCurve(Raster: TRideRaster; const A, B, C, D: TPointF;
  Radius: Single; Color: Cardinal; OffsetY: Single = 0);
const
  Steps = 16;
var
  I: Integer;
  U, V, W0, W1, W2, W3: Single;
  Last, Next: TPointF;
begin
  Last := PointF(A.X, A.Y + OffsetY);
  for I := 1 to Steps do
  begin
    U := I / Steps;
    V := 1 - U;
    W0 := Sqr(V) * V;
    W1 := 3 * Sqr(V) * U;
    W2 := 3 * V * Sqr(U);
    W3 := Sqr(U) * U;
    Next := PointF(A.X * W0 + B.X * W1 + C.X * W2 + D.X * W3,
      A.Y * W0 + B.Y * W1 + C.Y * W2 + D.Y * W3 + OffsetY);
    Raster.Capsule(Last, Next, Radius, Color);
    Last := Next;
  end;
end;

procedure QueueHeadlightGlow(Raster: TRideRaster; const Center: TPointF; RX, RY: Single;
  Color: Cardinal);
begin
  // 正面に向いた光は、投影されたレンズの縦横比に合わせて周囲へ広がる。
  Raster.QueueGlow(Center, 16 + RX * 2.55, 16 + RY * 2.5, Color);
end;

procedure DrawLight(Raster: TRideRaster; X, Y, RX, RY: Single;
  const Palette: TBodyPalette; const Settings: TRideSettings; RoundLens: Boolean);
var
  Lens, GlassHighlight: Cardinal;
begin
  Lens := $455665;
  if Settings.LightOn then
  begin
    Lens := Settings.Light;
    QueueHeadlightGlow(Raster, PointF(X, Y), RX, RY, Lens);
  end;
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

procedure DrawCityBody(Raster: TRideRaster; const Palette: TBodyPalette; const Settings: TRideSettings);
const
  Top = 84;
  Bottom = 246;
  TopHalf = 121;
  BottomHalf = 99;
var
  I, Side: Integer;
  Ratio, Y, HalfWidth: Single;
  Metal, MetalEdge: Cardinal;

  procedure Wire(const A, B: TPointF; Radius: Single);
  begin
    Raster.Capsule(A, B, Radius, MetalEdge);
    Raster.Capsule(PointF(A.X - 0.45, A.Y - 0.6), PointF(B.X - 0.45, B.Y - 0.6),
      Radius * 0.56, Metal);
  end;

begin
  Metal := MixColor(Palette.Trim, $EBEAE3, 0.70);
  MetalEdge := MixColor(Palette.Trim, $26323B, 0.37);
  Raster.Capsule(PointF(0, 146), PointF(0, 250), 15, Palette.Rim);
  Raster.Capsule(PointF(0, 150), PointF(0, 247), 11, Palette.Main);
  for Side := -1 to 1 do
  begin
    if Side = 0 then Continue;
    Wire(PointF(Side * 64, Bottom - 7), PointF(Side * 28, 301), 3.7);
    Raster.Capsule(PointF(Side * 11, 243), PointF(Side * 25, 271), 11, Palette.Rim);
    Raster.Capsule(PointF(Side * 25, 268), PointF(Side * 28, 314), 9, Palette.Rim);
    Raster.Capsule(PointF(Side * 11, 243), PointF(Side * 25, 271), 7, Palette.Main);
    Raster.Capsule(PointF(Side * 25, 268), PointF(Side * 28, 314), 6, Palette.Main);
    Raster.Capsule(PointF(Side * 23, 279), PointF(Side * 26, 309), 1.5, Palette.Highlight);
  end;

  // かごは後方を透かす。先に支柱を描いて、格子の隙間から見えるようにする。
  for I := -7 to 7 do
  begin
    Ratio := I / 8;
    Wire(PointF(TopHalf * Ratio, Top), PointF(BottomHalf * Ratio, Bottom), 1.92);
  end;
  for I := 1 to 13 do
  begin
    Ratio := I / 14;
    Y := Top + (Bottom - Top) * Ratio;
    HalfWidth := TopHalf + (BottomHalf - TopHalf) * Ratio;
    Wire(PointF(-HalfWidth, Y), PointF(HalfWidth, Y), 1.85);
  end;
  Wire(PointF(-TopHalf, Top), PointF(-BottomHalf, Bottom), 4.2);
  Wire(PointF(TopHalf, Top), PointF(BottomHalf, Bottom), 4.2);
  Wire(PointF(-BottomHalf, Bottom), PointF(BottomHalf, Bottom), 4.7);
  Wire(PointF(-TopHalf, Top), PointF(TopHalf, Top), 6);

  Wire(PointF(-27, 253), PointF(-48, 275), 5);
  Raster.Oval(PointF(-48, 286), 21, 23, Metal);
  DrawLight(Raster, -48, 286, 18.5, 20.5, Palette, Settings, True);
end;

procedure DrawRoadBody(Raster: TRideRaster; const Palette: TBodyPalette;
  const Settings: TRideSettings);
var
  Side: Integer;
  Carbon, Glint: Cardinal;
begin
  Carbon := MixColor(Palette.Trim, $171D24, 0.76);
  Glint := MixColor(Carbon, $CDD8DC, 0.38);
  for Side := -1 to 1 do
    if Side <> 0 then
    begin
      StrokeCurve(Raster, PointF(Side * 12, 185), PointF(Side * 30, 185),
        PointF(Side * 31, 263), PointF(Side * 39, 314), 8.6, Palette.Rim);
      StrokeCurve(Raster, PointF(Side * 12, 185), PointF(Side * 30, 185),
        PointF(Side * 31, 263), PointF(Side * 39, 314), 6.5, Carbon);
      Raster.Capsule(PointF(Side * 26, 227), PointF(Side * 34, 307), 1.35, Glint);
    end;
  Raster.OutlinedPolygon([PointF(-16, 83), PointF(16, 83), PointF(22, 91),
    PointF(20, 109), PointF(17, 148), PointF(22, 189), PointF(15, 196),
    PointF(-15, 196), PointF(-22, 189), PointF(-17, 148), PointF(-20, 109),
    PointF(-22, 91)], Palette.Main, Palette.Rim, 1.6);
  Raster.Capsule(PointF(-12, 112), PointF(-10, 164), 1.8, Palette.Highlight);
  DrawLight(Raster, 0, 80, 17, 7.8, Palette, Settings, False);
end;

procedure DrawMountainBody(Raster: TRideRaster; const Palette: TBodyPalette;
  const Settings: TRideSettings);
var
  Side: Integer;
  Carbon, Alloy: Cardinal;
begin
  Carbon := MixColor(Palette.Trim, $1B202A, 0.66);
  Alloy := MixColor(Palette.Trim, $DAE2E6, 0.64);
  Raster.Capsule(PointF(0, 78), PointF(0, 147), 17, Palette.Rim);
  Raster.Capsule(PointF(0, 79), PointF(0, 146), 13.4, Palette.Main);
  Raster.Capsule(PointF(-7, 102), PointF(-7, 132), 2, Palette.Highlight);
  Raster.Capsule(PointF(-26, 156), PointF(26, 156), 13, Carbon);
  for Side := -1 to 1 do
    if Side <> 0 then
    begin
      Raster.Capsule(PointF(Side * 29, 163), PointF(Side * 32, 243), 10, Palette.Rim);
      Raster.Capsule(PointF(Side * 29, 165), PointF(Side * 32, 242), 7, Alloy);
      Raster.Capsule(PointF(Side * 27, 171), PointF(Side * 30, 232), 1.6, $E4EBEC);
      Raster.Capsule(PointF(Side * 32, 237), PointF(Side * 34, 316), 13, Palette.Rim);
      Raster.Capsule(PointF(Side * 32, 237), PointF(Side * 34, 315), 9.7, Carbon);
      Raster.Oval(PointF(Side * 28, 150), 8, 5, Alloy);
    end;
  StrokeCurve(Raster, PointF(-31, 246), PointF(-25, 199), PointF(25, 199),
    PointF(31, 246), 7, Carbon);
  DrawLight(Raster, 0, 98, 16, 7.8, Palette, Settings, False);
end;

procedure DrawScooterBody(Raster: TRideRaster; const Palette: TBodyPalette);
var
  Metal, SidePaint: Cardinal;
begin
  Metal := MixColor(Palette.Trim, $F2E6D1, 0.70);
  SidePaint := MixColor(Palette.Main, Palette.Rim, 0.32);
  // 前フェンダーの取付部は、前カバー下部の切り欠きから見える。
  Raster.Capsule(PointF(0, 215), PointF(0, 251), 26, Palette.Rim);
  Raster.OutlinedPolygon([PointF(-23, 35), PointF(23, 35), PointF(42, 47),
    PointF(57, 72), PointF(79, 98), PointF(98, 124), PointF(108, 157), PointF(110, 197),
    PointF(104, 240), PointF(91, 275), PointF(77, 292), PointF(68, 290),
    PointF(68, 253), PointF(56, 228), PointF(31, 215), PointF(0, 211),
    PointF(-31, 215), PointF(-56, 228), PointF(-68, 253), PointF(-68, 290),
    PointF(-77, 292), PointF(-91, 275), PointF(-104, 240), PointF(-110, 197),
    PointF(-108, 157), PointF(-98, 124), PointF(-79, 98), PointF(-57, 72), PointF(-42, 47)],
    Palette.Main, Palette.Rim, 2.5);
  StrokeCurve(Raster, PointF(-69, 105), PointF(-104, 158), PointF(-66, 197),
    PointF(0, 194), 3.9, Metal);
  StrokeCurve(Raster, PointF(69, 105), PointF(104, 158), PointF(66, 197),
    PointF(0, 194), 3.9, Metal);
  Raster.Oval(PointF(0, 121), 15, 15, Palette.Rim);
  Raster.Oval(PointF(0, 121), 11, 11, Metal);
  Raster.Capsule(PointF(-4, 121), PointF(4, 121), 1.55, Palette.Rim);
  Raster.OutlinedPolygon([PointF(-48, 260), PointF(-41, 243), PointF(-23, 232),
    PointF(0, 228), PointF(23, 232), PointF(41, 243), PointF(48, 260),
    PointF(44, 283), PointF(29, 296), PointF(0, 300), PointF(-29, 296),
    PointF(-44, 283)], SidePaint, Palette.Rim, 2.1);
  Raster.Oval(PointF(-9, 254), 22, 11, Palette.Highlight);
end;

procedure DrawSportScooterBody(Raster: TRideRaster; const Palette: TBodyPalette;
  const Settings: TRideSettings);
var
  Side: Integer;
  Shade, Alloy, Lens: Cardinal;

  function P(X, Y: Single): TPointF;
  begin
    Result := PointF(Side * X, Y);
  end;

begin
  Shade := MixColor(Palette.Main, Palette.Rim, 0.48);
  Alloy := MixColor(Palette.Trim, $DCE6E9, 0.52);
  Lens := $52646C;
  if Settings.LightOn then Lens := Settings.Light;
  Raster.OutlinedPolygon([PointF(-31, 32), PointF(31, 32), PointF(68, 43),
    PointF(83, 62), PointF(99, 129), PointF(102, 206), PointF(92, 274),
    PointF(70, 304), PointF(58, 299), PointF(57, 255), PointF(43, 218),
    PointF(0, 196), PointF(-43, 218), PointF(-57, 255), PointF(-58, 299),
    PointF(-70, 304), PointF(-92, 274), PointF(-102, 206), PointF(-99, 129),
    PointF(-83, 62), PointF(-68, 43)], Palette.Main, Palette.Rim, 2.6);
  Raster.Convex([PointF(-51, 169), PointF(51, 169), PointF(63, 192),
    PointF(53, 243), PointF(-53, 243), PointF(-63, 192)], Palette.Rim);
  for Side := -1 to 1 do
    if Side <> 0 then
    begin
      Raster.Convex([P(9, 87), P(31, 44), P(69, 57), P(73, 84), P(47, 107)], Palette.Rim);
      Raster.Capsule(P(29, 61), P(55, 77), 1.8, Palette.Trim);
      Raster.Capsule(P(23, 71), P(48, 88), 1.35, Palette.Trim);
      Raster.OutlinedPolygon([P(12, 130), P(31, 111), P(76, 102), P(85, 118),
        P(76, 151), P(45, 161), P(21, 148)], Lens, Palette.Rim, 3.0);
      Raster.Capsule(P(24, 129), P(72, 114), 2.0, MixColor(Lens, $FFFFFF, 0.58));
      if Settings.LightOn then QueueHeadlightGlow(Raster, P(48, 132), 36, 27, Lens);
      Raster.Capsule(P(82, 164), P(85, 182), 4.1, Alloy);
      Raster.Capsule(P(43, 244), P(46, 309), 7.5, Palette.Rim);
      Raster.Capsule(P(43, 246), P(46, 306), 4.4, Alloy);
    end;
  Raster.Convex([PointF(-32, 40), PointF(32, 40),
    PointF(22, 94), PointF(0, 112), PointF(-22, 94)], Shade);
  Raster.OutlinedPolygon([PointF(-45, 260), PointF(-39, 224), PointF(-25, 209),
    PointF(0, 204), PointF(25, 209), PointF(39, 224), PointF(45, 260),
    PointF(23, 279), PointF(-23, 279)], Shade, Palette.Rim, 1.7);
  Raster.Capsule(PointF(-12, 223), PointF(-6, 257), 2.2, Palette.Highlight);
end;

procedure DrawNakedBody(Raster: TRideRaster; const Palette: TBodyPalette;
  const Settings: TRideSettings);
var
  Side, I: Integer;
  Chrome, Carbon: Cardinal;

  function P(X, Y: Single): TPointF;
  begin
    Result := PointF(Side * X, Y);
  end;

begin
  Chrome := MixColor(Palette.Trim, $EBEAE3, 0.75);
  Carbon := MixColor(Palette.Trim, $111920, 0.68);
  Raster.Capsule(PointF(0, 150), PointF(0, 228), 37, Palette.Rim);
  for Side := -1 to 1 do
    if Side <> 0 then
    begin
      Raster.OutlinedPolygon([P(17, 84), P(44, 80), P(67, 101), P(73, 132),
        P(57, 163), P(27, 169)], Palette.Main, Palette.Rim, 2.0);
      Raster.Capsule(P(43, 94), P(59, 115), 2.4, Palette.Highlight);
      Raster.Capsule(P(31, 177), P(57, 177), 10, Carbon);
      Raster.Capsule(P(32, 213), P(65, 213), 11, Carbon);
      for I := 0 to 3 do
        Raster.Capsule(P(14, 181 + 7 * I), P(55, 181 + 7 * I), 1.5, Palette.Trim);
      Raster.Capsule(P(29, 101), P(35, 242), 9, Palette.Rim);
      Raster.Capsule(P(29, 105), P(34, 222), 5.9, Chrome);
      Raster.Capsule(P(33, 211), P(37, 319), 9.9, Palette.Rim);
      Raster.Capsule(P(34, 216), P(37, 316), 6.25, Carbon);
      Raster.Capsule(P(53, 117), P(68, 117), 4.1, Palette.Rim);
      Raster.Oval(P(67, 117), 11, 8.5, Palette.Rim);
      Raster.Oval(P(67, 116), 8, 5.5, $C88140);
    end;
  Raster.Oval(PointF(0, 77), 42, 42, Palette.Rim);
  Raster.Oval(PointF(0, 77), 38.8, 38.5, Chrome);
  DrawLight(Raster, 0, 77, 35, 35, Palette, Settings, True);
  Raster.OutlinedPolygon([PointF(-41, 259), PointF(-33, 239), PointF(-16, 232),
    PointF(16, 232), PointF(33, 239), PointF(41, 259), PointF(27, 269),
    PointF(-27, 269)], Palette.Main, Palette.Rim, 2.1);
  Raster.Capsule(PointF(-22, 243), PointF(-8, 239), 2, Palette.Highlight);
end;

procedure DrawChildBody(Raster: TRideRaster; const Palette: TBodyPalette);
var
  Row, Column, Side: Integer;
  X, Y, Half: Single;
  Cream, Seam, RibbonShade: Cardinal;

  function P(X, Y: Single): TPointF;
  begin
    Result := PointF(Side * X, Y);
  end;

begin
  Cream := MixColor(Palette.Trim, $FFF5F8, 0.87);
  Seam := MixColor(Cream, Palette.Main, 0.20);
  RibbonShade := MixColor(Palette.Main, Palette.Rim, 0.45);
  Raster.Capsule(PointF(0, 172), PointF(0, 226), 14, Palette.Rim);
  Raster.Capsule(PointF(0, 169), PointF(0, 226), 10, Palette.Main);
  for Side := -1 to 1 do
    if Side <> 0 then
    begin
      StrokeCurve(Raster, P(8, 219), P(32, 226), P(33, 255), P(34, 279), 9.7, Palette.Rim);
      StrokeCurve(Raster, P(8, 219), P(32, 226), P(33, 255), P(34, 279), 7.3, Palette.Main);
      Raster.Capsule(P(28, 239), P(30, 269), 1.6, Palette.Highlight);
    end;
  Raster.OutlinedPolygon([PointF(-87, 82), PointF(-65, 72), PointF(0, 66),
    PointF(65, 72), PointF(87, 82), PointF(78, 149), PointF(67, 192),
    PointF(49, 201), PointF(-49, 201), PointF(-67, 192), PointF(-78, 149)],
    Cream, Palette.Main, 2.0);
  // 籠目の継ぎ目を各段で交互にずらし、白い編みかごの表面に見せる。
  for Row := 0 to 6 do
  begin
    Y := 98 + Row * 13;
    Half := 79 - Row * 2.2;
    Raster.Capsule(PointF(-Half, Y + 5), PointF(Half, Y + 5), 0.9, Seam);
    for Column := -4 to 4 do
    begin
      X := Column * 14 + (Row mod 2) * 7;
      if Abs(X) < Half - 3 then
        Raster.Capsule(PointF(X, Y - 6), PointF(X, Y + 4), 0.7, Seam);
    end;
  end;
  StrokeCurve(Raster, PointF(-86, 83), PointF(-59, 65), PointF(59, 65),
    PointF(86, 83), 7.4, Palette.Main);
  Raster.Capsule(PointF(-59, 196), PointF(59, 196), 5.8, Palette.Main);
  for Side := -1 to 1 do
    if Side <> 0 then
    begin
      Raster.OutlinedPolygon([P(4, 127), P(27, 132), P(34, 157),
        P(24, 151), P(17, 157)], Palette.Main, RibbonShade, 1.0);
      Raster.OutlinedPolygon([P(3, 122), P(17, 111), P(31, 106), P(39, 111),
        P(42, 122), P(37, 136), P(26, 141), P(11, 134)], Palette.Main, RibbonShade, 1.2);
      Raster.Capsule(P(20, 121), P(29, 116), 1.4, Palette.Highlight);
    end;
  Raster.Capsule(PointF(0, 117), PointF(0, 131), 8.3, RibbonShade);
  Raster.Capsule(PointF(0, 118), PointF(0, 130), 6.3, Palette.Main);
end;

procedure DrawRetroBody(Raster: TRideRaster; const Palette: TBodyPalette;
  const Settings: TRideSettings);
var
  Side, I: Integer;
  Chrome, Panel, Lens: Cardinal;

  function P(X, Y: Single): TPointF;
  begin
    Result := PointF(Side * X, Y);
  end;

begin
  Chrome := MixColor(Palette.Trim, $F1F0E7, 0.72);
  Panel := MixColor(Palette.Main, $1F2B38, 0.61);
  Lens := $536773;
  if Settings.LightOn then Lens := Settings.Light;
  Raster.Capsule(PointF(0, 91), PointF(0, 183), 17, Palette.Rim);
  Raster.Capsule(PointF(0, 95), PointF(0, 178), 12.8, Palette.Main);
  Raster.Capsule(PointF(-80, 70), PointF(80, 70), 7.8, Palette.Rim);
  Raster.Capsule(PointF(-73, 68), PointF(73, 68), 2.2, Chrome);
  for Side := -1 to 1 do
    if Side <> 0 then
    begin
      Raster.Capsule(P(13, 168), P(34, 228), 8.8, Palette.Rim);
      Raster.Capsule(P(33, 224), P(39, 284), 8.3, Panel);
      Raster.Capsule(P(22, 189), P(36, 276), 2.1, Chrome);
      Raster.OutlinedPolygon([P(7, 85), P(26, 66), P(94, 66), P(110, 82),
        P(101, 135), P(85, 151), P(38, 147), P(25, 135)],
        Panel, Chrome, 3.25);
      Raster.OutlinedPolygon([P(21, 85), P(32, 77), P(76, 77), P(88, 85),
        P(82, 112), P(33, 116)], Lens, Palette.Rim, 1.8);
      Raster.Capsule(P(36, 84), P(78, 84), 1.5, MixColor(Lens, $FFFFFF, 0.42));
      if Settings.LightOn then QueueHeadlightGlow(Raster, P(54, 96), 33, 19, Lens);
      for I := 0 to 2 do
      begin
        Raster.Capsule(P(96 - I * 5, 98 + I * 10), P(91 - I * 5, 120 + I * 7),
          2.25, $DD8D3F);
        Raster.Capsule(P(91 - I * 5, 120 + I * 7), P(43 + I * 6, 124 + I * 7),
          2.25, $DD8D3F);
      end;
    end;
end;

procedure DrawBody(Raster: TRideRaster; const Palette: TBodyPalette;
  const Settings: TRideSettings);
begin
  with Raster do
    case Settings.Kind of
      rkCityBike: DrawCityBody(Raster, Palette, Settings);
      rkRoadBike: DrawRoadBody(Raster, Palette, Settings);
      rkMountainBike: DrawMountainBody(Raster, Palette, Settings);
      rkScooter: DrawScooterBody(Raster, Palette);
      rkSportScooter: DrawSportScooterBody(Raster, Palette, Settings);
      rkNakedBike: DrawNakedBody(Raster, Palette, Settings);
      rkChildBike: DrawChildBody(Raster, Palette);
      rkRetroBike: DrawRetroBody(Raster, Palette, Settings);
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

procedure DrawCityBar(Raster: TRideRaster; const Bar: THandlebar; const Palette: TBodyPalette;
  Child: Boolean = False);
var
  I, Side: Integer;
  Span: Single;
  Grip, Inner, Outer, B, C, Pivot, Bell: TPointF;
  Steel, Edge, Shimmer, Cable, BellMetal: Cardinal;

  function AtGrip(X, Y: Single): TPointF;
  begin
    // 操作部品は同じグリップを原点にし、幅・高さ・手の動作に追従させる。
    Result := PointF(Grip.X + Side * X, Grip.Y + Y);
  end;

begin
  Steel := MixColor(Palette.Trim, $F4F2EB, 0.68);
  Edge := MixColor(Palette.Trim, $273139, 0.57);
  BellMetal := Steel;
  Cable := Steel;
  if Child then
  begin
    Steel := Palette.Main;
    Edge := MixColor(Palette.Main, Palette.Rim, 0.53);
    Cable := MixColor(BellMetal, $FFF3F2, 0.62);
  end;
  Shimmer := MixColor(Steel, $FFFFFF, 0.72);
  for I := 0 to 1 do
  begin
    Side := 2 * I - 1;
    Grip := Bar.GripCenter[I];
    Inner := AtGrip(-23, -5);
    Outer := AtGrip(24, 7);
    Span := Abs(Inner.X - Bar.Center.X);
    B := PointF(Bar.Center.X + Side * Span * 0.86, Bar.Center.Y + 2);
    C := PointF(Inner.X - Side * Span * 0.25, Inner.Y - 12);
    StrokeCurve(Raster, Bar.Center, B, C, Inner, 8.4, Edge);
    StrokeCurve(Raster, Bar.Center, B, C, Inner, 6.1, Steel);
    StrokeCurve(Raster, Bar.Center, B, C, Inner, 2.55, Shimmer, -2);

    Pivot := AtGrip(-19, -5);
    StrokeCurve(Raster, Pivot, AtGrip(-18, 13), AtGrip(20, 17), AtGrip(43, 18), 3.3, Edge);
    StrokeCurve(Raster, Pivot, AtGrip(-18, 13), AtGrip(20, 17), AtGrip(43, 18), 1.8, Shimmer, -0.7);
    Raster.Capsule(Inner, Outer, 10, Palette.Rim);
    Raster.Capsule(Inner, Outer, 8.2, Palette.Grip);
    Raster.Capsule(AtGrip(-15, -9), AtGrip(15, -1), 1.5, Palette.GripHighlight);
    if Child then Raster.Capsule(AtGrip(-23, -8), AtGrip(-19, 8), 6.4, Cable);
    Raster.Oval(Pivot, 5, 4.2, Edge);
    Raster.Oval(PointF(Pivot.X, Pivot.Y - 0.8), 2.45, 2, Shimmer);
  end;
  Raster.Oval(Bar.Center, 14, 10, Edge);
  Raster.Oval(PointF(Bar.Center.X, Bar.Center.Y - 1), 10.5, 7, Steel);

  // ワイヤーは可動側のレバーから車体側の留め具まで、正面で交差させる。
  for I := 0 to 1 do
  begin
    Side := 2 * I - 1;
    Grip := Bar.GripCenter[I];
    Pivot := AtGrip(-19, -5);
    B := PointF(Bar.Center.X + (Grip.X - Bar.Center.X) * 0.24, Grip.Y + 4);
    C := PointF(Bar.Center.X - Side * 12, Bar.Center.Y - 10);
    Outer := PointF(-Side * 28, 84);
    StrokeCurve(Raster, Pivot, B, C, Outer, 1.75, Edge);
    StrokeCurve(Raster, Pivot, B, C, Outer, 0.8, Cable, -0.55);
  end;
  I := 1;
  if Child then I := 0;
  Side := 2 * I - 1;
  Grip := Bar.GripCenter[I];
  Bell := AtGrip(-29, -15);
  Raster.Capsule(AtGrip(-27, -6), Bell, 4, Edge);
  Raster.Oval(Bell, 10.2, 6.8, Edge);
  Raster.Oval(PointF(Bell.X, Bell.Y - 2), 8.9, 5.25, BellMetal);
  Raster.Oval(PointF(Bell.X - 2, Bell.Y - 4.3), 4.5, 1.65, Shimmer);
end;

procedure DrawChildBar(Raster: TRideRaster; const Bar: THandlebar; const Palette: TBodyPalette);
var
  Y, Span, Pad: Single;
begin
  DrawCityBar(Raster, Bar, Palette, True);
  Y := Bar.Center.Y - 38;
  Span := (Bar.GripCenter[1].X - Bar.Center.X - 23) * 0.76;
  Pad := Min(49, Span * 0.72);
  Raster.Capsule(PointF(Bar.Center.X - Span, Y), PointF(Bar.Center.X + Span, Y),
    4.3, Palette.Main);
  Raster.Capsule(PointF(Bar.Center.X - Pad, Y), PointF(Bar.Center.X + Pad, Y),
    11.2, Palette.Main);
  Raster.Capsule(PointF(Bar.Center.X - Pad + 2, Y - 4),
    PointF(Bar.Center.X + Pad - 2, Y - 4), 2.1, Palette.Highlight);
end;

procedure DrawRetroBar(Raster: TRideRaster; const Bar: THandlebar; const Palette: TBodyPalette);
var
  X, Y: Single;
begin
  DrawCityBar(Raster, Bar, Palette);
  X := Bar.Center.X;
  Y := Bar.Center.Y - 47;
  Raster.Capsule(PointF(X, Y + 8), Bar.Center, 7.1, Palette.Rim);
  Raster.OutlinedPolygon([PointF(X - 23, Y - 14), PointF(X + 23, Y - 14),
    PointF(X + 27, Y - 9), PointF(X + 23, Y + 11), PointF(X - 23, Y + 11),
    PointF(X - 27, Y - 9)], Palette.Rim, Palette.Trim, 1.6);
  Raster.Capsule(PointF(X - 15, Y - 6), PointF(X + 15, Y - 6), 3.6,
    MixColor(Palette.Trim, $0E242E, 0.40));
  Raster.Capsule(PointF(X - 9, Y + 3), PointF(X + 9, Y + 3), 1.0, Palette.GripHighlight);
end;

procedure DrawRoadBar(Raster: TRideRaster; const Bar: THandlebar; const Palette: TBodyPalette);
var
  I, Side, J: Integer;
  X, Y: Single;
  Grip, Joint, Bolt: TPointF;
  Carbon, TapeEdge, Glint: Cardinal;

  function AtGrip(X, Y: Single): TPointF;
  begin
    Result := PointF(Grip.X + Side * X, Grip.Y + Y);
  end;

begin
  Carbon := MixColor(Palette.Trim, $11161D, 0.80);
  TapeEdge := MixColor(Palette.Grip, $121720, 0.58);
  Glint := MixColor(Palette.GripHighlight, $C4CDD1, 0.44);
  for I := 0 to 1 do
  begin
    Side := 2 * I - 1;
    Grip := Bar.GripCenter[I];
    Joint := AtGrip(3, 23);
    Raster.Capsule(Bar.Center, Joint, 9, Palette.Rim);
    Raster.Capsule(Bar.Center, Joint, 6.8, Carbon);
    Raster.Capsule(Along(Bar.Center, Joint, 0.30), Along(Bar.Center, Joint, 0.87),
      1.3, Glint);
    // 正面から縦に見えるドロップと、手が乗るブラケットは同じグリップに固定する。
    StrokeCurve(Raster, Joint, AtGrip(19, 44), AtGrip(22, 74), AtGrip(6, 104), 11, TapeEdge);
    StrokeCurve(Raster, Joint, AtGrip(19, 44), AtGrip(22, 74), AtGrip(6, 104), 8.8, Palette.Grip);
    for J := 0 to 5 do
    begin
      Y := 66 + J * 6;
      X := 15 - Sqr(J) * 0.19;
      Raster.Capsule(AtGrip(X - 5, Y - 1.3), AtGrip(X + 5, Y + 1.3), 0.85,
        Palette.GripHighlight);
    end;
    Raster.Capsule(AtGrip(-9, -42), AtGrip(4, 25), 12, TapeEdge);
    Raster.Capsule(AtGrip(-9, -42), AtGrip(4, 25), 9.5, Palette.Grip);
    Raster.Capsule(AtGrip(-12, -42), AtGrip(-7, -26), 2.2, Glint);
    StrokeCurve(Raster, AtGrip(4, -4), AtGrip(11, 9), AtGrip(18, 42),
      AtGrip(17, 58), 5.6, Carbon);
    Raster.Capsule(AtGrip(13, 22), AtGrip(16, 52), 1.35, Glint);
    Bolt := PointF(Bar.Center.X + Side * 9, Bar.Center.Y);
    Raster.Capsule(PointF(Bolt.X, Bolt.Y - 10), PointF(Bolt.X, Bolt.Y + 10), 4.2, TapeEdge);
    Raster.Oval(PointF(Bolt.X, Bolt.Y + 7), 2.2, 2.2, Glint);
  end;
end;

procedure DrawMountainBar(Raster: TRideRaster; const Bar: THandlebar; const Palette: TBodyPalette);
var
  I, Side, J: Integer;
  X: Single;
  Grip, Inner, Outer, Lever: TPointF;
  Carbon, Steel: Cardinal;

  function AtGrip(X, Y: Single): TPointF;
  begin
    Result := PointF(Grip.X + Side * X, Grip.Y + Y);
  end;

begin
  Carbon := MixColor(Palette.Trim, $1B2027, 0.72);
  Steel := MixColor(Palette.Trim, $E4E9E8, 0.45);
  for I := 0 to 1 do
  begin
    Side := 2 * I - 1;
    Grip := Bar.GripCenter[I];
    Inner := AtGrip(-28, 5);
    Outer := AtGrip(27, -4);
    StrokeCurve(Raster, Bar.Center, Along(Bar.Center, Inner, 0.44),
      AtGrip(-43, 7), Inner, 9.2, Palette.Rim);
    StrokeCurve(Raster, Bar.Center, Along(Bar.Center, Inner, 0.44),
      AtGrip(-43, 7), Inner, 6.8, Carbon, -0.7);
    Raster.Capsule(Inner, Outer, 10.5, Palette.Rim);
    Raster.Capsule(Inner, Outer, 8.7, Palette.Grip);
    for J := 0 to 5 do
    begin
      X := -18 + J * 8;
      Raster.Capsule(AtGrip(X - 1.9, -3.4 - X * 0.17),
        AtGrip(X + 1.9, 3.6 - X * 0.17), 0.85, Palette.GripHighlight);
    end;
    Lever := AtGrip(-29, 13);
    Raster.Oval(Lever, 12, 8.5, Carbon);
    StrokeCurve(Raster, Lever, AtGrip(3, 24), AtGrip(17, 6),
      AtGrip(41, 17), 3.25, Palette.Rim);
    StrokeCurve(Raster, Lever, AtGrip(3, 24), AtGrip(17, 6),
      AtGrip(41, 17), 1.5, Steel, -0.7);
    StrokeCurve(Raster, Lever, AtGrip(-63, 25),
      PointF(Bar.Center.X - Side * 10, Bar.Center.Y + 35), PointF(-Side * 22, 146),
      1.6, Carbon);
  end;
  Raster.Capsule(PointF(Bar.Center.X, Bar.Center.Y - 7),
    PointF(Bar.Center.X, Bar.Center.Y + 9), 10.5, Palette.Rim);
  Raster.Oval(Bar.Center, 6.2, 7.5, Steel);
end;

procedure DrawScooterBar(Raster: TRideRaster; const Bar: THandlebar; const Palette: TBodyPalette);
var
  I, Side: Integer;
  Grip, Mirror: TPointF;
  Metal, Lens: Cardinal;

  function AtGrip(X, Y: Single): TPointF;
  begin
    Result := PointF(Grip.X + Side * X, Grip.Y + Y);
  end;

begin
  Metal := MixColor(Palette.Trim, $ECECE4, 0.63);
  Lens := MixColor(Palette.Trim, $D9E3E4, 0.65);
  for I := 0 to 1 do
  begin
    Side := 2 * I - 1;
    Grip := Bar.GripCenter[I];
    Mirror := AtGrip(24, -99);
    Raster.Capsule(AtGrip(-26, -14), AtGrip(-17, -53), 4.6, Palette.Rim);
    Raster.Capsule(AtGrip(-17, -53), Mirror, 4.8, Palette.Rim);
    Raster.Capsule(AtGrip(-25, -16), AtGrip(-16, -52), 2.7, Metal);
    Raster.Capsule(AtGrip(-16, -52), Mirror, 2.7, Metal);
    Raster.Oval(Mirror, 20, 22, Palette.Rim);
    Raster.Oval(Mirror, 17, 19, Lens);
    Raster.Capsule(PointF(Mirror.X - 8, Mirror.Y + 3),
      PointF(Mirror.X + 8, Mirror.Y - 7), 2.2, $DCE7E7);
    Raster.Capsule(AtGrip(-20, -1), AtGrip(18, 11), 2.6, Metal);
    Raster.Capsule(AtGrip(-19, -2), AtGrip(21, 5), 9.4, Palette.Rim);
    Raster.Capsule(AtGrip(-19, -2), AtGrip(21, 5), 7.2, Palette.Grip);
  end;
end;

procedure DrawScooterFront(Raster: TRideRaster; const Bar: THandlebar;
  const Palette: TBodyPalette; const Settings: TRideSettings);
var
  I, Side: Integer;
  Joint, Signal, Lamp: TPointF;
  Metal: Cardinal;
begin
  Metal := MixColor(Palette.Trim, $ECECE4, 0.63);
  Lamp := PointF(Bar.Center.X, Bar.Center.Y - 38);
  for I := 0 to 1 do
  begin
    Side := 2 * I - 1;
    Joint := PointF(Bar.GripCenter[I].X - Side * 24, Bar.GripCenter[I].Y - 7);
    Raster.Capsule(Lamp, Joint, 21, Palette.Rim);
    Raster.Capsule(Lamp, Joint, 17, Palette.Main);
    Signal := PointF(Bar.GripCenter[I].X - Side * 32, Bar.GripCenter[I].Y + 2);
    Raster.Oval(Signal, 12.1, 12.1, Palette.Rim);
    Raster.Oval(Signal, 8.5, 8.5, $B06C34);
    Raster.Oval(PointF(Signal.X - 1.2, Signal.Y - 2.1), 4.8, 3.4, $E4A264);
  end;
  Raster.Oval(Lamp, 43, 43, Palette.Rim);
  Raster.Oval(Lamp, 39.5, 39.5, Metal);
  DrawLight(Raster, Lamp.X, Lamp.Y, 36, 36, Palette, Settings, True);
end;

procedure DrawMotorControls(Raster: TRideRaster; const Bar: THandlebar;
  const Palette: TBodyPalette; Sport: Boolean);
var
  I, Side: Integer;
  Grip, Mirror, Gauge: TPointF;
  Metal, Dark, Glass: Cardinal;

  function AtGrip(X, Y: Single): TPointF;
  begin
    Result := PointF(Grip.X + Side * X, Grip.Y + Y);
  end;

  function AtCenter(X, Y: Single): TPointF;
  begin
    Result := PointF(Bar.Center.X + X, Bar.Center.Y + Y);
  end;

begin
  Metal := MixColor(Palette.Trim, $E8E8E1, 0.70);
  Dark := MixColor(Palette.Grip, $151A22, 0.50);
  Glass := MixColor(Palette.Trim, $D2E3E8, 0.59);
  // ミラーとブレーキレバーの取り付け点は、左右それぞれの可動グリップ。
  for I := 0 to 1 do
  begin
    Side := 2 * I - 1;
    Grip := Bar.GripCenter[I];
    StrokeCurve(Raster, AtGrip(-24, -7), AtGrip(-21, -39), AtGrip(-8, -47),
      AtGrip(21, -82), 3.8, Palette.Rim);
    StrokeCurve(Raster, AtGrip(-24, -7), AtGrip(-21, -39), AtGrip(-8, -47),
      AtGrip(21, -82), 1.6, Metal);
    if Sport then
    begin
      Raster.OutlinedPolygon([AtGrip(10, -78), AtGrip(12, -92), AtGrip(27, -106),
        AtGrip(43, -107), AtGrip(45, -98), AtGrip(32, -85), AtGrip(18, -76)],
        Dark, Palette.Rim, 1.5);
      Raster.Capsule(AtGrip(17, -92), AtGrip(32, -101), 1.6, Palette.Trim);
    end
    else
    begin
      Mirror := AtGrip(24, -89);
      Raster.Oval(Mirror, 19.3, 19.3, Palette.Rim);
      Raster.Oval(Mirror, 16, 16, Glass);
      Raster.Capsule(AtGrip(18, -83), AtGrip(33, -97), 2.2, $EDF5F5);
    end;
    StrokeCurve(Raster, AtGrip(-25, 2), AtGrip(-13, 14), AtGrip(20, 15),
      AtGrip(39, 19), 3.15, Palette.Rim);
    StrokeCurve(Raster, AtGrip(-25, 2), AtGrip(-13, 14), AtGrip(20, 15),
      AtGrip(39, 19), 1.6, Metal, -0.6);
  end;
  DrawBar(Raster, Bar, Palette);
  if not Sport then
    for I := -1 to 1 do
      if I <> 0 then
      begin
        Gauge := AtCenter(I * 21, -12);
        Raster.Oval(Gauge, 18, 15.5, Palette.Rim);
        Raster.Oval(Gauge, 14.5, 12.2, Dark);
        Raster.Oval(AtCenter(I * 21, -16), 2.5, 2.2, Glass);
      end;
end;

procedure DrawSportScreen(Raster: TRideRaster; const Center: TPointF; const Palette: TBodyPalette);

  function AtCenter(X, Y: Single): TPointF;
  begin
    Result := PointF(Center.X + X, Center.Y + Y);
  end;

begin
  Raster.OutlinedPolygon([AtCenter(-36, -46), AtCenter(-22, -55),
    AtCenter(0, -58), AtCenter(22, -55), AtCenter(36, -46),
    AtCenter(28, -22), AtCenter(16, -13), AtCenter(-16, -13),
    AtCenter(-28, -22)], MixColor(Palette.Grip, $151A22, 0.50), Palette.Rim, 1.8);
  Raster.Capsule(AtCenter(-22, -48), AtCenter(9, -52), 1.8, Palette.Trim);
end;

function KickboardTubeColor(const Palette: TBodyPalette; Electric: Boolean): Cardinal;
begin
  if Electric then Result := MixColor(Palette.Main, $1B2128, 0.73)
  else Result := MixColor(Palette.Trim, $EDEDEA, 0.76);
end;

procedure DrawKickboardControls(Raster: TRideRaster; const Bar: THandlebar;
  const Palette: TBodyPalette; Electric: Boolean);
var
  Side: Integer;
  PostRadius: Single;
  Tube: Cardinal;
  Controls: TBodyPalette;
begin
  Tube := KickboardTubeColor(Palette, Electric);
  // 伸縮側のポストだけをハンドルに追従させ、下側の車体と前輪は車体座標に置く。
  PostRadius := 12.0;
  if Electric then PostRadius := 17.0;
  Raster.Capsule(Bar.Mount, Bar.Center, PostRadius, Palette.Rim);
  Raster.Capsule(Bar.Mount, Bar.Center, PostRadius - 2.8, Tube);
  Raster.Capsule(PointF(Bar.Mount.X - 4.5, Bar.Mount.Y),
    PointF(Bar.Center.X - 4.5, Bar.Center.Y), 1.35, MixColor(Tube, $FFFFFF, 0.54));
  Controls := Palette;
  Controls.Trim := Tube;
  DrawBar(Raster, Bar, Controls);
  if Electric then
  begin
    for Side := -1 to 1 do
      if Side <> 0 then
        Raster.Capsule(PointF(Bar.Center.X + Side * 15, Bar.Center.Y - 28),
          PointF(Bar.Center.X + Side * 15, Bar.Center.Y - 6), 2.6, Palette.Rim);
    Raster.Capsule(PointF(Bar.Center.X - 22, Bar.Center.Y - 32),
      PointF(Bar.Center.X + 22, Bar.Center.Y - 32), 9.7, Palette.Rim);
    Raster.Capsule(PointF(Bar.Center.X - 18, Bar.Center.Y - 34),
      PointF(Bar.Center.X + 18, Bar.Center.Y - 34), 4.0, Palette.Trim);
    StrokeCurve(Raster, PointF(Bar.GripCenter[1].X - 22, Bar.GripCenter[1].Y + 6),
      PointF(Bar.Center.X + 16, Bar.Center.Y + 21),
      PointF(Bar.Center.X + 44, Bar.Center.Y + 61), Bar.Mount, 1.8, Palette.Rim);
  end;
end;

procedure DrawKickboardFront(Raster: TRideRaster; const Bar: THandlebar; const Palette: TBodyPalette;
  const Settings: TRideSettings);
var
  Electric: Boolean;
  Side, Row: Integer;
  Y, PostRadius: Single;
  Tube, Metal, Rubber: Cardinal;
begin
  Electric := Settings.Kind = rkElectricKickboard;
  Tube := KickboardTubeColor(Palette, Electric);
  Metal := MixColor(Palette.Trim, $EDEDEA, 0.76);
  if Electric then
  begin
    Rubber := $161B20;
    // 太い前輪の接地面を正面から見せ、左右の溝は中心をずらして並べる。
    Raster.Capsule(PointF(0, 441), PointF(0, 531), 32, $12161A);
    Raster.Capsule(PointF(0, 445), PointF(0, 527), 27, Rubber);
    Raster.Capsule(PointF(-23, 461), PointF(-23, 531), 1.7, $30363A);
    for Row := 0 to 8 do
      for Side := -1 to 1 do
        if Side <> 0 then
        begin
          Y := 434 + Row * 13;
          if Side > 0 then Y := Y + 6;
          Raster.Capsule(PointF(Side * 5, Y), PointF(Side * 16, Y + 5), 1.35, $252C30);
          Raster.Capsule(PointF(Side * 16, Y + 5), PointF(Side * 22, Y + 2), 1.25, $252C30);
        end;
    for Side := -1 to 1 do
      if Side <> 0 then
      begin
        StrokeCurve(Raster, PointF(0, 362), PointF(Side * 55, 361),
          PointF(Side * 52, 374), PointF(Side * 52, 478), 12, Palette.Rim);
        StrokeCurve(Raster, PointF(0, 362), PointF(Side * 55, 361),
          PointF(Side * 52, 374), PointF(Side * 52, 478), 8.4, Tube, -2);
        Raster.Oval(PointF(Side * 48, 481), 8.6, 11.8, Palette.Trim);
        StrokeCurve(Raster, PointF(0, 396), PointF(Side * 45, 397),
          PointF(Side * 39, 420), PointF(Side * 39, 492), 10.4, Palette.Rim);
        StrokeCurve(Raster, PointF(0, 396), PointF(Side * 45, 397),
          PointF(Side * 39, 420), PointF(Side * 39, 492), 7.25, Tube, -1.3);
      end;
    Raster.Capsule(Bar.Mount, PointF(0, 373), 17.6, Palette.Rim);
    Raster.Capsule(Bar.Mount, PointF(0, 373), 14.2, Tube);
    Raster.Capsule(PointF(-8, Bar.Mount.Y), PointF(-8, 369), 1.4, Palette.Trim);
    Raster.Capsule(PointF(0, 228), PointF(0, 280), 21, Palette.Rim);
    Raster.Capsule(PointF(0, 232), PointF(0, 278), 17.5, Tube);
    Raster.Capsule(PointF(20, 234), PointF(20, 255), 4.4, Palette.Rim);
  end
  else
  begin
    Rubber := MixColor(Palette.Main, $10273D, 0.47);
    Raster.Capsule(PointF(0, 463), PointF(0, 535), 17.1, Palette.Rim);
    Raster.Capsule(PointF(0, 464), PointF(0, 533), 13.7, Rubber);
    Raster.Capsule(PointF(-6, 470), PointF(-6, 536), 2.0, MixColor(Rubber, $FFFFFF, 0.23));
    Raster.OutlinedPolygon([PointF(-24, 348), PointF(24, 348), PointF(40, 366),
      PointF(43, 444), PointF(32, 458), PointF(-32, 458), PointF(-43, 444),
      PointF(-40, 366)], Palette.Main, Palette.Rim, 1.9);
    for Side := -1 to 1 do
      if Side <> 0 then
      begin
        Raster.Capsule(PointF(Side * 24, 406), PointF(Side * 22, 491), 6.5, Palette.Rim);
        Raster.Capsule(PointF(Side * 23, 409), PointF(Side * 21, 489), 3.8, Metal);
        Raster.Oval(PointF(Side * 22, 490), 6.0, 6.0, Palette.Trim);
      end;
    Raster.Capsule(Bar.Mount, PointF(0, 411), 13.5, Palette.Rim);
    Raster.Capsule(Bar.Mount, PointF(0, 410), 10.4, Tube);
    Raster.Capsule(PointF(-4, Bar.Mount.Y), PointF(-4, 407), 1.8, $F8F8F2);
    Raster.Capsule(PointF(-11, 318), PointF(11, 318), 5.8, Palette.Trim);
    Raster.Capsule(PointF(-11, 334), PointF(11, 334), 4.6, Palette.Rim);
    Raster.Capsule(PointF(-9, 335), PointF(9, 335), 2.6, Metal);
  end;

  PostRadius := 12.0;
  if Electric then PostRadius := 17.0;
  Raster.Capsule(PointF(Bar.Mount.X - PostRadius, Bar.Mount.Y + 5),
    PointF(Bar.Mount.X + PostRadius, Bar.Mount.Y + 5), 4.0, Palette.Rim);
  Raster.Capsule(PointF(Bar.Mount.X - PostRadius + 1, Bar.Mount.Y + 4),
    PointF(Bar.Mount.X + PostRadius - 1, Bar.Mount.Y + 4), 1.7, Tube);

  if Electric then
    DrawLight(Raster, Bar.Center.X, Bar.Center.Y + 3, 16, 9, Palette, Settings, False)
  else
    DrawLight(Raster, Bar.Center.X, Bar.Center.Y + 23, 8, 8, Palette, Settings, True);
end;

procedure DrawForearm(Raster: TRideRaster; const Grip: TPointF; Side: Integer;
  HandScale: Single; const Settings: TRideSettings);
var
  Elbow: TPointF;
  ArmAnchorX: Single;
  SkinEdge: Cardinal;

  procedure Taper(const A, B: TPointF; RA, RB: Single; Color: Cardinal);
  var
    Length, NX, NY: Single;
  begin
    Length := Sqrt(Sqr(B.X - A.X) + Sqr(B.Y - A.Y));
    if Length < 0.01 then Exit;
    // 中心線を保ったまま太さを変え、手首をグリップに固定する。
    NX := (A.Y - B.Y) / Length * HandScale;
    NY := (B.X - A.X) / Length * HandScale;
    Raster.Convex([PointF(A.X + RA * NX, A.Y + RA * NY),
      PointF(B.X + RB * NX, B.Y + RB * NY), PointF(B.X - RB * NX, B.Y - RB * NY),
      PointF(A.X - RA * NX, A.Y - RA * NY)], Color);
  end;

begin
  ArmAnchorX := Side * (114 + Settings.Tracks[rtArmX]);
  Elbow.X := ArmAnchorX + (Grip.X - ArmAnchorX) * 0.55 + Side * 22;
  // 腕の調整幅を保ったまま、グリップの上下移動に肘を同じ距離だけ追従させる。
  Elbow.Y := Grip.Y + Profiles[Settings.Kind].DefaultElbowY
    + (Settings.Tracks[rtArmY] - RideTracks[rtArmY].Initial) * 0.45;
  SkinEdge := MixColor(Settings.Skin, $583F43, 0.38);
  Taper(Elbow, Grip, 16, 11, SkinEdge);
  Taper(Elbow, Grip, 14, 9, Settings.Skin);
end;

procedure DrawHand(Raster: TRideRaster; const Grip: TPointF; Side: Integer;
  Scale: Single; Skin: Cardinal; OnHood: Boolean);
const
  // グリップ中心が原点。X が正の側は車体中央、Y が正の側は指先。
  Fingers: array[0..32] of TPointF = (
    (X:-18;Y:-4), (X:-16;Y:-9), (X:-12;Y:-13), (X:-7;Y:-16),
    (X:-1;Y:-18), (X:5;Y:-18), (X:11;Y:-17), (X:15;Y:-15),
    (X:17;Y:-12), (X:17.4;Y:-9), (X:16.4;Y:-4), (X:15.3;Y:2),
    (X:15;Y:7), (X:15;Y:11), (X:14.1;Y:14), (X:11.7;Y:15.6),
    (X:8.9;Y:15.5), (X:7.1;Y:14.3), (X:6.3;Y:12.3), (X:5.5;Y:14.7),
    (X:3.2;Y:16.3), (X:0.3;Y:16.4), (X:-2.5;Y:15.3), (X:-3.3;Y:13.3),
    (X:-4.5;Y:15.3), (X:-7;Y:15.7), (X:-10.2;Y:14.7), (X:-11.8;Y:12),
    (X:-12.4;Y:13.5), (X:-14.5;Y:13.1), (X:-16.5;Y:10.8),
    (X:-18.2;Y:6), (X:-19;Y:1));
  Thumb: array[0..11] of TPointF = (
    (X:-3;Y:10), (X:10;Y:8), (X:15;Y:8), (X:17.8;Y:8.8),
    (X:19.3;Y:10.4), (X:19.1;Y:12.8), (X:17.4;Y:15.8), (X:14.1;Y:18.2),
    (X:10.4;Y:20.2), (X:6.3;Y:21.1), (X:2.7;Y:20.2), (X:-0.3;Y:17.7));
var
  Edge: Cardinal;

  function At(const P: TPointF): TPointF;
  begin
    // 縦のブラケットでは指先を車体側へ、親指を上へ90度回してから左右を鏡像にする。
    if OnHood then
      Result := PointF(Grip.X - Side * P.Y * Scale, Grip.Y - P.X * Scale)
    else
      Result := PointF(Grip.X - Side * P.X * Scale, Grip.Y + P.Y * Scale);
  end;

  procedure Shape(const Points: array of TPointF; Color: Cardinal);
  var
    Transformed: array of TPointF;
    I: Integer;
  begin
    SetLength(Transformed, Length(Points));
    for I := 0 to High(Points) do Transformed[I] := At(Points[I]);
    Raster.OutlinedPolygon(Transformed, Color, Edge, 0.63 * Scale);
  end;

  procedure Crease(const Points: array of TPointF);
  var
    I: Integer;
  begin
    for I := 1 to High(Points) do
      Raster.Capsule(At(Points[I - 1]), At(Points[I]), 0.64 * Scale, Edge);
  end;

begin
  Edge := MixColor(Skin, $292129, 0.75);
  // 親指を下に回し、グリップ手前の4本の指を重ねる。
  Shape(Thumb, MixColor(Skin, Edge, 0.13));
  Shape(Fingers, Skin);
  Crease([PointF(-12.6, -1.8), PointF(-13.2, 2.8), PointF(-12.8, 7.7), PointF(-11.8, 12)]);
  Crease([PointF(-3.6, -2), PointF(-4.1, 2), PointF(-3.9, 7.8), PointF(-3.3, 13.3)]);
  Crease([PointF(6.8, -2.6), PointF(6.3, 1.5), PointF(6, 7.3), PointF(6.3, 12.3)]);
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
  HandScale: Single;
  I: Integer;
begin
  FRaster.Clear;
  Bar := MakeHandlebar(Settings, Time);
  HandScale := Settings.Tracks[rtHandScale] / 100;
  Palette.Main := Settings.Body;
  Palette.Trim := Settings.Trim;
  Palette.Rim := MixColor(Settings.Trim, $16202A, 0.72);
  Palette.Highlight := MixColor(Settings.Body, $FFFFFF, 0.38);
  Palette.Grip := Settings.Grip;
  Palette.GripHighlight := MixColor(Settings.Grip, $FFFFFF, 0.28);

  // 前腕、ハンドル、指の順で握りを合成し、前かごや灯体などでその手前を覆う。
  if Settings.ShowArms then
    for I := 0 to 1 do DrawForearm(FRaster, Bar.GripCenter[I], 2 * I - 1, HandScale, Settings);
  if Settings.Kind in [rkKickboard, rkElectricKickboard] then
    DrawKickboardControls(FRaster, Bar, Palette, Settings.Kind = rkElectricKickboard)
  else
  begin
    if Settings.Kind = rkScooter then
    begin
      FRaster.Capsule(Bar.Mount, Bar.Center, 19, Palette.Rim);
      FRaster.Capsule(Bar.Mount, Bar.Center, 15, MixColor(Palette.Main, Palette.Rim, 0.18));
    end
    else
    begin
      FRaster.Capsule(Bar.Mount, Bar.Center, 13, Palette.Rim);
      FRaster.Capsule(Bar.Mount, Bar.Center, 8, Palette.Trim);
    end;
    case Settings.Kind of
      rkCityBike: DrawCityBar(FRaster, Bar, Palette);
      rkRoadBike: DrawRoadBar(FRaster, Bar, Palette);
      rkMountainBike: DrawMountainBar(FRaster, Bar, Palette);
      rkScooter: DrawScooterBar(FRaster, Bar, Palette);
      rkSportScooter: DrawMotorControls(FRaster, Bar, Palette, True);
      rkNakedBike: DrawMotorControls(FRaster, Bar, Palette, False);
      rkChildBike: DrawChildBar(FRaster, Bar, Palette);
      rkRetroBike: DrawRetroBar(FRaster, Bar, Palette);
    end;
  end;
  if Settings.ShowArms then
    for I := 0 to 1 do DrawHand(FRaster, Bar.GripCenter[I], 2 * I - 1, HandScale,
      Settings.Skin, Settings.Kind = rkRoadBike);
  DrawBody(FRaster, Palette, Settings);
  case Settings.Kind of
    rkScooter: DrawScooterFront(FRaster, Bar, Palette, Settings);
    rkSportScooter: DrawSportScreen(FRaster, Bar.Center, Palette);
    rkKickboard, rkElectricKickboard: DrawKickboardFront(FRaster, Bar, Palette, Settings);
    rkChildBike:
      DrawLight(FRaster, Bar.Center.X - Min(34, (Bar.GripCenter[1].X - Bar.Center.X) * 0.5),
        Bar.Center.Y - 7, 19, 10, Palette, Settings, False);
  end;
  // 視点側の光は灯体の手前にも重なり、車体の輪郭の外まで広がる。
  FRaster.ApplyGlows(Settings.Tracks[rtLightBrightness] / 100);
  Result := FRaster.Data;
end;

end.
