// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneProjectionSync;

{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}
{$B-}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses RuneProjection, RuneProjectionFamilies, RuneHostController, RuneButtonFaces;

type
  /// <summary>Witness of an already committed native input value delivered through the live generation's accepted route.</summary>
  /// <remarks>Do not substitute an arbitrary synthetic callback payload or a proposed but uncommitted edit.
  /// Callers must verify source identity and event provenance before recording a witness, and discard it at generation retirement.
  /// A witness allows a source-accepted genuine value to avoid needlessly cancelling a slider gesture or field draft.</remarks>
  TRuneProjectionFamilyWitness = record
    /// <summary>True when Value represents the current authorized event's native commit.</summary>
    Valid: Boolean;
    /// <summary>Typed committed input state, including the corresponding unchanged option identities.</summary>
    Value: TRuneProjectionFamilyState;
  end;
  /// <summary>Sparse witnesses corresponding exactly to the family snapshot order.</summary>
  TRuneProjectionFamilyWitnesses = array of TRuneProjectionFamilyWitness;

/// <summary>Silently synchronize a prevalidated snapshot of source values with the current projected Rune tree.</summary>
/// <remarks>Read every required actual edit value before making any changes. Skip equal edit text to preserve
/// revision, selection and undo state. Explicit refresh reconciles every supported scalar; automatic refresh
/// reconciles originating change events and source deltas since the last successful write. An unrelated raw
/// Rune-side override remains until the corresponding source changes or an explicit refresh is requested.
/// Checkbox and other scalar setters are idempotent at the native boundary.
/// Authored button face/caption deltas are one atomic bounded batch (2 MiB and 4096 assignments maximum).
/// The batch uses the exact current owner generation. A failed batch leaves the face/caption cache unchanged.
/// Family and scalar preflight precedes the first write. A later independent transport failure does not roll back
/// already committed face/scalar writes or replay source behavior; only their actual successful cache entries advance.
/// Visibility assignments are submitted together, atomically, after successful scalar writes; an unsuccessful
/// batch does not advance their cache. Other sequential scalar patches are not a transactional rollback.
/// Caller must own the source projection, verify its generation and original live objects, and serialize calls.</remarks>
procedure SyncRuneProjectionValues(Controller: TRuneHostController; var Last: TRuneProjectionValues; const Desired: TRuneProjectionValues; var Dirty: TRuneProjectionDirty; ExplicitRefresh: Boolean); overload;
/// <summary>Synchronize a prevalidated tree with additional typed family leaves and sparse native input commit witnesses.</summary>
/// <remarks>Validate every family identity, shape, proposed PNG and aggregate raster budget before making any native mutation.
/// The projection owns these fields; other raw writers must not compete with the source. Explicit refresh is authoritative
/// and may cancel a native input draft. An automatic accepted source readback equal to a genuine current native witness
/// does not echo a redundant input patch. Dynamic combo option updates always replace choices and selection atomically.
/// Clear or shrink known owner images before growing others. Each successful operation advances just its own cache;
/// sequential native mutations are not a multi-widget rollback. An invalid later call leaves the failed cache unchanged.
/// Caller verifies the original source lifetime, layout and live owning generation; no user callback is invoked here.</remarks>
procedure SyncRuneProjectionValues(Controller: TRuneHostController; var Last: TRuneProjectionValues; const Desired: TRuneProjectionValues;
  var Dirty: TRuneProjectionDirty; var LastFamilies: TRuneProjectionFamilyValues; const DesiredFamilies: TRuneProjectionFamilyValues;
  var Witnesses: TRuneProjectionFamilyWitnesses; ExplicitRefresh: Boolean; ExpectedGeneration: UInt64 = 0); overload;

/// <summary>Restore the last synchronized native value after a claimed family input was rejected before source application.</summary>
/// <remarks>Automatic mode only; use for pre-application rejection or best-effort recovery of a true veto whose live reconciliation failed. This does not read
/// any source object, nor make a retired source valid. It verifies the exact owning generation, projected ID and typed
/// cached shape; a valid differing input can be quietly reverted even when its source has retired. Combo choices and
/// selection are restored together. Malformed, passive, readonly and equal inputs are not replayed as writes.
/// A failed reconciliation disables only a provably still-owned target and preserves the error; never mutate a replacement
/// generation. The caller marks the projection invalid on failure.</remarks>
procedure ReconcileRejectedRuneProjectionFamily(Controller: TRuneHostController; ExpectedGeneration: UInt64;
  Document: TRuneProjectionDocument; const LastFamilies: TRuneProjectionFamilyValues; var Dirty: TRuneProjectionDirty;
  var Witnesses: TRuneProjectionFamilyWitnesses; const Event: TRuneHostEvent);

implementation

uses {$IFDEF FPC}SysUtils, fpjson, {$ELSE}System.SysUtils, System.JSON, {$ENDIF}
  RuneErrors, RuneWireUtf8, RuneBridge;

procedure ReconcileRejectedRuneProjectionFamily(Controller: TRuneHostController; ExpectedGeneration: UInt64;
  Document: TRuneProjectionDocument; const LastFamilies: TRuneProjectionFamilyValues; var Dirty: TRuneProjectionDirty;
  var Witnesses: TRuneProjectionFamilyWitnesses; const Event: TRuneHostEvent);
var Node, Slot: Integer;
  S, Proposed: TRuneProjectionFamilyState;
  Decoded: TRuneProjectionFamilyEvent;
{$IFDEF FPC}
  function PrefixRejectedMessage(const Original: AnsiString): AnsiString;
  const Prefix: AnsiString = 'Rejected family input; cached projection reconciliation failed: ';
  begin
    // Typed ANSI Concat preserves the original Exception.Message UTF-8 bytes in DelphiUnicode mode.
    Result := Concat(Prefix, Original)
  end;
{$ENDIF}
  procedure DisableOwned;
  begin
    if (Controller.Generation = ExpectedGeneration) and Controller.HasTree and
      (Document.FindWireId(Event.ControlId) = Node) then
      try
        Controller.SetEnabled(Event.ControlId, False)
      except
        on Exception do ; // Best-effort on this old owned node; preserve the reconciliation error.
      end
  end;
begin
  if (Controller = nil) or (Document = nil) or (Event.Kind <> 'change') or
    not Controller.HasTree or (Controller.Generation <> ExpectedGeneration) then Exit;
  Node := Document.FindWireId(Event.ControlId);
  Slot := Document.FamilyIndex(Node);
  if Slot < 0 then Exit;
  try
    if (Slot >= Length(LastFamilies)) or (Slot >= Length(Witnesses)) or (Node >= Length(Dirty)) or
      (LastFamilies[Slot].NodeIndex <> Node) or (LastFamilies[Slot].Id <> Event.ControlId) then
      raise ERuneSerializationError.Create('No matching synchronized family identity');
    S := LastFamilies[Slot].State;
    if not Document.FamilyValue(Node).SameShape(S) then
      raise ERuneSerializationError.Create('No matching synchronized family shape');
    Decoded := S.DecodeChange(Event.Kind, Event.Payload, Proposed);
    if Decoded = pfeRejected then Exit;
    if Decoded = pfeChanged then
    begin
      if Controller.Generation <> ExpectedGeneration then Exit;
      Controller.PatchInputJson(Event.ControlId, S.ToInputOwnerJson(S.Kind = pfCombo))
    end;
    Dirty[Node] := False;
    Witnesses[Slot] := Default(TRuneProjectionFamilyWitness)
  except
    on E: ERuneError do
    begin
      DisableOwned;
{$IFDEF FPC}
      E.Message := PrefixRejectedMessage(E.Message);
{$ELSE}
      E.Message := 'Rejected family input; cached projection reconciliation failed: ' + E.Message;
{$ENDIF}
      raise
    end
  end
end;

function EditText(Controller: TRuneHostController; const Id: UnicodeString): UnicodeString;
{$IFDEF FPC}var
  J, V: TJSONData; {$ELSE}var
  J, V: TJSONValue; {$ENDIF}
begin
{$IFDEF FPC}
  J := GetJSON(WireJsonUtf8(Controller.ReadEditJson(Id)), False);
{$ELSE}
  J := TJSONObject.ParseJSONValue(Controller.ReadEditJson(Id), True);
{$ENDIF}
  try
    if not(J is TJSONObject) then
      raise ERuneProtocolError.Create('Invalid projected edit snapshot');
{$IFDEF FPC}
    V := TJSONObject(J).Find('text');
    if (V = nil) or (V.JSONType <> jtString) then
      raise ERuneProtocolError.Create('Missing projected edit text');
    Result := WireJsonString(UTF8String(V.AsString));
{$ELSE}
    V := TJSONObject(J).GetValue('text');
    if (V = nil) or (V.ClassType <> TJSONString) then
      raise ERuneProtocolError.Create('Missing projected edit text');
    Result := V.Value;
{$ENDIF}
    WireEncode(Result);
  finally
    J.Free
  end;
end;

procedure SyncRuneProjectionValues(Controller: TRuneHostController; var Last: TRuneProjectionValues; const Desired: TRuneProjectionValues; var Dirty: TRuneProjectionDirty; ExplicitRefresh: Boolean);
var LastFamilies, DesiredFamilies: TRuneProjectionFamilyValues;
  Witnesses: TRuneProjectionFamilyWitnesses;
begin
  LastFamilies := nil;
  DesiredFamilies := nil;
  Witnesses := nil;
  SyncRuneProjectionValues(Controller, Last, Desired, Dirty, LastFamilies, DesiredFamilies, Witnesses, ExplicitRefresh)
end;

procedure SyncRuneProjectionValues(Controller: TRuneHostController; var Last: TRuneProjectionValues; const Desired: TRuneProjectionValues;
  var Dirty: TRuneProjectionDirty; var LastFamilies: TRuneProjectionFamilyValues; const DesiredFamilies: TRuneProjectionFamilyValues;
  var Witnesses: TRuneProjectionFamilyWitnesses; ExplicitRefresh: Boolean; ExpectedGeneration: UInt64);
type
  TFamilyPlan = record
    Change: TRuneProjectionFamilyChange;
    Patch: UnicodeString;
    Png: TBytes;
    ImageDelta: Int64;
  end;
var
  I, N, FaceCount: Integer;
  Plan: array of TFamilyPlan;
  NeedEdit, FaceOwned, NeedFace: array of Boolean;
  FacePatches: TRuneButtonFacePatches;
  FaceIndices: array of Integer;
  Generation: UInt64;
  Visibility: TRuneNodeVisibilities;
  procedure PreflightScalar(Index: Integer);
  var F: TRuneButtonFace;
  begin
    if (Length(Desired[Index].Id) > RuneProjectionMaxId) or
      (Length(WireEncode(Desired[Index].Id)) > RuneProjectionMaxId) then
      raise ERuneSerializationError.Create('Projected scalar identity exceeds its wire limit');
    if (Desired[Index].Kind in [rpkLabel, rpkButton, rpkCheckBox, rpkEdit]) and
      (ExplicitRefresh or Dirty[Index] or (Last[Index].Text <> Desired[Index].Text)) and
      ((Length(Desired[Index].Text) > RuneProjectionMaxBytes) or
       (Length(WireEncode(Desired[Index].Text)) > RuneProjectionMaxBytes)) then
      raise ERuneSerializationError.Create('Projected scalar text exceeds its wire limit');
    if Desired[Index].Kind <> rpkButton then
    begin
      if Last[Index].ButtonFace.Present or Desired[Index].ButtonFace.Present then
        raise ERuneSerializationError.Create('Artwork belongs only to a projected ordinary button');
      Exit
    end;
    FaceOwned[Index] := Last[Index].ButtonFace.Present or Desired[Index].ButtonFace.Present;
    if not FaceOwned[Index] then Exit;
    F := Desired[Index].ButtonFace.Face;
    F.ValidateCaption(Desired[Index].Text);
    NeedFace[Index] := ExplicitRefresh or (Last[Index].Text <> Desired[Index].Text) or
      not Last[Index].ButtonFace.SameAs(Desired[Index].ButtonFace);
    if NeedFace[Index] then
    begin
      Inc(FaceCount);
      if FaceCount > 4096 then
        raise ERuneSerializationError.Create('Projected button face cohort exceeds one atomic batch')
    end
  end;
  procedure PrepareFaces;
  var J, K: Integer;
  begin
    SetLength(FacePatches, FaceCount);
    SetLength(FaceIndices, FaceCount);
    K := 0;
    for J := 0 to High(Desired) do
      if NeedFace[J] then
      begin
        FaceIndices[K] := J;
        FacePatches[K] := TRuneButtonFacePatch.SetFaceAndText(Desired[J].Id,
          Desired[J].ButtonFace.Face, Desired[J].Text);
        Inc(K)
      end;
    // Build and bound the entire typed cohort before any native mutation.
    // The controller also validates its exact owner generation and wire.
    if FaceCount <> 0 then RuneButtonFacesPatchJson(FacePatches)
  end;
  procedure ApplyFaces;
  var K, J: Integer;
  begin
    if FaceCount = 0 then Exit;
    Controller.PatchButtonFacesAt(Generation, FacePatches);
    // No fallible allocation or source read after success; update only the
    // committed face/caption cohort, leaving enabled/visibility/family cache
    // to their own successful writes below.
    for K := 0 to High(FaceIndices) do
    begin
      J := FaceIndices[K];
      Last[J].ButtonFace := Desired[J].ButtonFace;
      Last[J].Text := Desired[J].Text
    end
  end;
  procedure PreflightFamilies;
  var J, K: Integer;
    Area: UInt64;
    Change: TRuneProjectionFamilyChange;
    S: TRuneProjectionFamilyState;
  begin
    if (Length(LastFamilies) <> Length(DesiredFamilies)) or (Length(Witnesses) <> Length(DesiredFamilies)) then
      raise ERuneSerializationError.Create('No matching projected family snapshots');
    SetLength(Plan, Length(DesiredFamilies));
    K := 0;
    Area := 0;
    for J := 0 to High(Desired) do
      if Desired[J].Kind = rpkFamily then
      begin
        if (K >= Length(DesiredFamilies)) or (LastFamilies[K].NodeIndex <> J) or
          (DesiredFamilies[K].NodeIndex <> J) or (LastFamilies[K].Id <> Desired[J].Id) or
          (DesiredFamilies[K].Id <> Desired[J].Id) then
          raise ERuneSerializationError.Create('Projected family identity changed');
        S := DesiredFamilies[K].State;
        Change := S.DifferenceFrom(LastFamilies[K].State);
        if Change = pfcReproject then
          raise ERuneSerializationError.Create('Projected family shape changed; reload the blueprint');
        if S.ImagePixels > UInt64(RuneProjectionMaxImagePixels) - Area then
          raise ERuneSerializationError.Create('Projected family image area exceeds the native budget');
        Inc(Area, S.ImagePixels);
        if ExplicitRefresh then
          case S.Kind of
            pfProgress: Change := pfcSetProgress;
            pfImage: Change := pfcSetImage;
            pfCombo: Change := pfcPatchComboOptions;
          else
            Change := pfcPatchInput
          end
        else if (S.Kind in [pfSlider..pfRadio]) and Dirty[J] then
        begin
          // A value witness is not evidence of a changed collection. Always publish owner options
          // whose source snapshot changed; otherwise a genuine unchanged native value needs no echo.
          if (Change <> pfcPatchComboOptions) and Witnesses[K].Valid and S.SameValue(Witnesses[K].Value) then
            Change := pfcNone
          else if Change = pfcNone then
            Change := pfcPatchInput
        end;
        Plan[K].Change := Change;
        case Change of
          pfcSetImage:
            begin
              Plan[K].ImageDelta := Int64(S.ImagePixels) - Int64(LastFamilies[K].State.ImagePixels);
              Plan[K].Png := S.ImagePng;
              if Length(Plan[K].Png) <> 0 then
                CheckRune('validate projected image PNG', rune_bridge_validate_png(@Plan[K].Png[0], Length(Plan[K].Png)))
            end;
          pfcPatchInput, pfcPatchComboOptions:
            Plan[K].Patch := S.ToInputOwnerJson(Change = pfcPatchComboOptions)
        end;
        Inc(K)
      end;
    if K <> Length(DesiredFamilies) then
      raise ERuneSerializationError.Create('Projected family node order changed')
  end;
  procedure ApplyFamily(K: Integer);
  var S: TRuneProjectionFamilyState;
  begin
    S := DesiredFamilies[K].State;
    case Plan[K].Change of
      pfcSetProgress: Controller.SetValue(DesiredFamilies[K].Id, S.ProgressValue);
      pfcSetImage: Controller.SetImagePng(DesiredFamilies[K].Id, Plan[K].Png);
      pfcPatchInput, pfcPatchComboOptions: Controller.PatchInputJson(DesiredFamilies[K].Id, Plan[K].Patch)
    end;
    LastFamilies[K].State := S;
    Dirty[DesiredFamilies[K].NodeIndex] := False;
    Witnesses[K] := Default(TRuneProjectionFamilyWitness)
  end;
begin
  if (Controller = nil) or not Controller.HasTree or ((Length(Last) <> Length(Desired)) or (Length(Dirty) <> Length(Desired))) then
    raise ERuneSerializationError.Create('No matching projection value snapshot');
  Generation := ExpectedGeneration;
  if Generation = 0 then Generation := Controller.Generation;
  if Generation <> Controller.Generation then
    raise ERuneSerializationError.Create('Projection generation retired before refresh');
  SetLength(NeedEdit, Length(Desired));
  SetLength(FaceOwned, Length(Desired));
  SetLength(NeedFace, Length(Desired));
  FaceCount := 0;
  N := 0;
  SetLength(Visibility, Length(Desired));
  for I := 0 to High(Desired) do
  begin
    if (Last[I].Id <> Desired[I].Id) or (Last[I].Kind <> Desired[I].Kind) then
      raise ERuneSerializationError.Create('Projected value snapshot identity changed');
    PreflightScalar(I);
    if (Desired[I].Kind = rpkEdit) and (ExplicitRefresh or Dirty[I] or (Last[I].Text <> Desired[I].Text)) then
      NeedEdit[I] := EditText(Controller, Desired[I].Id) <> Desired[I].Text;
    if (I <> 0) and (ExplicitRefresh or (Last[I].Visible <> Desired[I].Visible)) then
    begin
      Visibility[N].Id := Desired[I].Id;
      Visibility[N].Visible := Desired[I].Visible;
      Inc(N)
    end
  end;
  SetLength(Visibility, N);
  PreflightFamilies;
  PrepareFaces;
  if Generation <> Controller.Generation then
    raise ERuneSerializationError.Create('Projection generation changed during refresh');
  // Face validation/retained quota is native and transactional. Run it before
  // independent family/scalar writes. If a later transport operation fails,
  // the successful cohort cache stays accurate and the calling projection
  // marks its view invalid; do not pretend rollback or repeat source action.
  ApplyFaces;
  // Family images can exchange bounded raster space in one valid desired snapshot. Decrease first.
  for I := 0 to High(Plan) do
    if (Plan[I].Change = pfcSetImage) and (Plan[I].ImageDelta <= 0) then
      ApplyFamily(I);
  for I := 0 to High(Plan) do
    if Plan[I].Change <> pfcSetImage then
      ApplyFamily(I);
  for I := 0 to High(Plan) do
    if (Plan[I].Change = pfcSetImage) and (Plan[I].ImageDelta > 0) then
      ApplyFamily(I);
  for I := 0 to High(Desired) do
  begin
    if (Desired[I].Kind = rpkEdit) then
    begin
      // Native push_text clamps the existing caret by scalar count, retains undo history and
      // increments the edit revision only for this truly different replacement.
      if NeedEdit[I] then
        Controller.SetText(Desired[I].Id, Desired[I].Text);
      Last[I].Text := Desired[I].Text;
      Dirty[I] := False
    end
    else if Desired[I].Kind in [rpkLabel, rpkButton, rpkCheckBox] then
    begin
      // Authored face transitions/updates own caption atomically in ApplyFaces.
      // Plain legacy nodes retain their original scalar SetText path.
      if not FaceOwned[I] then
      begin
        if ExplicitRefresh or (Last[I].Text <> Desired[I].Text) then
          Controller.SetText(Desired[I].Id, Desired[I].Text);
        Last[I].Text := Desired[I].Text
      end
    end;
    if Desired[I].Kind = rpkCheckBox then
    begin
      // Captured change events may have optimistically toggled; explicit refresh
      // reconciles even if a different exact route owned the change. The native
      // setter performs no model mutation when the value is already equal.
      if ExplicitRefresh or Dirty[I] or (Last[I].Checked <> Desired[I].Checked) then
        Controller.SetChecked(Desired[I].Id, Desired[I].Checked);
      Last[I].Checked := Desired[I].Checked;
      Dirty[I] := False
    end;
    if ExplicitRefresh or (Last[I].Enabled <> Desired[I].Enabled) then
      Controller.SetEnabled(Desired[I].Id, Desired[I].Enabled);
    Last[I].Enabled := Desired[I].Enabled;
  end;
  // Submit all changed visibility flags as one native transaction. The hidden blueprint
  // root itself is never sent. Do not advance the visibility cache after failure.
  Controller.SetVisibilityBatch(Visibility);
  for I := 1 to High(Desired) do
    Last[I].Visible := Desired[I].Visible
end;

end.
