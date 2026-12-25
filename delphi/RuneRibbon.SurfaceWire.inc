// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
{ Stable, host-independent public surface value types and their JSON codec.
  All byte sources are supplied by the caller; resource_ref is never dereferenced. }
function SurfaceHexDigit(C: WideChar): Integer;
begin
  if (C >= '0') and (C <= '9') then
    Exit(Ord(C) - Ord('0'));
  if (C >= 'A') and (C <= 'F') then
    Exit(Ord(C) - Ord('A') + 10);
  if (C >= 'a') and (C <= 'f') then
    Exit(Ord(C) - Ord('a') + 10);
  Result := -1;
end;

class function TRuneRibbonColor.RGB(R, G, B: Byte): TRuneRibbonColor;
begin
  Result.FRgb := (Cardinal(R) shl 16) or (Cardinal(G) shl 8) or Cardinal(B)
end;

function SurfaceTryColor(const S: string; out Value: TRuneRibbonColor): Boolean;
var
  I, D: Integer;
  N: Cardinal;
begin
  Value := Default (TRuneRibbonColor);
  if (Length(S) <> 7) or (S[1] <> '#') then
    Exit(False);
  N := 0;
  for I := 2 to 7 do
  begin
    D := SurfaceHexDigit(S[I]);
    if D < 0 then
      Exit(False);
    N := (N shl 4) or Cardinal(D)
  end;
  Value := TRuneRibbonColor.RGB(Byte(N shr 16), Byte((N shr 8) and $FF), Byte(N and $FF));
  Result := True;
end;

class function TRuneRibbonColor.FromHex(const Hex: string): TRuneRibbonColor;
begin
  if not SurfaceTryColor(Hex, Result) then
    Bad('ribbon RGB', 'Expected # followed by six hexadecimal digits')
end;

function TRuneRibbonColor.Hex: string;
begin
  Result := '#' + string(IntToHex(FRgb, 6))
end;

class function TRuneRibbonOptionalColor.Some(const AColor: TRuneRibbonColor): TRuneRibbonOptionalColor;
begin
  Result.HasValue := True;
  Result.Color := AColor
end;

class function TRuneRibbonOptionalColor.None: TRuneRibbonOptionalColor;
begin
  Result := Default (TRuneRibbonOptionalColor)
end;

class function TRuneRibbonCollectionEntry.Make(const AnId, ALabel: string): TRuneRibbonCollectionEntry;
begin
  Result := Default (TRuneRibbonCollectionEntry);
  Result.Id := AnId;
  Result.LabelText := ALabel;
  Result.Visible := True;
  Result.Enabled := True
end;

class function TRuneRibbonCollectionGroup.Make(const AnId, ALabel: string): TRuneRibbonCollectionGroup;
begin
  Result.Id := AnId;
  Result.LabelText := ALabel
end;

function TRuneRibbonCollection.EntryIndex(const EntryId: string): Integer;
var
  I: Integer;
begin
  for I := 0 to High(Entries) do
    if Entries[I].Id = EntryId then
      Exit(I);
  Result := -1
end;

class function TRuneRibbonQatItem.Make(const PlacementId, TargetId: string; IsPinned: Boolean): TRuneRibbonQatItem;
begin
  Result.Id := PlacementId;
  Result.CommandId := TargetId;
  Result.Pinned := IsPinned
end;

function TRuneRibbonUtilities.PlacementIndex(const PlacementId: string): Integer;
var
  I: Integer;
begin
  if Present then
    for I := 0 to High(Items) do
      if Items[I].Id = PlacementId then
        Exit(I);
  Result := -1;
end;

function TRuneRibbonQat.PlacementIndex(const PlacementId: string): Integer;
var
  I: Integer;
begin
  for I := 0 to High(Items) do
    if Items[I].Id = PlacementId then
      Exit(I);
  Result := -1
end;

function SurfaceKindOf(const Name: string): TRuneRibbonSurfaceKind;
begin
  if Name = 'colorPalette' then
    Exit(rskColorPalette);
  if Name = 'gallery' then
    Exit(rskGallery);
  if Name = 'undoList' then
    Exit(rskUndoList);
  if Name = 'contextGroup' then
    Exit(rskContextGroup);
  if Name = 'backstage' then
    Exit(rskBackstage);
  if Name = 'page' then
    Exit(rskPage);
  Result := rskNone;
end;

function TRuneRibbonControl.SurfaceKind: TRuneRibbonSurfaceKind;
begin
  Result := SurfaceKindOf(Kind)
end;

function TRuneRibbonEvent.SurfaceKind: TRuneRibbonSurfaceKind;
begin
  Result := SurfaceKindOf(Kind)
end;

class function TRuneRibbonIcon.Png(const Bytes: TBytes): TRuneRibbonIcon;
begin
  if (Length(Bytes) = 0) or (Length(Bytes) > MaxSvg) then
    Bad('read ribbon PNG', 'Expected 1..65536 encoded bytes', RUNE_BAD_RANGE);
  Result := Default (TRuneRibbonIcon);
  Result.Kind := rikPng;
  Result.PngBytes := Copy(Bytes, 0, Length(Bytes));
end;

class function TRuneRibbonIcon.Png(Stream: TStream): TRuneRibbonIcon;
var
  Raw: UTF8String;
begin
  Raw := ReadBounded(Stream, 'read ribbon PNG', MaxSvg);
  if Length(Raw) = 0 then
    Bad('read ribbon PNG', 'Empty stream', RUNE_BAD_RANGE);
  Result := Default (TRuneRibbonIcon);
  Result.Kind := rikPng;
  SetLength(Result.PngBytes, Length(Raw));
  Move(Raw[1], Result.PngBytes[0], Length(Raw));
end;

class function TRuneRibbonIcon.Svg(Stream: TStream): TRuneRibbonIcon;
var
  Raw: UTF8String;
  S: string;
begin
  Raw := ReadBounded(Stream, 'read ribbon SVG', MaxSvg);
  if (Length(Raw) >= 3) and (Byte(Raw[1]) = $EF) and (Byte(Raw[2]) = $BB) and (Byte(Raw[3]) = $BF) then
    Delete(Raw, 1, 3);
{$IFDEF FPC}S := UTF8Decode(Raw); {$ELSE}S := UTF8ToString(Raw); {$ENDIF}
  if UTF8Encode(S) <> Raw then
    Bad('read ribbon SVG', 'Invalid UTF-8', RUNE_BAD_UTF8);
  Result := TRuneRibbonIcon.Svg(S);
end;

function SurfaceHexBytes(const Bytes: TBytes): string;
const
  Digits = '0123456789abcdef';
var
  I: Integer;
  B: Byte;
begin
  if (Length(Bytes) = 0) or (Length(Bytes) > MaxSvg) then
    Bad('encode ribbon PNG', 'Expected 1..65536 bytes', RUNE_BAD_RANGE);
  SetLength(Result, 2 * Length(Bytes));
  for I := 0 to High(Bytes) do
  begin
    B := Bytes[I];
    Result[2 * I + 1] := Digits[(B shr 4) + 1];
    Result[2 * I + 2] := Digits[(B and 15) + 1]
  end;
end;

function SurfaceDecodeBytes(const S: string): TBytes;
var
  I, L, H: Integer;
begin
  Result := nil;
  if (Length(S) = 0) or (Length(S) > 2 * MaxSvg) or Odd(Length(S)) then
    InvalidJson('icon.png length');
  SetLength(Result, Length(S) div 2);
  for I := 0 to High(Result) do
  begin
    H := SurfaceHexDigit(S[2 * I + 1]);
    L := SurfaceHexDigit(S[2 * I + 2]);
    if (L < 0) or (H < 0) then
      InvalidJson('icon.png hex');
    Result[I] := Byte(H * 16 + L)
  end;
end;

function SurfaceIconJson(const Icon: TRuneRibbonIcon): string;
begin
  case Icon.Kind of
    rikNone:
      Result := 'null';
    rikFont:
      Result := '{"kind":"font","family":' + Quoted(Icon.FontFamily) + ',"glyph":' + Quoted(Icon.GlyphText) + '}';
    rikSvg:
      Result := '{"kind":"svg","svg":' + Quoted(Icon.SvgText) + '}';
    rikPng:
      Result := '{"kind":"png","png":' + Quoted(SurfaceHexBytes(Icon.PngBytes)) + '}';
  else
    begin
      Bad('ribbon icon', 'Unknown custom source');
      Result := ''
    end;
  end;
end;

function SurfaceIcon(N: TNode): TRuneRibbonIcon;
var
  K: string;
begin
  Result := Default (TRuneRibbonIcon);
  if IsNull(N) then
    Exit;
  K := Str(N, 'kind');
  if K = 'font' then
    Result := TRuneRibbonIcon.Font(Str(N, 'family'), Str(N, 'glyph'))
  else if K = 'svg' then
    Result := TRuneRibbonIcon.Svg(Str(N, 'svg'))
  else if K = 'png' then
  begin
    Result.Kind := rikPng;
    Result.PngBytes := SurfaceDecodeBytes(Str(N, 'png'))
  end
  else
    InvalidJson('icon.kind');
end;

function SurfaceOptColor(N: TNode; const Key: string; InSnapshot: Boolean = False): TRuneRibbonOptionalColor;
var
  C: TRuneRibbonColor;
  V: TNode;
begin
  Result := TRuneRibbonOptionalColor.None;
  if InSnapshot then
    V := SnapshotField(N, Key)
  else
    V := Field(N, Key);
  if IsNull(V) then
    Exit;
  if not SurfaceTryColor(StrNode(V, Key, False), C) then
    InvalidJson(Key);
  Result := TRuneRibbonOptionalColor.Some(C);
end;

function SurfaceColorJson(const C: TRuneRibbonOptionalColor): string;
begin
  if C.HasValue then
    Result := Quoted(C.Color.Hex)
  else
    Result := 'null'
end;

function SurfaceNullString(const S: string): string;
begin
  if S = '' then
    Result := 'null'
  else
    Result := Quoted(S)
end;

function SurfacePosName(P: TRuneRibbonQatPosition): string;
begin
  case P of
    rqpAbove:
      Result := 'above';
    rqpBelow:
      Result := 'below';
  else
    begin
      Bad('ribbon QAT', 'Unknown position');
      Result := ''
    end
  end
end;

function SurfaceResizeName(R: TRuneRibbonMenuResize): string;
begin
  case R of
    rmrNone:
      Result := 'none';
    rmrVertical:
      Result := 'vertical';
    rmrBoth:
      Result := 'both';
  else
    begin
      Bad('ribbon menu', 'Unknown resize mode');
      Result := ''
    end
  end
end;

function SurfaceEntry(N: TNode): TRuneRibbonCollectionEntry;
begin
  Result := TRuneRibbonCollectionEntry.Make(SnapshotStr(N, 'id'), SnapshotStr(N, 'label'));
  Result.Tag := SnapshotStr(N, 'tag');
  Result.GroupId := SnapshotStr(N, 'group_id', True);
  Result.Visible := Bool(N, 'visible');
  Result.Enabled := Bool(N, 'enabled');
  Result.Color := SurfaceOptColor(N, 'color', True);
  Result.ResourceRef := SnapshotStr(N, 'resource_ref', True);
  Result.ImageMso := SnapshotStr(N, 'image_mso', True);
  Result.Icon := SurfaceIcon(SnapshotField(N, 'icon'));
  if (Result.ImageMso <> '') and (Result.Icon.Kind <> rikNone) then
    InvalidJson('collection.entries.icon and image_mso');
end;

function SurfaceInt(N: TNode; const Key: string): Integer;
begin
  if not SignedNumber(N, Key, Result, True) then
    InvalidJson(Key);
  if (Result < 0) or (Result > High(Word)) then
    InvalidJson(Key);
end;

function SurfaceCollection(N: TNode): TRuneRibbonCollection;
var
  I: Integer;
  A, G: TNode;
  S: string;
begin
  Result := Default (TRuneRibbonCollection);
  if IsNull(N) then
    Exit;
  A := SnapshotField(N, 'groups');
  SetLength(Result.Groups, ArraySize(A, 'collection.groups'));
  for I := 0 to High(Result.Groups) do
  begin
    G := TJSONArray(A).Items[I];
    Result.Groups[I] := TRuneRibbonCollectionGroup.Make(SnapshotStr(G, 'id'), SnapshotStr(G, 'label'))
  end;
  A := SnapshotField(N, 'entries');
  SetLength(Result.Entries, ArraySize(A, 'collection.entries'));
  for I := 0 to High(Result.Entries) do
    Result.Entries[I] := SurfaceEntry(TJSONArray(A).Items[I]);
  Result.SelectedId := SnapshotStr(N, 'selected_id', True);
  Result.Color := SurfaceOptColor(N, 'color', True);
  Result.Automatic := Bool(N, 'automatic');
  Result.DefaultCommand := Bool(N, 'default_command');
  Result.NoColor := Bool(N, 'no_color');
  Result.NoneLabel := SnapshotStr(N, 'none_label', True);
  Result.NoneTooltip := SnapshotStr(N, 'none_tooltip', True);
  if (Result.SelectedId <> '') and (Result.EntryIndex(Result.SelectedId) < 0) then
    InvalidJson('collection.selected_id');
  Result.Columns := SurfaceInt(N, 'columns');
  Result.ItemWidth := SurfaceInt(N, 'item_width');
  Result.ItemHeight := SurfaceInt(N, 'item_height');
  Result.InlineMode := Bool(N, 'inline');
  Result.ResourceRef := SnapshotStr(N, 'resource_ref', True);
  Result.AutomaticLabel := SnapshotStr(N, 'automatic_label', True);
  Result.AutomaticColor := SurfaceOptColor(N, 'automatic_color', True);
  Result.AutomaticTooltip := SnapshotStr(N, 'automatic_tooltip', True);
  Result.OtherLabel := SnapshotStr(N, 'other_label', True);
  Result.OtherTooltip := SnapshotStr(N, 'other_tooltip', True);
  Result.AutomaticTop := Bool(N, 'automatic_top');
  Result.AutomaticBorder := Bool(N, 'automatic_border');
  Result.SimpleLook := Bool(N, 'simple_look');
  S := SnapshotStr(N, 'menu_resize');
  if S = 'none' then
    Result.MenuResize := rmrNone
  else if S = 'vertical' then
    Result.MenuResize := rmrVertical
  else if S = 'both' then
    Result.MenuResize := rmrBoth
  else
    InvalidJson('collection.menu_resize');
end;

function DecodeUtilities(N: TNode): TRuneRibbonUtilities;
var
  A, Row: TNode;
  I, J, Count: Integer;
begin
  Result := Default (TRuneRibbonUtilities);
  if IsNull(N) then
    Exit; { No utilities were authored. }
  Result.Id := SnapshotStr(N, 'id');
  Result.LabelText := SnapshotStr(N, 'label');
  Result.Keytip := SnapshotStr(N, 'keytip');
  Result.Visible := Bool(N, 'visible');
  A := SnapshotField(N, 'items');
  Count := ArraySize(A, 'utilities.items');
  if (Result.Id = '') or (Trim(Result.LabelText) = '') or (Count < 1) or (Count > 256) then
    InvalidJson('utilities');
  SetLength(Result.Items, Count);
  for I := 0 to Count - 1 do
  begin
    Row := TJSONArray(A).Items[I];
    Result.Items[I].Id := SnapshotStr(Row, 'id');
    Result.Items[I].CommandId := SnapshotStr(Row, 'command_id');
    if (Result.Items[I].Id = '') or (Result.Items[I].Id = Result.Id) or (Result.Items[I].CommandId = '') or (Result.Items[I].CommandId = Result.Items[I].Id) then
      InvalidJson('utilities.items identity');
    for J := 0 to I - 1 do
      if (Result.Items[J].Id = Result.Items[I].Id) or (Result.Items[J].CommandId = Result.Items[I].CommandId) then
        InvalidJson('utilities.items duplicate');
  end;
  Result.Present := True;
end;

procedure SurfaceRoots(N: TNode; var S: TRuneRibbonSnapshot);
var
  Q, A, V: TNode;
  I: Integer;
  P: string;
begin
  S.Qat := Default (TRuneRibbonQat);
  S.Backstage := Default (TRuneRibbonBackstage);
  S.ContextGroups := nil;
  S.Utilities := DecodeUtilities(SnapshotField(N, 'utilities'));
  Q := SnapshotField(N, 'qat');
  if not IsNull(Q) then
  begin
    S.Qat.Present := True;
    S.Qat.Id := SnapshotStr(Q, 'id');
    S.Qat.LabelText := SnapshotStr(Q, 'label');
    S.Qat.OnAction := SnapshotStr(Q, 'on_action', True);
    S.Qat.Visible := Bool(Q, 'visible');
    P := SnapshotStr(Q, 'position');
    if P = 'above' then
      S.Qat.Position := rqpAbove
    else if P = 'below' then
      S.Qat.Position := rqpBelow
    else
      InvalidJson('qat.position');
    A := SnapshotField(Q, 'items');
    SetLength(S.Qat.Items, ArraySize(A, 'qat.items'));
    for I := 0 to High(S.Qat.Items) do
    begin
      V := TJSONArray(A).Items[I];
      S.Qat.Items[I] := TRuneRibbonQatItem.Make(SnapshotStr(V, 'id'), SnapshotStr(V, 'command_id'), Bool(V, 'pinned'))
    end;
  end;
  V := SnapshotField(N, 'backstage');
  if not IsNull(V) then
  begin
    S.Backstage.Present := True;
    S.Backstage.Id := SnapshotStr(V, 'id');
    S.Backstage.Open := Bool(V, 'open');
    S.Backstage.ActivePage := SnapshotStr(V, 'active_page', True);
    S.Backstage.Pages := Ids(V, 'pages')
  end;
  S.ContextGroups := Ids(N, 'context_groups');
  S.Commands := Ids(N, 'commands');
end;

procedure SurfacePair(B: TRibbonBuilder; var First: Boolean; const Key, Value: string);
begin
  if not First then
    B.Append(',');
  First := False;
  B.Append('"');
  B.Append(Key);
  B.Append('":');
  B.Append(Value);
end;

function SurfaceGroupsJson(const Groups: TRuneRibbonCollectionGroups): string;
var
  B: TRibbonBuilder;
  I: Integer;
begin
  B := TRibbonBuilder.Create;
  try
    B.Append('[');
    for I := 0 to High(Groups) do
    begin
      if I <> 0 then
        B.Append(',');
      B.Append('{"id":');
      B.Append(Quoted(Groups[I].Id));
      B.Append(',"label":');
      B.Append(Quoted(Groups[I].LabelText));
      B.Append('}')
    end;
    B.Append(']');
    Result := B.Finish;
  finally
    B.Free
  end;
end;

function SurfaceEntriesJson(const Entries: TRuneRibbonCollectionEntries): string;
var
  B: TRibbonBuilder;
  I: Integer;
  First: Boolean;
  E: TRuneRibbonCollectionEntry;
begin
  B := TRibbonBuilder.Create;
  try
    B.Append('[');
    for I := 0 to High(Entries) do
    begin
      if I <> 0 then
        B.Append(',');
      E := Entries[I];
      B.Append('{');
      First := True;
      SurfacePair(B, First, 'id', Quoted(E.Id));
      SurfacePair(B, First, 'label', Quoted(E.LabelText));
      if E.Tag <> '' then
        SurfacePair(B, First, 'tag', Quoted(E.Tag));
      if E.GroupId <> '' then
        SurfacePair(B, First, 'group_id', Quoted(E.GroupId));
      SurfacePair(B, First, 'visible', BoolText(E.Visible));
      SurfacePair(B, First, 'enabled', BoolText(E.Enabled));
      if E.Color.HasValue then
        SurfacePair(B, First, 'color', SurfaceColorJson(E.Color));
      if E.ResourceRef <> '' then
        SurfacePair(B, First, 'resource_ref', Quoted(E.ResourceRef));
      if (E.ImageMso <> '') and (E.Icon.Kind <> rikNone) then
        Bad('ribbon entry', 'Specify icon or image_mso, not both');
      if E.ImageMso <> '' then
        SurfacePair(B, First, 'image_mso', Quoted(E.ImageMso));
      if E.Icon.Kind <> rikNone then
        SurfacePair(B, First, 'icon', SurfaceIconJson(E.Icon));
      B.Append('}');
    end;
    B.Append(']');
    Result := B.Finish;
  finally
    B.Free
  end;
end;

function SurfaceCollectionJson(const Delta: TRuneRibbonCollectionDelta): string;
var
  B: TRibbonBuilder;
  First: Boolean;
  D: TRuneRibbonCollection;
  procedure Add(F: TRuneRibbonCollectionField; const K, V: string);
  begin
    if F in Delta.Fields then
      SurfacePair(B, First, K, V)
  end;

begin
  if Ord(rcfSelectedId in Delta.Fields) + Ord(rcfColor in Delta.Fields) + Ord(rcfAutomatic in Delta.Fields) + Ord(rcfNoColor in Delta.Fields) > 1 then
    Bad('patch ribbon collection', 'Use only one of selected_id, color, automatic or no_color');
  D := Delta.Data;
  B := TRibbonBuilder.Create;
  try
    First := True;
    B.Append('{');
    if rcfGroups in Delta.Fields then
      SurfacePair(B, First, 'groups', SurfaceGroupsJson(D.Groups));
    if rcfEntries in Delta.Fields then
      SurfacePair(B, First, 'entries', SurfaceEntriesJson(D.Entries));
    if rcfSelectedId in Delta.Fields then
      SurfacePair(B, First, 'selected_id', SurfaceNullString(D.SelectedId));
    if rcfColor in Delta.Fields then
      SurfacePair(B, First, 'color', SurfaceColorJson(D.Color));
    Add(rcfDefaultCommand, 'default_command', BoolText(D.DefaultCommand));
    Add(rcfAutomatic, 'automatic', BoolText(D.Automatic));
    Add(rcfNoColor, 'no_color', BoolText(D.NoColor));
    if rcfNoneLabel in Delta.Fields then
      SurfacePair(B, First, 'none_label', SurfaceNullString(D.NoneLabel));
    if rcfNoneTooltip in Delta.Fields then
      SurfacePair(B, First, 'none_tooltip', SurfaceNullString(D.NoneTooltip));
    Add(rcfColumns, 'columns', string(IntToStr(D.Columns)));
    Add(rcfItemWidth, 'item_width', string(IntToStr(D.ItemWidth)));
    Add(rcfItemHeight, 'item_height', string(IntToStr(D.ItemHeight)));
    Add(rcfInline, 'inline', BoolText(D.InlineMode));
    if rcfResourceRef in Delta.Fields then
      SurfacePair(B, First, 'resource_ref', SurfaceNullString(D.ResourceRef));
    if rcfAutomaticLabel in Delta.Fields then
      SurfacePair(B, First, 'automatic_label', SurfaceNullString(D.AutomaticLabel));
    if rcfAutomaticColor in Delta.Fields then
      SurfacePair(B, First, 'automatic_color', SurfaceColorJson(D.AutomaticColor));
    if rcfAutomaticTooltip in Delta.Fields then
      SurfacePair(B, First, 'automatic_tooltip', SurfaceNullString(D.AutomaticTooltip));
    if rcfOtherLabel in Delta.Fields then
      SurfacePair(B, First, 'other_label', SurfaceNullString(D.OtherLabel));
    if rcfOtherTooltip in Delta.Fields then
      SurfacePair(B, First, 'other_tooltip', SurfaceNullString(D.OtherTooltip));
    Add(rcfAutomaticTop, 'automatic_top', BoolText(D.AutomaticTop));
    Add(rcfAutomaticBorder, 'automatic_border', BoolText(D.AutomaticBorder));
    Add(rcfSimpleLook, 'simple_look', BoolText(D.SimpleLook));
    if rcfMenuResize in Delta.Fields then
      SurfacePair(B, First, 'menu_resize', Quoted(SurfaceResizeName(D.MenuResize)));
    B.Append('}');
    Result := B.Finish;
  finally
    B.Free
  end;
end;

function SurfaceQatItemsJson(const Items: TRuneRibbonQatItems): string;
var
  B: TRibbonBuilder;
  I: Integer;
begin
  B := TRibbonBuilder.Create;
  try
    B.Append('[');
    for I := 0 to High(Items) do
    begin
      if I <> 0 then
        B.Append(',');
      B.Append('{"id":');
      B.Append(Quoted(Items[I].Id));
      B.Append(',"command_id":');
      B.Append(Quoted(Items[I].CommandId));
      B.Append(',"pinned":');
      B.Append(BoolText(Items[I].Pinned));
      B.Append('}')
    end;
    B.Append(']');
    Result := B.Finish;
  finally
    B.Free
  end;
end;

function SurfaceModelJson(const D: TRuneRibbonModelDelta; CheckedVersion: Boolean; const V: TRuneRibbonVersion): string;
var
  B, N: TRibbonBuilder;
  I: Integer;
  First, Inner: Boolean;
begin
  if D.Fields = [] then
    Bad('patch ribbon model', 'Select at least one root field');
  B := TRibbonBuilder.Create;
  try
    N := TRibbonBuilder.Create;
    try
      First := True;
      B.Append('{');
      if CheckedVersion then
      begin
        SurfacePair(B, First, 'generation', string(UIntToStr(V.Generation)));
        SurfacePair(B, First, 'revision', string(UIntToStr(V.Revision)))
      end;
      if rmfControls in D.Fields then
      begin
        N.Append('[');
        for I := 0 to High(D.Controls) do
        begin
          if I <> 0 then
            N.Append(',');
          N.Append(DeltaJson(D.Controls[I].Id, D.Controls[I].Delta))
        end;
        N.Append(']');
        SurfacePair(B, First, 'controls', N.Finish);
        N.Used := 0;
      end;
      if rmfActiveTab in D.Fields then
        SurfacePair(B, First, 'active_tab', Quoted(D.ActiveTab));
      if D.Fields * [rmfQatItems, rmfQatPosition, rmfQatVisible] <> [] then
      begin
        Inner := True;
        N.Append('{');
        if rmfQatPosition in D.Fields then
          SurfacePair(N, Inner, 'position', Quoted(SurfacePosName(D.QatPosition)));
        if rmfQatItems in D.Fields then
          SurfacePair(N, Inner, 'items', SurfaceQatItemsJson(D.QatItems));
        if rmfQatVisible in D.Fields then
          SurfacePair(N, Inner, 'visible', BoolText(D.QatVisible));
        N.Append('}');
        SurfacePair(B, First, 'qat', N.Finish);
        N.Used := 0;
      end;
      if D.Fields * [rmfUtilitiesLabel, rmfUtilitiesKeytip, rmfUtilitiesVisible] <> [] then
      begin
        Inner := True;
        N.Append('{');
        if rmfUtilitiesLabel in D.Fields then
          SurfacePair(N, Inner, 'label', Quoted(D.UtilitiesLabel));
        if rmfUtilitiesKeytip in D.Fields then
          SurfacePair(N, Inner, 'keytip', Quoted(D.UtilitiesKeytip));
        if rmfUtilitiesVisible in D.Fields then
          SurfacePair(N, Inner, 'visible', BoolText(D.UtilitiesVisible));
        N.Append('}');
        SurfacePair(B, First, 'utilities', N.Finish);
        N.Used := 0;
      end;
      if D.Fields * [rmfBackstageOpen, rmfBackstagePage] <> [] then
      begin
        Inner := True;
        N.Append('{');
        if rmfBackstageOpen in D.Fields then
          SurfacePair(N, Inner, 'open', BoolText(D.BackstageOpen));
        if rmfBackstagePage in D.Fields then
          SurfacePair(N, Inner, 'active_page', SurfaceNullString(D.BackstagePage));
        N.Append('}');
        SurfacePair(B, First, 'backstage', N.Finish);
      end;
      B.Append('}');
      Result := B.Finish;
    finally
      N.Free
    end;
  finally
    B.Free
  end;
end;

function RuneRibbonVersionedModelPatch(const Delta:TRuneRibbonModelDelta;const Expected:TRuneRibbonVersion):string;
begin
  Result:=SurfaceModelJson(Delta,True,Expected)
end;

procedure TRuneRibbon.ApplyModel(const Delta: TRuneRibbonModelDelta);
begin
  ApplyJson(SurfaceModelJson(Delta, False, Default (TRuneRibbonVersion)))
end;

procedure TRuneRibbon.ApplyModelAt(const Delta: TRuneRibbonModelDelta; const Expected: TRuneRibbonVersion);
begin
  ApplyJson(SurfaceModelJson(Delta, True, Expected))
end;

procedure TRuneRibbon.UpdateCollection(const Id: string; const Delta: TRuneRibbonCollectionDelta);
var
  D: TRuneRibbonDelta;
begin
  D.Fields := [rrCollection];
  D.Collection := Delta;
  ApplyOne(Id, D)
end;

procedure TRuneRibbon.SelectCollectionEntry(const Id, EntryId: string);
var
  D: TRuneRibbonCollectionDelta;
begin
  D := Default (TRuneRibbonCollectionDelta);
  D.Fields := [rcfSelectedId];
  D.Data.SelectedId := EntryId;
  UpdateCollection(Id, D)
end;

procedure TRuneRibbon.SetPaletteColor(const Id: string; const Value: TRuneRibbonOptionalColor);
var
  D: TRuneRibbonCollectionDelta;
begin
  D := Default (TRuneRibbonCollectionDelta);
  D.Fields := [rcfColor];
  D.Data.Color := Value;
  UpdateCollection(Id, D)
end;

procedure TRuneRibbon.SetPaletteAutomatic(const Id: string; Automatic: Boolean);
var
  D: TRuneRibbonCollectionDelta;
begin
  D := Default (TRuneRibbonCollectionDelta);
  D.Fields := [rcfAutomatic];
  D.Data.Automatic := Automatic;
  UpdateCollection(Id, D)
end;

procedure TRuneRibbon.SetNoColor(const Id: string; NoColor: Boolean);
var
  U: TRuneRibbonCollectionDelta;
begin
  U := Default (TRuneRibbonCollectionDelta);
  U.Fields := [rcfNoColor];
  U.Data.NoColor := NoColor;
  UpdateCollection(Id, U)
end;

procedure TRuneRibbon.SetUtilitiesVisible(Visible: Boolean);
var
  D: TRuneRibbonModelDelta;
begin
  D := Default (TRuneRibbonModelDelta);
  D.Fields := [rmfUtilitiesVisible];
  D.UtilitiesVisible := Visible;
  ApplyModel(D);
end;

procedure TRuneRibbon.SetQuickAccess(const Items: TRuneRibbonQatItems; Position: TRuneRibbonQatPosition);
var
  D: TRuneRibbonModelDelta;
begin
  D := Default (TRuneRibbonModelDelta);
  D.Fields := [rmfQatItems, rmfQatPosition];
  D.QatItems := Items;
  D.QatPosition := Position;
  ApplyModel(D)
end;

procedure TRuneRibbon.SetQuickAccessPinned(const PlacementId: string; Pinned: Boolean);
var
  S: TRuneRibbonSnapshot;
  I: Integer;
  D: TRuneRibbonModelDelta;
begin
  S := ReadState;
  I := S.Qat.PlacementIndex(PlacementId);
  if I < 0 then
    Bad('pin ribbon QAT placement', PlacementId, RUNE_BAD_TARGET);
  D := Default (TRuneRibbonModelDelta);
  D.Fields := [rmfQatItems];
  D.QatItems := Copy(S.Qat.Items, 0, Length(S.Qat.Items));
  D.QatItems[I].Pinned := Pinned;
  ApplyModelAt(D, S.Version);
end;

procedure TRuneRibbon.MoveQuickAccess(const PlacementId: string; NewIndex: Integer);
var
  S: TRuneRibbonSnapshot;
  I, J: Integer;
  D: TRuneRibbonModelDelta;
  Old: TRuneRibbonQatItem;
begin
  S := ReadState;
  I := S.Qat.PlacementIndex(PlacementId);
  if I < 0 then
    Bad('move ribbon QAT placement', PlacementId, RUNE_BAD_TARGET);
  if (NewIndex < 0) or (NewIndex >= Length(S.Qat.Items)) then
    Bad('move ribbon QAT placement', 'New index', RUNE_BAD_RANGE);
  D := Default (TRuneRibbonModelDelta);
  D.Fields := [rmfQatItems];
  D.QatItems := Copy(S.Qat.Items, 0, Length(S.Qat.Items));
  Old := D.QatItems[I];
  if I < NewIndex then
    for J := I to NewIndex - 1 do
      D.QatItems[J] := D.QatItems[J + 1]
  else
    for J := I downto NewIndex + 1 do
      D.QatItems[J] := D.QatItems[J - 1];
  D.QatItems[NewIndex] := Old;
  ApplyModelAt(D, S.Version);
end;

procedure TRuneRibbon.SetBackstageOpen(Open: Boolean);
var
  D: TRuneRibbonModelDelta;
begin
  D := Default (TRuneRibbonModelDelta);
  D.Fields := [rmfBackstageOpen];
  D.BackstageOpen := Open;
  ApplyModel(D)
end;

procedure TRuneRibbon.NavigateBackstage(const PageId: string; Open: Boolean);
var
  D: TRuneRibbonModelDelta;
begin
  D := Default (TRuneRibbonModelDelta);
  D.Fields := [rmfBackstageOpen, rmfBackstagePage];
  D.BackstageOpen := Open;
  D.BackstagePage := PageId;
  ApplyModel(D)
end;

procedure TRuneRibbon.SetContextVisible(const GroupId: string; Visible: Boolean; const SelectTab: string);
var
  S: TRuneRibbonSnapshot;
  D: TRuneRibbonModelDelta;
  T: TRuneRibbonControl;
begin
  S := ReadState;
  if S.Control(GroupId).SurfaceKind <> rskContextGroup then
    Bad('set ribbon context visibility', GroupId, RUNE_BAD_TARGET);
  if SelectTab <> '' then
  begin
    T := S.Control(SelectTab);
    if not Visible or (T.Kind <> 'tab') or (T.Parent <> GroupId) then
      Bad('set ribbon context visibility', 'SelectTab must be a tab of the group being shown', RUNE_BAD_TARGET);
  end;
  D := Default (TRuneRibbonModelDelta);
  D.Fields := [rmfControls];
  SetLength(D.Controls, 1);
  D.Controls[0].Id := GroupId;
  D.Controls[0].Delta.Fields := [rrVisible];
  D.Controls[0].Delta.Visible := Visible;
  if SelectTab <> '' then
  begin
    Include(D.Fields, rmfActiveTab);
    D.ActiveTab := SelectTab
  end;
  ApplyModelAt(D, S.Version);
end;

procedure TRuneRibbon.SetContextAccent(const GroupId: string; const Accent: TRuneRibbonOptionalColor);
var
  S: TRuneRibbonSnapshot;
  D: TRuneRibbonDelta;
begin
  S := ReadState;
  if S.Control(GroupId).SurfaceKind <> rskContextGroup then
    Bad('set ribbon context accent', GroupId, RUNE_BAD_TARGET);
  D.Fields := [rrAccent];
  D.Accent := Accent;
  UpdateAt(GroupId, D, S.Version);
end;
