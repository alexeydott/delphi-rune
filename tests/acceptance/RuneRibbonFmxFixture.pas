// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneRibbonFmxFixture;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}
procedure TestRuneRibbonProjection;

implementation

uses System.SysUtils, System.Classes, System.JSON, System.Types, System.UITypes, System.Generics.Collections,
  FMX.Forms, FMX.Controls, FMX.Types, FMX.Layouts, FMX.Edit, RuneErrors, RuneBridge,
  RuneRibbon, RuneRibbonFmx, FmxToRuneJson;

procedure Check(OK: Boolean; const Detail: string);
begin
  if not OK then
    raise Exception.Create(Detail)
end;

procedure TestRuneRibbonProjection;
const
  Xml = '<customUI><ribbon><tabs><tab id="home" label="Home"/></tabs></ribbon></customUI>';
var
  Form: TForm;
  Layout: TRuneRibbonLayout;
  Plain: TLayout;
  Edit, Invalid: TEdit;
  S, Before: string;
  Root: TJSONObject;
  N: TJSONValue;
  FoundRibbon, FoundEdit, FoundPlain, Rejected: Boolean;
  Host: PRuneHost;
  R: TRuneRibbon;
  U: UTF8String;
begin
  Form := TForm.CreateNew(nil);
  try
    Form.Name := 'Document';
    Layout := TRuneRibbonLayout.Create(Form);
    Layout.Name := 'MainRibbon';
    Layout.Parent := Form;
    Layout.Height := 132;
    Layout.Align := TAlignLayout.Top;
    Plain := TLayout.Create(Form);
    Plain.Name := 'ExtraRibbon';
    Plain.Parent := Form;
    Plain.Tag := 47;
    Plain.Anchors := [TAnchorKind.akTop, TAnchorKind.akRight];
    ConfigureRuneRibbon(Plain);
    ConfigureRuneRibbon(Plain);
    Edit := TEdit.Create(Form);
    Edit.Name := 'BodyEdit';
    Edit.Parent := Form;
    Edit.Text := 'Preserve me';
    S := SerializeFormToRuneJson(Form, True);
    Root := TJSONObject.ParseJSONValue(S) as TJSONObject;
    try
      FoundRibbon := False;
      FoundEdit := False;
      FoundPlain := False;
      for N in Root.GetValue<TJSONArray>('children') do
      begin
        if N.GetValue<string>('name') = Layout.Name then
          FoundRibbon := (N.GetValue<string>('kind') = 'ribbon') and (N.GetValue<string>('align') = 'top') and (N.GetValue<Double>('h') = 132) and ((N as TJSONObject).GetValue('children') = nil)
        else if N.GetValue<string>('name') = Plain.Name then
          FoundPlain := (N.GetValue<string>('kind') = 'ribbon') and N.GetValue<Boolean>('anchors.right') and not N.GetValue<Boolean>('anchors.left')
        else if N.GetValue<string>('name') = Edit.Name then
          FoundEdit := N.GetValue<string>('kind') = 'edit';
      end;
      Check(FoundRibbon and FoundEdit and FoundPlain and (Plain.Tag = 47), 'Ribbon projection lost bounds, alignment, anchors or sibling edit');
    finally
      Root.Free
    end;
    Host := rune_host_create(nil, nil);
    Check(Host <> nil, 'create projection host');
    try
      U := UTF8Encode(S);
      CheckRune('load FMX projection', rune_bridge_load_tree(Host, PAnsiChar(U)));
      Before := ReadRuneEditJson(Host, 'BodyEdit');
      R := TRuneRibbon.Create(Host, Layout.Name);
      try
        R.LoadXml(Xml);
        Check(R.ReadState.ActiveTab = 'home', 'projected ribbon did not accept XML')
      finally
        R.Free
      end;
      Check(ReadRuneEditJson(Host, 'BodyEdit') = Before, 'sibling edit lost in projected ribbon import');
    finally
      rune_host_destroy(Host)
    end;
    Invalid := TEdit.Create(Form);
    Invalid.Name := 'MustNotDisappear';
    Invalid.Parent := Layout;
    Rejected := False;
    try
      SerializeFormToRuneJson(Form, True)
    except
      on E: ERuneSerializationError do
        Rejected := (Pos('MustNotDisappear', E.Message) > 0)
    end;
    Check(Rejected, 'authored child silently dropped by Ribbon projection');
  finally
    Form.Free
  end;
end;

end.
