unit Ride_Parameters;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// AviUtl2 に公開する項目を所有し、ホストが設定した現在値を描画用に取得する。

interface

uses
  Ride_Settings;

// DLL が所有する設定項目と選択肢を登録テーブルに追加する。初期化時に1度呼ぶ。
procedure RegisterRideParameters;
// 描画コールバック中の現在値を Settings に複製する。ホストの入力項目は読み取り専用。
procedure ReadRideSettings(out Settings: TRideSettings);

implementation

uses
  System.Math, AviUtl2FilterTypes, PluginFilterTable;

type
  TRideGroup = (rgBasic, rgHandlebar, rgArms, rgHelmet, rgLight, rgColors);

var
  KindItem, SleeveItem, HelmetItem: TFILTER_ITEM_SELECT;
  KindOptions: array[0..Ord(High(TRideKind)) + 1] of TFILTER_ITEM_SELECT_ITEM;
  SleeveOptions: array[0..Ord(High(TSleeveKind)) + 1] of TFILTER_ITEM_SELECT_ITEM;
  HelmetOptions: array[0..Ord(High(THelmetKind)) + 1] of TFILTER_ITEM_SELECT_ITEM;
  ArmsItem, LightItem: TFILTER_ITEM_CHECK;
  SkinItem, SleeveColorItem, BodyItem, TrimItem, GripItem, LightColorItem: TFILTER_ITEM_COLOR;
  TrackItems: array[TRideTrack] of TFILTER_ITEM_TRACK;
  Groups, GroupEnds: array[TRideGroup] of TFILTER_ITEM_GROUP;

procedure RegisterTracks(First, Last: TRideTrack);
var
  Track: TRideTrack;
begin
  for Track := First to Last do
    with RideTracks[Track] do
      AddTrack(TrackItems[Track], Name, Initial, MinValue, MaxValue, Step);
end;

procedure RegisterSelect(var Item: TFILTER_ITEM_SELECT; Name: PWideChar;
  const Names: array of PWideChar; var Options: array of TFILTER_ITEM_SELECT_ITEM);
var
  Index: Integer;
begin
  for Index := 0 to High(Names) do
  begin
    Options[Index].Name := Names[Index];
    Options[Index].Value := Index;
  end;
  Options[High(Options)] := Default(TFILTER_ITEM_SELECT_ITEM);
  AddSelect(Item, Name, 0, @Options[0]);
end;

procedure RegisterColor(var Item: TFILTER_ITEM_COLOR; Name: PWideChar; Value: Cardinal);
begin
  AddColor(Item, Name, Byte(Value and $FF), Byte((Value shr 8) and $FF),
    Byte((Value shr 16) and $FF), 0);
end;

function ReadColor(const Item: TFILTER_ITEM_COLOR): Cardinal;
begin
  Result := (Cardinal(Item.R) shl 16) or (Cardinal(Item.G) shl 8) or Item.B;
end;

procedure RegisterRideParameters;
begin
  AddGroup(Groups[rgBasic], '基本', 1);
  RegisterSelect(KindItem, '種類', RideNames, KindOptions);
  AddCheck(ArmsItem, '手・腕表示', 1);
  RegisterTracks(rtHandMotion, rtHandMotion);
  AddGroup(GroupEnds[rgBasic], '', 0);

  AddGroup(Groups[rgHandlebar], 'ハンドル', 1);
  RegisterTracks(rtGripWidth, rtGripX);
  AddGroup(GroupEnds[rgHandlebar], '', 0);

  AddGroup(Groups[rgArms], '手・腕', 0);
  RegisterSelect(SleeveItem, '腕の種類', SleeveNames, SleeveOptions);
  RegisterColor(SkinItem, '手・肌の色', DefaultSkin);
  RegisterColor(SleeveColorItem, '袖の色', DefaultSleeve);
  RegisterTracks(rtArmX, rtArmY);
  AddGroup(GroupEnds[rgArms], '', 0);

  AddGroup(Groups[rgHelmet], 'ヘルメット', 0);
  RegisterSelect(HelmetItem, 'ヘルメット種類', HelmetNames, HelmetOptions);
  RegisterTracks(rtHelmetX, rtHelmetScale);
  AddGroup(GroupEnds[rgHelmet], '', 0);

  AddGroup(Groups[rgLight], 'ライト', 0);
  AddCheck(LightItem, 'ライト点灯', 0);
  AddGroup(GroupEnds[rgLight], '', 0);

  AddGroup(Groups[rgColors], '色設定', 0);
  RegisterColor(BodyItem, '本体色', DefaultBody);
  RegisterColor(TrimItem, '補助色', DefaultTrim);
  RegisterColor(GripItem, 'グリップ色', DefaultGrip);
  RegisterColor(LightColorItem, 'ライト色', DefaultLight);
  AddGroup(GroupEnds[rgColors], '', 0);
end;

procedure ReadRideSettings(out Settings: TRideSettings);
var
  Track: TRideTrack;
begin
  Settings.Kind := TRideKind(EnsureRange(KindItem.Value, 0, Ord(High(TRideKind))));
  Settings.Sleeve := TSleeveKind(EnsureRange(SleeveItem.Value, 0, Ord(High(TSleeveKind))));
  Settings.Helmet := THelmetKind(EnsureRange(HelmetItem.Value, 0, Ord(High(THelmetKind))));
  Settings.ShowArms := ArmsItem.Value <> 0;
  Settings.LightOn := LightItem.Value <> 0;
  Settings.Skin := ReadColor(SkinItem);
  Settings.SleeveColor := ReadColor(SleeveColorItem);
  Settings.Body := ReadColor(BodyItem);
  Settings.Trim := ReadColor(TrimItem);
  Settings.Grip := ReadColor(GripItem);
  Settings.Light := ReadColor(LightColorItem);
  for Track := Low(TRideTrack) to High(TRideTrack) do
    Settings.Tracks[Track] := ClampRideTrack(Track, TrackItems[Track].Value);
end;

end.
