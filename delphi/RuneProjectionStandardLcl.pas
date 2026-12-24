// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneProjectionStandardLcl;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
  Classes, Controls, ComCtrls, RuneProjectionStandard,
  RuneProjectionAdapters, RuneProjectionFamilies;

type
  /// <summary>Explicit adapter for exactly LCL TProgressBar with horizontal determinate progress.</summary>
  /// <remarks>No native handle is created, no drawing or events are synthesized and no source reference is retained.
  /// The source supplies range and position; Rune paints its ordinary themed progress control.</remarks>
  TRuneLclProgressBarAdapter = class(TRuneProjectionFamilyLeafAdapter)
  public
    /// <summary>Validate supported metadata before reading the stock range and position.</summary>
    function CaptureFamily(Source: TComponent; out State: TRuneProjectionFamilyState;
      out UnsupportedProperty, Reason: UnicodeString): Boolean; override;
  end;

/// <summary>Register selected exact stock LCL scalar adapters in an application-owned recipe.</summary>
/// <remarks>Registration is explicit; the built-in projection is unchanged. Duplicate requested classes
/// are rejected before registration. Subclasses are not accepted by these stock adapters.</remarks>
procedure RegisterRuneLclStandardScalarAdapters(Recipe: TRuneProjectionAdapters;
  Kinds: TRuneProjectionStandardKinds = [rpsProgressBar]);

implementation

uses
  SysUtils, RuneErrors;

type
  TStandardWinAccess = class(TWinControl);

function TRuneLclProgressBarAdapter.CaptureFamily(Source: TComponent;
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
    Exit(Reject('ClassType', 'Only the exact stock LCL progress bar is supported'));
  if Source.ComponentState * [csLoading, csReading, csDestroying] <> [] then
    Exit(Reject('ComponentState', 'The source must be a complete live component'));
  C := TProgressBar(Source);
  W := TStandardWinAccess(TWinControl(C));
  if C.Orientation <> pbHorizontal then
    Exit(Reject('Orientation', 'Only horizontal progress is supported'));
  if C.Style <> pbstNormal then
    Exit(Reject('Style', 'Only determinate progress is supported'));
  if C.BarShowText then
    Exit(Reject('BarShowText', 'Native progress text is not projected'));
  if not C.ParentColor then
    Exit(Reject('ParentColor', 'Explicit native background colors are not projected'));
  if C.TabStop then
    Exit(Reject('TabStop', 'Passive progress has no native input or focus route'));
  if C.ShowHint then
    Exit(Reject('ShowHint', 'Native hint presentation is not projected'));
  if C.BorderWidth <> 0 then
    Exit(Reject('BorderWidth', 'Native client border insets are not projected'));
  if C.BiDiMode <> bdLeftToRight then
    Exit(Reject('BiDiMode', 'Only left-to-right progress is supported'));
  if C.AutoSize then
    Exit(Reject('AutoSize', 'Intrinsic native size negotiation is not projected'));
  if (C.Constraints.MinWidth <> 0) or (C.Constraints.MaxWidth <> 0) or
    (C.Constraints.MinHeight <> 0) or (C.Constraints.MaxHeight <> 0) then
    Exit(Reject('Constraints', 'Native size constraints are not projected'));
  if (C.Width <= 0) or (C.Height <= 0) then
    Exit(Reject('Bounds', 'A progress leaf requires positive authored bounds'));
  if (C.DragMode <> dmManual) or (C.DragKind <> dkDrag) then
    Exit(Reject('DragMode/DragKind', 'Native drag and docking are not projected'));
  if Assigned(W.OnEditingDone) then
    Exit(Reject('OnEditingDone', 'Passive progress has no native editing route'));
  if Assigned(W.OnResize) or Assigned(W.OnChangeBounds) or Assigned(W.OnConstrainedResize) then
    Exit(Reject('OnResize/OnChangeBounds/OnConstrainedResize', 'Native layout callbacks are not projected'));
  // The exact LCL class getters read fields and do not allocate a native handle.
  Result := CaptureRuneStandardProgress(C.Min, C.Max, C.Position, State, UnsupportedProperty, Reason);
end;

procedure RegisterRuneLclStandardScalarAdapters(Recipe: TRuneProjectionAdapters; Kinds: TRuneProjectionStandardKinds);
var
  Progress: IRuneProjectionLeafAdapter;
begin
  if Recipe = nil then
    raise ERuneSerializationError.Create('Standard LCL projection requires a recipe');
  if rpsProgressBar in Kinds then
  begin
    if Recipe.Find(TProgressBar) <> nil then
      raise ERuneSerializationError.Create('Duplicate standard LCL progress registration');
    Progress := TRuneLclProgressBarAdapter.Create;
    Recipe.RegisterAdapter(TProgressBar, Progress);
  end;
end;

end.
