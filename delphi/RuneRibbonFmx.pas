// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneRibbonFmx;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses System.Classes, FMX.Types, FMX.Controls, FMX.Layouts;

type
  /// <summary>A streamed FMX blueprint placeholder for one Rune Ribbon; XML owns its inner controls.</summary>
  /// <remarks>Set Name, Align, Anchors, margins and bounds as for TLayout. Load the XML
  /// into that name after projecting the form. Place other authored FMX content beside, not inside, this control.</remarks>
  TRuneRibbonLayout = class(TLayout);

  /// <summary>Design with a regular TLayout in the IDE, then mark it as a ribbon before exporting the form. Idempotent; leaves Tag and TagObject untouched.</summary>
procedure ConfigureRuneRibbon(Layout: TLayout);
/// <summary>Test for a streamed Ribbon subclass or a configured plain layout.</summary>
function IsRuneRibbonLayout(Node: TFmxObject): Boolean;
/// <summary>Reject authored child controls, instead of silently omitting content that should be a sibling.</summary>
procedure ValidateRuneRibbonLeaf(Layout: TControl);

implementation

uses RuneErrors;

type
  TRibbonMarker = class(TComponent);

function IsRuneRibbonLayout(Node: TFmxObject): Boolean;
var
  I: Integer;
begin
  Result := Node is TRuneRibbonLayout;
  if Result or not(Node is TLayout) then
    Exit;
  for I := 0 to Node.ComponentCount - 1 do
    if Node.Components[I] is TRibbonMarker then
      Exit(True);
end;

procedure ConfigureRuneRibbon(Layout: TLayout);
begin
  if Layout = nil then
    raise ERuneSerializationError.Create('Cannot configure a nil Ribbon layout');
  if IsRuneRibbonLayout(Layout) then
    Exit;
  if Layout.ClassType <> TLayout then
    raise ERuneSerializationError.Create('Use an ordinary TLayout or TRuneRibbonLayout for a Ribbon');
  ValidateRuneRibbonLeaf(Layout);
  // A nonvisual owned component has exactly the layout lifetime. It is not a
  // visual child, does not overwrite application metadata and never needs a global registry.
  TRibbonMarker.Create(Layout);
end;

procedure ValidateRuneRibbonLeaf(Layout: TControl);
var
  I: Integer;
begin
  for I := 0 to Layout.ControlsCount - 1 do
    if Layout.Controls[I].Stored then
      raise ERuneSerializationError.CreateFmt('Ribbon "%s" is an XML-owned leaf: move FMX child "%s" beside the ribbon.', [Layout.Name, Layout.Controls[I].Name]);
end;

initialization

RegisterFmxClasses([TRuneRibbonLayout]);

end.
