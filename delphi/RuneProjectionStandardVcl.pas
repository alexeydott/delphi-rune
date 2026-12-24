// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneProjectionStandardVcl;

{$B-}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
  System.Classes, Vcl.Controls, Vcl.ComCtrls, RuneProjectionStandard,
  RuneProjectionAdapters, RuneProjectionFamilies;

type
  /// <summary>Explicit adapter for exactly VCL TProgressBar with horizontal determinate progress.</summary>
  /// <remarks>No native handle is created, no drawing or events are synthesized and no source reference is retained.
  /// The source supplies range and position; Rune paints its ordinary themed progress control.</remarks>
  TRuneVclProgressBarAdapter = class(TRuneProjectionFamilyLeafAdapter)
  public
    /// <summary>Validate supported metadata before reading the stock range and position.</summary>
    function CaptureFamily(Source: TComponent; out State: TRuneProjectionFamilyState;
      out UnsupportedProperty, Reason: UnicodeString): Boolean; override;
  end;

/// <summary>Register selected exact stock VCL scalar adapters in an application-owned recipe.</summary>
/// <remarks>Registration is explicit; the built-in projection is unchanged. Duplicate requested classes
/// are rejected before registration. Subclasses are not accepted by these stock adapters.</remarks>
procedure RegisterRuneVclStandardScalarAdapters(Recipe: TRuneProjectionAdapters;
  Kinds: TRuneProjectionStandardKinds = [rpsProgressBar]);

implementation

uses
  System.SysUtils, Vcl.Graphics, RuneErrors;

type
  TStandardWinAccess = class(TWinControl);

function TRuneVclProgressBarAdapter.CaptureFamily(Source: TComponent;
  out State: TRuneProjectionFamilyState; out UnsupportedProperty, Reason: UnicodeString): Boolean;
var
  C: TProgressBar;
  W: TStandardWinAccess;
  function Reject(const Prop, Detail: UnicodeString): Boolean;
  begin
    UnsupportedProperty := Prop;
    Reason := Detail;
    Result := False;
  end;
begin
  State := Default(TRuneProjectionFamilyState);
  UnsupportedProperty := '';
  Reason := '';
  if (Source = nil) or (Source.ClassType <> TProgressBar) then
    Exit(Reject('ClassType', 'Only the exact stock VCL progress bar is supported'));
  if Source.ComponentState * [csLoading, csReading, csDestroying] <> [] then
    Exit(Reject('ComponentState', 'The source must be a complete live component'));
  C := TProgressBar(Source);
  W := TStandardWinAccess(C);
  if C.Orientation <> pbHorizontal then
    Exit(Reject('Orientation', 'Only horizontal progress is supported'));
  if C.Style <> pbstNormal then
    Exit(Reject('Style', 'Only determinate progress is supported'));
  if C.State <> pbsNormal then
    Exit(Reject('State', 'Native warning and error colors are not projected'));
  if C.BarColor <> clDefault then
    Exit(Reject('BarColor', 'The progress bar uses the Rune theme'));
  if C.BackgroundColor <> clDefault then
    Exit(Reject('BackgroundColor', 'The progress background uses the Rune theme'));
  if C.SmoothReverse then
    Exit(Reject('SmoothReverse', 'Native progress transition policy is not projected'));
  if C.TabStop then
    Exit(Reject('TabStop', 'Passive progress has no native input or focus route'));
  if C.ShowHint then
    Exit(Reject('ShowHint', 'Native hint presentation is not projected'));
  if C.BorderWidth <> 0 then
    Exit(Reject('BorderWidth', 'Native client border insets are not projected'));
  if (C.StyleName <> '') or (C.StyleElements <> [seFont, seClient, seBorder]) then
    Exit(Reject('StyleName/StyleElements', 'Native style overrides are not projected'));
  if C.BiDiMode <> bdLeftToRight then
    Exit(Reject('BiDiMode', 'Only left-to-right progress is supported'));
  if W.AutoSize then
    Exit(Reject('AutoSize', 'Intrinsic native size negotiation is not projected'));
  if (C.Constraints.MinWidth <> 0) or (C.Constraints.MaxWidth <> 0) or
    (C.Constraints.MinHeight <> 0) or (C.Constraints.MaxHeight <> 0) then
    Exit(Reject('Constraints', 'Native size constraints are not projected'));
  if (C.Width <= 0) or (C.Height <= 0) then
    Exit(Reject('Bounds', 'A progress leaf requires positive authored bounds'));
  if (C.DragMode <> dmManual) or (C.DragKind <> dkDrag) then
    Exit(Reject('DragMode/DragKind', 'Native drag and docking are not projected'));
  if Assigned(C.OnGesture) or (C.Touch.GestureManager <> nil) then
    Exit(Reject('Touch/OnGesture', 'Native gesture routing is not projected'));
  if Assigned(W.OnResize) then
    Exit(Reject('OnResize', 'Native resize callbacks are not projected'));
  if Assigned(W.OnCanResize) or Assigned(W.OnConstrainedResize) then
    Exit(Reject('OnCanResize/OnConstrainedResize', 'Native size negotiation callbacks are not projected'));
  // GetMin/GetMax/GetPosition in the exact VCL class query an existing HWND or
  // read the fields; they never realize a hidden source window.
  Result := CaptureRuneStandardProgress(C.Min, C.Max, C.Position, State, UnsupportedProperty, Reason);
end;

procedure RegisterRuneVclStandardScalarAdapters(Recipe: TRuneProjectionAdapters; Kinds: TRuneProjectionStandardKinds);
var
  Progress: IRuneProjectionLeafAdapter;
begin
  if Recipe = nil then
    raise ERuneSerializationError.Create('Standard VCL projection requires a recipe');
  if rpsProgressBar in Kinds then
  begin
    if Recipe.Find(TProgressBar) <> nil then
      raise ERuneSerializationError.Create('Duplicate standard VCL progress registration');
    Progress := TRuneVclProgressBarAdapter.Create;
    Recipe.RegisterAdapter(TProgressBar, Progress);
  end;
end;

end.
