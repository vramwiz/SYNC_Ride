unit Ride_Mesh;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 車体の立体形状を三角形に組み立て、AviUtl2 の描画先へ送る。

interface

uses
  System.Types, System.Math.Vectors, System.Generics.Defaults, AviUtl2FilterTypes;

type
  TRideMesh = class
  private type
    TGlow = record
      Center: TPoint3D;
      RX, RY: Single;
      Color: Cardinal;
    end;
    TDepthFace = record
      Index: Integer;
      Depth: Single;
    end;
  private
    FVertices, FSorted: TArray<TVertexColor>;
    FOutlineFaces: TArray<Boolean>;
    FOrder: TArray<TDepthFace>;
    FDepthComparer: IComparer<TDepthFace>;
    FGlows: TArray<TGlow>;
    FCount, FGlowCount, FFirstGlow: Integer;
    FScale, FFront, FThickness: Single;
    procedure Triangle(const A, B, C: TPoint3D; Color: Cardinal;
      AlphaA: Single = 1; AlphaB: Single = 1; AlphaC: Single = 1;
      Outline: Boolean = False);
    procedure Prism(const Points: array of TPointF; Color: Cardinal;
      Thickness: Single; Concave: Boolean);
    function SortForOutput(const Output: TOBJECT_IMAGE_PARAM): Pointer;
  public
    constructor Create;
    // 描画命令をクリアする。Scale はオブジェクトの原点を基準に XYZ 全軸へ適用する。
    procedure Clear(Scale: Single);
    // 輪郭パーツの手前側 Z と厚さを指定する。Z が小さい側が正面。
    procedure BeginPart(Front, Thickness: Single);
    // 現在のパーツ位置に、丸端・楕円・多角形を前後に厚みのある形で追加する。
    procedure Capsule(const A, B: TPointF; Radius: Single; Color: Cardinal);
    procedure Oval(const Center: TPointF; RX, RY: Single; Color: Cardinal;
      BottomRatio: Single = 1);
    procedure Convex(const Points: array of TPointF; Color: Cardinal);
    procedure OutlinedPolygon(const Points: array of TPointF; Fill, Outline: Cardinal;
      Radius: Single);
    // 円形断面の管を追加する。Sections は奥行き順を細かく評価するための軸方向分割数。
    procedure Tube(const A, B: TPoint3D; RA, RB: Single; Color: Cardinal;
      Sections: Integer = 1);
    // 各中心に楕円断面（Radii の X・Y が半径）を置き、均一色の面と裏面の輪郭を追加する。
    // Across は断面の X 方向を揃える参照軸。LineWidth は拡大率適用前の輪郭幅。
    procedure AnimeTube(const Points: array of TPoint3D; const Radii: array of TPointF;
      const Across: TPoint3D; Color, LineColor: Cardinal; LineWidth: Single);
    procedure Tire(const Center: TPoint3D; Radius, HalfWidth, Tread: Single; Color: Cardinal);
    // ライトの位置を記録し、不透明な車体の後で明るさに応じた光を追加する。
    procedure QueueGlow(const Center: TPointF; RX, RY: Single; Color: Cardinal);
    procedure ApplyGlows(Brightness: Single);
    // ホストの描画コールバック中に限り Video を借用する。画像やバッファの所有権は移動しない。
    procedure Draw(Video: PFILTER_PROC_VIDEO);
  end;

// $RRGGBB の2色を Ratio (0～1) で補間する。
function MixColor(A, B: Cardinal; Ratio: Single): Cardinal;

implementation

uses
  System.Math, System.Generics.Collections;

const
  LayerStep = 0.25;
  MaxDrawVertices = 12288; // 三角形の境界で分割する。
  TransparentPixel: TPIXEL_RGBA = (R: 0; G: 0; B: 0; A: 0);

function MixColor(A, B: Cardinal; Ratio: Single): Cardinal;
var
  Red, Green, Blue: Cardinal;
begin
  Red := Round((A shr 16) * (1 - Ratio) + (B shr 16) * Ratio);
  Green := Round(((A shr 8) and $FF) * (1 - Ratio) + ((B shr 8) and $FF) * Ratio);
  Blue := Round((A and $FF) * (1 - Ratio) + (B and $FF) * Ratio);
  Result := (Red shl 16) or (Green shl 8) or Blue;
end;

function Cross2D(const A, B, C: TPointF): Single; inline;
begin
  Result := (B.X - A.X) * (C.Y - A.Y) - (B.Y - A.Y) * (C.X - A.X);
end;

function CompareDepth(const A, B: TRideMesh.TDepthFace): Integer;
begin
  if A.Depth > B.Depth then Exit(-1);
  if A.Depth < B.Depth then Exit(1);
  Result := A.Index - B.Index;
end;

constructor TRideMesh.Create;
begin
  inherited;
  FDepthComparer := TComparer<TDepthFace>.Construct(CompareDepth);
end;

procedure TRideMesh.Clear(Scale: Single);
begin
  FScale := Scale;
  FCount := 0;
  FGlowCount := 0;
  FFirstGlow := 0;
end;

procedure TRideMesh.BeginPart(Front, Thickness: Single);
begin
  FFront := Front;
  FThickness := Thickness;
end;

procedure TRideMesh.Triangle(const A, B, C: TPoint3D; Color: Cardinal;
  AlphaA, AlphaB, AlphaC: Single; Outline: Boolean);
var
  R, G, BColor: Single;

  procedure Vertex(var V: TVertexColor; const P: TPoint3D; Alpha: Single);
  begin
    V.X := P.X * FScale;
    V.Y := P.Y * FScale;
    V.Z := P.Z * FScale;
    V.R := R * Alpha;
    V.G := G * Alpha;
    V.B := BColor * Alpha;
    V.A := Alpha;
  end;

begin
  if FCount + 3 > Length(FVertices) then
  begin
    SetLength(FVertices, Max(1024, Length(FVertices) * 2));
    SetLength(FOutlineFaces, Length(FVertices) div 3);
  end;
  FOutlineFaces[FCount div 3] := Outline;
  R := (Color shr 16) / 255;
  G := ((Color shr 8) and $FF) / 255;
  BColor := (Color and $FF) / 255;
  Vertex(FVertices[FCount], A, AlphaA);
  Vertex(FVertices[FCount + 1], B, AlphaB);
  Vertex(FVertices[FCount + 2], C, AlphaC);
  Inc(FCount, 3);
end;

procedure TRideMesh.Prism(const Points: array of TPointF; Color: Cardinal;
  Thickness: Single; Concave: Boolean);
var
  Order: TArray<Integer>;
  I, J, Prev, Next, Number, Candidate: Integer;
  Area, Front, Back: Single;
  SideColor: Cardinal;
  ContainsPoint, FoundEar: Boolean;
  A, B, C, P: TPointF;

  function At(const Point: TPointF; Z: Single): TPoint3D; inline;
  begin
    Result := TPoint3D.Create(Point.X, Point.Y, Z);
  end;

  procedure Cap(const A, B, C: TPointF);
  begin
    Triangle(At(A, Front), At(B, Front), At(C, Front), Color);
    Triangle(At(C, Back), At(B, Back), At(A, Back), MixColor(Color, $111821, 0.26));
  end;

begin
  Number := Length(Points);
  if Number < 3 then Exit;
  Area := 0;
  for I := 1 to Number - 2 do
    Area := Area + Cross2D(Points[0], Points[I], Points[I + 1]);
  if Abs(Area) < 0.0001 then Exit;
  SetLength(Order, Number);
  for I := 0 to Number - 1 do
    if Area > 0 then Order[I] := I
    else Order[I] := Number - 1 - I;

  FFront := FFront - LayerStep;
  Front := FFront;
  Back := Front + Thickness;
  for I := 0 to Number - 1 do
  begin
    A := Points[Order[I]];
    B := Points[Order[(I + 1) mod Number]];
    if A = B then Continue;
    // 側面の明暗を輪郭の向きに合わせ、カメラ制御の光源なしでも厚みを見せる。
    SideColor := MixColor(Color, $15202A,
      0.24 + 0.20 * (B.X - A.X) / A.Distance(B));
    Triangle(At(B, Front), At(A, Front), At(A, Back), SideColor);
    Triangle(At(B, Front), At(A, Back), At(B, Back), SideColor);
  end;

  if not Concave then
  begin
    for I := 1 to Number - 2 do
      Cap(Points[Order[0]], Points[Order[I]], Points[Order[I + 1]]);
    Exit;
  end;

  // 指や前カバーには凹部があるため、輪郭の内側だけを耳切りで三角形に分ける。
  while Number > 3 do
  begin
    FoundEar := False;
    for I := 0 to Number - 1 do
    begin
      Prev := (I + Number - 1) mod Number;
      Next := (I + 1) mod Number;
      A := Points[Order[Prev]];
      B := Points[Order[I]];
      C := Points[Order[Next]];
      Area := Cross2D(A, B, C);
      if Area < -0.0001 then Continue;
      ContainsPoint := False;
      if Area > 0.0001 then
        for J := 0 to Number - 1 do
        begin
          if (J = Prev) or (J = I) or (J = Next) then Continue;
          P := Points[Order[J]];
          if (Cross2D(A, B, P) >= 0) and (Cross2D(B, C, P) >= 0) and
            (Cross2D(C, A, P) >= 0) then
          begin
            ContainsPoint := True;
            Break;
          end;
        end;
      if ContainsPoint then Continue;
      if Area > 0.0001 then Cap(A, B, C);
      for Candidate := I to Number - 2 do
        Order[Candidate] := Order[Candidate + 1];
      Dec(Number);
      FoundEar := True;
      Break;
    end;
    if not FoundEar then Exit;
  end;
  Cap(Points[Order[0]], Points[Order[1]], Points[Order[2]]);
end;

procedure TRideMesh.Capsule(const A, B: TPointF; Radius: Single; Color: Cardinal);
const
  ArcSteps = 6;
var
  Points: array[0..2 * ArcSteps + 1] of TPointF;
  Direction, Angle: Double;
  I: Integer;
begin
  if A.Distance(B) < 0.0001 then
  begin
    Oval(A, Radius, Radius, Color);
    Exit;
  end;
  Direction := ArcTan2(B.Y - A.Y, B.X - A.X) - Pi / 2;
  for I := 0 to ArcSteps do
  begin
    Angle := Direction + Pi * I / ArcSteps;
    Points[I] := B + PointF(Cos(Angle) * Radius, Sin(Angle) * Radius);
    Points[ArcSteps + 1 + I] := A - PointF(Cos(Angle) * Radius, Sin(Angle) * Radius);
  end;
  Prism(Points, Color, Min(FThickness, 2 * Radius), False);
end;

procedure TRideMesh.Oval(const Center: TPointF; RX, RY: Single; Color: Cardinal;
  BottomRatio: Single);
const
  Segments = 24;
var
  Points: array[0..Segments - 1] of TPointF;
  First, Span, Angle: Double;
  I: Integer;
begin
  if BottomRatio >= 1 then
  begin
    First := 0;
    Span := 2 * Pi * (Segments - 1) / Segments;
  end
  else
  begin
    First := Pi - ArcSin(BottomRatio);
    Span := 3 * Pi - 2 * First;
  end;
  for I := 0 to High(Points) do
  begin
    Angle := First + Span * I / High(Points);
    Points[I] := Center + PointF(RX * Cos(Angle), RY * Sin(Angle));
  end;
  Prism(Points, Color, Min(FThickness, Min(RX, RY) * 1.4), False);
end;

procedure TRideMesh.Convex(const Points: array of TPointF; Color: Cardinal);
begin
  Prism(Points, Color, FThickness, False);
end;

procedure TRideMesh.OutlinedPolygon(const Points: array of TPointF; Fill, Outline: Cardinal;
  Radius: Single);
var
  I, J: Integer;
begin
  Prism(Points, Fill, FThickness, True);
  J := High(Points);
  for I := 0 to High(Points) do
  begin
    Capsule(Points[J], Points[I], Radius, Outline);
    J := I;
  end;
end;

procedure TRideMesh.Tube(const A, B: TPoint3D; RA, RB: Single; Color: Cardinal;
  Sections: Integer);
const
  Sides = 12;
var
  Axis, U, V, Offset, A0, B0, A1, B1, Start0, Start1, End0, End1: TPoint3D;
  Angle, S, C: Double;
  I, Section: Integer;
  T: Single;
  Shade: Cardinal;
begin
  Axis := B - A;
  if Axis.Length < 0.0001 then Exit;
  Axis := Axis.Normalize;
  if Abs(Axis.Y) < 0.9 then U := TPoint3D.Create(0, 1, 0)
  else U := TPoint3D.Create(1, 0, 0);
  U := U.CrossProduct(Axis).Normalize;
  V := Axis.CrossProduct(U);
  A0 := A + U * RA;
  B0 := B + U * RB;
  for I := 1 to Sides do
  begin
    Angle := 2 * Pi * I / Sides;
    SinCos(Angle, S, C);
    Offset := U * Single(C) + V * Single(S);
    A1 := A + Offset * RA;
    B1 := B + Offset * RB;
    Shade := MixColor(Color, $26323B, 0.18 + 0.17 * Offset.Y + 0.09 * Offset.Z);
    Start0 := A0;
    Start1 := A1;
    for Section := 1 to Sections - 1 do
    begin
      T := Section / Sections;
      End0 := A0 + (B0 - A0) * T;
      End1 := A1 + (B1 - A1) * T;
      Triangle(Start1, Start0, End0, Shade);
      Triangle(Start1, End0, End1, Shade);
      Start0 := End0;
      Start1 := End1;
    end;
    Triangle(Start1, Start0, B0, Shade);
    Triangle(Start1, B0, B1, Shade);
    Triangle(A, A0, A1, Color);
    Triangle(B, B1, B0, Color);
    A0 := A1;
    B0 := B1;
  end;
end;

procedure TRideMesh.AnimeTube(const Points: array of TPoint3D; const Radii: array of TPointF;
  const Across: TPoint3D; Color, LineColor: Cardinal; LineWidth: Single);
const
  Sides = 16;
var
  AxesX, AxesY, Tangents: TArray<TPoint3D>;
  Section: Integer;
  Axis, U: TPoint3D;

  procedure AddSurface(SurfaceColor: Cardinal; Expansion: Single; Reverse: Boolean);
  var
    Previous, Ring: array[0..Sides - 1] of TPoint3D;
    Center: TPoint3D;
    I, J, K: Integer;
    S, C: Double;

    procedure Face(const A, B, C: TPoint3D);
    begin
      if Reverse then Triangle(A, C, B, SurfaceColor, 1, 1, 1, True)
      else Triangle(A, B, C, SurfaceColor);
    end;

  begin
    for K := 0 to High(Points) do
    begin
      Center := Points[K];
      if K = 0 then Center := Center - Tangents[K] * Expansion;
      if K = High(Points) then Center := Center + Tangents[K] * Expansion;
      for I := 0 to Sides - 1 do
      begin
        SinCos(2 * Pi * I / Sides, S, C);
        Ring[I] := Center + AxesX[K] * (Single(C) * (Radii[K].X + Expansion)) +
          AxesY[K] * (Single(S) * (Radii[K].Y + Expansion));
      end;
      for I := 0 to Sides - 1 do
      begin
        J := (I + 1) mod Sides;
        if K = 0 then Face(Center, Ring[I], Ring[J])
        else
        begin
          Face(Previous[J], Previous[I], Ring[I]);
          Face(Previous[J], Ring[I], Ring[J]);
        end;
        if K = High(Points) then Face(Center, Ring[J], Ring[I]);
      end;
      Previous := Ring;
    end;
  end;

begin
  SetLength(AxesX, Length(Points));
  SetLength(AxesY, Length(Points));
  SetLength(Tangents, Length(Points));
  for Section := 0 to High(Points) do
  begin
    Axis := Points[Min(High(Points), Section + 1)] - Points[Max(0, Section - 1)];
    if (Axis.Length < 0.0001) and (Section < High(Points)) then
      Axis := Points[Section + 1] - Points[Section];
    if Axis.Length < 0.0001 then Exit;
    Axis := Axis.Normalize;
    U := Across - Axis * Across.DotProduct(Axis);
    if U.Length < 0.0001 then
      U := TPoint3D.Create(0, 0, 1).CrossProduct(Axis);
    U := U.Normalize;
    Tangents[Section] := Axis;
    AxesX[Section] := U;
    AxesY[Section] := Axis.CrossProduct(U);
  end;
  // 拡張したメッシュは裏面だけを描き、肌色の面が内側を覆う。
  AddSurface(LineColor, LineWidth, True);
  AddSurface(Color, 0, False);
end;

procedure TRideMesh.Tire(const Center: TPoint3D; Radius, HalfWidth, Tread: Single; Color: Cardinal);
const
  Sectors = 32;
  Across = 10;
var
  I, J: Integer;
  A, B, C, D: TPoint3D;
  Shade: Cardinal;

  function PointOnTire(Sector, Band: Integer): TPoint3D;
  var
    AroundAngle, WidthAngle, R: Double;
  begin
    AroundAngle := 2 * Pi * (Sector mod Sectors) / Sectors;
    WidthAngle := 2 * Pi * (Band mod Across) / Across;
    R := Radius - Tread + Tread * Cos(WidthAngle);
    Result := Center + TPoint3D.Create(HalfWidth * Sin(WidthAngle),
      R * Cos(AroundAngle), R * Sin(AroundAngle));
  end;

begin
  for I := 0 to Sectors - 1 do
    for J := 0 to Across - 1 do
    begin
      A := PointOnTire(I, J);
      B := PointOnTire(I + 1, J);
      C := PointOnTire(I + 1, J + 1);
      D := PointOnTire(I, J + 1);
      Shade := MixColor(Color, $87939D,
        0.06 + 0.08 * (1 - Cos(2 * Pi * I / Sectors)) * (1 - 0.4 * Cos(2 * Pi * J / Across)));
      Triangle(A, D, B, Shade);
      Triangle(B, D, C, Shade);
    end;
end;

procedure TRideMesh.QueueGlow(const Center: TPointF; RX, RY: Single; Color: Cardinal);
begin
  if Color = 0 then Exit;
  if FGlowCount = Length(FGlows) then SetLength(FGlows, FGlowCount + 4);
  FGlows[FGlowCount].Center := TPoint3D.Create(Center.X, Center.Y, FFront - 2);
  FGlows[FGlowCount].RX := RX;
  FGlows[FGlowCount].RY := RY;
  FGlows[FGlowCount].Color := Color;
  Inc(FGlowCount);
end;

procedure TRideMesh.ApplyGlows(Brightness: Single);
const
  Sectors = 32;
  Rings = 6;
var
  I, Ring, Sector: Integer;
  Inner, Outer, Spread, Opacity, AlphaInner, AlphaOuter: Single;
  Glow: TGlow;

  function PointOnRing(AngleIndex: Integer; Radius: Single): TPoint3D;
  var
    Angle: Double;
  begin
    Angle := 2 * Pi * (AngleIndex mod Sectors) / Sectors;
    Result := Glow.Center + TPoint3D.Create(Cos(Angle) * Radius * Glow.RX,
      Sin(Angle) * Radius * Glow.RY, 0);
  end;

begin
  FFirstGlow := FCount;
  if Brightness <= 0 then Exit;
  Spread := 0.4 + 0.6 * Brightness;
  Opacity := 1 - Power(0.44, Brightness);
  for I := 0 to FGlowCount - 1 do
  begin
    Glow := FGlows[I];
    for Ring := 1 to Rings do
    begin
      Inner := (Ring - 1) / Rings;
      Outer := Ring / Rings;
      AlphaInner := Opacity * Sqr(1 - Sqr(Inner));
      AlphaOuter := Opacity * Sqr(1 - Sqr(Outer));
      for Sector := 0 to Sectors - 1 do
      begin
        Triangle(PointOnRing(Sector, Inner * Spread), PointOnRing(Sector, Outer * Spread),
          PointOnRing(Sector + 1, Outer * Spread), Glow.Color, AlphaInner, AlphaOuter, AlphaOuter);
        if Ring > 1 then
          Triangle(PointOnRing(Sector, Inner * Spread), PointOnRing(Sector + 1, Outer * Spread),
            PointOnRing(Sector + 1, Inner * Spread), Glow.Color, AlphaInner, AlphaOuter, AlphaInner);
      end;
    end;
  end;
end;

function TRideMesh.SortForOutput(const Output: TOBJECT_IMAGE_PARAM): Pointer;
var
  SinX, CosX, SinY, CosY: Double;
  Axis: TPoint3D;
  I, J, Index: Integer;
  A, B, C: TVertexColor;

  function Depth(const Vertex: TVertexColor): Single;
  begin
    Result := Vertex.X * Axis.X + Vertex.Y * Axis.Y + Vertex.Z * Axis.Z;
  end;

begin
  // 通常描画にはシーンの深度バッファがないため、回転後の Z で遠い面から並べる。
  SinCos(DegToRad(Output.RX), SinX, CosX);
  SinCos(DegToRad(Output.RY), SinY, CosY);
  Axis := TPoint3D.Create(-SinY * Output.SX, SinX * CosY * Output.SY, CosX * CosY * Output.SZ);
  SetLength(FOrder, FCount div 3);
  SetLength(FSorted, FCount);
  for I := 0 to High(FOrder) do
  begin
    Index := I * 3;
    A := FVertices[Index];
    B := FVertices[Index + 1];
    C := FVertices[Index + 2];
    FOrder[I].Index := Index;
    // 通常描画では輪郭の裏面を先に寄せ、肌色の面を横切る黒い筋を抑える。
    if FOutlineFaces[I] then
      FOrder[I].Depth := (Max(Depth(A), Max(Depth(B), Depth(C))) + FScale) * 3
    else
      FOrder[I].Depth := (A.X + B.X + C.X) * Axis.X + (A.Y + B.Y + C.Y) * Axis.Y +
        (A.Z + B.Z + C.Z) * Axis.Z;
  end;
  TArray.Sort<TDepthFace>(FOrder, FDepthComparer);
  for J := 0 to High(FOrder) do
    Move(FVertices[FOrder[J].Index], FSorted[J * 3], 3 * SizeOf(TVertexColor));
  Result := Pointer(FSorted);
end;

procedure TRideMesh.Draw(Video: PFILTER_PROC_VIDEO);
var
  Data: Pointer;
  Output, HostOutput: TOBJECT_IMAGE_PARAM;
  CameraTarget: Boolean;

  function Submit(First, Last: Integer): Boolean;
  var
    Count: Integer;
  begin
    while First < Last do
    begin
      Count := Min(MaxDrawVertices, Last - First);
      if not Video^.DrawPoly(VERTEX_TRIANGLE_COLOR,
        PByte(Data) + First * SizeOf(TVertexColor), Count, nil) then Exit(False);
      Inc(First, Count);
    end;
    Result := True;
  end;

begin
  if FCount = 0 then Exit;
  Video^.SetImageData(@TransparentPixel, 1, 1);
  if Assigned(Video^.SetDefaultAnchor) then
    Video^.SetDefaultAnchor(Round(1024 * FScale), Round(1200 * FScale));
  CameraTarget := (Video^.Object_^.Flag and OBJECT_FLAG_CAMERA_TARGET) <> 0;
  Output := Default(TOBJECT_IMAGE_PARAM);
  Output.SX := 1;
  Output.SY := 1;
  Output.SZ := 1;
  if not CameraTarget and Assigned(Video^.GetOutputImageParam) and
    Video^.GetOutputImageParam(nil, 0, @HostOutput, SizeOf(HostOutput)) then
    Output := HostOutput;

  if Assigned(Video^.SetCullingState) then Video^.SetCullingState(True);
  try
    if CameraTarget then
    begin
      Data := Pointer(FVertices);
      if Submit(0, FFirstGlow) then Submit(FFirstGlow, FCount);
    end
    else
    begin
      Data := SortForOutput(Output);
      Submit(0, FCount);
    end;
  finally
    if Assigned(Video^.SetCullingState) then Video^.SetCullingState(False);
  end;
end;

end.
