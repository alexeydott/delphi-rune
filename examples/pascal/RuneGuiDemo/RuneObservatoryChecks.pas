// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneObservatoryChecks;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses RuneBridge, RuneRibbon, RuneObservatory;

/// <summary>Check the actual installed Atlas rich FMX nodes, model and local clip without
/// opening a window, playing media or pretending an owner write is a user event.</summary>
procedure VerifyObservatory(Host: PRuneHost; Ribbon: TRuneRibbon; Page: TObservatoryFrame);

implementation

uses System.SysUtils, RuneRichControls, RuneErrors;

procedure VerifyObservatory(Host: PRuneHost; Ribbon: TRuneRibbon; Page: TObservatoryFrame);
const
  Ids: array [TRuneRichKind] of string = ('obsChart', 'obsCode', 'obsMarkdown', 'obsMedia', 'obsGraph');
  Draft = 'Entry: ' + #$D83D#$DD2D;
var
  W: TRuneRichState;
  K: TRuneRichKind;
  G, Pulses: UInt64;
  OldText: string;
  A, B: TBytes;
  X: Double;
  I: Integer;
  procedure Require(Ok: Boolean; const Detail: string);
  begin
    if not Ok then
      raise ERuneProtocolError.Create('Observatory selftest: ' + Detail);
  end;
  function SensorIndex(const S: TRuneRichSpec): Integer;
  var
    N: Integer;
  begin
    for N := 0 to High(S.Nodes) do
      if S.Nodes[N].Key = 'sensor' then
        Exit(N);
    raise ERuneProtocolError.Create('Observatory selftest: missing sensor node');
  end;
  function HasEdge(const S: TRuneRichSpec; const Key, FromKey, ToKey: string): Boolean;
  var
    N: Integer;
  begin
    for N := 0 to High(S.Edges) do
      if S.Edges[N].Key = Key then
        Exit((S.Edges[N].FromNode = FromKey) and (S.Edges[N].ToNode = ToKey));
    Result := False;
  end;
  function At(const Name: string): TRuneRichSpec;
  begin
    Result := TRuneRichControl.ReadState(Host, Name).Widget
  end;

begin
  Pulses := Page.Gestures;
  G := 0;
  for K := Low(K) to High(K) do
  begin
    W := TRuneRichControl.ReadState(Host, Ids[K]);
    Require((W.Id = Ids[K]) and (W.Widget.Kind = K) and (W.Version.Revision <> 0), 'wrong rich projection for ' + Ids[K]);
    if G = 0 then
      G := W.Version.Generation;
    Require((G <> 0) and (G = W.Version.Generation), 'different frame generations');
  end;
  W := TRuneRichControl.ReadState(Host, 'obsChart');
  Require((W.Widget.SelectedKey = 'dawn') and (Length(W.Widget.Categories) = 3) and (Length(W.Widget.Series) = 1) and (Length(W.Widget.Series[0].Values) = 3) and (W.Widget.Series[0].Values[1] = 76)
    and (W.Widget.Categories[1].Key = 'noon'), 'chart sample');
  Require(Pos('app:atlas/station/north', At('obsMarkdown').Source) > 0, 'owner-only station link');
  W := TRuneRichControl.ReadState(Host, 'obsMedia');
  // The decoder may be unavailable on a machine without an OS codec. The physical playback
  // gate is separate: this tests real bytes in native state, not just a plausible duration.
  A := Page.Clip.Bytes;
  B := W.Widget.MediaSource.Bytes;
  Require((Length(A) > 0) and (Length(A) = Length(B)), 'sample missing or not installed in the native widget');
  Require(CompareMem(@A[0], @B[0], Length(A)), 'sample does not match the owner bytes');
  Require((W.Widget.Transport = rmtStopped) and (W.Widget.PositionMs = 0), 'media requested playback at startup');
  W := TRuneRichControl.ReadState(Host, 'obsGraph');
  Require((Length(W.Widget.Nodes) = 3) and (Length(W.Widget.Edges) = 2) and HasEdge(W.Widget, 'sensor-filter', 'sensor', 'filter') and HasEdge(W.Widget, 'filter-journal', 'filter', 'journal'),
    'graph nodes and connections');
  Require(not At('obsCode').ReadOnly and not Ribbon.ReadControl('obsCommit').Enabled, 'initial editor commands');
  OldText := Page.AcceptedCode;
  W := TRuneRichControl.ReadState(Host, 'obsCode');
  W.Widget.Text := Draft;
  W.Widget.Selection := TRuneCodeSelection.Make(Length(Draft), Length(Draft));
  TRuneRichControl.ApplyAt(Host, W, [rrfText, rrfSelection]);
  Page.Command('obsReadOnly');
  Require(At('obsCode').ReadOnly and Ribbon.ReadControl('obsReadOnly').Pressed, 'read-only state');
  Page.Command('obsCommit');
  Require(Page.AcceptedCode = OldText, 'protected text was accepted');
  Page.Command('obsReadOnly');
  Page.Command('obsCommit');
  Require(Page.AcceptedCode = Draft, 'quiet owner commit did not read the true editor');
  Require(Pos('8 characters.', At('obsMarkdown').Source) > 0, 'Unicode count for the accepted note');
  W := TRuneRichControl.ReadState(Host, 'obsGraph');
  I := SensorIndex(W.Widget);
  X := W.Widget.Nodes[I].X;
  W.Widget.Nodes[I].X := X + 35;
  TRuneRichControl.ApplyAt(Host, W, [rrfNodes]);
  W := TRuneRichControl.ReadState(Host, 'obsGraph');
  Require(W.Widget.Nodes[SensorIndex(W.Widget)].X = X + 35, 'graph move');
  Page.Command('obsReset');
  W := TRuneRichControl.ReadState(Host, 'obsGraph');
  Require((Page.AcceptedCode = OldText) and not At('obsCode').ReadOnly and (W.Widget.Nodes[SensorIndex(W.Widget)].X = X) and not Ribbon.ReadControl('obsCommit').Enabled, 'reset');
  Require((At('obsMedia').Transport = rmtStopped) and (At('obsMedia').PositionMs = 0), 'reset started media');
  Require(Page.Gestures = Pulses, 'owner changes emitted a user gesture');
end;

end.
