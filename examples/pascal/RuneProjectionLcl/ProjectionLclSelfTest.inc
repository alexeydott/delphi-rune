// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
{ Negative and headless checks entered only by --self-test. }
procedure TProjectionDemo.SelfTest;
var
  T, P: TLclRuneProjection;
  S: UnicodeString;
  E: TEdit;
  B, B2: TButton;
  O1, O2: TComponent;
  Combo: TComboBox;
  X0, Y0, W0, H0, Ed0, Toggle0: Integer;
  Buf: UTF8String;
  W: PGtkEntry;
  SaveName: string;
  procedure Rejects(const Reason: UnicodeString);
  var
    Z: TLclRuneProjection;
    I: Integer;
    DidRaise, Matched: Boolean;
    Discard: UnicodeString;
  begin
    Z := TLclRuneProjection.CreateProjection(F);
    try
      Matched := False;
      DidRaise := False;
      try
        Discard := Z.ToJson;
        Need(Discard = '', 'partial JSON was published')
      except
        on ERuneSerializationError do
          DidRaise := True
      end;
      for I := 0 to Z.DiagnosticCount - 1 do
      begin
        if Z.Diagnostics[I].Code = Reason then
          Matched := True;
        Need(Pos('private-projection-marker', Z.Diagnostics[I].MessageText) = 0, 'sensitive value leaked in diagnostic');
      end;
      Need(DidRaise and Matched, 'missing rejection: ' + UTF8Encode(Reason));
      Need(not Z.DispatchRuneEvent('Apply', 'press', '{}'), 'partial projection dispatched button');
    finally
      Z.Free
    end;
  end;

begin
  X0 := F.Draft.Left;
  Y0 := F.Draft.Top;
  W0 := F.Draft.Width;
  H0 := F.Draft.Height;
  Ed0 := F.Edits;
  Toggle0 := F.Toggles;
  F.Draft.PasswordChar := '*';
  F.Draft.Text := 'private-projection-marker';
  try
    Rejects('protected-edit')
  finally
    F.Draft.PasswordChar := #0;
    F.Draft.EchoMode := emNormal;
    F.Draft.Text := 'Blueprint title'
  end;
  F.Draft.EchoMode := emNone;
  try
    Rejects('protected-edit')
  finally
    F.Draft.EchoMode := emNormal
  end;
  E := TEdit.Create(nil);
  try
    E.Parent := F.HiddenGroup;
    E.Name := 'NativeMasked';
    E.Text := 'private-projection-marker';
    E.HandleNeeded;
    Need(E.HandleAllocated and GTK_IS_ENTRY(PGtkWidget(E.Handle)), 'LCL edit uses unexpected native widget');
    W := PGtkEntry(E.Handle);
    gtk_entry_set_visibility(W, False);
    try
      Rejects('protected-edit')
    finally
      gtk_entry_set_visibility(W, True)
    end;
  finally
    E.Free
  end;
  Combo := TComboBox.Create(nil);
  try
    Combo.Parent := F.HiddenGroup;
    Rejects('unsupported-class')
  finally
    Combo.Free
  end;
  F.Included.AllowGrayed := True;
  try
    Rejects('unsupported-property')
  finally
    F.Included.AllowGrayed := False
  end;
  O1 := TComponent.Create(nil);
  O2 := TComponent.Create(nil);
  try
    B := TButton.Create(O1);
    B.Name := 'SameID';
    B.Parent := F.Body;
    B2 := TButton.Create(O2);
    B2.Name := 'sAMeid';
    B2.Parent := F.HiddenGroup;
    Rejects('duplicate-id');
  finally
    O1.Free;
    O2.Free
  end;
  SaveName := F.Heading.Caption;
  F.Heading.Caption := #255'bad';
  try
    Rejects('invalid-utf8')
  finally
    F.Heading.Caption := SaveName
  end;
  F.Apply.Default := True;
  try
    Rejects('unsupported-property')
  finally
    F.Apply.Default := False
  end;
  B := TButton.Create(nil);
  try
    B.Parent := F.Body;
    T := TLclRuneProjection.CreateProjection(F, 'PaneA');
    try
      S := T.ToJson;
      Need((SerializeLclFormToRuneJson(F, 'PaneA') = S) and (S = T.ToJson) and (Pos('PaneA/Draft', S) > 0) and (Pos('PaneA/@root%2F', S) > 0), 'scoped stable/anonymous identity');
      Need(T.SourceInfo(T.FindWireId('PaneA/Draft')).SourceName = 'Draft', 'source map incorrect');
    finally
      T.Free
    end;
  finally
    B.Free
  end;
  Need((X0 = F.Draft.Left) and (Y0 = F.Draft.Top) and (W0 = F.Draft.Width) and (H0 = F.Draft.Height), 'projection mutated source geometry');
  BaseEdits := F.Edits;
  BaseToggles := F.Toggles;
  Publish;
  P := TLclRuneProjection.CreateProjection(F, '', Mode);
  try
    Need(not P.DispatchRuneEvent('HiddenButton', 'press', '{}'), 'hidden native descendant pressed');
    Need(not P.DispatchRuneEvent('BlockedButton', 'press', '{}'), 'disabled native descendant pressed');
    Need(not P.DispatchRuneEvent('draft', 'change', '{"text":"X"}'), 'case-folded wire dispatch');
    Need(not P.DispatchRuneEvent('Draft', 'change', '{"text":3}'), 'bad edit payload');
    Need(not P.DispatchRuneEvent('Draft', 'change', '{"text":"x\ny"}'), 'newline accepted');
    Need(not P.DispatchRuneEvent('Draft', 'change', 'not-json'), 'bad JSON accepted');
    Need(not P.DispatchRuneEvent('Draft', 'change', '{"text":"x"} false'), 'trailing payload accepted');
    Need(not P.DispatchRuneEvent('Draft', 'change', '{"text":"x","text":"y"}'), 'ambiguous duplicate accepted');
    Need(not P.DispatchRuneEvent('Draft', 'change', '{"text":"a\u0000b"}'), 'escaped NUL accepted');
    Need(not P.DispatchRuneEvent('Draft', 'change', '{"text":"\ud800"}'), 'dangling surrogate accepted');
    F.Draft.ReadOnly := True;
    try
      Need(not P.DispatchRuneEvent('Draft', 'change', '{"text":"bad"}'), 'readonly target changed')
    finally
      F.Draft.ReadOnly := False
    end;
    B := F.Apply;
    SaveName := B.Name;
    B.Name := 'Renamed';
    try
      Need(not P.DispatchRuneEvent('Apply', 'press', '{}'), 'stale renamed target invoked')
    finally
      B.Name := SaveName
    end;
    Need((Ed0 <= F.Edits) and (Toggle0 = F.Toggles) and (BaseEdits = F.Edits), 'invalid payload or scan invoked handlers');
    try
      Host.Press('HiddenButton');
      Need(False, 'bridge accepted hidden press')
    except
      on ERuneBridgeError do;
    end;
    try
      Host.Press('BlockedButton');
      Need(False, 'bridge accepted disabled press')
    except
      on ERuneBridgeError do;
    end;
    Preview('before.png');
    Buf := 'ABI αβ';
    Need(P.DispatchRuneEvent('Draft', 'change', '{"text":"ABI αβ"}'), 'typed Unicode edit rejected');
    Host.CheckCallbackError;
    Need((F.Draft.Text = Buf) and (F.Edits - BaseEdits = 1), 'ordinary native edit notification not exactly once: ' + IntToStr(F.Edits - BaseEdits) + ' text ' + F.Draft.Text);
    Need(P.DispatchRuneEvent('Draft', 'change', '{"text":"ABI αβ"}') and (F.Edits - BaseEdits = 1), 'duplicate native edit');
    Need(P.DispatchRuneEvent('Included', 'change', '{"checked":true}') and (F.Toggles - BaseToggles = 1), 'native checkbox did not notify exactly once');
    Need(P.DispatchRuneEvent('Included', 'change', '{"checked":true}') and (F.Toggles - BaseToggles = 1), 'duplicate checkbox change');
    Host.Press('Apply');
    Host.CheckCallbackError;
    Need((F.Applies = 1) and (F.Details.Caption = 'Applied: ' + Buf), 'native compiled button handler failed');
    Need((F.Shows = 0) and not F.Visible and not F.Showing and (F.Forbidden = 0), 'source form shown or forbidden handler invoked');
    Preview('after.png');
    B := TButton.Create(nil);
    B.Parent := F.Body;
    B.Name := 'Ephemeral';
    T := TLclRuneProjection.CreateProjection(F);
    try
      B.Free;
      Need(not T.DispatchRuneEvent('Ephemeral', 'press', '{}'), 'released target was dispatched');
    finally
      T.Free
    end;
  finally
    P.Free
  end;
  State;
  Writeln('PASS: trusted compiled LFM, exact typed events, source lifecycle, checked Rune rendering');
end;
