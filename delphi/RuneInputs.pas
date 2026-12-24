// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneInputs;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
  System.JSON, System.UITypes, FMX.Controls, FMX.Layouts, FMX.ListBox, RuneBridge;

type
  /// <summary>A designer-streamable Rune range. Add two horizontal FMX track bars, low then high, with the same limits and frequency.</summary>
  TRuneRangeLayout = class(TLayout);
  /// <summary>A designer-streamable single-choice group. Its named FMX radio buttons supply stable keys, captions and the initial selection.</summary>
  TRuneRadioLayout = class(TLayout);

  /// <summary>A standard FMX combo with translatable text for Rune's filtered popup.</summary>
  TRuneSearchComboBox = class(TComboBox)
  private
    FPlaceholder, FSearchPlaceholder, FEmptyText: string;
  published
    /// <summary>Caption of the trigger when no item is selected.</summary>
    property Placeholder: string read FPlaceholder write FPlaceholder;
    /// <summary>Prompt and accessible name of the search editor.</summary>
    property SearchPlaceholder: string read FSearchPlaceholder write FSearchPlaceholder;
    /// <summary>Message shown when filtering leaves no matches.</summary>
    property EmptyText: string read FEmptyText write FEmptyText;
  end;

  /// <summary>Opt a stock FMX layout into a single-choice radio group before serializing its owning form.</summary>
procedure ConfigureRuneRadio(Layout: TLayout);
/// <summary>Opt a stock layout with two FMX track bars into one range slider without changing its TagString.</summary>
procedure ConfigureRuneRange(Layout: TLayout);
/// <summary>Set translatable closed, search and no-results prompts on a stock, Designer-friendly FMX combo.</summary>
/// <remarks>Empty strings leave the corresponding Rune fallback unchanged. The combo owns its metadata.</remarks>
procedure ConfigureRuneSearch(Combo: TComboBox; const ClosedPrompt, SearchPrompt, EmptyMessage: string);

/// <summary>Return True for native inputs whose private FMX children must not be exported.</summary>
function RuneIsInputLeaf(C: TControl): Boolean;
/// <summary>Serialize one FMX input and its native Rune options. Return False for other controls.</summary>
/// <remarks>TMemo, horizontal TTrackBar, TSwitch, TNumberBox, TDateEdit, TColorPanel and TComboBox are automatic.
/// A TLayout tagged rune-fmx/radio contains TRadioButtons; rune-fmx/range contains exactly two
/// horizontal TTrackBars, low then high, with matching domains. Use stable component names as option IDs.
/// Hidden radio and combo options are omitted; a hidden selection becomes empty. Unnamed keys use source indices.
/// Color uses opaque RGB. Dates use the calendar date without time zone or time of day.
/// Number and date fields preserve ReadOnly; application-driven value updates remain possible.
/// Integer number boxes require integral values and horizontal increments. Fractional drafts are not committed on Enter or blur; correct the draft and commit a whole value explicitly. Float boxes retain decimal input.</remarks>
function AddRuneInput(C: TControl; Dest: TJSONObject): Boolean;
/// <summary>Set a number field or slider to a finite, in-range value without raising change.</summary>
procedure SetRuneInputNumber(Host: PRuneHost; const Name: string; Value: Double);
/// <summary>Set both endpoints atomically; the domain must contain LowValue through HighValue.</summary>
procedure SetRuneInputRange(Host: PRuneHost; const Name: string; LowValue, HighValue: Double);
/// <summary>Set an enabled or disabled switch without echoing a user change event.</summary>
procedure SetRuneInputChecked(Host: PRuneHost; const Name: string; Checked: Boolean);
/// <summary>Select the option with this stable key; an empty key clears the selection.</summary>
procedure SetRuneInputChoice(Host: PRuneHost; const Name, Key: string);
/// <summary>Set a calendar date. Pass Empty=True to clear the field.</summary>
procedure SetRuneInputDate(Host: PRuneHost; const Name: string; Date: TDateTime; Empty: Boolean = False);
/// <summary>Set an opaque RGB color. Alpha is not represented by Rune's HSV picker.</summary>
procedure SetRuneInputColor(Host: PRuneHost; const Name: string; Color: TAlphaColor);

implementation

uses
  System.SysUtils, System.Classes, System.Math, FMX.Types, FMX.Text, FMX.Memo,
  FMX.StdCtrls, FMX.Colors, FMX.NumberBox, FMX.DateTimeCtrls, RuneErrors;

type
  TConfigRole = (crNone, crRadio, crRange);

  TInputConfig = class(TComponent)
  public
    Role: TConfigRole;
    ClosedPrompt, SearchPrompt, EmptyMessage: string;
  end;

function Config(C: TControl; Ensure: Boolean): TInputConfig;
var
  I: Integer;
begin
  if C = nil then
    raise ERuneSerializationError.Create('Missing FMX input control');
  for I := 0 to C.ComponentCount - 1 do
    if C.Components[I] is TInputConfig then
      Exit(TInputConfig(C.Components[I]));
  if Ensure then
    Result := TInputConfig.Create(C)
  else
    Result := nil;
end;

/// <summary>Associate the stock FMX layout with a Rune radio group without changing TagString.</summary>
procedure ConfigureRuneRadio(Layout: TLayout);
begin
  Config(Layout, True).Role := crRadio;
end;

procedure ConfigureRuneRange(Layout: TLayout);
begin
  Config(Layout, True).Role := crRange;
end;

procedure ConfigureRuneSearch(Combo: TComboBox; const ClosedPrompt, SearchPrompt, EmptyMessage: string);
var
  Opt: TInputConfig;
begin
  Opt := Config(Combo, True);
  Opt.ClosedPrompt := ClosedPrompt;
  Opt.SearchPrompt := SearchPrompt;
  Opt.EmptyMessage := EmptyMessage;
end;

function IsTagged(C: TControl; const Tag: string): Boolean;
var
  Opt: TInputConfig;
begin
  if not(C is TLayout) then
    Exit(False);
  if C.TagString = 'rune-fmx/' + Tag then
    Exit(True);
  if (Tag = 'range') and (C is TRuneRangeLayout) then
    Exit(True);
  if (Tag = 'radio') and (C is TRuneRadioLayout) then
    Exit(True);
  Opt := Config(C, False);
  if Opt = nil then
    Exit(False); // safe with either short-circuit or complete boolean evaluation
  Result := ((Tag = 'range') and (Opt.Role = crRange)) or ((Tag = 'radio') and (Opt.Role = crRadio));
end;

function RuneIsInputLeaf(C: TControl): Boolean;
begin
  Result := (C is TMemo) or (C is TTrackBar) or (C is TSwitch) or (C is TNumberBox) or (C is TDateEdit) or (C is TColorPanel) or (C is TComboBox) or IsTagged(C, 'radio') or IsTagged(C, 'range');
end;

function ISODate(Date: TDateTime): string;
begin
  Result := FormatDateTime('yyyy"-"mm"-"dd"', Date, TFormatSettings.Invariant);
end;

function RGBColor(Color: TAlphaColor): string;
begin
  Result := '#' + LowerCase(IntToHex(Cardinal(Color) and $FFFFFF, 6));
end;

procedure RequireFinite(Value: Double);
begin
  if IsNan(Value) or IsInfinite(Value) then
    raise ERuneSerializationError.Create('Rune inputs require finite numeric values');
end;

procedure PutNumber(O: TJSONObject; const Name: string; Value: Double);
begin
  RequireFinite(Value);
  O.AddPair(Name, TJSONNumber.Create(Value));
end;

procedure PutDomain(O: TJSONObject; Min, Max, Step: Double);
begin
  if (Min >= Max) or (Step < 0) then
    raise ERuneSerializationError.Create('Rune input requires min < max and a nonnegative step');
  PutNumber(O, 'min', Min);
  PutNumber(O, 'max', Max);
  PutNumber(O, 'step', Step);
end;

procedure ExportTrack(Track: TTrackBar; O: TJSONObject);
begin
  if Track.Orientation <> TOrientation.Horizontal then
    raise ERuneSerializationError.CreateFmt('Rune currently supports only horizontal sliders: %s', [Track.Name]);
  PutDomain(O, Track.Min, Track.Max, Track.Frequency);
end;

procedure ExportRange(C: TControl; O: TJSONObject);
var
  I, N: Integer;
  T: array [0 .. 1] of TTrackBar;
  Child: TFmxObject;
begin
  N := 0;
  for I := 0 to C.ChildrenCount - 1 do
  begin
    Child := C.Children[I];
    if not((Child is TControl) and Child.Stored) then
      Continue;
    if not(Child is TTrackBar) or (N >= 2) then
      raise ERuneSerializationError.CreateFmt('%s: range requires two track bars', [C.Name]);
    T[N] := TTrackBar(Child);
    Inc(N);
  end;
  if N <> 2 then
    raise ERuneSerializationError.CreateFmt('%s: missing range endpoint', [C.Name]);
  if (T[0].Min <> T[1].Min) or (T[0].Max <> T[1].Max) or (T[0].Frequency <> T[1].Frequency) or (T[0].Value > T[1].Value) or (T[1].Orientation <> TOrientation.Horizontal) then
    raise ERuneSerializationError.CreateFmt('%s: incompatible range endpoints', [C.Name]);
  O.AddPair('type', 'range');
  ExportTrack(T[0], O);
  PutNumber(O, 'low', T[0].Value);
  PutNumber(O, 'high', T[1].Value);
end;

procedure ExportOptions(C: TControl; O: TJSONObject);
var
  Items: TJSONArray;
  Selected: string;
  I, RadioIndex: Integer;
  H: TFmxObject;
  R: TRadioButton;
  Item: TListBoxItem;
  Combo: TComboBox;
  procedure Add(const StableKey, Caption: string; Enabled, Chosen: Boolean; Index: Integer);
  var
    Option: TJSONObject;
    K: string;
  begin
    K := StableKey;
    if K = '' then
      K := IntToStr(Index);
    Option := TJSONObject.Create;
    Items.AddElement(Option);
    Option.AddPair('key', K);
    Option.AddPair('label', Caption);
    Option.AddPair('enabled', TJSONBool.Create(Enabled));
    if Chosen then
    begin
      if Selected <> '' then
        raise ERuneSerializationError.CreateFmt('%s: multiple checked options', [C.Name]);
      Selected := K;
    end;
  end;

begin
  Selected := '';
  Items := TJSONArray.Create;
  O.AddPair('options', Items);
  if C is TComboBox then
  begin
    O.AddPair('type', 'combo');
    Combo := TComboBox(C);
    for I := 0 to Combo.Count - 1 do
    begin
      Item := Combo.ListItems[I];
      if Item.Visible then
        Add(Item.Name, Item.Text, Item.Enabled, I = Combo.ItemIndex, I);
    end;
  end
  else
  begin
    O.AddPair('type', 'radio');
    RadioIndex := 0;
    for I := 0 to C.ChildrenCount - 1 do
    begin
      H := C.Children[I];
      if not((H is TControl) and H.Stored) then
        Continue;
      if not(H is TRadioButton) then
        raise ERuneSerializationError.CreateFmt('%s: a radio group accepts radio buttons only', [C.Name]);
      R := TRadioButton(H);
      if R.Visible then
        Add(R.Name, R.Text, R.Enabled, R.IsChecked, RadioIndex);
      Inc(RadioIndex); // An unnamed option keeps its authored key across visibility changes.
    end;
  end;
  if Selected = '' then
    O.AddPair('selected', TJSONNull.Create)
  else
    O.AddPair('selected', Selected);
end;

function AddRuneInput(C: TControl; Dest: TJSONObject): Boolean;
var
  O: TJSONObject;
  N: TNumberBox;
  M: TMemo;
  T: TTrackBar;
  D: TDateEdit;
  Opt: TInputConfig;
  procedure Prompts(const Closed, Search, EmptyMsg: string);
  begin
    if Closed <> '' then
      Dest.AddPair('placeholder', Closed);
    if Search <> '' then
      Dest.AddPair('input_search', Search);
    if EmptyMsg <> '' then
      Dest.AddPair('input_empty', EmptyMsg);
  end;

begin
  Result := RuneIsInputLeaf(C);
  if not Result then
    Exit;
  if C.Hint <> '' then
    Dest.AddPair('input_label', C.Hint);
  if C is TComboBox then
  begin
    Opt := Config(C, False);
    if Opt <> nil then
      Prompts(Opt.ClosedPrompt, Opt.SearchPrompt, Opt.EmptyMessage)
    else if C is TRuneSearchComboBox then
      with TRuneSearchComboBox(C) do
        Prompts(Placeholder, SearchPlaceholder, EmptyText);
  end;
  if C is TMemo then
  begin
    M := TMemo(C);
    if M.ReadOnly then
      Dest.AddPair('read_only', TJSONBool.Create(True));
    Dest.AddPair('kind', 'edit');
    Dest.AddPair('multiline', TJSONBool.Create(True));
    Dest.AddPair('text', StringReplace(M.Text, #13#10, #10, [rfReplaceAll]));
    Exit;
  end;
  Dest.AddPair('kind', 'input');
  O := TJSONObject.Create;
  Dest.AddPair('input', O);
  if C is TTrackBar then
  begin
    T := TTrackBar(C);
    O.AddPair('type', 'slider');
    ExportTrack(T, O);
    PutNumber(O, 'value', T.Value);
  end
  else if IsTagged(C, 'range') then
    ExportRange(C, O)
  else if C is TSwitch then
  begin
    O.AddPair('type', 'switch');
    O.AddPair('checked', TJSONBool.Create(TSwitch(C).IsChecked))
  end
  else if (C is TComboBox) or IsTagged(C, 'radio') then
    ExportOptions(C, O)
  else if C is TNumberBox then
  begin
    N := TNumberBox(C);
    if N.ReadOnly then
      Dest.AddPair('read_only', TJSONBool.Create(True));
    O.AddPair('type', 'number');
    PutDomain(O, N.Min, N.Max, N.HorzIncrement);
    if N.HorzIncrement <= 0 then
      raise ERuneSerializationError.Create('Number field requires a positive increment');
    if N.ValueType = TNumValueType.Integer then
    begin
      // The public bridge never silently rounds a supplied value or increment.
      if (Frac(N.HorzIncrement) <> 0) or (Frac(N.Value) <> 0) then
        raise ERuneSerializationError.CreateFmt('%s: an integer number field requires a whole value and increment', [C.Name]);
      O.AddPair('integer', TJSONBool.Create(True));
    end;
    PutNumber(O, 'value', N.Value);
  end
  else if C is TDateEdit then
  begin
    D := TDateEdit(C);
    if D.ReadOnly then
      Dest.AddPair('read_only', TJSONBool.Create(True));
    O.AddPair('type', 'date');
    if D.IsEmpty then
      O.AddPair('value', TJSONNull.Create)
    else
      O.AddPair('value', ISODate(D.Date));
  end
  else
  begin
    O.AddPair('type', 'color');
    O.AddPair('value', RGBColor(TColorPanel(C).Color))
  end;
end;

procedure Send(Host: PRuneHost; const Name: string; O: TJSONObject);
var
  WireName, WireValue: UTF8String;
begin
  try
    if (Name = '') or (Pos(#0, Name) <> 0) then
      raise ERuneBridgeInputError.CreateStatus('input', RUNE_BAD_ARGUMENT, 'a nonempty NUL-free name is required');
    WireName := UTF8String(Name);
    WireValue := UTF8String(O.ToJSON);
    CheckRune('patch input ' + Name, rune_bridge_patch_input(Host, PAnsiChar(WireName), PAnsiChar(WireValue)));
  finally
    O.Free
  end;
end;

procedure SetRuneInputNumber(Host: PRuneHost; const Name: string; Value: Double);
begin
  RequireFinite(Value);
  Send(Host, Name, TJSONObject.Create.AddPair('value', TJSONNumber.Create(Value)));
end;

procedure SetRuneInputRange(Host: PRuneHost; const Name: string; LowValue, HighValue: Double);
var
  O: TJSONObject;
begin
  RequireFinite(LowValue);
  RequireFinite(HighValue);
  O := TJSONObject.Create;
  O.AddPair('low', TJSONNumber.Create(LowValue));
  O.AddPair('high', TJSONNumber.Create(HighValue));
  Send(Host, Name, O);
end;

procedure SetRuneInputChecked(Host: PRuneHost; const Name: string; Checked: Boolean);
begin
  Send(Host, Name, TJSONObject.Create.AddPair('checked', TJSONBool.Create(Checked)));
end;

procedure SetRuneInputChoice(Host: PRuneHost; const Name, Key: string);
var
  O: TJSONObject;
begin
  O := TJSONObject.Create;
  if Key = '' then
    O.AddPair('selected', TJSONNull.Create)
  else
    O.AddPair('selected', Key);
  Send(Host, Name, O);
end;

procedure SetRuneInputDate(Host: PRuneHost; const Name: string; Date: TDateTime; Empty: Boolean);
var
  O: TJSONObject;
  S: string;
begin
  if not Empty then
    S := ISODate(Date);
  O := TJSONObject.Create;
  if Empty then
    O.AddPair('value', TJSONNull.Create)
  else
    O.AddPair('value', S);
  Send(Host, Name, O);
end;

procedure SetRuneInputColor(Host: PRuneHost; const Name: string; Color: TAlphaColor);
begin
  Send(Host, Name, TJSONObject.Create.AddPair('value', RGBColor(Color)));
end;

initialization

RegisterFmxClasses([TRuneRangeLayout, TRuneRadioLayout, TRuneSearchComboBox]);

end.
