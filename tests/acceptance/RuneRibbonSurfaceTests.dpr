// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneRibbonSurfaceTests;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$CODEPAGE UTF8}{$ELSE}{$APPTYPE CONSOLE}{$ENDIF}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}
{$B-}

uses
{$IFDEF FPC}{$IFDEF UNIX}cthreads, cwstring, {$ENDIF}SysUtils, Classes, {$ELSE}System.SysUtils, System.Classes, {$ENDIF}
{$IF DEFINED(FPC) AND DEFINED(LINUX) AND DEFINED(CPUX86_64)}RuneFpcFloatEnv, {$ENDIF}
  RuneBridge, RuneErrors, RuneRibbon;

type
  TEvents = class
    Last: TRuneRibbonEvent;
    Actions, Previews, Changes, Navs: Integer;
    procedure Action(const E: TRuneRibbonEvent);
    procedure Preview(const E: TRuneRibbonEvent);
    procedure Change(const E: TRuneRibbonEvent);
    procedure Navigate(const E: TRuneRibbonEvent);
  end;

procedure TEvents.Action(const E: TRuneRibbonEvent);
begin
  Inc(Actions);
  Last := E
end;

procedure TEvents.Preview(const E: TRuneRibbonEvent);
begin
  Inc(Previews);
  Last := E
end;

procedure TEvents.Change(const E: TRuneRibbonEvent);
begin
  Inc(Changes);
  Last := E
end;

procedure TEvents.Navigate(const E: TRuneRibbonEvent);
begin
  Inc(Navs);
  Last := E
end;

procedure Check(B: Boolean; const S: string);
begin
  if not B then
    raise Exception.Create({$IFDEF FPC}UTF8Encode(S){$ELSE}S{$ENDIF})
end;

procedure HostEvent(Ctx: Pointer; Node, Kind, Payload: PAnsiChar); cdecl;
begin
  if Ctx <> nil then
    Inc(PInteger(Ctx)^)
end;

function Color(const S: string): TRuneRibbonOptionalColor;
begin
  Result := TRuneRibbonOptionalColor.Some(TRuneRibbonColor.FromHex(S))
end;

procedure Routes(R: TRuneRibbon; O: TEvents);
const
  H = '{"generation":7,"revision":11,"id":"surface",';
var
  Failed: Boolean;
begin
  R.OnAction := O.Action;
  R.OnPreview := O.Preview;
  R.OnChange := O.Change;
  R.OnNavigation := O.Navigate;
  Check(not R.HandleEvent('another', 'ribbon_navigation', '{}'), 'foreign node');
  Check(not R.HandleEvent('r', 'ribbon_chrome', '{}'), 'internal Rust name is not a public event');
  R.HandleEvent('r', 'ribbon_preview', H + '"kind":"undoList","phase":"preview","on_action":"Undo","callback":"See","source":"control","item_id":"two","undo_ids":["one","two"],"count":2}');
  Check((O.Previews = 1) and (O.Last.Phase = repPreview) and (O.Last.SurfaceKind = rskUndoList) and (O.Last.Source = rsoControl) and (O.Last.Count = 2) and (O.Last.UndoIds[0] = 'one') and
    (O.Last.ItemId = 'two') and (O.Last.Callback = 'See'), 'undo preview');
  R.HandleEvent('r', 'ribbon_preview', H + '"kind":"undoList","phase":"cancel","source":"control","item_id":null,"color":null,"automatic":false,"undo_ids":[],"count":0}');
  Check((O.Previews = 2) and (O.Last.Phase = repCancel) and not O.Last.Color.HasValue and O.Last.HasAutomatic and not O.Last.Automatic and (Length(O.Last.UndoIds) = 0), 'transient cancellation');
  R.HandleEvent('r', 'ribbon_action', H + '"kind":"undoList","phase":"commit","callback":"Undo","source":"control","item_id":"two","undo_ids":["one","two"],"count":2}');
  Check((O.Actions = 1) and (O.Changes = 0) and (O.Last.UndoIds[1] = 'two') and (O.Last.Callback = 'Undo'), 'undo is an owner action');
  R.HandleEvent('r', 'ribbon_change', H + '"kind":"colorPalette","phase":"commit","callback":"Ink","automatic":true,"color":"#000000","item_id":null}');
  Check((O.Changes = 1) and (O.Last.SurfaceKind = rskColorPalette) and O.Last.Color.HasValue and (O.Last.Color.Color.Value = 0) and O.Last.HasAutomatic and O.Last.Automatic,
    'black automatic is not null');
  R.HandleEvent('r', 'ribbon_preview', H + '"kind":"colorPalette","source":"control","phase":"preview","action":"no_color","no_color":true,"automatic":false,"color":null}');
  Check(O.Last.HasNoColor and O.Last.NoColor and (O.Last.SurfaceAction = rsaNoColor) and not O.Last.Color.HasValue and (O.Last.Phase = repPreview), 'No Color preview');
  R.HandleEvent('r', 'ribbon_change', H + '"kind":"gallery","phase":"commit","callback":"Style","item_id":"duplicate_label_b","color":null}');
  Check((O.Changes = 2) and (O.Last.ItemId = 'duplicate_label_b') and (O.Last.Phase = repCommit), 'gallery identity');
  R.HandleEvent('r', 'ribbon_action', H + '"kind":"colorPalette","phase":"request","callback":"Ink","action":"other_color"}');
  Check((O.Actions = 2) and (O.Last.Phase = repRequest) and (O.Last.SurfaceAction = rsaOtherColor), 'Other is an explicit request');
  R.HandleEvent('r', 'ribbon_action', H + '"kind":"button","source":"qat","source_id":"pin","callback":"Save"}');
  Check((O.Actions = 3) and (O.Last.Phase = repNone) and (O.Last.Source = rsoQuickAccess) and (O.Last.SourceId = 'pin'), 'one target action');
  R.HandleEvent('r', 'ribbon_action', H + '"kind":"page","source":"backstage","phase":"commit","item_id":"r2","item_tag":"not-a-file","callback":"Recent"}');
  Check((O.Actions = 4) and (O.Last.ItemTag = 'not-a-file') and (O.Last.Source = rsoBackstage), 'inert recent item metadata');
  R.HandleEvent('r', 'ribbon_navigation', H + '"kind":"qat","source":"qat","phase":"commit","action":"pin","source_id":"place","pinned":false}');
  Check((O.Navs = 1) and O.Last.HasPinned and not O.Last.Pinned and (O.Last.SourceId = 'place') and (O.Last.SurfaceAction = rsaPin), 'explicit unpin');
  R.HandleEvent('r', 'ribbon_navigation', H + '"kind":"qat","source":"qat","phase":"commit","action":"position","position":"below"}');
  Check((O.Navs = 2) and O.Last.HasQatPosition and (O.Last.QatPosition = rqpBelow), 'placement position');
  R.HandleEvent('r', 'ribbon_navigation', H + '"kind":"backstage","source":"backstage","phase":"commit","action":"open","open":false,"active_page":"recent"}');
  Check((O.Navs = 3) and O.Last.HasOpen and not O.Last.Open and (O.Last.ActivePage = 'recent') and (O.Last.SurfaceAction = rsaOpen), 'Backstage close');
  R.HandleEvent('r', 'ribbon_action', H + '"kind":"colorPalette","source":"control","phase":"commit","action":"apply_current","no_color":true,"color":null,"automatic":false}');
  Check((O.Actions = 5) and (O.Last.Phase = repCommit) and (O.Last.SurfaceAction = rsaApplyCurrent) and O.Last.NoColor, 'split primary applies, not another selection');
  Failed := False;
  try
    R.HandleEvent('r', 'ribbon_action', H + '"kind":"undoList","phase":"commit","item_id":"two","undo_ids":["one"],"count":2}')
  except
    on ERuneProtocolError do
      Failed := True
  end;
  Check(Failed and (O.Actions = 5), 'bad prefix count reached application');
  Failed := False;
  try
    R.HandleEvent('r', 'ribbon_action', H + '"kind":"undoList","phase":"commit","item_id":"two","undo_ids":["one"],"count":1}')
  except
    on ERuneProtocolError do
      Failed := True
  end;
  Check(Failed and (O.Actions = 5), 'bad terminal item reached application');
  R.HandleEvent('r', 'ribbon_action', H + '"kind":"button","source":"qat","source_id":"pin","phase":"commit","callback":"Save"}');
  Check((O.Actions = 6) and (O.Last.Phase = repCommit) and (O.Last.SourceId = 'pin') and (O.Last.Id = 'surface') and (O.Last.Callback = 'Save'), 'committed QAT target');
  R.HandleEvent('r', 'ribbon_action', H + '"kind":"button","source":"backstage","phase":"commit","callback":"NewDemo"}');
  Check((O.Actions = 7) and (O.Last.Phase = repCommit) and (O.Last.Source = rsoBackstage) and (O.Last.Callback = 'NewDemo'), 'committed Backstage command');
  R.HandleEvent('r', 'ribbon_action', H + '"kind":"toggleButton","source":"qat","source_id":"p","phase":"commit","pressed":false}');
  Check((O.Actions = 8) and O.Last.HasPressed and not O.Last.Pressed, 'QAT target pressed state');
  R.HandleEvent('r', 'ribbon_action', H + '"kind":"hyperlink","source":"backstage","phase":"commit","href":"just-an-id"}');
  Check((O.Actions = 9) and (O.Last.Href = 'just-an-id'), 'Backstage hyperlink remains data');
  Failed := False;
  try
    R.HandleEvent('r', 'ribbon_action', H + '"kind":"button","source":"qat","phase":"commit"}')
  except
    on ERuneProtocolError do
      Failed := True
  end;
  Check(Failed and (O.Actions = 9), 'QAT command missing placement');
  Failed := False;
  try
    R.HandleEvent('r', 'ribbon_action', H + '"kind":"button","source":"control","phase":"commit"}')
  except
    on ERuneProtocolError do
      Failed := True
  end;
  Check(Failed and (O.Actions = 9), 'unrouted ordinary command invented phase');
  Failed := False;
  try
    R.HandleEvent('r', 'ribbon_action', H + '"kind":"button","source":"backstage","phase":"preview"}')
  except
    on ERuneProtocolError do
      Failed := True
  end;
  Check(Failed and (O.Actions = 9), 'Backstage command wrong phase');
end;

function TinyPng: TBytes;
const
  H = '89504E470D0A1A0A0000000D49484452000000010000000108060000001F15C4890000000D49444154789C63D06F3EFF1F0004E70281A59F24FC0000000049454E44AE426082';
var
  I: Integer;
begin
  Result := nil;
  SetLength(Result, Length(H) div 2);
  for I := 0 to High(Result) do
    Result[I] := Byte(StrToInt('$' + Copy(H, I * 2 + 1, 2)))
end;

procedure Values;
var
  B: TBytes;
  M: TMemoryStream;
  I: TRuneRibbonIcon;
  C: TRuneRibbonColor;
  Failed: Boolean;
  U: UTF8String;
begin
  C := TRuneRibbonColor.RGB($00, $CC, $AF);
  Check((C.Value = $00CCAF) and (C.Hex = '#00CCAF'), 'RGB order and padding');
  Check(Color('#b8c0d0').Color.Hex = '#B8C0D0', 'color normalization');
  Failed := False;
  try
    C := TRuneRibbonColor.FromHex('#00000G')
  except
    on ERuneRibbonError do
      Failed := True
  end;
  Check(Failed, 'non-hex color accepted');
  B := TinyPng;
  I := TRuneRibbonIcon.Png(B);
  B[0] := 0;
  Check(I.PngBytes[0] = $89, 'PNG aliases caller bytes');
  M := TMemoryStream.Create;
  try
    U := 'XX';
    M.WriteBuffer(U[1], 2);
    M.WriteBuffer(I.PngBytes[0], Length(I.PngBytes));
    M.Position := 2;
    I := TRuneRibbonIcon.Png(M);
    Check((I.Kind = rikPng) and (I.PngBytes[0] = $89) and (M.Position = M.Size), 'read PNG from current position');
    M.Size := 0;
    M.Position := 0;
    U := UTF8Encode('<svg xmlns="http://www.w3.org/2000/svg" width="1" height="1"/>');
    M.WriteBuffer(U[1], Length(U));
    M.Position := 0;
    I := TRuneRibbonIcon.Svg(M);
    Check((I.Kind = rikSvg) and (I.SvgText <> '') and (M.Position = M.Size), 'read private SVG stream');
    M.Size := 65537;
    M.Position := 0;
    Failed := False;
    try
      I := TRuneRibbonIcon.Png(M)
    except
      on ERuneRibbonError do
        Failed := True
    end;
    Check(Failed, 'oversize PNG accepted');
  finally
    M.Free
  end;
end;

procedure Actual(R: TRuneRibbon; const XML: string; var Calls: Integer);
var
  F: TFileStream;
  S, A: TRuneRibbonSnapshot;
  C: TRuneRibbonControl;
  U: TRuneRibbonCollectionDelta;
  D: TRuneRibbonModelDelta;
  Failed: Boolean;
  StartCalls, I: Integer;
  P: TBytes;
begin
  F := TFileStream.Create({$IFDEF FPC}UTF8Encode(XML){$ELSE}XML{$ENDIF}, fmOpenRead);
  try
    R.LoadXml(F)
  finally
    F.Free
  end;
  S := R.ReadState;
  StartCalls := Calls;
  Check(S.Qat.Present and S.Qat.Visible and (S.Qat.OnAction = 'Customize') and (S.Qat.Id = 'quick') and (S.Qat.Position = rqpAbove) and (Length(S.Qat.Items) = 2) and
    (S.Qat.PlacementIndex('pinCopy') = 1) and not S.Qat.Items[1].Pinned, 'QAT read');
  Check((Length(S.Commands) = 1) and (S.Commands[0] = 'sharedSave') and S.TryControl('sharedSave', C) and (C.Callbacks.OnAction = 'SaveDocument') and not S.TryControl('quick', C),
    'standalone target and toolbar placement are distinct');
  Check((C.Id = '') and (C.SelectedIndex = -1) and (C.SelectedItemId = ''), 'TryControl miss retained phantom selection');
  Check(S.Backstage.Present and not S.Backstage.Open and (S.Backstage.ActivePage = 'info') and (Length(S.Backstage.Pages) = 2) and (S.Backstage.Pages[1] = 'recent'), 'Backstage read');
  C := S.Control('recent');
  Check(C.Recent and C.HasCollection and (C.RecentWidth = 240) and (C.RecentLabel = 'Recent documents') and (Length(C.Collection.Entries) = 1) and (C.Collection.Entries[0].Tag = 'do-not-open'),
    'inert recent item');
  Check((Length(S.ContextGroups) = 1) and (S.ContextGroups[0] = 'ctx') and (S.ActiveTab = 'home'), 'context group');
  C := S.Control('ctx');
  Check((C.SurfaceKind = rskContextGroup) and not C.Visible and C.Accent.HasValue and (C.Accent.Color.Hex = '#7865AB') and (Length(C.Children) = 1) and (C.Children[0] = 'format'),
    'real context tab parent');
  C := S.Control('ink');
  Check((C.SurfaceKind = rskColorPalette) and C.HasCollection and (C.SelectedItemId = 'red') and (C.Collection.Groups[0].Id = 'basic') and (C.Collection.Entries[1].GroupId = 'basic') and
    (C.Collection.Color.Color.Hex = '#E00000') and (C.Collection.AutomaticColor.Color.Value = 0) and C.Collection.DefaultCommand and (C.Collection.MenuResize = rmrBoth) and (C.Collection.Columns = 2)
    and (C.Collection.OtherTooltip = 'Ask the owner'), 'palette snapshot');
  C := S.Control('look');
  Check((C.Collection.SelectedId = 'facet') and (C.Collection.EntryIndex('flat') = 1) and (C.Collection.Entries[0].LabelText = C.Collection.Entries[1].LabelText) and
    (C.Collection.Entries[1].ResourceRef = '164'), 'stable duplicate labels');
  C := S.Control('undo');
  Check((C.SurfaceKind = rskUndoList) and (Length(C.Collection.Entries) = 3) and (C.Collection.Entries[0].Id = 'newest'), 'owner history');
  R.SelectCollectionEntry('look', 'flat');
  C := R.ReadControl('look');
  Check(C.SelectedItemId = 'flat', 'gallery owner selection');
  R.SetPaletteAutomatic('ink', True);
  C := R.ReadControl('ink');
  Check(C.Collection.Automatic and C.Collection.Color.HasValue and (C.Collection.Color.Color.Value = 0) and (C.SelectedItemId = ''), 'automatic black');
  R.SetNoColor('ink', True);
  C := R.ReadControl('ink');
  Check(C.Collection.NoColor and not C.Collection.Color.HasValue and not C.Collection.Automatic and (C.Collection.NoneLabel = 'No color') and (C.Collection.NoneTooltip = 'Explicit pass-through'),
    'explicit no color');
  R.SetNoColor('ink', False);
  C := R.ReadControl('ink');
  Check(not C.Collection.NoColor and not C.Collection.Color.HasValue, 'clear no color distinct from choosing No Color');
  R.SetPaletteColor('ink', Color('#FFFFFF'));
  R.SetNoColor('ink', False);
  C := R.ReadControl('ink');
  Check((C.Collection.Color.Color.Value = $FFFFFF) and not C.Collection.NoColor, 'false did not preserve real white');
  R.SetPaletteColor('ink', Color('#010203'));
  C := R.ReadControl('ink');
  Check(not C.Collection.Automatic and (C.Collection.Color.Color.Hex = '#010203'), 'custom RGB');
  R.SetPaletteColor('ink', TRuneRibbonOptionalColor.None);
  Check(not R.ReadControl('ink').Collection.Color.HasValue, 'clear color');
  R.SelectCollectionEntry('ink', 'blue');
  Check(R.ReadControl('ink').Collection.Color.Color.Hex = '#0044EE', 'choose by stable ID');
  S := R.ReadState;
  R.SelectCollectionEntry('ink', 'blue');
  Check(R.ReadState.Revision = S.Revision, 'identical selection bumped version');
  U := Default (TRuneRibbonCollectionDelta);
  U.Fields := [rcfGroups, rcfEntries, rcfSelectedId, rcfColumns, rcfInline];
  SetLength(U.Data.Groups, 1);
  U.Data.Groups[0] := TRuneRibbonCollectionGroup.Make('styles2', 'Group');
  SetLength(U.Data.Entries, 2);
  U.Data.Entries[0] := TRuneRibbonCollectionEntry.Make('leftStyle', 'Same');
  U.Data.Entries[1] := TRuneRibbonCollectionEntry.Make('rightStyle', 'Same');
  for I := 0 to 1 do
    U.Data.Entries[I].GroupId := 'styles2';
  U.Data.Entries[0].Enabled := False;
  U.Data.Entries[1].ResourceRef := '164';
  U.Data.Entries[1].Tag := 'local';
  P := TinyPng;
  U.Data.Entries[1].Icon := TRuneRibbonIcon.Png(P);
  U.Data.SelectedId := 'rightStyle';
  U.Data.Columns := 2;
  U.Data.InlineMode := True;
  D := Default (TRuneRibbonModelDelta);
  D.Fields := [rmfControls, rmfQatItems, rmfQatPosition, rmfBackstageOpen, rmfBackstagePage, rmfActiveTab];
  SetLength(D.Controls, 2);
  D.Controls[0].Id := 'look';
  D.Controls[0].Delta.Fields := [rrCollection];
  D.Controls[0].Delta.Collection := U;
  D.Controls[1].Id := 'ctx';
  D.Controls[1].Delta.Fields := [rrVisible, rrAccent];
  D.Controls[1].Delta.Visible := True;
  D.Controls[1].Delta.Accent := Color('#BADC0D');
  D.ActiveTab := 'format';
  D.QatPosition := rqpBelow;
  SetLength(D.QatItems, 2);
  D.QatItems[0] := TRuneRibbonQatItem.Make('pinCopy', 'copy', True);
  D.QatItems[1] := TRuneRibbonQatItem.Make('pinSave', 'sharedSave', False);
  D.BackstagePage := 'recent';
  D.BackstageOpen := True;
  R.ApplyModelAt(D, S.Version);
  A := R.ReadState;
  Check(A.Generation = S.Generation, 'owner patch changed document identity');
  Check(A.Revision = S.Revision + 1, 'batch was not one revision');
  Check(A.Backstage.Open and (A.Backstage.ActivePage = 'recent') and (A.ActiveTab = 'format') and A.Control('ctx').Visible and (A.Control('ctx').Accent.Color.Hex = '#BADC0D') and
    (A.Qat.Position = rqpBelow) and (A.Qat.PlacementIndex('pinCopy') = 0) and not A.Qat.Items[1].Pinned, 'atomic structural change');
  C := A.Control('look');
  Check((C.SelectedItemId = 'rightStyle') and C.Collection.InlineMode and (C.Collection.EntryIndex('leftStyle') = 0) and not C.Collection.Entries[0].Enabled and
    (C.Collection.Entries[1].Icon.Kind = rikPng) and (Length(C.Collection.Entries[1].Icon.PngBytes) = Length(P)) and CompareMem(@C.Collection.Entries[1].Icon.PngBytes[0], @P[0], Length(P)),
    'atomic owned collection/asset');
  Failed := False;
  try
    R.ApplyModelAt(D, S.Version)
  except
    on E: ERuneRibbonStaleError do
      Failed := E.Status = RUNE_STALE
  end;
  Check(Failed, 'stale patch not typed');
  D.Controls[0].Delta.Collection.Data.Entries[1].GroupId := 'missingGroup';
  D.BackstageOpen := False;
  Failed := False;
  try
    R.ApplyModelAt(D, A.Version)
  except
    on ERuneRibbonError do
      Failed := True
  end;
  S := R.ReadState;
  Check(Failed and (S.Revision = A.Revision) and S.Backstage.Open and (S.Control('look').Collection.Entries[1].GroupId = 'styles2'), 'partial invalid mixed patch');
  Failed := False;
  try
    R.SelectCollectionEntry('look', 'leftStyle')
  except
    on ERuneRibbonError do
      Failed := True
  end;
  Check(Failed, 'disabled owner choice accepted');
  Failed := False;
  U.Fields := [rcfColor, rcfAutomatic];
  try
    R.UpdateCollection('ink', U)
  except
    on ERuneRibbonError do
      Failed := True
  end;
  Check(Failed, 'ambiguous palette discriminators');
  R.MoveQuickAccess('pinSave', 0);
  R.SetQuickAccessPinned('pinSave', True);
  Check((R.ReadState.Qat.PlacementIndex('pinSave') = 0) and R.ReadState.Qat.Items[0].Pinned, 'QAT by placement ID');
  Failed := False;
  try
    R.MoveQuickAccess('pinSave', 2)
  except
    on ERuneRibbonError do
      Failed := True
  end;
  Check(Failed, 'bad QAT index');
  R.NavigateBackstage('info', True);
  R.SetBackstageOpen(False);
  Check(not R.ReadState.Backstage.Open and (R.ReadState.Backstage.ActivePage = 'info'), 'explicit Backstage state');
  R.SetContextVisible('ctx', False);
  S := R.ReadState;
  Check((S.ActiveTab = 'home') and not S.Control('ctx').Visible, 'fallback on hidden context');
  Failed := False;
  try
    R.SetContextVisible('ctx', True, 'home')
  except
    on ERuneRibbonError do
      Failed := True
  end;
  Check(Failed and not R.ReadControl('ctx').Visible, 'unrelated tab accepted by group convenience method');
  R.SetContextVisible('ctx', True, 'format');
  R.SetContextAccent('ctx', Color('#AABBCC'));
  Check((R.ReadState.ActiveTab = 'format') and (R.ReadControl('ctx').Accent.Color.Hex = '#AABBCC'), 'context owner activation');
  D := Default (TRuneRibbonModelDelta);
  D.Fields := [rmfQatVisible];
  D.QatVisible := False;
  R.ApplyModel(D);
  Check(not R.ReadState.Qat.Visible, 'QAT hidden');
  R.SetPngIcon('copy', P);
  Check(R.ReadControl('copy').Icon.Kind = rikPng, 'command PNG');
  S := R.ReadState;
  P[0] := 0;
  Failed := False;
  try
    R.SetPngIcon('copy', P)
  except
    on ERuneRibbonError do
      Failed := True
  end;
  Check(Failed and (R.ReadState.Revision = S.Revision) and (R.ReadControl('copy').Icon.PngBytes[0] = $89), 'invalid PNG partial update');
  U := Default (TRuneRibbonCollectionDelta);
  U.Fields := [rcfEntries];
  SetLength(U.Data.Entries, 1);
  U.Data.Entries[0] := TRuneRibbonCollectionEntry.Make('lastAction', 'Owner kept this');
  R.UpdateCollection('undo', U);
  Check((Length(R.ReadControl('undo').Collection.Entries) = 1) and (R.ReadControl('undo').Collection.Entries[0].Id = 'lastAction'), 'owner replaces history');
  Check(Calls = StartCalls, 'programmatic update echoed as user input');
  S := R.ReadState;
  R.LoadXml('<customUI><ribbon><tabs><tab id="t"><group id="g"><button id="b"/></group></tab></tabs></ribbon></customUI>');
  A := R.ReadState;
  Check(not A.Qat.Present and not A.Backstage.Present and (Length(A.ContextGroups) = 0) and not A.Control('b').HasCollection, 'legacy absent surfaces');
  Failed := False;
  try
    R.ApplyModelAt(D, S.Version)
  except
    on E: ERuneRibbonStaleError do
      Failed := E.Status = RUNE_STALE
  end;
  Check(Failed and (R.ReadState.Generation = A.Generation), 'stale generation survived reload');
end;

procedure RepeatedRasterIcons(R: TRuneRibbon; var Calls: Integer);
const
  N = 260;
  Vector = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><rect width="24" height="24" fill="#112233"/></svg>';
var
  Xml, Id: string;
  D: TRuneRibbonModelDelta;
  S, After: TRuneRibbonSnapshot;
  C: TRuneRibbonControl;
  Pixel, Bad: TBytes;
  PngIcon, SvgIcon: TRuneRibbonIcon;
  I, Start: Integer;
  Failed: Boolean;
begin
  Xml := '<customUI><ribbon><tabs><tab id="t"><group id="g">';
  for I := 0 to N - 1 do
    Xml := Xml + '<button id="b' + IntToStr(I) + '"/>';
  R.LoadXml(Xml + '</group></tab></tabs></ribbon></customUI>');
  S := R.ReadState;
  Start := Calls;
  Pixel := TinyPng;
  PngIcon := TRuneRibbonIcon.Png(Pixel);
  SvgIcon := TRuneRibbonIcon.Svg(Vector);
  D := Default (TRuneRibbonModelDelta);
  D.Fields := [rmfControls];
  SetLength(D.Controls, N);
  // A single typed transaction sets 260 references to only two immutable sources.
  for I := 0 to High(D.Controls) do
  begin
    D.Controls[I].Id := 'b' + IntToStr(I);
    D.Controls[I].Delta.Fields := [rrIcon];
    if Odd(I) then
      D.Controls[I].Delta.Icon := SvgIcon
    else
      D.Controls[I].Delta.Icon := PngIcon;
  end;
  R.ApplyModelAt(D, S.Version);
  After := R.ReadState;
  Check((After.Revision = S.Revision + 1) and (After.Generation = S.Generation) and (Calls = Start), 'repeated icon batch is one atomic owner revision');
  for I := 0 to N - 1 do
  begin
    Id := 'b' + IntToStr(I);
    C := After.Control(Id);
    if Odd(I) then
      Check((C.Icon.Kind = rikSvg) and (C.Icon.SvgText = Vector), 'repeated SVG readback: ' + Id)
    else
      Check((C.Icon.Kind = rikPng) and (Length(C.Icon.PngBytes) = Length(Pixel)) and (C.Icon.PngBytes[0] = $89), 'repeated PNG readback: ' + Id);
  end;
  S := After;
  R.ApplyModelAt(D, S.Version);
  Check(R.ReadState.Revision = S.Revision, 'equal icon batch must retain revision');
  // A corrupt replacement with the same PNG dimensions must not use a
  // previously cached raster. Earlier, valid label changes must roll back.
  SetLength(Bad, Length(Pixel));
  Move(Pixel[0], Bad[0], Length(Pixel));
  Bad[32] := Bad[32] xor $FF;
  SetLength(D.Controls, 2);
  D.Controls[0].Id := 'b1';
  D.Controls[0].Delta := Default (TRuneRibbonDelta);
  D.Controls[0].Delta.Fields := [rrLabel];
  D.Controls[0].Delta.LabelText := 'must not commit';
  D.Controls[1].Id := 'b0';
  D.Controls[1].Delta := Default (TRuneRibbonDelta);
  D.Controls[1].Delta.Fields := [rrIcon];
  D.Controls[1].Delta.Icon := TRuneRibbonIcon.Png(Bad);
  Failed := False;
  try
    R.ApplyModelAt(D, S.Version)
  except
    on ERuneRibbonError do
      Failed := True;
  end;
  After := R.ReadState;
  C := After.Control('b0');
  Check(Failed and (After.Revision = S.Revision) and (After.Control('b1').LabelText = S.Control('b1').LabelText) and
    (C.Icon.Kind = rikPng) and (C.Icon.PngBytes[32] = Pixel[32]) and (Calls = Start), 'malformed repeated PNG cannot bypass validation or partially commit');
end;

procedure BlankGroupCaptions(R: TRuneRibbon; var Calls: Integer);
var
  S, After: TRuneRibbonSnapshot;
  D: TRuneRibbonDelta;
  Start: Integer;
begin
  R.LoadXml('<customUI><ribbon><tabs><tab id="t"><group id="blank" label=""><button id="a"/></group>' +
    '<group id="missing"><button id="b"/></group></tab><contextGroup id="context" visible="true" label=""><tab id="u"><group id="ug"><button id="c"/></group></tab></contextGroup></tabs>' +
    '<backstage id="file"><page id="p"><group id="pg" label=""><button id="d"/></group></page></backstage></ribbon></customUI>');
  S := R.ReadState;
  Start := Calls;
  Check((S.Control('blank').LabelText = '') and (S.Control('missing').LabelText = 'missing') and
    (S.Control('context').LabelText = '') and (S.Control('pg').LabelText = ''), 'explicit blank group captions differ from missing label');
  D := Default (TRuneRibbonDelta);
  D.Fields := [rrLabel];
  D.LabelText := 'Owner caption';
  R.UpdateAt('blank', D, S.Version);
  After := R.ReadState;
  Check((After.Control('blank').LabelText = 'Owner caption') and (After.Revision = S.Revision + 1) and
    (After.Generation = S.Generation), 'owner can set a caption without changing group identity');
  D.LabelText := '';
  R.UpdateAt('blank', D, After.Version);
  After := R.ReadState;
  Check((After.Control('blank').LabelText = '') and (After.Control('a').Id = 'a') and
    (After.Revision = S.Revision + 2) and (After.Generation = S.Generation), 'owner can remove caption without losing command');
  R.UpdateAt('blank', D, After.Version);
  Check((R.ReadState.Revision = After.Revision) and (Calls = Start), 'blank-caption no-op does not commit or echo');
end;

procedure Main;
var
  H: PRuneHost;
  R: TRuneRibbon;
  O: TEvents;
  Calls: Integer;
  Arg: string;
{$IF DEFINED(FPC) AND DEFINED(LINUX) AND DEFINED(CPUX86_64)}Saved: TRuneFpcFloatEnvironment; {$ENDIF}
begin
{$IF DEFINED(FPC) AND DEFINED(LINUX) AND DEFINED(CPUX86_64)}Saved := EnterRuneFpcFloatEnvironment;
  try {$ENDIF}
    Values;
    Calls := 0;
    H := rune_host_create(@HostEvent, @Calls);
    Check(H <> nil, 'null native host');
    try
      TRuneRibbon.PrepareStandalone(H, 'r');
      R := TRuneRibbon.Create(H, 'r');
      try
        O := TEvents.Create;
        try
          Routes(R, O)
        finally
          O.Free
        end;
        if ParamCount = 0 then
          Arg := 'tests/acceptance/RibbonSurfaceConsumer.xml'
        else
        begin
          Check(ParamCount = 1, 'usage: RuneRibbonSurfaceTests [fixture.xml|--routes-only|--repeated-only|--blank-groups-only]');
          Arg := string(ParamStr(1))
        end;
        if Arg = '--repeated-only' then
          RepeatedRasterIcons(R, Calls)
        else if Arg = '--blank-groups-only' then
          BlankGroupCaptions(R, Calls)
        else if Arg <> '--routes-only' then
        begin
          Actual(R, Arg, Calls);
          RepeatedRasterIcons(R, Calls);
          BlankGroupCaptions(R, Calls)
        end;
      finally
        R.Free
      end
    finally
      rune_host_destroy(H)
    end;
{$IF DEFINED(FPC) AND DEFINED(LINUX) AND DEFINED(CPUX86_64)} finally
    LeaveRuneFpcFloatEnvironment(Saved)
  end; {$ENDIF}
end;

begin
  try
    Main;
    Writeln('PASS: typed Ribbon command surfaces')
  except
    on E: Exception do
    begin
      Writeln(E.ClassName, ': ', E.Message);
      ExitCode := 1
    end
  end

end.
