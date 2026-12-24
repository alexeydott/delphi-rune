// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneEventGraphics;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
  System.JSON, FMX.Controls;

/// <summary>Attach declarative event or graphic options without changing the FMX control or its TagString.</summary>
/// <remarks>Options is a JSON object with file_drop, shortcuts, motion [dx,dy] (DIP), opacity_motion [from,to] (0..1), canvas or svg.
/// Graphics supply a drawable kind; the other options decorate the original control kind.
/// The matching SDK library includes animation_v1. Declare motion, opacity_motion or both on the target,
/// then bind its exact node name with TRuneAnimation to play, pause or seek.
/// Configure before serializing the form. Reconfiguration replaces the previous options.
/// Existing FMX handlers and an in-window drag/scroll TagString are preserved.</remarks>
procedure ConfigureRuneEventGraphics(AControl: TControl; const Options: string);

/// <summary>Export authored options; returns True for canvas and SVG drawables.</summary>
/// <remarks>The returned flag prevents the generic FMX fallback from serializing a second kind.</remarks>
function ExportRuneEventGraphics(AControl: TControl; ANode: TJSONObject): Boolean;

implementation

uses System.Classes, System.SysUtils, RuneErrors;

type
  // Nonvisual ordinary component; ownership follows the specific control, not a global ID map.
  TEventGraphicsOptions = class(TComponent)
  private
    FValue: TJSONObject;
  public
    destructor Destroy; override;
  end;

destructor TEventGraphicsOptions.Destroy;
begin
  FValue.Free;
  inherited;
end;

function FindOptions(AControl: TControl): TEventGraphicsOptions;
var
  I: Integer;
begin
  for I := 0 to AControl.ComponentCount - 1 do
    if AControl.Components[I] is TEventGraphicsOptions then
      Exit(TEventGraphicsOptions(AControl.Components[I]));
  Result := nil;
end;

procedure ConfigureRuneEventGraphics(AControl: TControl; const Options: string);
var
  Parsed: TJSONValue;
  Settings: TEventGraphicsOptions;
begin
  if AControl = nil then
    raise ERuneSerializationError.Create('Missing event/graphic control');
  Parsed := TJSONObject.ParseJSONValue(Options);
  try
    if not(Parsed is TJSONObject) then
      raise ERuneSerializationError.CreateFmt('Invalid Rune event/graphics object on %s', [AControl.Name]);
    Settings := FindOptions(AControl);
    if Settings = nil then
      Settings := TEventGraphicsOptions.Create(AControl);
    Settings.FValue.Free;
    Settings.FValue := TJSONObject(Parsed);
    Parsed := nil;
  finally
    Parsed.Free;
  end;
end;

function ExportRuneEventGraphics(AControl: TControl; ANode: TJSONObject): Boolean;
var
  Settings: TEventGraphicsOptions;
  Rules: TJSONObject;
begin
  Result := False;
  Settings := FindOptions(AControl);
  if Settings = nil then
    Exit;
  Rules := TJSONObject(Settings.FValue.Clone);
  ANode.AddPair('event_graphics', Rules);
  if Rules.GetValue('canvas') <> nil then
  begin
    ANode.AddPair('kind', 'canvas');
    Result := True;
  end
  else if Rules.GetValue('svg') <> nil then
  begin
    ANode.AddPair('kind', 'svg');
    Result := True;
  end;
end;

end.
