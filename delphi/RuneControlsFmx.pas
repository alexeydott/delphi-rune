// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneControlsFmx;

{$B-}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses System.Classes, System.JSON, FMX.Types, FMX.Controls, FMX.StdCtrls, FMX.Layouts,
  FMX.DateTimeCtrls, FMX.Memo, RuneControls, RuneRichControls;

type
  /// <summary>A streamed, ordinary FMX layout usable as a widget source. Attach its typed descriptor before projecting the form.</summary>
  TRuneWidgetLayout = class(TLayout);

  /// <summary>Bind a typed descriptor to a real FMX blueprint control. Its Name, Align, Anchors, padding, margins, Enabled, Visible and children keep their normal FMX ownership.</summary>
  /// <remarks>Stored children are accepted for Card, Accordion, HoverCard, Sheet and Drawer on a TLayout; a leaf rejects authored children rather than losing them.
  /// The source component owns a copied descriptor. Reconfigure to replace it; Tag, TagObject and event properties are never overwritten.
  /// Call on the FMX owner thread before the next projection. To change a running host in place use TRuneControl.ApplyAt instead.</remarks>
procedure ConfigureRuneControl(C: TControl; const Spec: TRuneControlSpec);
/// <summary>Bind one independent rich leaf to an actual FMX control, preserving generic bounds, anchors, visibility and disabled state. Does not read files, open links or play media.</summary>
procedure ConfigureRuneRichControl(C: TControl; const Spec: TRuneRichSpec);
/// <summary>Project the actual FMX TMemo.Text, ReadOnly, WordWrap and forward SelStart/SelLength as an editable Rune code surface. It never evaluates code.</summary>
procedure ConfigureRuneCodeMemo(Memo: TMemo; const Spec: TRuneRichSpec);
/// <summary>Project actual TMemo.Text as a locally rendered Markdown document. Editing the source affects a future projection only.</summary>
procedure ConfigureRuneMarkdownMemo(Memo: TMemo; const Spec: TRuneRichSpec);
/// <summary>Project the actual TButton.Text as a link label at snapshot time; Href is inert application data.</summary>
procedure ConfigureRuneLink(Button: TButton; const Href: string);
/// <summary>Project the actual TLabel.Text with a native semantic status tone.</summary>
procedure ConfigureRuneBadge(LabelControl: TLabel; Tone: TRuneBadgeTone = rbtNeutral);
/// <summary>Opt a stock linear TProgressBar into a circle; the real FMX Value is normalized within its current Min/Max at projection.</summary>
procedure ConfigureRuneProgressCircle(Bar: TProgressBar; const AccessibleLabel: string);
/// <summary>Bind the actual TTimeEdit.Time/IsEmpty using whole seconds. Unsupported running-clock and read-only or unchecked author modes are rejected, not silently turned editable.</summary>
procedure ConfigureRuneTimeEdit(Edit: TTimeEdit; const AccessibleLabel: string);
/// <summary>Mark a genuine FMX activity indicator as Spinner or Loader. Its current Enabled state supplies running intent.</summary>
procedure ConfigureRuneActivityIndicator(Indicator: TAniIndicator; const AccessibleLabel: string; AsLoader: Boolean = False);
/// <summary>Whether this is an explicitly bound widget mount, independent of Tag fields and control Name.</summary>
function IsConfiguredRuneControl(Node: TFmxObject): Boolean;
/// <summary>Whether a bound widget is a leaf whose framework presentation children must not be visited.</summary>
function RuneWidgetIsLeaf(Node: TFmxObject): Boolean;
/// <summary>Add the native kind and descriptor, without replacing the containing object's ordinary layout and state.</summary>
function TryWriteRuneControl(C: TControl; Dest: TJSONObject): Boolean;

implementation

uses System.SysUtils, System.Math, System.Generics.Collections, RuneErrors;

type
  TSourceKind = (skSpec, skLink, skBadge, skProgress, skTime, skActivity, skRich, skCodeMemo, skMarkdownMemo);

  TWidgetBinding = class(TComponent)
  public
    Spec: TRuneControlSpec;
    Rich: TRuneRichSpec;
    Source: TSourceKind;
  end;

function FindBinding(C: TControl): TWidgetBinding;
var
  I: Integer;
begin
  Result := nil;
  if C = nil then
    Exit;
  for I := 0 to C.ComponentCount - 1 do
    if C.Components[I] is TWidgetBinding then
      Exit(TWidgetBinding(C.Components[I]));
end;

function IsConfiguredRuneControl(Node: TFmxObject): Boolean;
begin
  Result := False;
  if Node is TControl then
    Result := FindBinding(TControl(Node)) <> nil
end;

function IsContainer(K: TRuneControlKind): Boolean;
begin
  Result := K in [rckCard, rckAccordion, rckHoverCard, rckSheet, rckDrawer]
end;

function RuneWidgetIsLeaf(Node: TFmxObject): Boolean;
var
  P: TWidgetBinding;
begin
  Result := False;
  if not(Node is TControl) then
    Exit;
  P := FindBinding(TControl(Node));
  if P <> nil then
    Result := (P.Source in [skRich, skCodeMemo, skMarkdownMemo]) or not IsContainer(P.Spec.Kind)
end;

procedure AssignBinding(C: TControl; const Spec: TRuneControlSpec; Source: TSourceKind);
var
  P: TWidgetBinding;
  Temp: TRuneControlSpec;
begin
  if C = nil then
    raise ERuneSerializationError.Create('Cannot bind a nil FMX widget');
  if IsContainer(Spec.Kind) and not(C is TLayout) then
    raise ERuneSerializationError.Create('Author container widgets on a real TLayout with directly owned visual children');
  Temp := Spec;
  // Dynamic arrays are reference-counted but not copy-on-write.
  Temp.Options := Copy(Spec.Options, 0, Length(Spec.Options));
  Temp.Sections := Copy(Spec.Sections, 0, Length(Spec.Sections));
  Temp.ToWidgetJson; // validate before replacing the previous component binding
  P := FindBinding(C);
  if P = nil then
    P := TWidgetBinding.Create(C);
  P.Spec := Temp;
  P.Rich := Default (TRuneRichSpec);
  P.Source := Source;
end;

procedure ConfigureRuneControl(C: TControl; const Spec: TRuneControlSpec);
begin
  AssignBinding(C, Spec, skSpec)
end;

procedure ReadMemo(C: TControl; Source: TSourceKind; var R: TRuneRichSpec);
var
  M: TMemo;
  P, L: Integer;
begin
  if not(Source in [skCodeMemo, skMarkdownMemo]) then
    Exit;
  M := TMemo(C);
  if Source = skMarkdownMemo then
    R.Source := M.Text
  else
  begin
    R.Text := M.Text;
    R.ReadOnly := M.ReadOnly;
    R.Wrap := M.WordWrap;
    P := M.SelStart;
    L := M.SelLength;
    if (P < 0) or (L < 0) or (Int64(P) + L > Length(R.Text)) then
      raise ERuneSerializationError.Create('FMX memo has an invalid UTF-16 selection');
    R.Selection := TRuneCodeSelection.Make(Cardinal(P), Cardinal(P + L));
  end
end;

procedure BindRich(C: TControl; const S: TRuneRichSpec; Source: TSourceKind);
var
  P: TWidgetBinding;
  Temp: TRuneRichSpec;
begin
  if C = nil then
    raise ERuneSerializationError.Create('Missing rich widget source');
  if ((Source = skCodeMemo) and (S.Kind <> rrkCodeEditor)) or ((Source = skMarkdownMemo) and (S.Kind <> rrkMarkdown)) then
    raise ERuneSerializationError.Create('Wrong rich descriptor for this FMX memo');
  Temp := S;
  ReadMemo(C, Source, Temp);
  Temp.ToWidgetJson;
  Temp := Temp.Clone;
  P := FindBinding(C);
  if P = nil then
    P := TWidgetBinding.Create(C);
  P.Rich := Temp;
  P.Spec := Default (TRuneControlSpec);
  P.Source := Source;
end;

procedure ConfigureRuneRichControl(C: TControl; const Spec: TRuneRichSpec);
begin
  BindRich(C, Spec, skRich)
end;

procedure ConfigureRuneCodeMemo(Memo: TMemo; const Spec: TRuneRichSpec);
begin
  BindRich(Memo, Spec, skCodeMemo)
end;

procedure ConfigureRuneMarkdownMemo(Memo: TMemo; const Spec: TRuneRichSpec);
begin
  BindRich(Memo, Spec, skMarkdownMemo)
end;

procedure ConfigureRuneLink(Button: TButton; const Href: string);
begin
  if Button = nil then
    raise ERuneSerializationError.Create('Missing link button');
  AssignBinding(Button, TRuneControlSpec.Link(Button.Text, Href), skLink)
end;

procedure ConfigureRuneBadge(LabelControl: TLabel; Tone: TRuneBadgeTone);
begin
  if LabelControl = nil then
    raise ERuneSerializationError.Create('Missing badge label');
  AssignBinding(LabelControl, TRuneControlSpec.Badge(LabelControl.Text, Tone), skBadge)
end;

procedure ConfigureRuneProgressCircle(Bar: TProgressBar; const AccessibleLabel: string);
begin
  AssignBinding(Bar, TRuneControlSpec.ProgressCircle(AccessibleLabel, 0), skProgress)
end;

procedure ConfigureRuneTimeEdit(Edit: TTimeEdit; const AccessibleLabel: string);
begin
  AssignBinding(Edit, TRuneControlSpec.Time(AccessibleLabel, TRuneCivil.Empty), skTime)
end;

procedure ConfigureRuneActivityIndicator(Indicator: TAniIndicator; const AccessibleLabel: string; AsLoader: Boolean);
var
  S: TRuneControlSpec;
begin
  if AsLoader then
    S := TRuneControlSpec.Loader(AccessibleLabel)
  else
    S := TRuneControlSpec.Spinner(AccessibleLabel);
  AssignBinding(Indicator, S, skActivity);
end;

procedure ValidateChildren(C: TControl; const S: TRuneControlSpec);
var
  I: Integer;
  Child: TControl;
  Pending: TDictionary<string, Boolean>;
begin
  if IsContainer(S.Kind) and (S.Kind <> rckAccordion) then
    Exit;
  Pending := nil;
  try
    if S.Kind = rckAccordion then
    begin
      Pending := TDictionary<string, Boolean>.Create;
      for I := 0 to High(S.Sections) do
      begin
        if Pending.ContainsKey(S.Sections[I].ChildName) then
          raise ERuneSerializationError.CreateFmt('Accordion "%s": repeated body "%s"', [C.Name, S.Sections[I].ChildName]);
        Pending.Add(S.Sections[I].ChildName, True)
      end;
    end;
    for I := 0 to C.ControlsCount - 1 do
    begin
      Child := C.Controls[I];
      if not Child.Stored then
        Continue;
      if Pending = nil then
        raise ERuneSerializationError.CreateFmt('Rune widget leaf "%s" cannot own authored child "%s"', [C.Name, Child.Name]);
      if not Pending.ContainsKey(Child.Name) then
        raise ERuneSerializationError.CreateFmt('Accordion "%s": child "%s" must belong to exactly one section', [C.Name, Child.Name]);
      Pending.Remove(Child.Name);
    end;
    if (Pending <> nil) and (Pending.Count <> 0) then
      for I := 0 to High(S.Sections) do
        if Pending.ContainsKey(S.Sections[I].ChildName) then
          raise ERuneSerializationError.CreateFmt('Accordion "%s": missing direct child "%s"', [C.Name, S.Sections[I].ChildName]);
  finally
    Pending.Free
  end;
end;

function TryWriteRuneControl(C: TControl; Dest: TJSONObject): Boolean;
var
  P: TWidgetBinding;
  S: TRuneControlSpec;
  Rich: TRuneRichSpec;
  W: string;
  O: TJSONValue;
  H, M, Sec, MS: Word;
  E: TTimeEdit;
  Bar: TProgressBar;
  I: Integer;
begin
  P := FindBinding(C);
  Result := P <> nil;
  if not Result then
    Exit;
  if Dest = nil then
    raise ERuneSerializationError.Create('Missing Rune widget destination');
  if P.Source in [skRich, skCodeMemo, skMarkdownMemo] then
  begin
    for I := 0 to C.ControlsCount - 1 do
      if C.Controls[I].Stored then
        raise ERuneSerializationError.CreateFmt('Rich widget "%s" is a leaf; refusing to discard child "%s"', [C.Name, C.Controls[I].Name]);
    Rich := P.Rich;
    ReadMemo(C, P.Source, Rich);
    W := Rich.ToWidgetJson;
  end
  else
  begin
    S := P.Spec;
    ValidateChildren(C, S);
    case P.Source of
      skLink:
        S.LabelText := TButton(C).Text;
      skBadge:
        S.LabelText := TLabel(C).Text;
      skActivity:
        S.Running := C.Enabled;
      skProgress:
        begin
          Bar := TProgressBar(C);
          if not(Bar.Max > Bar.Min) then
            raise ERuneSerializationError.Create('Invalid FMX progress domain');
          S.Progress := (Double(Bar.Value) - Bar.Min) / (Double(Bar.Max) - Bar.Min)
        end;
      skTime:
        begin
          E := TTimeEdit(C);
          if E.UseNowTime or E.ReadOnly or (E.ShowCheckBox and not E.IsChecked) then
            raise ERuneSerializationError.Create('TimeEdit running-clock, read-only and unchecked modes are not editable Rune time fields');
          if E.IsEmpty then
            S.Value := TRuneCivil.Empty
          else
          begin
            DecodeTime(E.Time, H, M, Sec, MS);
            S.Value := TRuneCivil.Time(H, M, Sec)
          end;
        end;
    end;
    W := S.ToWidgetJson
  end;
  O := TJSONObject.ParseJSONValue(W);
  try
    if not(O is TJSONObject) then
      raise ERuneSerializationError.Create('Invalid prepared Rune widget descriptor');
    Dest.AddPair('kind', 'widget');
    Dest.AddPair('widget', O);
    O := nil;
  finally
    O.Free
  end;
end;

initialization

RegisterFmxClasses([TRuneWidgetLayout]);

end.
