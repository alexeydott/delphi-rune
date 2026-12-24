// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneOverlayControls;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses System.JSON, FMX.Controls, FMX.StdCtrls;

type
  /// <summary>Transient Rune surface associated with one Designer button.</summary>
  /// <remarks>Menus open on secondary click or Shift+F10. A tooltip uses hover/focus.
  /// A popover or modal can return named actions; a toast never traps focus.</remarks>
  TRuneOverlayKind = (rokContextMenu, rokTooltip, rokPopover, rokToast, rokModal);

  /// <summary>One application-defined action. Id is stable and independent from its localized caption.</summary>
  TRuneOverlayAction = record
    Id: string;
    Caption: string;
    /// <summary>Create an action for a popup descriptor.</summary>
    class function Make(const AId, ACaption: string): TRuneOverlayAction; static;
  end;

  /// <summary>Declare a Rune overlay on a stock FMX button without installing a design-time package.</summary>
  /// <remarks>Stores the declaration in a nonvisual component owned by the button. The caller's TagString
  /// is never overwritten. Up to 16 unique actions (one for a toast, none for a tooltip).
  /// A duration of zero leaves a notification visible until dismissed.
  /// This changes the form blueprint and takes effect on its next snapshot.</remarks>
procedure ConfigureRuneOverlay(AButton: TButton; AKind: TRuneOverlayKind; const ATitle, ABody: string; const AActions: array of TRuneOverlayAction; const ADismissLabel: string = '';
  AToastDurationMs: Cardinal = 5000);
/// <summary>Append a stock button's optional overlay descriptor to its snapshot node.</summary>
/// <remarks>Copies owned JSON; non-overlay controls are untouched. Malformed reserved
/// tags are reported as ERuneSerializationError. The bridge validates the full schema on load.</remarks>
procedure AddRuneOverlayDescriptor(AControl: TControl; ANode: TJSONObject);

implementation

uses System.Classes, System.SysUtils, RuneErrors;

type
  // Lifetime follows the actual FMX sender; no global table, dangling pointer or TagString collision.
  TRuneOverlayBinding = class(TComponent)
  public
    Descriptor: string;
  end;

function FindBinding(AControl: TControl): TRuneOverlayBinding;
var
  I: Integer;
begin
  for I := 0 to AControl.ComponentCount - 1 do
    if AControl.Components[I] is TRuneOverlayBinding then
      Exit(TRuneOverlayBinding(AControl.Components[I]));
  Result := nil;
end;

const
  Prefix = 'rune-fmx/overlay:';
  Names: array [TRuneOverlayKind] of string = ('context_menu', 'tooltip', 'popover', 'toast', 'modal');

class function TRuneOverlayAction.Make(const AId, ACaption: string): TRuneOverlayAction;
begin
  Result.Id := AId;
  Result.Caption := ACaption;
end;

procedure ConfigureRuneOverlay(AButton: TButton; AKind: TRuneOverlayKind; const ATitle, ABody: string; const AActions: array of TRuneOverlayAction; const ADismissLabel: string;
  AToastDurationMs: Cardinal);
var
  Obj, Row: TJSONObject;
  Actions: TJSONArray;
  A: TRuneOverlayAction;
  Binding: TRuneOverlayBinding;
  Wire: string;
begin
  if AButton = nil then
    raise ERuneSerializationError.Create('Missing Rune overlay button');
  Obj := TJSONObject.Create;
  try
    Obj.AddPair('kind', Names[AKind]);
    Obj.AddPair('title', ATitle);
    Obj.AddPair('body', ABody);
    Obj.AddPair('dismiss_label', ADismissLabel);
    Obj.AddPair('duration_ms', TJSONNumber.Create(Int64(AToastDurationMs)));
    Actions := TJSONArray.Create;
    Obj.AddPair('actions', Actions);
    for A in AActions do
    begin
      Row := TJSONObject.Create;
      Actions.AddElement(Row);
      Row.AddPair('id', A.Id);
      Row.AddPair('label', A.Caption);
    end;
    Wire := Obj.ToJSON;
    Binding := FindBinding(AButton);
    if Binding = nil then
      Binding := TRuneOverlayBinding.Create(AButton);
    Binding.Descriptor := Wire;
  finally
    Obj.Free
  end;
end;

procedure AddRuneOverlayDescriptor(AControl: TControl; ANode: TJSONObject);
var
  Value: TJSONValue;
  Obj: TJSONObject;
  Binding: TRuneOverlayBinding;
  Wire: string;
begin
  if AControl = nil then
    Exit;
  Binding := FindBinding(AControl);
  if (Binding <> nil) or AControl.TagString.StartsWith(Prefix) then
  begin
    if not(AControl is TButton) then
      raise ERuneSerializationError.CreateFmt('Rune overlay needs a button: %s', [AControl.Name]);
    if Binding <> nil then
      Wire := Binding.Descriptor
    else
      Wire := AControl.TagString.Substring(Length(Prefix));
    if Length(Wire) > 32768 then
      raise ERuneSerializationError.CreateFmt('Rune overlay object is too large: %s', [AControl.Name]);
    Value := TJSONObject.ParseJSONValue(Wire);
    if not(Value is TJSONObject) then
    begin
      Value.Free;
      raise ERuneSerializationError.CreateFmt('Invalid Rune overlay object: %s', [AControl.Name]);
    end;
    ANode.AddPair('overlay', Value);
  end
  else if (AControl is TButton) and AControl.ShowHint and (Trim(AControl.Hint) <> '') then
  begin
    Obj := TJSONObject.Create;
    ANode.AddPair('overlay', Obj);
    Obj.AddPair('kind', 'tooltip');
    Obj.AddPair('body', AControl.Hint);
  end;
end;

end.
