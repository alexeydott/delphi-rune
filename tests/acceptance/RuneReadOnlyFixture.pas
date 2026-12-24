// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneReadOnlyFixture;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}
/// <summary>Check publication of read-only fields and rejection of protected edit text by the FMX exporter.</summary>
procedure TestRuneFieldPolicies;
/// <summary>Check that an authored single-line UTF-16 limit is exported separately from text.</summary>
procedure TestRuneEditLength;

implementation

uses System.SysUtils, System.JSON, System.Generics.Collections, FMX.Types, FMX.Text, FMX.Forms, FMX.Edit, FMX.DateTimeCtrls,
  FMX.NumberBox, FmxToRuneJson, RuneErrors;

procedure TestRuneFieldPolicies;
const
  SyntheticText = 'synthetic-probe-only';
var
  F: TForm;
  D: TDateEdit;
  N, FloatN: TNumberBox;
  E: TEdit;
  J: TJSONObject;
  Child: TJSONValue;
  ReadOnlyN, ReadOnlyD, IntegerN, FloatOK, Rejected: Boolean;
begin
  F := TForm.CreateNew(nil);
  try
    F.Name := 'FieldPolicy';
    N := TNumberBox.Create(F);
    N.Name := 'NumberPolicy';
    N.Parent := F;
    N.Min := 0;
    N.Max := 100;
    N.HorzIncrement := 1;
    N.Value := 12;
    N.ReadOnly := True;
    FloatN := TNumberBox.Create(F);
    FloatN.Name := 'DecimalField';
    FloatN.Parent := F;
    FloatN.Min := 0;
    FloatN.Max := 10;
    FloatN.ValueType := TNumValueType.Float;
    FloatN.HorzIncrement := 0.5;
    FloatN.Value := 1.5;
    D := TDateEdit.Create(F);
    D.Name := 'DatePolicy';
    D.Parent := F;
    D.ReadOnly := True;
    J := TJSONObject.ParseJSONValue(SerializeFormToRuneJson(F)) as TJSONObject;
    try
      ReadOnlyN := False;
      ReadOnlyD := False;
      IntegerN := False;
      FloatOK := False;
      for Child in J.GetValue<TJSONArray>('children') do
        if Child.GetValue<string>('name') = N.Name then
        begin
          ReadOnlyN := Child.GetValue<Boolean>('read_only', False);
          IntegerN := Child.GetValue<Boolean>('input.integer', False);
        end
        else if Child.GetValue<string>('name') = FloatN.Name then
          FloatOK := not Child.GetValue<Boolean>('input.integer', False) and (Child.GetValue<Double>('input.value') = 1.5)
        else if Child.GetValue<string>('name') = D.Name then
          ReadOnlyD := Child.GetValue<Boolean>('read_only', False);
      if not(IntegerN and FloatOK) then
        raise Exception.Create('FMX integer/float number modes were lost');
      if not(ReadOnlyN and ReadOnlyD) then
        raise Exception.Create('ReadOnly number/date flag was lost by the FMX exporter');
    finally
      J.Free
    end;
    E := TEdit.Create(F);
    E.Name := 'PrivateField';
    E.Parent := F;
    E.Password := True;
    E.Text := SyntheticText;
    Rejected := False;
    try
      SerializeFormToRuneJson(F);
    except
      on Problem: ERuneSerializationError do
      begin
        if Pos(SyntheticText, Problem.Message) <> 0 then
          raise Exception.Create('Diagnostic included the protected field value');
        Rejected := True;
      end;
    end;
    if not Rejected then
      raise Exception.Create('Password edit was accepted for a plain-text snapshot');
  finally
    F.Free
  end;
end;

procedure TestRuneEditLength;
var
  F: TForm;
  E: TEdit;
  J, Item: TJSONObject;
begin
  F := TForm.CreateNew(nil);
  try
    E := TEdit.Create(F);
    E.Name := 'Bounded';
    E.Parent := F;
    E.MaxLength := 2;
    E.Text := #$D83D#$DE00 + 'x';
    if E.Text <> #$D83D#$DE00 then
      raise Exception.Create('RAD Studio TEdit length is not two UTF-16 units for a surrogate pair');
    J := TJSONObject.ParseJSONValue(SerializeFormToRuneJson(F)) as TJSONObject;
    try
      Item := J.GetValue<TJSONArray>('children').Items[0] as TJSONObject;
      if (Item.GetValue<Integer>('max_length', 0) <> 2) or (Item.GetValue<string>('text') <> E.Text) then
        raise Exception.Create('The single-line FMX length budget or text was lost');
    finally
      J.Free
    end;
  finally
    F.Free
  end;
end;

end.
