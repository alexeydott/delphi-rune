// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneProjectionSync;

{$IFDEF FPC}{$mode delphiunicode}{$ENDIF}
{$B-}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses RuneProjection, RuneHostController;

/// <summary>Silently synchronize a prevalidated snapshot of source values with the current projected Rune tree.</summary>
/// <remarks>Read every required actual edit value before making any changes. Skip equal edit text to preserve
/// revision, selection and undo state. Explicit refresh reconciles every supported scalar; automatic refresh
/// reconciles originating change events and source deltas since the last successful write. An unrelated raw
/// Rune-side override remains until the corresponding source changes or an explicit refresh is requested.
/// Checkbox and other scalar setters are idempotent at the native boundary.
/// Visibility assignments are submitted together, atomically, after successful scalar writes; an unsuccessful
/// batch does not advance their cache. Other sequential scalar patches are not a transactional rollback.
/// Caller must own the source projection, verify its generation and original live objects, and serialize calls.</remarks>
procedure SyncRuneProjectionValues(Controller: TRuneHostController; var Last: TRuneProjectionValues; const Desired: TRuneProjectionValues; var Dirty: TRuneProjectionDirty; ExplicitRefresh: Boolean);

implementation

uses {$IFDEF FPC}SysUtils, fpjson, {$ELSE}System.SysUtils, System.JSON, {$ENDIF}
  RuneErrors, RuneWireUtf8;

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
var
  I, N: Integer;
  NeedEdit: array of Boolean;
  Generation: UInt64;
  Visibility: TRuneNodeVisibilities;
begin
  if (Controller = nil) or not Controller.HasTree or ((Length(Last) <> Length(Desired)) or (Length(Dirty) <> Length(Desired))) then
    raise ERuneSerializationError.Create('No matching projection value snapshot');
  Generation := Controller.Generation;
  SetLength(NeedEdit, Length(Desired));
  N := 0;
  SetLength(Visibility, Length(Desired));
  for I := 0 to High(Desired) do
  begin
    if (Last[I].Id <> Desired[I].Id) or (Last[I].Kind <> Desired[I].Kind) then
      raise ERuneSerializationError.Create('Projected value snapshot identity changed');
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
  if Generation <> Controller.Generation then
    raise ERuneSerializationError.Create('Projection generation changed during refresh');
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
      if ExplicitRefresh or (Last[I].Text <> Desired[I].Text) then
        Controller.SetText(Desired[I].Id, Desired[I].Text);
      Last[I].Text := Desired[I].Text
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
