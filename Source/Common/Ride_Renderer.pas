unit Ride_Renderer;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 車種ごとの車体と可動部を組み立て、立ち絵と共通の3D空間に配置する。

interface

uses
  AviUtl2FilterTypes, Ride_Settings, Ride_Mesh;

type
  TRideRenderer = class
  private
    FMesh: TRideMesh;
    FMeshReady: Boolean;
    FMeshSettings: TRideSettings;
    FMeshTime: Double;
    procedure BuildMesh(const Settings: TRideSettings; Time: Double);
  public
    // インスタンス内で再利用するメッシュを所有する。破棄時に頂点バッファも解放する。
    constructor Create;
    destructor Destroy; override;
    // 設定と Video 内の時刻（秒）から1フレームを作り、ホストへ三角形を送る。
    // Video は描画コールバック中だけ借用する。
    procedure Render(Video: PFILTER_PROC_VIDEO; const Settings: TRideSettings);
  end;

implementation

uses
  System.Math, System.Types, System.Math.Vectors, System.SysUtils, Ride_Grip;

type
  TVehicleProfile = record
    GripY, Rise, MountY: Single;
    DefaultElbowY: Single; // ハンドル調整に追従する、グリップから肘までの初期の上下差。
  end;

  THandlebar = record
    Center, Mount: TPointF;
    Bend, GripCenter: array[0..1] of TPointF;
    Grips: array[0..1] of TRideGrip;
  end;

  TBodyPalette = record
    Main, Trim, Rim, Highlight, Grip, GripHighlight: Cardinal;
  end;

  TChassisProfile = record
    AxleY, WheelRadius, HalfTire, FrontZ, RearZ, SaddleY: Single;
  end;

const
  BaseRenderScale = 2; // 設定値100%に対応する、図形座標から出力ピクセルへの倍率。
  HandleFront = -118;
  GripDepth = HandleFront + 8;
  FrontCover = -174;
  RiderPlane = 0;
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
  ChassisProfiles: array[TRideKind] of TChassisProfile = (
    (AxleY: 312; WheelRadius: 132; HalfTire: 13; FrontZ: -160; RearZ: 262; SaddleY: 146),
    (AxleY: 314; WheelRadius: 137; HalfTire: 9;  FrontZ: -166; RearZ: 276; SaddleY: 109),
    (AxleY: 315; WheelRadius: 145; HalfTire: 19; FrontZ: -158; RearZ: 287; SaddleY: 122),
    (AxleY: 326; WheelRadius: 105; HalfTire: 24; FrontZ: -177; RearZ: 284; SaddleY: 178),
    (AxleY: 319; WheelRadius: 109; HalfTire: 27; FrontZ: -179; RearZ: 303; SaddleY: 161),
    (AxleY: 321; WheelRadius: 125; HalfTire: 26; FrontZ: -170; RearZ: 307; SaddleY: 149),
    (AxleY: 503; WheelRadius: 49;  HalfTire: 13; FrontZ: -172; RearZ: 191; SaddleY: 0),
    (AxleY: 486; WheelRadius: 72;  HalfTire: 26; FrontZ: -177; RearZ: 232; SaddleY: 0),
    (AxleY: 280; WheelRadius: 97;  HalfTire: 14; FrontZ: -144; RearZ: 194; SaddleY: 140),
    (AxleY: 287; WheelRadius: 109; HalfTire: 17; FrontZ: -157; RearZ: 238; SaddleY: 130)
  );

function Along(const A, B: TPointF; Ratio: Single): TPointF;
begin
  Result := PointF(A.X + (B.X - A.X) * Ratio, A.Y + (B.Y - A.Y) * Ratio);
end;

function GripForBar(const Anchor, Bend: TPointF; Kind: TRideKind; Side: Integer): TRideGrip;
var
  Inner, Outer: TPointF;
  Radius: Single;
begin
  Inner := Along(Anchor, Bend, 0.6);
  Outer := PointF(Anchor.X + Side * 20, Anchor.Y);
  Radius := 10;
  case Kind of
    rkCityBike, rkChildBike, rkRetroBike:
      begin
        Inner := PointF(Anchor.X - Side * 23, Anchor.Y - 5);
        Outer := PointF(Anchor.X + Side * 24, Anchor.Y + 7);
        Radius := 9.0;
      end;
    rkRoadBike:
      begin
        Inner := PointF(Anchor.X - Side * 9, Anchor.Y - 42);
        Outer := PointF(Anchor.X + Side * 4, Anchor.Y + 25);
        Radius := 10.5;
      end;
    rkMountainBike:
      begin
        Inner := PointF(Anchor.X - Side * 28, Anchor.Y + 5);
        Outer := PointF(Anchor.X + Side * 27, Anchor.Y - 4);
        Radius := 9.5;
      end;
    rkScooter:
      begin
        Inner := PointF(Anchor.X - Side * 19, Anchor.Y - 2);
        Outer := PointF(Anchor.X + Side * 21, Anchor.Y + 5);
        Radius := 8.5;
      end;
  end;
  Result := MakeRideGrip(Anchor, Inner, Outer, GripDepth, Radius, Side);
end;

function MakeHandlebar(const Settings: TRideSettings; Time: Double): THandlebar;
var
  Profile: TVehicleProfile;
  X, Y, HalfWidth, Amount, Phase, Tilt: Single;
  I, Side: Integer;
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
    Result.Grips[I] := GripForBar(Result.GripCenter[I], Result.Bend[I], Settings.Kind, Side);
  end;
end;

// 画素座標の3次曲線を丸端の線分でつなぐ。金属の反射は同じ曲線に重ねる。
procedure StrokeCurve(Mesh: TRideMesh; const A, B, C, D: TPointF;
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
    Mesh.Capsule(Last, Next, Radius, Color);
    Last := Next;
  end;
end;

procedure QueueHeadlightGlow(Mesh: TRideMesh; const Center: TPointF; RX, RY: Single;
  Color: Cardinal);
begin
  // 正面に向いた光は、投影されたレンズの縦横比に合わせて周囲へ広がる。
  Mesh.QueueGlow(Center, 16 + RX * 2.55, 16 + RY * 2.5, Color);
end;

procedure DrawLight(Mesh: TRideMesh; X, Y, RX, RY: Single;
  const Palette: TBodyPalette; const Settings: TRideSettings; RoundLens: Boolean);
var
  Lens, GlassHighlight: Cardinal;
  LensRX, LensRY: Single;
begin
  Lens := $455665;
  if Settings.LightOn then Lens := Settings.Light;
  GlassHighlight := MixColor(Lens, $FFFFFF, 0.34);
  LensRX := RX;
  LensRY := RY;
  if RoundLens then
  begin
    Mesh.Oval(PointF(X, Y), RX, RY, Palette.Rim);
    Mesh.Oval(PointF(X, Y), RX - 4, RY - 4, Lens);
  end
  else
  begin
    Mesh.Convex([PointF(X - RX, Y - RY), PointF(X + RX, Y - RY),
      PointF(X + RX * 0.75, Y + RY), PointF(X - RX * 0.75, Y + RY)], Palette.Rim);
    LensRX := RX - 5;
    LensRY := RY - 4;
    Mesh.Convex([PointF(X - LensRX, Y - LensRY), PointF(X + LensRX, Y - LensRY),
      PointF(X + LensRX * 0.75, Y + LensRY), PointF(X - LensRX * 0.75, Y + LensRY)], Lens);
  end;
  Mesh.Capsule(PointF(X - 0.40 * LensRX, Y - 0.25 * LensRY),
    PointF(X + 0.40 * LensRX, Y - 0.25 * LensRY), 1.8, GlassHighlight);
  if Settings.LightOn then QueueHeadlightGlow(Mesh, PointF(X, Y), RX, RY, Lens);
end;

procedure DrawCityBody(Mesh: TRideMesh; const Palette: TBodyPalette; const Settings: TRideSettings);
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
    Mesh.Capsule(A, B, Radius, MetalEdge);
    Mesh.Capsule(PointF(A.X - 0.45, A.Y - 0.6), PointF(B.X - 0.45, B.Y - 0.6),
      Radius * 0.56, Metal);
  end;

begin
  Metal := MixColor(Palette.Trim, $EBEAE3, 0.70);
  MetalEdge := MixColor(Palette.Trim, $26323B, 0.37);
  Mesh.Capsule(PointF(0, 146), PointF(0, 250), 15, Palette.Rim);
  Mesh.Capsule(PointF(0, 150), PointF(0, 247), 11, Palette.Main);
  for Side := -1 to 1 do
  begin
    if Side = 0 then Continue;
    Wire(PointF(Side * 64, Bottom - 7), PointF(Side * 28, 301), 3.7);
    Mesh.Capsule(PointF(Side * 11, 243), PointF(Side * 25, 271), 11, Palette.Rim);
    Mesh.Capsule(PointF(Side * 25, 268), PointF(Side * 28, 314), 9, Palette.Rim);
    Mesh.Capsule(PointF(Side * 11, 243), PointF(Side * 25, 271), 7, Palette.Main);
    Mesh.Capsule(PointF(Side * 25, 268), PointF(Side * 28, 314), 6, Palette.Main);
    Mesh.Capsule(PointF(Side * 23, 279), PointF(Side * 26, 309), 1.5, Palette.Highlight);
  end;

  // かごは後方を透かす。先に支柱を描いて、格子の隙間から見えるようにする。
  for Side := -1 to 1 do
    if Side <> 0 then
    begin
      Mesh.Tube(TPoint3D.Create(Side * TopHalf, Top, FrontCover - 26),
        TPoint3D.Create(Side * 106, Top, FrontCover + 90), 5, 4, MetalEdge);
      Mesh.Tube(TPoint3D.Create(Side * BottomHalf, Bottom, FrontCover - 26),
        TPoint3D.Create(Side * 81, Bottom - 8, FrontCover + 73), 4, 3, MetalEdge);
      for I := 1 to 4 do
      begin
        Ratio := I / 4;
        Mesh.Tube(TPoint3D.Create(Side * (TopHalf - 15 * Ratio), Top,
          FrontCover - 26 + 116 * Ratio), TPoint3D.Create(Side * (BottomHalf - 18 * Ratio),
          Bottom - 8 * Ratio, FrontCover - 26 + 99 * Ratio), 2.2, 1.8, Metal);
      end;
    end;
  Mesh.Tube(TPoint3D.Create(-106, Top, FrontCover + 90),
    TPoint3D.Create(106, Top, FrontCover + 90), 4, 4, MetalEdge);
  Mesh.BeginPart(FrontCover - 21, 14);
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
  Mesh.Oval(PointF(-48, 286), 21, 23, Metal);
  DrawLight(Mesh, -48, 286, 18.5, 20.5, Palette, Settings, True);
end;

procedure DrawRoadBody(Mesh: TRideMesh; const Palette: TBodyPalette;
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
      StrokeCurve(Mesh, PointF(Side * 12, 185), PointF(Side * 30, 185),
        PointF(Side * 31, 263), PointF(Side * 39, 314), 8.6, Palette.Rim);
      StrokeCurve(Mesh, PointF(Side * 12, 185), PointF(Side * 30, 185),
        PointF(Side * 31, 263), PointF(Side * 39, 314), 6.5, Carbon);
      Mesh.Capsule(PointF(Side * 26, 227), PointF(Side * 34, 307), 1.35, Glint);
    end;
  Mesh.OutlinedPolygon([PointF(-16, 83), PointF(16, 83), PointF(22, 91),
    PointF(20, 109), PointF(17, 148), PointF(22, 189), PointF(15, 196),
    PointF(-15, 196), PointF(-22, 189), PointF(-17, 148), PointF(-20, 109),
    PointF(-22, 91)], Palette.Main, Palette.Rim, 1.6);
  Mesh.Capsule(PointF(-12, 112), PointF(-10, 164), 1.8, Palette.Highlight);
  DrawLight(Mesh, 0, 80, 17, 7.8, Palette, Settings, False);
end;

procedure DrawMountainBody(Mesh: TRideMesh; const Palette: TBodyPalette;
  const Settings: TRideSettings);
var
  Side: Integer;
  Carbon, Alloy: Cardinal;
begin
  Carbon := MixColor(Palette.Trim, $1B202A, 0.66);
  Alloy := MixColor(Palette.Trim, $DAE2E6, 0.64);
  Mesh.Capsule(PointF(0, 78), PointF(0, 147), 17, Palette.Rim);
  Mesh.Capsule(PointF(0, 79), PointF(0, 146), 13.4, Palette.Main);
  Mesh.Capsule(PointF(-7, 102), PointF(-7, 132), 2, Palette.Highlight);
  Mesh.Capsule(PointF(-26, 156), PointF(26, 156), 13, Carbon);
  for Side := -1 to 1 do
    if Side <> 0 then
    begin
      Mesh.Capsule(PointF(Side * 29, 163), PointF(Side * 32, 243), 10, Palette.Rim);
      Mesh.Capsule(PointF(Side * 29, 165), PointF(Side * 32, 242), 7, Alloy);
      Mesh.Capsule(PointF(Side * 27, 171), PointF(Side * 30, 232), 1.6, $E4EBEC);
      Mesh.Capsule(PointF(Side * 32, 237), PointF(Side * 34, 316), 13, Palette.Rim);
      Mesh.Capsule(PointF(Side * 32, 237), PointF(Side * 34, 315), 9.7, Carbon);
      Mesh.Oval(PointF(Side * 28, 150), 8, 5, Alloy);
    end;
  StrokeCurve(Mesh, PointF(-31, 246), PointF(-25, 199), PointF(25, 199),
    PointF(31, 246), 7, Carbon);
  DrawLight(Mesh, 0, 98, 16, 7.8, Palette, Settings, False);
end;

procedure DrawScooterBody(Mesh: TRideMesh; const Palette: TBodyPalette);
var
  Metal, SidePaint: Cardinal;
begin
  Metal := MixColor(Palette.Trim, $F2E6D1, 0.70);
  SidePaint := MixColor(Palette.Main, Palette.Rim, 0.32);
  // 前フェンダーの取付部は、前カバー下部の切り欠きから見える。
  Mesh.Capsule(PointF(0, 215), PointF(0, 251), 26, Palette.Rim);
  Mesh.OutlinedPolygon([PointF(-23, 35), PointF(23, 35), PointF(42, 47),
    PointF(57, 72), PointF(79, 98), PointF(98, 124), PointF(108, 157), PointF(110, 197),
    PointF(104, 240), PointF(91, 275), PointF(77, 292), PointF(68, 290),
    PointF(68, 253), PointF(56, 228), PointF(31, 215), PointF(0, 211),
    PointF(-31, 215), PointF(-56, 228), PointF(-68, 253), PointF(-68, 290),
    PointF(-77, 292), PointF(-91, 275), PointF(-104, 240), PointF(-110, 197),
    PointF(-108, 157), PointF(-98, 124), PointF(-79, 98), PointF(-57, 72), PointF(-42, 47)],
    Palette.Main, Palette.Rim, 2.5);
  StrokeCurve(Mesh, PointF(-69, 105), PointF(-104, 158), PointF(-66, 197),
    PointF(0, 194), 3.9, Metal);
  StrokeCurve(Mesh, PointF(69, 105), PointF(104, 158), PointF(66, 197),
    PointF(0, 194), 3.9, Metal);
  Mesh.Oval(PointF(0, 121), 15, 15, Palette.Rim);
  Mesh.Oval(PointF(0, 121), 11, 11, Metal);
  Mesh.Capsule(PointF(-4, 121), PointF(4, 121), 1.55, Palette.Rim);
  Mesh.OutlinedPolygon([PointF(-48, 260), PointF(-41, 243), PointF(-23, 232),
    PointF(0, 228), PointF(23, 232), PointF(41, 243), PointF(48, 260),
    PointF(44, 283), PointF(29, 296), PointF(0, 300), PointF(-29, 296),
    PointF(-44, 283)], SidePaint, Palette.Rim, 2.1);
  Mesh.Oval(PointF(-9, 254), 22, 11, Palette.Highlight);
end;

procedure DrawSportScooterBody(Mesh: TRideMesh; const Palette: TBodyPalette;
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
  Mesh.OutlinedPolygon([PointF(-31, 32), PointF(31, 32), PointF(68, 43),
    PointF(83, 62), PointF(99, 129), PointF(102, 206), PointF(92, 274),
    PointF(70, 304), PointF(58, 299), PointF(57, 255), PointF(43, 218),
    PointF(0, 196), PointF(-43, 218), PointF(-57, 255), PointF(-58, 299),
    PointF(-70, 304), PointF(-92, 274), PointF(-102, 206), PointF(-99, 129),
    PointF(-83, 62), PointF(-68, 43)], Palette.Main, Palette.Rim, 2.6);
  Mesh.Convex([PointF(-51, 169), PointF(51, 169), PointF(63, 192),
    PointF(53, 243), PointF(-53, 243), PointF(-63, 192)], Palette.Rim);
  for Side := -1 to 1 do
    if Side <> 0 then
    begin
      Mesh.Convex([P(9, 87), P(31, 44), P(69, 57), P(73, 84), P(47, 107)], Palette.Rim);
      Mesh.Capsule(P(29, 61), P(55, 77), 1.8, Palette.Trim);
      Mesh.Capsule(P(23, 71), P(48, 88), 1.35, Palette.Trim);
      Mesh.OutlinedPolygon([P(12, 130), P(31, 111), P(76, 102), P(85, 118),
        P(76, 151), P(45, 161), P(21, 148)], Lens, Palette.Rim, 3.0);
      Mesh.Capsule(P(24, 129), P(72, 114), 2.0, MixColor(Lens, $FFFFFF, 0.58));
      if Settings.LightOn then QueueHeadlightGlow(Mesh, P(48, 132), 36, 27, Lens);
      Mesh.Capsule(P(82, 164), P(85, 182), 4.1, Alloy);
      Mesh.Capsule(P(43, 244), P(46, 309), 7.5, Palette.Rim);
      Mesh.Capsule(P(43, 246), P(46, 306), 4.4, Alloy);
    end;
  Mesh.Convex([PointF(-32, 40), PointF(32, 40),
    PointF(22, 94), PointF(0, 112), PointF(-22, 94)], Shade);
  Mesh.OutlinedPolygon([PointF(-45, 260), PointF(-39, 224), PointF(-25, 209),
    PointF(0, 204), PointF(25, 209), PointF(39, 224), PointF(45, 260),
    PointF(23, 279), PointF(-23, 279)], Shade, Palette.Rim, 1.7);
  Mesh.Capsule(PointF(-12, 223), PointF(-6, 257), 2.2, Palette.Highlight);
end;

procedure DrawNakedBody(Mesh: TRideMesh; const Palette: TBodyPalette;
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
  Mesh.Capsule(PointF(0, 150), PointF(0, 228), 37, Palette.Rim);
  for Side := -1 to 1 do
    if Side <> 0 then
    begin
      Mesh.OutlinedPolygon([P(17, 84), P(44, 80), P(67, 101), P(73, 132),
        P(57, 163), P(27, 169)], Palette.Main, Palette.Rim, 2.0);
      Mesh.Capsule(P(43, 94), P(59, 115), 2.4, Palette.Highlight);
      Mesh.Capsule(P(31, 177), P(57, 177), 10, Carbon);
      Mesh.Capsule(P(32, 213), P(65, 213), 11, Carbon);
      for I := 0 to 3 do
        Mesh.Capsule(P(14, 181 + 7 * I), P(55, 181 + 7 * I), 1.5, Palette.Trim);
      Mesh.Capsule(P(29, 101), P(35, 242), 9, Palette.Rim);
      Mesh.Capsule(P(29, 105), P(34, 222), 5.9, Chrome);
      Mesh.Capsule(P(33, 211), P(37, 319), 9.9, Palette.Rim);
      Mesh.Capsule(P(34, 216), P(37, 316), 6.25, Carbon);
      Mesh.Capsule(P(53, 117), P(68, 117), 4.1, Palette.Rim);
      Mesh.Oval(P(67, 117), 11, 8.5, Palette.Rim);
      Mesh.Oval(P(67, 116), 8, 5.5, $C88140);
    end;
  Mesh.Oval(PointF(0, 77), 42, 42, Palette.Rim);
  Mesh.Oval(PointF(0, 77), 38.8, 38.5, Chrome);
  DrawLight(Mesh, 0, 77, 35, 35, Palette, Settings, True);
  Mesh.OutlinedPolygon([PointF(-41, 259), PointF(-33, 239), PointF(-16, 232),
    PointF(16, 232), PointF(33, 239), PointF(41, 259), PointF(27, 269),
    PointF(-27, 269)], Palette.Main, Palette.Rim, 2.1);
  Mesh.Capsule(PointF(-22, 243), PointF(-8, 239), 2, Palette.Highlight);
end;

procedure DrawChildBody(Mesh: TRideMesh; const Palette: TBodyPalette);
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
  Mesh.Capsule(PointF(0, 172), PointF(0, 226), 14, Palette.Rim);
  Mesh.Capsule(PointF(0, 169), PointF(0, 226), 10, Palette.Main);
  for Side := -1 to 1 do
    if Side <> 0 then
    begin
      StrokeCurve(Mesh, P(8, 219), P(32, 226), P(33, 255), P(34, 279), 9.7, Palette.Rim);
      StrokeCurve(Mesh, P(8, 219), P(32, 226), P(33, 255), P(34, 279), 7.3, Palette.Main);
      Mesh.Capsule(P(28, 239), P(30, 269), 1.6, Palette.Highlight);
    end;
  Mesh.OutlinedPolygon([PointF(-87, 82), PointF(-65, 72), PointF(0, 66),
    PointF(65, 72), PointF(87, 82), PointF(78, 149), PointF(67, 192),
    PointF(49, 201), PointF(-49, 201), PointF(-67, 192), PointF(-78, 149)],
    Cream, Palette.Main, 2.0);
  // 籠目の継ぎ目を各段で交互にずらし、白い編みかごの表面に見せる。
  for Row := 0 to 6 do
  begin
    Y := 98 + Row * 13;
    Half := 79 - Row * 2.2;
    Mesh.Capsule(PointF(-Half, Y + 5), PointF(Half, Y + 5), 0.9, Seam);
    for Column := -4 to 4 do
    begin
      X := Column * 14 + (Row mod 2) * 7;
      if Abs(X) < Half - 3 then
        Mesh.Capsule(PointF(X, Y - 6), PointF(X, Y + 4), 0.7, Seam);
    end;
  end;
  StrokeCurve(Mesh, PointF(-86, 83), PointF(-59, 65), PointF(59, 65),
    PointF(86, 83), 7.4, Palette.Main);
  Mesh.Capsule(PointF(-59, 196), PointF(59, 196), 5.8, Palette.Main);
  for Side := -1 to 1 do
    if Side <> 0 then
    begin
      Mesh.OutlinedPolygon([P(4, 127), P(27, 132), P(34, 157),
        P(24, 151), P(17, 157)], Palette.Main, RibbonShade, 1.0);
      Mesh.OutlinedPolygon([P(3, 122), P(17, 111), P(31, 106), P(39, 111),
        P(42, 122), P(37, 136), P(26, 141), P(11, 134)], Palette.Main, RibbonShade, 1.2);
      Mesh.Capsule(P(20, 121), P(29, 116), 1.4, Palette.Highlight);
    end;
  Mesh.Capsule(PointF(0, 117), PointF(0, 131), 8.3, RibbonShade);
  Mesh.Capsule(PointF(0, 118), PointF(0, 130), 6.3, Palette.Main);
end;

procedure DrawRetroBody(Mesh: TRideMesh; const Palette: TBodyPalette;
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
  Mesh.Capsule(PointF(0, 91), PointF(0, 183), 17, Palette.Rim);
  Mesh.Capsule(PointF(0, 95), PointF(0, 178), 12.8, Palette.Main);
  Mesh.Capsule(PointF(-80, 70), PointF(80, 70), 7.8, Palette.Rim);
  Mesh.Capsule(PointF(-73, 68), PointF(73, 68), 2.2, Chrome);
  for Side := -1 to 1 do
    if Side <> 0 then
    begin
      Mesh.Capsule(P(13, 168), P(34, 228), 8.8, Palette.Rim);
      Mesh.Capsule(P(33, 224), P(39, 284), 8.3, Panel);
      Mesh.Capsule(P(22, 189), P(36, 276), 2.1, Chrome);
      Mesh.OutlinedPolygon([P(7, 85), P(26, 66), P(94, 66), P(110, 82),
        P(101, 135), P(85, 151), P(38, 147), P(25, 135)],
        Panel, Chrome, 3.25);
      Mesh.OutlinedPolygon([P(21, 85), P(32, 77), P(76, 77), P(88, 85),
        P(82, 112), P(33, 116)], Lens, Palette.Rim, 1.8);
      Mesh.Capsule(P(36, 84), P(78, 84), 1.5, MixColor(Lens, $FFFFFF, 0.42));
      if Settings.LightOn then QueueHeadlightGlow(Mesh, P(54, 96), 33, 19, Lens);
      for I := 0 to 2 do
      begin
        Mesh.Capsule(P(96 - I * 5, 98 + I * 10), P(91 - I * 5, 120 + I * 7),
          2.25, $DD8D3F);
        Mesh.Capsule(P(91 - I * 5, 120 + I * 7), P(43 + I * 6, 124 + I * 7),
          2.25, $DD8D3F);
      end;
    end;
end;

procedure DrawBody(Mesh: TRideMesh; const Palette: TBodyPalette;
  const Settings: TRideSettings);
begin
  case Settings.Kind of
    rkCityBike: DrawCityBody(Mesh, Palette, Settings);
    rkRoadBike: DrawRoadBody(Mesh, Palette, Settings);
    rkMountainBike: DrawMountainBody(Mesh, Palette, Settings);
    rkScooter: DrawScooterBody(Mesh, Palette);
    rkSportScooter: DrawSportScooterBody(Mesh, Palette, Settings);
    rkNakedBike: DrawNakedBody(Mesh, Palette, Settings);
    rkChildBike: DrawChildBody(Mesh, Palette);
    rkRetroBike: DrawRetroBody(Mesh, Palette, Settings);
  end;
end;

procedure DrawChassis(Mesh: TRideMesh; const Bar: THandlebar; const Palette: TBodyPalette;
  Kind: TRideKind);
var
  P: TChassisProfile;
  Neck, Bottom, Seat, Hub: TPoint3D;
  Side: Integer;
  Half, SeatDepth: Single;

  procedure DrawWheel(Z: Single);
  var
    Center, EndOfSpoke: TPoint3D;
    I, Spokes: Integer;
    Radius, Thickness, Angle: Single;
  begin
    Center := TPoint3D.Create(0, P.AxleY, Z);
    Thickness := P.HalfTire * 0.78;
    Radius := P.WheelRadius - Thickness * 1.25;
    Mesh.Tire(Center, P.WheelRadius, P.HalfTire, Thickness, $151C23);
    Mesh.Tire(Center, Radius + 4, P.HalfTire * 0.60, 4.5, Palette.Trim);
    Mesh.Tube(Center + TPoint3D.Create(-P.HalfTire - 4, 0, 0),
      Center + TPoint3D.Create(P.HalfTire + 4, 0, 0), P.HalfTire * 0.62 + 4,
      P.HalfTire * 0.62 + 4, Palette.Rim);
    Spokes := 14;
    if Kind in [rkScooter, rkSportScooter, rkNakedBike, rkKickboard, rkElectricKickboard] then
      Spokes := 6;
    for I := 0 to Spokes - 1 do
    begin
      Angle := I * (2 * Pi / Spokes);
      EndOfSpoke := Center + TPoint3D.Create(0, Cos(Angle) * Radius, Sin(Angle) * Radius);
      Mesh.Tube(Center + TPoint3D.Create((2 * (I mod 2) - 1) * P.HalfTire * 0.65, 0, 0),
        EndOfSpoke, 1.4 + (14 - Spokes) * 0.48, 1.4 + (14 - Spokes) * 0.33, Palette.Trim);
    end;
  end;

begin
  P := ChassisProfiles[Kind];
  DrawWheel(P.FrontZ);
  DrawWheel(P.RearZ);
  Neck := TPoint3D.Create(Bar.Mount.X, Bar.Mount.Y, HandleFront + 30);
  Hub := TPoint3D.Create(0, P.AxleY, P.RearZ);
  Half := P.HalfTire + 10;
  for Side := -1 to 1 do
    if Side <> 0 then
      Mesh.Tube(Neck + TPoint3D.Create(Side * 10, 0, 0),
        TPoint3D.Create(Side * Half, P.AxleY, P.FrontZ), 7, 5.5, Palette.Trim);

  if Kind in [rkKickboard, rkElectricKickboard] then
  begin
    Half := 25 + P.HalfTire;
    Mesh.BeginPart(P.FrontZ + 24, P.RearZ - P.FrontZ - 35);
    Mesh.Convex([PointF(-Half, P.AxleY - 12), PointF(Half, P.AxleY - 12),
      PointF(Half - 5, P.AxleY + 5), PointF(5 - Half, P.AxleY + 5)], Palette.Main);
    Mesh.Tube(TPoint3D.Create(0, P.AxleY - 82, P.FrontZ + 14),
      TPoint3D.Create(0, P.AxleY - 9, P.FrontZ + 38), 10, 13, Palette.Main);
    for Side := -1 to 1 do
      if Side <> 0 then
        Mesh.Tube(TPoint3D.Create(Side * 0.7 * Half, P.AxleY, P.RearZ - 45),
          Hub + TPoint3D.Create(Side * (P.HalfTire + 5), 0, 0), 6, 5, Palette.Rim);
    Exit;
  end;

  Bottom := TPoint3D.Create(0, P.AxleY - 25, 38);
  Seat := TPoint3D.Create(0, P.SaddleY + 5, P.RearZ * 0.55);
  if Kind = rkNakedBike then
  begin
    // ネイキッドはタンクと座面を分け、横から見えるエンジンと後輪のアームを出す。
    Mesh.BeginPart(-92, 190);
    Mesh.Convex([PointF(-36, 99), PointF(36, 99), PointF(61, 129), PointF(55, 170),
      PointF(31, 180), PointF(-31, 180), PointF(-55, 170), PointF(-61, 129)], Palette.Main);
    Mesh.BeginPart(92, P.RearZ - 80);
    Mesh.Convex([PointF(-39, P.SaddleY - 3), PointF(39, P.SaddleY - 3),
      PointF(34, P.SaddleY + 15), PointF(-34, P.SaddleY + 15)], Palette.Grip);
    Mesh.Tube(Neck, Bottom, 12, 15, Palette.Trim);
    Mesh.Tube(Bottom, Seat, 16, 13, Palette.Rim);
    Mesh.Tube(TPoint3D.Create(0, 201, -16), TPoint3D.Create(0, 256, 74), 52, 34, Palette.Rim);
    for Side := -1 to 1 do
      if Side <> 0 then
      begin
        Mesh.Tube(Bottom + TPoint3D.Create(Side * 23, 0, 0),
          Hub + TPoint3D.Create(Side * Half, 0, 0), 12, 7, Palette.Trim);
        Mesh.Tube(Bottom + TPoint3D.Create(Side * 50, 9, 9),
          Hub + TPoint3D.Create(Side * 56, 9, 33), 11, 9, Palette.Rim);
      end;
  end
  else if Kind in [rkScooter, rkSportScooter] then
  begin
    SeatDepth := P.RearZ * 0.79;
    Mesh.BeginPart(P.FrontZ + 37, SeatDepth - P.FrontZ + 37);
    Half := 52 + P.HalfTire;
    Mesh.Convex([PointF(-44, P.SaddleY + 22), PointF(44, P.SaddleY + 22),
      PointF(Half, P.SaddleY + 53), PointF(Half - 7, P.SaddleY + 102),
      PointF(32, P.SaddleY + 119), PointF(-32, P.SaddleY + 119),
      PointF(7 - Half, P.SaddleY + 102), PointF(-Half, P.SaddleY + 53)], Palette.Main);
    Mesh.BeginPart(-12, SeatDepth);
    Mesh.Convex([PointF(-55, P.SaddleY), PointF(55, P.SaddleY),
      PointF(47, P.SaddleY + 21), PointF(-47, P.SaddleY + 21)], Palette.Grip);
    Mesh.Tube(Bottom, Seat, 28, 24, Palette.Rim);
    Mesh.Tube(Bottom, Hub, 16, 7, Palette.Trim);
  end
  else
  begin
    Mesh.Tube(Neck, Bottom, 11, 13, Palette.Main);
    Mesh.Tube(Bottom, Seat, 11, 8, Palette.Main);
    if Kind in [rkRoadBike, rkMountainBike] then
      Mesh.Tube(Neck, Seat, 8, 7, Palette.Main)
    else
      Mesh.Tube(Neck + TPoint3D.Create(0, 55, 0), Bottom + TPoint3D.Create(0, -20, 0),
        7, 8, Palette.Trim);
    for Side := -1 to 1 do
      if Side <> 0 then
      begin
        Mesh.Tube(Seat + TPoint3D.Create(Side * 9, 8, 0),
          Hub + TPoint3D.Create(Side * Half, 0, 0), 5.5, 4, Palette.Main);
        Mesh.Tube(Bottom + TPoint3D.Create(Side * 9, 0, 0),
          Hub + TPoint3D.Create(Side * Half, 0, 0), 6, 4, Palette.Main);
        Mesh.Tube(Bottom, Bottom + TPoint3D.Create(Side * 51, 12 * Side, 0), 4, 4, Palette.Trim);
      end;
    Mesh.BeginPart(Seat.Z - 29, 74);
    Mesh.Convex([PointF(-26, Seat.Y - 9), PointF(26, Seat.Y - 9), PointF(30, Seat.Y + 2),
      PointF(-30, Seat.Y + 2)], Palette.Grip);
  end;
end;

procedure DrawBar(Mesh: TRideMesh; const Bar: THandlebar; const Palette: TBodyPalette);
var
  I: Integer;
begin
  for I := 0 to 1 do
  begin
    Mesh.BeginPart(GripDepth - 4, 16);
    Mesh.Capsule(Bar.Center, Bar.Bend[I], 10, Palette.Rim);
    Mesh.Capsule(Bar.Center, Bar.Bend[I], 6, Palette.Trim);
    Mesh.Tube(TPoint3D.Create(Bar.Bend[I].X, Bar.Bend[I].Y, GripDepth),
      Bar.Grips[I].Inner, 6, 6, Palette.Trim);
  end;
  Mesh.Oval(Bar.Center, 20, 13, Palette.Rim);
  Mesh.Oval(Bar.Center, 14, 8, Palette.Trim);
end;

procedure DrawCityBar(Mesh: TRideMesh; const Bar: THandlebar; const Palette: TBodyPalette;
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
    Inner := PointF(Bar.Grips[I].Inner.X, Bar.Grips[I].Inner.Y);
    Span := Abs(Inner.X - Bar.Center.X);
    B := PointF(Bar.Center.X + Side * Span * 0.86, Bar.Center.Y + 2);
    C := PointF(Inner.X - Side * Span * 0.25, Inner.Y - 12);
    Mesh.BeginPart(GripDepth + 1, 16);
    StrokeCurve(Mesh, Bar.Center, B, C, Inner, 8.4, Edge);
    Mesh.BeginPart(GripDepth + 0.5, 12);
    StrokeCurve(Mesh, Bar.Center, B, C, Inner, 6.1, Steel);
    Mesh.BeginPart(GripDepth, 5);
    StrokeCurve(Mesh, Bar.Center, B, C, Inner, 2.55, Shimmer, -2);

    Pivot := AtGrip(-19, -5);
    // レバーとワイヤーは握りから別の深さに置き、描画順の加算で指の前へ出ないようにする。
    Mesh.BeginPart(GripDepth + 7, 10);
    StrokeCurve(Mesh, Pivot, AtGrip(-18, 13), AtGrip(20, 17), AtGrip(43, 18), 3.3, Edge);
    Mesh.BeginPart(GripDepth + 6.5, 4);
    StrokeCurve(Mesh, Pivot, AtGrip(-18, 13), AtGrip(20, 17), AtGrip(43, 18), 1.8, Shimmer, -0.7);
    if Child then Mesh.Capsule(AtGrip(-23, -8), AtGrip(-19, 8), 6.4, Cable);
    Mesh.Oval(Pivot, 5, 4.2, Edge);
    Mesh.Oval(PointF(Pivot.X, Pivot.Y - 0.8), 2.45, 2, Shimmer);
  end;
  Mesh.Oval(Bar.Center, 14, 10, Edge);
  Mesh.Oval(PointF(Bar.Center.X, Bar.Center.Y - 1), 10.5, 7, Steel);

  // ワイヤーは可動側のレバーから車体側の留め具まで、正面で交差させる。
  for I := 0 to 1 do
  begin
    Side := 2 * I - 1;
    Grip := Bar.GripCenter[I];
    Pivot := AtGrip(-19, -5);
    B := PointF(Bar.Center.X + (Grip.X - Bar.Center.X) * 0.24, Grip.Y + 4);
    C := PointF(Bar.Center.X - Side * 12, Bar.Center.Y - 10);
    Outer := PointF(-Side * 28, 84);
    Mesh.BeginPart(GripDepth + 3, 6);
    StrokeCurve(Mesh, Pivot, B, C, Outer, 1.75, Edge);
    Mesh.BeginPart(GripDepth + 2.5, 4);
    StrokeCurve(Mesh, Pivot, B, C, Outer, 0.8, Cable, -0.55);
  end;
  I := 1;
  if Child then I := 0;
  Side := 2 * I - 1;
  Grip := Bar.GripCenter[I];
  Bell := AtGrip(-29, -15);
  Mesh.BeginPart(GripDepth - 4, 14);
  Mesh.Capsule(AtGrip(-27, -6), Bell, 4, Edge);
  Mesh.Oval(Bell, 10.2, 6.8, Edge);
  Mesh.Oval(PointF(Bell.X, Bell.Y - 2), 8.9, 5.25, BellMetal);
  Mesh.Oval(PointF(Bell.X - 2, Bell.Y - 4.3), 4.5, 1.65, Shimmer);
end;

procedure DrawChildBar(Mesh: TRideMesh; const Bar: THandlebar; const Palette: TBodyPalette);
var
  Y, Span, Pad: Single;
begin
  DrawCityBar(Mesh, Bar, Palette, True);
  Y := Bar.Center.Y - 38;
  Span := (Bar.GripCenter[1].X - Bar.Center.X - 23) * 0.76;
  Pad := Min(49, Span * 0.72);
  Mesh.Capsule(PointF(Bar.Center.X - Span, Y), PointF(Bar.Center.X + Span, Y),
    4.3, Palette.Main);
  Mesh.Capsule(PointF(Bar.Center.X - Pad, Y), PointF(Bar.Center.X + Pad, Y),
    11.2, Palette.Main);
  Mesh.Capsule(PointF(Bar.Center.X - Pad + 2, Y - 4),
    PointF(Bar.Center.X + Pad - 2, Y - 4), 2.1, Palette.Highlight);
end;

procedure DrawRetroBar(Mesh: TRideMesh; const Bar: THandlebar; const Palette: TBodyPalette);
var
  X, Y: Single;
begin
  DrawCityBar(Mesh, Bar, Palette);
  X := Bar.Center.X;
  Y := Bar.Center.Y - 47;
  Mesh.Capsule(PointF(X, Y + 8), Bar.Center, 7.1, Palette.Rim);
  Mesh.OutlinedPolygon([PointF(X - 23, Y - 14), PointF(X + 23, Y - 14),
    PointF(X + 27, Y - 9), PointF(X + 23, Y + 11), PointF(X - 23, Y + 11),
    PointF(X - 27, Y - 9)], Palette.Rim, Palette.Trim, 1.6);
  Mesh.Capsule(PointF(X - 15, Y - 6), PointF(X + 15, Y - 6), 3.6,
    MixColor(Palette.Trim, $0E242E, 0.40));
  Mesh.Capsule(PointF(X - 9, Y + 3), PointF(X + 9, Y + 3), 1.0, Palette.GripHighlight);
end;

procedure DrawRoadBar(Mesh: TRideMesh; const Bar: THandlebar; const Palette: TBodyPalette);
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
    Joint := PointF(Bar.Grips[I].Outer.X, Bar.Grips[I].Outer.Y);
    Mesh.BeginPart(GripDepth, 18);
    Mesh.Capsule(Bar.Center, Joint, 9, Palette.Rim);
    Mesh.Capsule(Bar.Center, Joint, 6.8, Carbon);
    Mesh.Capsule(Along(Bar.Center, Joint, 0.30), Along(Bar.Center, Joint, 0.87),
      1.3, Glint);
    // 正面から縦に見えるドロップと、手が乗るブラケットは同じグリップに固定する。
    StrokeCurve(Mesh, Joint, AtGrip(19, 44), AtGrip(22, 74), AtGrip(6, 104), 11, TapeEdge);
    StrokeCurve(Mesh, Joint, AtGrip(19, 44), AtGrip(22, 74), AtGrip(6, 104), 8.8, Palette.Grip);
    for J := 0 to 5 do
    begin
      Y := 66 + J * 6;
      X := 15 - Sqr(J) * 0.19;
      Mesh.Capsule(AtGrip(X - 5, Y - 1.3), AtGrip(X + 5, Y + 1.3), 0.85,
        Palette.GripHighlight);
    end;
    Mesh.BeginPart(GripDepth + 5, 12);
    StrokeCurve(Mesh, AtGrip(4, -4), AtGrip(11, 9), AtGrip(18, 42),
      AtGrip(17, 58), 5.6, Carbon);
    Mesh.Capsule(AtGrip(13, 22), AtGrip(16, 52), 1.35, Glint);
    Bolt := PointF(Bar.Center.X + Side * 9, Bar.Center.Y);
    Mesh.Capsule(PointF(Bolt.X, Bolt.Y - 10), PointF(Bolt.X, Bolt.Y + 10), 4.2, TapeEdge);
    Mesh.Oval(PointF(Bolt.X, Bolt.Y + 7), 2.2, 2.2, Glint);
  end;
end;

procedure DrawMountainBar(Mesh: TRideMesh; const Bar: THandlebar; const Palette: TBodyPalette);
var
  I, Side: Integer;
  Grip, Inner, Lever: TPointF;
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
    Inner := PointF(Bar.Grips[I].Inner.X, Bar.Grips[I].Inner.Y);
    Mesh.BeginPart(GripDepth + 1, 16);
    StrokeCurve(Mesh, Bar.Center, Along(Bar.Center, Inner, 0.44),
      AtGrip(-43, 7), Inner, 9.2, Palette.Rim);
    Mesh.BeginPart(GripDepth + 0.5, 13);
    StrokeCurve(Mesh, Bar.Center, Along(Bar.Center, Inner, 0.44),
      AtGrip(-43, 7), Inner, 6.8, Carbon, -0.7);
    Mesh.BeginPart(GripDepth + 8, 10);
    Lever := AtGrip(-29, 13);
    Mesh.Oval(Lever, 12, 8.5, Carbon);
    StrokeCurve(Mesh, Lever, AtGrip(3, 24), AtGrip(17, 6),
      AtGrip(41, 17), 3.25, Palette.Rim);
    Mesh.BeginPart(GripDepth + 7.5, 5);
    StrokeCurve(Mesh, Lever, AtGrip(3, 24), AtGrip(17, 6),
      AtGrip(41, 17), 1.5, Steel, -0.7);
    StrokeCurve(Mesh, Lever, AtGrip(-63, 25),
      PointF(Bar.Center.X - Side * 10, Bar.Center.Y + 35), PointF(-Side * 22, 146),
      1.6, Carbon);
  end;
  Mesh.Capsule(PointF(Bar.Center.X, Bar.Center.Y - 7),
    PointF(Bar.Center.X, Bar.Center.Y + 9), 10.5, Palette.Rim);
  Mesh.Oval(Bar.Center, 6.2, 7.5, Steel);
end;

procedure DrawScooterBar(Mesh: TRideMesh; const Bar: THandlebar; const Palette: TBodyPalette);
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
    Mesh.BeginPart(GripDepth + 6, 18);
    Mesh.Capsule(AtGrip(-26, -14), AtGrip(-17, -53), 4.6, Palette.Rim);
    Mesh.Capsule(AtGrip(-17, -53), Mirror, 4.8, Palette.Rim);
    Mesh.Capsule(AtGrip(-25, -16), AtGrip(-16, -52), 2.7, Metal);
    Mesh.Capsule(AtGrip(-16, -52), Mirror, 2.7, Metal);
    Mesh.Oval(Mirror, 20, 22, Palette.Rim);
    Mesh.Oval(Mirror, 17, 19, Lens);
    Mesh.Capsule(PointF(Mirror.X - 8, Mirror.Y + 3),
      PointF(Mirror.X + 8, Mirror.Y - 7), 2.2, $DCE7E7);
    Mesh.Capsule(AtGrip(-20, -1), AtGrip(18, 11), 2.6, Metal);
    Mesh.Tube(Bar.Grips[I].Inner - Bar.Grips[I].Axis * 28,
      Bar.Grips[I].Inner, 6, 6, Metal);
  end;
end;

procedure DrawScooterFront(Mesh: TRideMesh; const Bar: THandlebar;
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
    Joint := PointF(Bar.Grips[I].Inner.X - Side * 25, Bar.Grips[I].Inner.Y - 5);
    Mesh.Capsule(Lamp, Joint, 21, Palette.Rim);
    Mesh.Capsule(Lamp, Joint, 17, Palette.Main);
    Signal := PointF(Bar.GripCenter[I].X - Side * 32, Bar.GripCenter[I].Y + 2);
    Mesh.Oval(Signal, 12.1, 12.1, Palette.Rim);
    Mesh.Oval(Signal, 8.5, 8.5, $B06C34);
    Mesh.Oval(PointF(Signal.X - 1.2, Signal.Y - 2.1), 4.8, 3.4, $E4A264);
  end;
  Mesh.Oval(Lamp, 43, 43, Palette.Rim);
  Mesh.Oval(Lamp, 39.5, 39.5, Metal);
  DrawLight(Mesh, Lamp.X, Lamp.Y, 36, 36, Palette, Settings, True);
end;

procedure DrawMotorControls(Mesh: TRideMesh; const Bar: THandlebar;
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
    Mesh.BeginPart(GripDepth + 9, 14);
    StrokeCurve(Mesh, AtGrip(-24, -7), AtGrip(-21, -39), AtGrip(-8, -47),
      AtGrip(21, -82), 3.8, Palette.Rim);
    StrokeCurve(Mesh, AtGrip(-24, -7), AtGrip(-21, -39), AtGrip(-8, -47),
      AtGrip(21, -82), 1.6, Metal);
    if Sport then
    begin
      Mesh.OutlinedPolygon([AtGrip(10, -78), AtGrip(12, -92), AtGrip(27, -106),
        AtGrip(43, -107), AtGrip(45, -98), AtGrip(32, -85), AtGrip(18, -76)],
        Dark, Palette.Rim, 1.5);
      Mesh.Capsule(AtGrip(17, -92), AtGrip(32, -101), 1.6, Palette.Trim);
    end
    else
    begin
      Mirror := AtGrip(24, -89);
      Mesh.Oval(Mirror, 19.3, 19.3, Palette.Rim);
      Mesh.Oval(Mirror, 16, 16, Glass);
      Mesh.Capsule(AtGrip(18, -83), AtGrip(33, -97), 2.2, $EDF5F5);
    end;
    Mesh.BeginPart(GripDepth + 7, 8);
    StrokeCurve(Mesh, AtGrip(-25, 2), AtGrip(-13, 14), AtGrip(20, 15),
      AtGrip(39, 19), 3.15, Palette.Rim);
    Mesh.BeginPart(GripDepth + 6.5, 4);
    StrokeCurve(Mesh, AtGrip(-25, 2), AtGrip(-13, 14), AtGrip(20, 15),
      AtGrip(39, 19), 1.6, Metal, -0.6);
  end;
  DrawBar(Mesh, Bar, Palette);
  if not Sport then
    for I := -1 to 1 do
      if I <> 0 then
      begin
        Gauge := AtCenter(I * 21, -12);
        Mesh.Oval(Gauge, 18, 15.5, Palette.Rim);
        Mesh.Oval(Gauge, 14.5, 12.2, Dark);
        Mesh.Oval(AtCenter(I * 21, -16), 2.5, 2.2, Glass);
      end;
end;

procedure DrawSportScreen(Mesh: TRideMesh; const Center: TPointF; const Palette: TBodyPalette);

  function AtCenter(X, Y: Single): TPointF;
  begin
    Result := PointF(Center.X + X, Center.Y + Y);
  end;

begin
  Mesh.OutlinedPolygon([AtCenter(-36, -46), AtCenter(-22, -55),
    AtCenter(0, -58), AtCenter(22, -55), AtCenter(36, -46),
    AtCenter(28, -22), AtCenter(16, -13), AtCenter(-16, -13),
    AtCenter(-28, -22)], MixColor(Palette.Grip, $151A22, 0.50), Palette.Rim, 1.8);
  Mesh.Capsule(AtCenter(-22, -48), AtCenter(9, -52), 1.8, Palette.Trim);
end;

function KickboardTubeColor(const Palette: TBodyPalette; Electric: Boolean): Cardinal;
begin
  if Electric then Result := MixColor(Palette.Main, $1B2128, 0.73)
  else Result := MixColor(Palette.Trim, $EDEDEA, 0.76);
end;

procedure DrawKickboardControls(Mesh: TRideMesh; const Bar: THandlebar;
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
  Mesh.Capsule(Bar.Mount, Bar.Center, PostRadius, Palette.Rim);
  Mesh.Capsule(Bar.Mount, Bar.Center, PostRadius - 2.8, Tube);
  Mesh.Capsule(PointF(Bar.Mount.X - 4.5, Bar.Mount.Y),
    PointF(Bar.Center.X - 4.5, Bar.Center.Y), 1.35, MixColor(Tube, $FFFFFF, 0.54));
  Controls := Palette;
  Controls.Trim := Tube;
  DrawBar(Mesh, Bar, Controls);
  if Electric then
  begin
    for Side := -1 to 1 do
      if Side <> 0 then
        Mesh.Capsule(PointF(Bar.Center.X + Side * 15, Bar.Center.Y - 28),
          PointF(Bar.Center.X + Side * 15, Bar.Center.Y - 6), 2.6, Palette.Rim);
    Mesh.Capsule(PointF(Bar.Center.X - 22, Bar.Center.Y - 32),
      PointF(Bar.Center.X + 22, Bar.Center.Y - 32), 9.7, Palette.Rim);
    Mesh.Capsule(PointF(Bar.Center.X - 18, Bar.Center.Y - 34),
      PointF(Bar.Center.X + 18, Bar.Center.Y - 34), 4.0, Palette.Trim);
    StrokeCurve(Mesh, PointF(Bar.GripCenter[1].X - 22, Bar.GripCenter[1].Y + 6),
      PointF(Bar.Center.X + 16, Bar.Center.Y + 21),
      PointF(Bar.Center.X + 44, Bar.Center.Y + 61), Bar.Mount, 1.8, Palette.Rim);
  end;
end;

procedure DrawKickboardFront(Mesh: TRideMesh; const Bar: THandlebar; const Palette: TBodyPalette;
  const Settings: TRideSettings);
var
  Electric: Boolean;
  Side: Integer;
  PostRadius: Single;
  Tube, Metal: Cardinal;
begin
  Electric := Settings.Kind = rkElectricKickboard;
  Tube := KickboardTubeColor(Palette, Electric);
  Metal := MixColor(Palette.Trim, $EDEDEA, 0.76);
  if Electric then
  begin
    for Side := -1 to 1 do
      if Side <> 0 then
      begin
        StrokeCurve(Mesh, PointF(0, 362), PointF(Side * 55, 361),
          PointF(Side * 52, 374), PointF(Side * 52, 478), 12, Palette.Rim);
        StrokeCurve(Mesh, PointF(0, 362), PointF(Side * 55, 361),
          PointF(Side * 52, 374), PointF(Side * 52, 478), 8.4, Tube, -2);
        Mesh.Oval(PointF(Side * 48, 481), 8.6, 11.8, Palette.Trim);
        StrokeCurve(Mesh, PointF(0, 396), PointF(Side * 45, 397),
          PointF(Side * 39, 420), PointF(Side * 39, 492), 10.4, Palette.Rim);
        StrokeCurve(Mesh, PointF(0, 396), PointF(Side * 45, 397),
          PointF(Side * 39, 420), PointF(Side * 39, 492), 7.25, Tube, -1.3);
      end;
    Mesh.Capsule(Bar.Mount, PointF(0, 373), 17.6, Palette.Rim);
    Mesh.Capsule(Bar.Mount, PointF(0, 373), 14.2, Tube);
    Mesh.Capsule(PointF(-8, Bar.Mount.Y), PointF(-8, 369), 1.4, Palette.Trim);
    Mesh.Capsule(PointF(0, 228), PointF(0, 280), 21, Palette.Rim);
    Mesh.Capsule(PointF(0, 232), PointF(0, 278), 17.5, Tube);
    Mesh.Capsule(PointF(20, 234), PointF(20, 255), 4.4, Palette.Rim);
  end
  else
  begin
    Mesh.OutlinedPolygon([PointF(-24, 348), PointF(24, 348), PointF(40, 366),
      PointF(43, 444), PointF(32, 458), PointF(-32, 458), PointF(-43, 444),
      PointF(-40, 366)], Palette.Main, Palette.Rim, 1.9);
    for Side := -1 to 1 do
      if Side <> 0 then
      begin
        Mesh.Capsule(PointF(Side * 24, 406), PointF(Side * 22, 491), 6.5, Palette.Rim);
        Mesh.Capsule(PointF(Side * 23, 409), PointF(Side * 21, 489), 3.8, Metal);
        Mesh.Oval(PointF(Side * 22, 490), 6.0, 6.0, Palette.Trim);
      end;
    Mesh.Capsule(Bar.Mount, PointF(0, 411), 13.5, Palette.Rim);
    Mesh.Capsule(Bar.Mount, PointF(0, 410), 10.4, Tube);
    Mesh.Capsule(PointF(-4, Bar.Mount.Y), PointF(-4, 407), 1.8, $F8F8F2);
    Mesh.Capsule(PointF(-11, 318), PointF(11, 318), 5.8, Palette.Trim);
    Mesh.Capsule(PointF(-11, 334), PointF(11, 334), 4.6, Palette.Rim);
    Mesh.Capsule(PointF(-9, 335), PointF(9, 335), 2.6, Metal);
  end;

  PostRadius := 12.0;
  if Electric then PostRadius := 17.0;
  Mesh.Capsule(PointF(Bar.Mount.X - PostRadius, Bar.Mount.Y + 5),
    PointF(Bar.Mount.X + PostRadius, Bar.Mount.Y + 5), 4.0, Palette.Rim);
  Mesh.Capsule(PointF(Bar.Mount.X - PostRadius + 1, Bar.Mount.Y + 4),
    PointF(Bar.Mount.X + PostRadius - 1, Bar.Mount.Y + 4), 1.7, Tube);

  Mesh.BeginPart(HandleFront - 34, 44);
  if Electric then
    DrawLight(Mesh, Bar.Center.X, Bar.Center.Y + 3, 16, 9, Palette, Settings, False)
  else
    DrawLight(Mesh, Bar.Center.X, Bar.Center.Y + 23, 8, 8, Palette, Settings, True);
end;

function ElbowPosition(const Grip: TRideGrip; Side: Integer;
  const Settings: TRideSettings): TPoint3D;
var
  ArmAnchorX: Single;
begin
  ArmAnchorX := Side * (114 + Settings.Tracks[rtArmX]);
  Result.X := ArmAnchorX + (Grip.Center.X - ArmAnchorX) * 0.55 + Side * 22;
  // 幅や高さを動かしたときは、肘を新しい握り位置から計算する。
  Result.Y := Grip.Center.Y + Profiles[Settings.Kind].DefaultElbowY
    + (Settings.Tracks[rtArmY] - RideTracks[rtArmY].Initial) * 0.45;
  Result.Z := RiderPlane + Settings.Tracks[rtArmZ];
end;

constructor TRideRenderer.Create;
begin
  inherited;
  FMesh := TRideMesh.Create;
end;

destructor TRideRenderer.Destroy;
begin
  FMesh.Free;
  inherited;
end;

procedure TRideRenderer.BuildMesh(const Settings: TRideSettings; Time: Double);
var
  Bar: THandlebar;
  Palette: TBodyPalette;
  HandScale: Single;
  I: Integer;
begin
  FMesh.Clear(BaseRenderScale * Settings.Tracks[rtRideScale] / 100);
  Bar := MakeHandlebar(Settings, Time);
  HandScale := Settings.Tracks[rtHandScale] / 100;
  Palette.Main := Settings.Body;
  Palette.Trim := Settings.Trim;
  Palette.Rim := MixColor(Settings.Trim, $16202A, 0.72);
  Palette.Highlight := MixColor(Settings.Body, $FFFFFF, 0.38);
  Palette.Grip := Settings.Grip;
  Palette.GripHighlight := MixColor(Settings.Grip, $FFFFFF, 0.28);

  DrawChassis(FMesh, Bar, Palette, Settings.Kind);
  FMesh.BeginPart(HandleFront, 24);
  FMesh.Tube(TPoint3D.Create(Bar.Mount.X, Bar.Mount.Y, HandleFront + 30),
    TPoint3D.Create(Bar.Center.X, Bar.Center.Y, HandleFront + 8), 12, 10, Palette.Trim);
  if Settings.Kind in [rkKickboard, rkElectricKickboard] then
    DrawKickboardControls(FMesh, Bar, Palette, Settings.Kind = rkElectricKickboard)
  else
  begin
    if Settings.Kind = rkScooter then
    begin
      FMesh.Capsule(Bar.Mount, Bar.Center, 19, Palette.Rim);
      FMesh.Capsule(Bar.Mount, Bar.Center, 15, MixColor(Palette.Main, Palette.Rim, 0.18));
    end
    else
    begin
      FMesh.Capsule(Bar.Mount, Bar.Center, 13, Palette.Rim);
      FMesh.Capsule(Bar.Mount, Bar.Center, 8, Palette.Trim);
    end;
    case Settings.Kind of
      rkCityBike: DrawCityBar(FMesh, Bar, Palette);
      rkRoadBike: DrawRoadBar(FMesh, Bar, Palette);
      rkMountainBike: DrawMountainBar(FMesh, Bar, Palette);
      rkScooter: DrawScooterBar(FMesh, Bar, Palette);
      rkSportScooter: DrawMotorControls(FMesh, Bar, Palette, True);
      rkNakedBike: DrawMotorControls(FMesh, Bar, Palette, False);
      rkChildBike: DrawChildBar(FMesh, Bar, Palette);
      rkRetroBike: DrawRetroBar(FMesh, Bar, Palette);
    end;
  end;
  for I := 0 to 1 do
  begin
    DrawRideGrip(FMesh, Bar.Grips[I], Palette.Grip, Palette.Rim, Palette.GripHighlight);
    if Settings.ShowArms then
      DrawRideHand(FMesh, Bar.Grips[I], ElbowPosition(Bar.Grips[I], 2 * I - 1, Settings),
        HandScale, Settings.Skin);
  end;
  FMesh.BeginPart(FrontCover, 68);
  DrawBody(FMesh, Palette, Settings);
  case Settings.Kind of
    rkScooter:
      begin
        FMesh.BeginPart(HandleFront - 44, 44);
        DrawScooterFront(FMesh, Bar, Palette, Settings);
      end;
    rkSportScooter:
      begin
        FMesh.BeginPart(HandleFront - 62, 38);
        DrawSportScreen(FMesh, Bar.Center, Palette);
      end;
    rkKickboard, rkElectricKickboard: DrawKickboardFront(FMesh, Bar, Palette, Settings);
    rkChildBike:
      begin
        FMesh.BeginPart(HandleFront - 27, 24);
        DrawLight(FMesh, Bar.Center.X - Min(34, (Bar.GripCenter[1].X - Bar.Center.X) * 0.5),
          Bar.Center.Y - 7, 19, 10, Palette, Settings, False);
      end;
  end;
  FMesh.ApplyGlows(Settings.Tracks[rtLightBrightness] / 100);
end;

procedure TRideRenderer.Render(Video: PFILTER_PROC_VIDEO; const Settings: TRideSettings);
var
  Time: Double;
begin
  Time := 0;
  if Settings.Tracks[rtHandMotion] > 0 then Time := Video^.Object_^.Time;
  // 静止時の頂点はインスタンス内だけで再利用する。カメラや標準描画の変換は送信時に適用される。
  if not FMeshReady or (Time <> FMeshTime) or
    not CompareMem(@Settings, @FMeshSettings, SizeOf(Settings)) then
  begin
    FMeshReady := False;
    BuildMesh(Settings, Time);
    FMeshSettings := Settings;
    FMeshTime := Time;
    FMeshReady := True;
  end;
  FMesh.Draw(Video);
end;

end.
