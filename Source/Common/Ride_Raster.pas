unit Ride_Raster;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 透明な RGBA フレームへ、アンチエイリアス付きの図形を合成する。

interface

uses
  System.Types, AviUtl2FilterTypes;

const
  RIDE_IMAGE_WIDTH = 1024;
  RIDE_IMAGE_HEIGHT = 1200;

type
  TRideRaster = class
  private type
    TGlow = record
      Center: TPointF;
      RX, RY: Single;
      Color: Cardinal;
    end;
  private
    FPixels: array of TPIXEL_RGBA;
    FGlows: array of TGlow;
    FGlowCount: Integer;
    procedure BlendPixel(Index: Integer; Color: Cardinal; Coverage: Single);
    procedure DrawGlow(const Glow: TGlow; Spread, Opacity: Single);
  public
    // バッファを確保して透明に戻す。座標は画像中心を原点、右・下を正とするピクセル単位。
    procedure Clear;
    // Clear 後の非乗算 RGBA を返す。ポインターは解放せず、次の Clear または破棄までに使う。
    function Data: PPIXEL_RGBA;
    // 線分 A–B を半径 Radius の丸端で塗る。各図形の Color は $RRGGBB。
    procedure Capsule(const A, B: TPointF; Radius: Single; Color: Cardinal);
    // 正の横・縦半径で楕円を塗る。下端は中心から縦半径の BottomRatio 倍の位置で切る。
    procedure Oval(const Center: TPointF; RX, RY: Single; Color: Cardinal;
      BottomRatio: Single = 1);
    // 凸多角形の頂点を外周順に並べる。時計回り・反時計回りの両方に対応。
    procedure Convex(const Points: array of TPointF; Color: Cardinal);
    // 凹部を含む閉じた頂点列を塗り、輪郭の両側に Radius ピクセルずつ線を描く。
    procedure OutlinedPolygon(const Points: array of TPointF; Fill, Outline: Cardinal;
      Radius: Single);
    // 正の横・縦半径と $RRGGBB の光を、このフレームの最前面に描くために登録する。
    procedure QueueGlow(const Center: TPointF; RX, RY: Single; Color: Cardinal);
    // 明るさ倍率（0～2、1 が基準）で広がりと不透明度を調整し、登録した光を重ねる。
    // 0 では描画を省き、いずれの値でもフレーム内の登録を消費する。
    procedure ApplyGlows(Brightness: Single);
  end;

// $RRGGBB の2色を Ratio (0..1) で補間する。
function MixColor(A, B: Cardinal; Ratio: Single): Cardinal;

implementation

uses
  System.Math;

const
  OriginX = RIDE_IMAGE_WIDTH div 2;
  OriginY = RIDE_IMAGE_HEIGHT div 2;

function MixColor(A, B: Cardinal; Ratio: Single): Cardinal;
var
  Red, Green, Blue: Cardinal;
begin
  Red := Round((A shr 16) * (1 - Ratio) + (B shr 16) * Ratio);
  Green := Round(((A shr 8) and $FF) * (1 - Ratio) + ((B shr 8) and $FF) * Ratio);
  Blue := Round((A and $FF) * (1 - Ratio) + (B and $FF) * Ratio);
  Result := (Red shl 16) or (Green shl 8) or Blue;
end;

procedure TRideRaster.Clear;
begin
  SetLength(FPixels, RIDE_IMAGE_WIDTH * RIDE_IMAGE_HEIGHT);
  FillChar(FPixels[0], Length(FPixels) * SizeOf(TPIXEL_RGBA), 0);
  FGlowCount := 0;
end;

function TRideRaster.Data: PPIXEL_RGBA;
begin
  Result := @FPixels[0];
end;

procedure TRideRaster.BlendPixel(Index: Integer; Color: Cardinal; Coverage: Single);
var
  Pixel: PPIXEL_RGBA;
  Alpha, Background, Total: Integer;
  Red, Green, Blue: Byte;
begin
  if Coverage <= 0 then Exit;
  Alpha := Round(Min(Coverage, 1) * 255);
  if Alpha = 0 then Exit;
  Pixel := @FPixels[Index];
  Red := Byte(Color shr 16);
  Green := Byte((Color shr 8) and $FF);
  Blue := Byte(Color and $FF);
  // AviUtl2 に渡す色は非乗算 RGBA。端の画素を source-over で合成する。
  if (Pixel^.A = 0) or (Alpha = 255) then
  begin
    Pixel^.R := Red;
    Pixel^.G := Green;
    Pixel^.B := Blue;
    Pixel^.A := Byte(Alpha);
    Exit;
  end;
  Background := Pixel^.A * (255 - Alpha);
  Alpha := Alpha * 255;
  Total := Alpha + Background;
  Pixel^.R := Byte((Red * Alpha + Pixel^.R * Background + Total div 2) div Total);
  Pixel^.G := Byte((Green * Alpha + Pixel^.G * Background + Total div 2) div Total);
  Pixel^.B := Byte((Blue * Alpha + Pixel^.B * Background + Total div 2) div Total);
  Pixel^.A := Byte((Total + 127) div 255);
end;

procedure TRideRaster.QueueGlow(const Center: TPointF; RX, RY: Single; Color: Cardinal);
begin
  if Color = 0 then Exit;
  if FGlowCount = Length(FGlows) then SetLength(FGlows, FGlowCount + 1);
  FGlows[FGlowCount].Center := Center;
  FGlows[FGlowCount].RX := RX;
  FGlows[FGlowCount].RY := RY;
  FGlows[FGlowCount].Color := Color;
  Inc(FGlowCount);
end;

function ScreenChannel(Base, Light, Opacity: Cardinal): Cardinal;
begin
  // 透明部分には光の色を置き、描画済みの部分にはスクリーン合成を適用する。
  Result := Light + (Base * Opacity * (255 - Light) + 32512) div 65025;
end;

procedure TRideRaster.DrawGlow(const Glow: TGlow; Spread, Opacity: Single);
var
  X, Y, L, R, T, B, Index: Integer;
  Red, Green, Blue, Peak, LightColor, Color: Cardinal;
  RX, RY, InvRX, InvRY, DY2, Falloff, Strength: Single;
  Pixel: PPIXEL_RGBA;
begin
  Red := Glow.Color shr 16;
  Green := (Glow.Color shr 8) and $FF;
  Blue := Glow.Color and $FF;
  Peak := Max(Red, Max(Green, Blue));
  // 非乗算 RGBA では光色の明るさをアルファに織り込むと暗い光の縁が濁らない。
  Strength := Opacity * Peak / 255;
  Red := Red * 255 div Peak;
  Green := Green * 255 div Peak;
  Blue := Blue * 255 div Peak;
  LightColor := (Red shl 16) or (Green shl 8) or Blue;

  RX := Glow.RX * Spread;
  RY := Glow.RY * Spread;
  L := Max(0, Floor(Glow.Center.X - RX) + OriginX);
  R := Min(RIDE_IMAGE_WIDTH - 1, Ceil(Glow.Center.X + RX) + OriginX);
  T := Max(0, Floor(Glow.Center.Y - RY) + OriginY);
  B := Min(RIDE_IMAGE_HEIGHT - 1, Ceil(Glow.Center.Y + RY) + OriginY);
  InvRX := 1 / RX;
  InvRY := 1 / RY;
  for Y := T to B do
  begin
    DY2 := Sqr((Y + 0.5 - OriginY - Glow.Center.Y) * InvRY);
    for X := L to R do
    begin
      Falloff := 1 - DY2 - Sqr((X + 0.5 - OriginX - Glow.Center.X) * InvRX);
      if Falloff <= 0 then Continue;
      Index := Y * RIDE_IMAGE_WIDTH + X;
      Pixel := @FPixels[Index];
      if Pixel^.A = 0 then Color := LightColor
      else
        Color := (ScreenChannel(Pixel^.R, Red, Pixel^.A) shl 16)
          or (ScreenChannel(Pixel^.G, Green, Pixel^.A) shl 8)
          or ScreenChannel(Pixel^.B, Blue, Pixel^.A);
      Falloff := Sqr(Falloff);
      BlendPixel(Index, Color, Strength * Falloff * (0.7 + 0.3 * Falloff));
    end;
  end;
end;

procedure TRideRaster.ApplyGlows(Brightness: Single);
var
  I: Integer;
  Spread, Opacity: Single;
begin
  if (FGlowCount > 0) and (Brightness > 0) then
  begin
    Spread := 0.40 + 0.60 * Brightness;
    // 光を強めても中心の半透明部分が急に飽和しないよう、透過率を逓減させる。
    Opacity := 1 - Power(0.44, Brightness);
    for I := 0 to FGlowCount - 1 do DrawGlow(FGlows[I], Spread, Opacity);
  end;
  FGlowCount := 0;
end;

procedure TRideRaster.Capsule(const A, B: TPointF; Radius: Single; Color: Cardinal);
var
  X, Y, L, R, T, Bottom, Row: Integer;
  DX, DY, InvLength2, PX, PY, U, Dist2, Inner2, Outer2: Single;
begin
  L := Max(0, Floor(Min(A.X, B.X) - Radius - 1) + OriginX);
  R := Min(RIDE_IMAGE_WIDTH - 1, Ceil(Max(A.X, B.X) + Radius + 1) + OriginX);
  T := Max(0, Floor(Min(A.Y, B.Y) - Radius - 1) + OriginY);
  Bottom := Min(RIDE_IMAGE_HEIGHT - 1, Ceil(Max(A.Y, B.Y) + Radius + 1) + OriginY);
  DX := B.X - A.X;
  DY := B.Y - A.Y;
  InvLength2 := 1 / Max(1E-6, Sqr(DX) + Sqr(DY));
  Inner2 := Sqr(Max(0, Radius - 0.5));
  Outer2 := Sqr(Radius + 0.5);
  for Y := T to Bottom do
  begin
    Row := Y * RIDE_IMAGE_WIDTH;
    PY := Y + 0.5 - OriginY - A.Y;
    for X := L to R do
    begin
      PX := X + 0.5 - OriginX - A.X;
      U := EnsureRange((PX * DX + PY * DY) * InvLength2, 0, 1);
      Dist2 := Sqr(PX - U * DX) + Sqr(PY - U * DY);
      if Dist2 <= Inner2 then BlendPixel(Row + X, Color, 1)
      else if Dist2 < Outer2 then BlendPixel(Row + X, Color, Radius + 0.5 - Sqrt(Dist2));
    end;
  end;
end;

procedure TRideRaster.Oval(const Center: TPointF; RX, RY: Single; Color: Cardinal;
  BottomRatio: Single);
var
  X, Y, L, R, T, B, Row: Integer;
  PX, PY, DY2, Q, Bound, Distance, InvRX, InvRY, EdgeScale: Single;
begin
  Bound := Center.Y + RY * BottomRatio;
  L := Max(0, Floor(Center.X - RX - 1) + OriginX);
  R := Min(RIDE_IMAGE_WIDTH - 1, Ceil(Center.X + RX + 1) + OriginX);
  T := Max(0, Floor(Center.Y - RY - 1) + OriginY);
  B := Min(RIDE_IMAGE_HEIGHT - 1, Ceil(Bound + 1) + OriginY);
  InvRX := 1 / RX;
  InvRY := 1 / RY;
  EdgeScale := Min(RX, RY);
  for Y := T to B do
  begin
    Row := Y * RIDE_IMAGE_WIDTH;
    PY := Y + 0.5 - OriginY;
    DY2 := Sqr((PY - Center.Y) * InvRY);
    for X := L to R do
    begin
      PX := (X + 0.5 - OriginX - Center.X) * InvRX;
      Q := Sqr(PX) + DY2;
      Distance := (1 - Sqrt(Q)) * EdgeScale;
      if BottomRatio < 1 then Distance := Min(Distance, Bound - PY);
      BlendPixel(Row + X, Color, Distance + 0.5);
    end;
  end;
end;

procedure TRideRaster.Convex(const Points: array of TPointF; Color: Cardinal);
type
  TEdge = record
    X, Y, Offset: Single;
  end;
var
  Edges: array of TEdge;
  I, J, X, Y, L, R, T, Bottom, Row: Integer;
  A, B: TPointF;
  MinX, MinY, MaxX, MaxY, Area, DX, DY, W, PX, PY, Distance: Single;
begin
  MinX := Points[0].X;
  MaxX := MinX;
  MinY := Points[0].Y;
  MaxY := MinY;
  Area := 0;
  J := High(Points);
  for I := 0 to High(Points) do
  begin
    A := Points[J];
    B := Points[I];
    Area := Area + A.X * B.Y - A.Y * B.X;
    MinX := Min(MinX, B.X);
    MinY := Min(MinY, B.Y);
    MaxX := Max(MaxX, B.X);
    MaxY := Max(MaxY, B.Y);
    J := I;
  end;
  if Abs(Area) < 1E-5 then Exit;

  SetLength(Edges, Length(Points));
  J := High(Points);
  for I := 0 to High(Points) do
  begin
    A := Points[J];
    B := Points[I];
    DX := B.X - A.X;
    DY := B.Y - A.Y;
    W := Sign(Area) / Max(1E-6, Sqrt(Sqr(DX) + Sqr(DY)));
    Edges[I].X := -DY * W;
    Edges[I].Y := DX * W;
    Edges[I].Offset := -(A.X * Edges[I].X + A.Y * Edges[I].Y);
    J := I;
  end;

  L := Max(0, Floor(MinX - 1) + OriginX);
  R := Min(RIDE_IMAGE_WIDTH - 1, Ceil(MaxX + 1) + OriginX);
  T := Max(0, Floor(MinY - 1) + OriginY);
  Bottom := Min(RIDE_IMAGE_HEIGHT - 1, Ceil(MaxY + 1) + OriginY);
  for Y := T to Bottom do
  begin
    Row := Y * RIDE_IMAGE_WIDTH;
    PY := Y + 0.5 - OriginY;
    for X := L to R do
    begin
      PX := X + 0.5 - OriginX;
      Distance := 0.5;
      for I := 0 to High(Edges) do
      begin
        Distance := Min(Distance, Edges[I].X * PX + Edges[I].Y * PY + Edges[I].Offset);
        if Distance <= -0.5 then Break;
      end;
      BlendPixel(Row + X, Color, Distance + 0.5);
    end;
  end;
end;

procedure TRideRaster.OutlinedPolygon(const Points: array of TPointF; Fill, Outline: Cardinal;
  Radius: Single);
type
  TEdge = record
    Start, Delta: TPointF;
    InvLength, MinY, MaxY: Single;
  end;
var
  Edges: array of TEdge;
  Crossings: array of Single;
  Nearby: array of Integer;
  I, J, X, Y, L, R, T, Bottom, Row, CrossingCount, NearCount: Integer;
  A, B: TPointF;
  MinX, MaxX, MinY, MaxY, Margin, PX, PY, DX, DY, U, Nearest, Distance: Single;
  Inside: Boolean;
begin
  if Length(Points) < 3 then Exit;
  SetLength(Edges, Length(Points));
  SetLength(Crossings, Length(Points));
  SetLength(Nearby, Length(Points));
  MinX := Points[0].X; MaxX := MinX;
  MinY := Points[0].Y; MaxY := MinY;
  J := High(Points);
  for I := 0 to High(Points) do
  begin
    A := Points[J]; B := Points[I];
    Edges[I].Start := A;
    Edges[I].Delta := PointF(B.X - A.X, B.Y - A.Y);
    Edges[I].InvLength := 1 / Max(1E-6, Sqr(B.X - A.X) + Sqr(B.Y - A.Y));
    Edges[I].MinY := Min(A.Y, B.Y);
    Edges[I].MaxY := Max(A.Y, B.Y);
    MinX := Min(MinX, B.X); MaxX := Max(MaxX, B.X);
    MinY := Min(MinY, B.Y); MaxY := Max(MaxY, B.Y);
    J := I;
  end;

  Margin := Radius + 0.5;
  L := Max(0, Floor(MinX - Margin) + OriginX);
  R := Min(RIDE_IMAGE_WIDTH - 1, Ceil(MaxX + Margin) + OriginX);
  T := Max(0, Floor(MinY - Margin) + OriginY);
  Bottom := Min(RIDE_IMAGE_HEIGHT - 1, Ceil(MaxY + Margin) + OriginY);
  for Y := T to Bottom do
  begin
    Row := Y * RIDE_IMAGE_WIDTH;
    PY := Y + 0.5 - OriginY;
    CrossingCount := 0;
    NearCount := 0;
    // 内外判定用の交点と、輪郭のカバー率に影響する辺を走査行ごとに求める。
    for I := 0 to High(Edges) do
      with Edges[I] do
      begin
        if (MinY <= PY) and (PY < MaxY) then
        begin
          Crossings[CrossingCount] := Start.X + (PY - Start.Y) * Delta.X / Delta.Y;
          Inc(CrossingCount);
        end;
        if (MinY - Margin <= PY) and (PY <= MaxY + Margin) then
        begin
          Nearby[NearCount] := I;
          Inc(NearCount);
        end;
      end;
    for X := L to R do
    begin
      PX := X + 0.5 - OriginX;
      Inside := False;
      for I := 0 to CrossingCount - 1 do
        if PX < Crossings[I] then Inside := not Inside;
      Nearest := Sqr(Margin);
      for I := 0 to NearCount - 1 do
        with Edges[Nearby[I]] do
        begin
          DX := PX - Start.X;
          DY := PY - Start.Y;
          U := EnsureRange((DX * Delta.X + DY * Delta.Y) * InvLength, 0, 1);
          Nearest := Min(Nearest, Sqr(DX - U * Delta.X) + Sqr(DY - U * Delta.Y));
        end;
      Distance := Sqrt(Nearest);
      if not Inside then Distance := -Distance;
      BlendPixel(Row + X, Outline, Distance + Margin);
      BlendPixel(Row + X, Fill, Distance - Radius + 0.5);
    end;
  end;
end;

end.
