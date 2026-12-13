unit Ride_Grip;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// グリップの軸・半径を手と共有し、指と前腕を実際の握り位置へ組み立てる。

interface

uses
  System.Types, System.Math.Vectors, Ride_Mesh;

type
  TRideGrip = record
    Inner, Outer, Center: TPoint3D;
    Axis, Down: TPoint3D;
    Radius: Single;
  end;

// 車体側・外側の端点、元の握り位置、奥行きから、手の基準となるグリップを返す。
// Center は Anchor をグリップの中心線へ投影した位置。Side は左 -1、右 +1。
function MakeRideGrip(const Anchor, Inner, Outer: TPointF; Depth, Radius: Single;
  Side: Integer): TRideGrip;

// グリップ本体と端のリングを現在のメッシュへ追加する。
procedure DrawRideGrip(Mesh: TRideMesh; const Grip: TRideGrip;
  Color, Rim, Highlight: Cardinal);

// 4本の指をひとまとまりの面で Grip の軸に沿って巻き付け、親指と前腕をつなぐ。
// HandScale は倍率（0.5～2）。グリップとの接触半径は車種の半径を基準にする。
procedure DrawRideHand(Mesh: TRideMesh; const Grip: TRideGrip;
  const Elbow: TPoint3D; HandScale: Single; Skin: Cardinal);

implementation

uses
  System.Math;

function MakeRideGrip(const Anchor, Inner, Outer: TPointF; Depth, Radius: Single;
  Side: Integer): TRideGrip;
var
  Target: TPoint3D;
begin
  Result.Inner := TPoint3D.Create(Inner.X, Inner.Y, Depth);
  Result.Outer := TPoint3D.Create(Outer.X, Outer.Y, Depth);
  Result.Axis := (Result.Outer - Result.Inner).Normalize;
  Result.Down := TPoint3D.Create(-Side * Result.Axis.Y, Side * Result.Axis.X, 0);
  Target := TPoint3D.Create(Anchor.X, Anchor.Y, Depth);
  Result.Center := Result.Inner + Result.Axis * (Target - Result.Inner).DotProduct(Result.Axis);
  Result.Radius := Radius;
end;

procedure DrawRideGrip(Mesh: TRideMesh; const Grip: TRideGrip;
  Color, Rim, Highlight: Cardinal);
const
  RingWidth = 2.4;
var
  InnerJoin, OuterJoin: TPoint3D;
begin
  InnerJoin := Grip.Inner + Grip.Axis * RingWidth;
  OuterJoin := Grip.Outer - Grip.Axis * RingWidth;
  Mesh.Tube(InnerJoin, OuterJoin, Grip.Radius, Grip.Radius,
    MixColor(Color, Highlight, 0.12), Ceil((OuterJoin - InnerJoin).Length / 5));
  Mesh.Tube(Grip.Inner, InnerJoin, Grip.Radius * 1.05, Grip.Radius * 1.04, Rim);
  Mesh.Tube(OuterJoin, Grip.Outer, Grip.Radius * 1.04, Grip.Radius * 1.02, Rim);
end;

procedure DrawRideHand(Mesh: TRideMesh; const Grip: TRideGrip;
  const Elbow: TPoint3D; HandScale: Single; Skin: Cardinal);
const
  ArmSections = 6;
  FingerSections = 12;
  ThumbSections = 8;
  Back: TPoint3D = (X: 0; Y: 0; Z: 1);
var
  CloseEnd, WidthScale, LineWidth: Single;
  Wrist: TPoint3D;
  LineColor: Cardinal;

  function Around(Along, Angle, Thickness: Single): TPoint3D;
  var
    S, C: Double;
  begin
    SinCos(DegToRad(Angle), S, C);
    // 指の内側がグリップの表面に届くよう、車種ごとの半径に断面の厚さを足す。
    Result := Grip.Center + Grip.Axis * Along +
      (Grip.Down * Single(C) + Back * Single(S)) * (Grip.Radius + Thickness * 0.57);
  end;

  procedure DrawArmAndFingers;
  var
    Points: TArray<TPoint3D>;
    Radii: TArray<TPointF>;
    I, WristIndex, Index: Integer;
    T, Width, Thickness: Single;
  begin
    WristIndex := ArmSections;
    if (Wrist - Elbow).Length < 0.01 then WristIndex := 0;
    SetLength(Points, WristIndex + FingerSections + 2);
    SetLength(Radii, Length(Points));
    for I := 0 to WristIndex - 1 do
    begin
      T := I / WristIndex;
      Points[I] := Elbow + (Wrist - Elbow) * T;
      Radii[I] := PointF((15 - 5.5 * T) * HandScale, (15 - 6.6 * T) * HandScale);
    end;
    Points[WristIndex] := Wrist;
    Radii[WristIndex] := PointF(9.5 * HandScale, 8.4 * HandScale);
    // 前腕から指先までを同じメッシュにして、手首に内部の輪郭を作らない。
    for I := 0 to FingerSections do
    begin
      T := I / FingerSections;
      Width := (15.4 - 2.2 * Sqr(T)) * WidthScale;
      Thickness := (6.2 - 2.7 * T) * HandScale;
      if I = FingerSections then
      begin
        Width := Width * 0.82;
        Thickness := Thickness * 0.44;
      end;
      Index := WristIndex + I + 1;
      Points[Index] := Around(-0.75 * WidthScale * T, 122 + 227 * T, Thickness);
      Radii[Index] := PointF(Width, Thickness);
    end;
    Mesh.AnimeTube(Points, Radii, Grip.Axis, Skin, LineColor, LineWidth);
  end;

  procedure DrawThumb;
  var
    Points: array[0..ThumbSections] of TPoint3D;
    Radii: array[0..ThumbSections] of TPointF;
    I: Integer;
    T, Width, Thickness: Single;
  begin
    for I := 0 to ThumbSections do
    begin
      T := I / ThumbSections;
      Width := (4.8 - 1.6 * T) * WidthScale;
      Thickness := (4.3 - 1.7 * T) * HandScale;
      if I = ThumbSections then Thickness := Thickness * 0.56;
      Points[I] := Around((-11.5 + 4.2 * T) * WidthScale, 108 - 135 * T, Thickness);
      Radii[I] := PointF(Width, Thickness);
    end;
    Mesh.AnimeTube(Points, Radii, Grip.Axis, Skin, LineColor, LineWidth * 0.7);
  end;

begin
  CloseEnd := Min((Grip.Center - Grip.Inner).Length, (Grip.Outer - Grip.Center).Length);
  // 短いグリップでも、指の帯を車種ごとの握れる幅に収める。
  WidthScale := Min(HandScale, (CloseEnd - 1.5) / 14);
  LineWidth := 0.95 * HandScale;
  LineColor := MixColor(Skin, $251E27, 0.91);
  Wrist := Grip.Center - Grip.Down * (Grip.Radius * 0.52 + 3.2 * HandScale) +
    Back * (Grip.Radius + 6.4 * HandScale);
  DrawThumb;
  DrawArmAndFingers;
end;

end.
