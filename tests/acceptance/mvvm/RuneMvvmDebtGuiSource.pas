// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneMvvmDebtGuiSource;
{$IFDEF FPC}{$mode delphi}{$H+}{$ENDIF}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses {$IFDEF FPC}Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls{$ELSE}
    System.Classes, System.SysUtils, Vcl.Forms, Vcl.Controls, Vcl.StdCtrls, Vcl.ExtCtrls{$ENDIF},
  RuneProjection, RuneProjectionAdapters, RuneHostController;

type
  // An implementation-only native child; its intentionally instrumented
  // protected getter must never be reached by the projection.
  TDomainProtectedChild = class(TEdit)
  private
    function ReadProtectedText: TCaption;
  published
    property Text: TCaption read ReadProtectedText;
  end;

  // Deliberately unrelated to stock edit/button classes. Application owns business actions.
  TDomainAction = class(TCustomControl)
  public
    Display: UnicodeString;
    OnInvoke: TNotifyEvent;
    Internal: TDomainProtectedChild;
    procedure MakeInternal;
    procedure Invoke;
  end;

  TDomainEditor = class(TCustomControl)
  public
    Value: UnicodeString;
    OnValue: TNotifyEvent;
    procedure AssignInput(const S: UnicodeString);
  end;

  TUnexpectedAction = class(TDomainAction);

  TActionAdapter = class(TRuneProjectionCompoundLeafAdapter)
  public
    function AcceptInternalChild(Source, Child: TComponent): Boolean; override;
    function Capture(Source: TComponent; out State: TRuneProjectionLeafState; out UnsupportedProperty, Reason: UnicodeString): Boolean; override;
    function Press(Source: TComponent): Boolean; override;
  end;

  TEditorAdapter = class(TRuneProjectionLeafAdapter)
  public
    function Capture(Source: TComponent; out State: TRuneProjectionLeafState; out UnsupportedProperty, Reason: UnicodeString): Boolean; override;
    function ChangeText(Source: TComponent; const Text: UnicodeString): Boolean; override;
  end;

  TDebtSource = class
  private
    FCustom: Boolean;
    procedure EditChange(Sender: TObject);
    procedure Invoke(Sender: TObject);
    procedure DockChange(Sender: TObject);
    function Px(N: Integer): Integer;
    procedure BuildCustom;
    procedure BuildDock;
  public
    Blueprint: TForm;
    Editor: TDomainEditor;
    Action: TDomainAction;
    Summary: TLabel;
    Dock, Body: TPanel;
    Edit: TEdit;
    Calls, Changes, WrongSenders, Rejected, ChildReplacements: Integer;
    constructor Create(Custom: Boolean; InitiallyHidden: Boolean = False);
    destructor Destroy; override;
    procedure Load(Doc: TRuneHostController);
    procedure TryUnknown(Doc: TRuneHostController);
    procedure HideOrShowDock(Doc: TRuneHostController);
    procedure ReplaceImplementationChild;
    function ProtectedTextReads: Integer;
  end;

implementation

uses RuneErrors, {$IFDEF FPC}LclToRuneJson{$ELSE}VclToRuneJson{$ENDIF};

var
  ImplementationTextReads: Integer;

function TDomainProtectedChild.ReadProtectedText: TCaption;
begin
  Inc(ImplementationTextReads);
  Result := TEdit(Self).Text
end;

procedure TDomainAction.MakeInternal;
begin
  Internal := TDomainProtectedChild.Create(Self);
  Internal.Parent := Self;
  Internal.Name := 'ImplementationSecret';
  Internal.PasswordChar := '*';
  Internal.TabStop := False;
  TEdit(Internal).Text := 'NATIVE PRIVATE CHILD';
  Internal.SetBounds(0, 0, 24, 24)
end;

procedure TDomainAction.Invoke;
begin
  if Assigned(OnInvoke) then
    OnInvoke(Self)
end;

procedure TDomainEditor.AssignInput(const S: UnicodeString);
var
  I, N: Integer;
  Clean: UnicodeString;
begin
  if S = Value then
    Exit;
  SetLength(Clean, Length(S));
  N := 0;
  for I := 1 to Length(S) do
    if S[I] <> '!' then
    begin
      Inc(N);
      Clean[N] := S[I]
    end;
  SetLength(Clean, N);
  Value := WideUpperCase(Clean);
  if Assigned(OnValue) then
    OnValue(Self);
end;

function TActionAdapter.AcceptInternalChild(Source, Child: TComponent): Boolean;
begin
  Result := (Child = TDomainAction(Source).Internal) and (Child.ClassType = TDomainProtectedChild)
end;

function TActionAdapter.Capture(Source: TComponent; out State: TRuneProjectionLeafState; out UnsupportedProperty, Reason: UnicodeString): Boolean;
begin
  State := Default (TRuneProjectionLeafState);
  UnsupportedProperty := '';
  Reason := '';
  State.Kind := rpkButton;
  State.Text := TDomainAction(Source).Display;
  Result := True;
end;

function TActionAdapter.Press(Source: TComponent): Boolean;
begin
  TDomainAction(Source).Invoke;
  Result := True
end;

function TEditorAdapter.Capture(Source: TComponent; out State: TRuneProjectionLeafState; out UnsupportedProperty, Reason: UnicodeString): Boolean;
begin
  State := Default (TRuneProjectionLeafState);
  UnsupportedProperty := '';
  Reason := '';
  State.Kind := rpkEdit;
  State.Text := TDomainEditor(Source).Value;
  Result := True;
end;

function TEditorAdapter.ChangeText(Source: TComponent; const Text: UnicodeString): Boolean;
begin
  TDomainEditor(Source).AssignInput(Text);
  Result := True
end;

function TDebtSource.Px(N: Integer): Integer;
begin
  Result := Round(N * Blueprint.PixelsPerInch / 96)
end;

constructor TDebtSource.Create(Custom: Boolean; InitiallyHidden: Boolean);
begin
  inherited Create;
  FCustom := Custom;
  Blueprint := TForm.CreateNew(nil);
  Blueprint.Name := 'Fixture';
  Blueprint.ClientWidth := Px(480);
  Blueprint.ClientHeight := Px(300);
  if Custom then
    BuildCustom
  else
  begin
    BuildDock;
    if InitiallyHidden then
      Dock.Visible := False
  end;
end;

destructor TDebtSource.Destroy;
begin
  Blueprint.Free;
  inherited Destroy
end;

procedure TDebtSource.BuildCustom;
begin
  Editor := TDomainEditor.Create(Blueprint);
  Editor.Name := 'Field';
  Editor.Parent := Blueprint;
  Editor.SetBounds(Px(12), Px(12), Px(240), Px(32));
  Editor.TabStop := True;
  Editor.Value := 'A';
  Editor.OnValue := EditChange;
  Action := TDomainAction.Create(Blueprint);
  Action.Name := 'Action';
  Action.Parent := Blueprint;
  Action.SetBounds(Px(12), Px(105), Px(150), Px(35));
  Action.TabStop := True;
  Action.Display := 'Invoke';
  Action.Enabled := False;
  Action.OnInvoke := Invoke;
  Action.MakeInternal;
  Summary := TLabel.Create(Blueprint);
  Summary.Name := 'Summary';
  Summary.Parent := Blueprint;
  Summary.AutoSize := False;
  Summary.SetBounds(Px(12), Px(58), Px(440), Px(28));
  Summary.Caption := 'Draft A';
end;

procedure TDebtSource.EditChange(Sender: TObject);
begin
  Inc(Changes);
  if Sender <> Editor then
    Inc(WrongSenders);
  Action.Enabled := Length(Editor.Value) > 1;
  Summary.Caption := {$IFDEF FPC}UTF8Encode('Draft ' + Editor.Value){$ELSE}'Draft ' + Editor.Value{$ENDIF};
end;

procedure TDebtSource.Invoke(Sender: TObject);
begin
  Inc(Calls);
  if Sender <> Action then
    Inc(WrongSenders);
  Summary.Caption := {$IFDEF FPC}UTF8Encode('Saved ' + Editor.Value){$ELSE}'Saved ' + Editor.Value{$ENDIF};
  Action.Display := 'Saved';
  Action.Enabled := False;
end;

procedure TDebtSource.BuildDock;
var
  L: TLabel;
begin
  Dock := TPanel.Create(Blueprint);
  Dock.Name := 'Dock';
  Dock.Parent := Blueprint;
  Dock.BevelOuter := bvNone;
  Dock.BevelInner := bvNone;
  Dock.BorderWidth := 0;
  Dock.Caption := '';
  Dock.Height := Px(60);
  Dock.Align := alTop;
  L := TLabel.Create(Blueprint);
  L.Name := 'DockCaption';
  L.Parent := Dock;
  L.AutoSize := False;
  L.SetBounds(Px(12), Px(12), Px(210), Px(28));
  L.Caption := 'Docked area';
  Body := TPanel.Create(Blueprint);
  Body.Name := 'Body';
  Body.Parent := Blueprint;
  Body.Caption := '';
  Body.BevelOuter := bvNone;
  Body.BevelInner := bvNone;
  Body.BorderWidth := 0;
  // A programmatic hidden GTK form does not eagerly resolve alClient. Like a streamed
  // LFM, author the initial panel bounds before specifying a child's anchor baseline.
  Body.SetBounds(0, Px(60), Px(480), Px(240));
  Body.Align := alClient;
  Edit := TEdit.Create(Blueprint);
  Edit.Name := 'Field';
  Edit.Parent := Body;
  Edit.AutoSize := False;
  Edit.SetBounds(Px(12), Px(12), Px(420), Px(32));
  Edit.Anchors := [akLeft, akTop, akRight];
  Edit.Text := 'ABCDEF';
  Edit.OnChange := DockChange;
  Summary := TLabel.Create(Blueprint);
  Summary.Name := 'Summary';
  Summary.Parent := Body;
  Summary.AutoSize := False;
  Summary.SetBounds(Px(12), Px(65), Px(420), Px(28));
  Summary.Caption := 'Current: ABCDEF';
end;

procedure TDebtSource.DockChange(Sender: TObject);
begin
  Inc(Changes);
  if Sender <> Edit then
    Inc(WrongSenders);
  Summary.Caption := 'Current: ' + Edit.Text;
end;

procedure TDebtSource.Load(Doc: TRuneHostController);
var
  Registry: TRuneProjectionAdapters;
begin
  if FCustom then
  begin
    Registry := TRuneProjectionAdapters.Create;
    try
      Registry.RegisterAdapter(TDomainAction, TActionAdapter.Create);
      Registry.RegisterAdapter(TDomainEditor, TEditorAdapter.Create);
{$IFDEF FPC}LoadLclForm{$ELSE}LoadVclForm{$ENDIF}(Doc, Blueprint, '', rpmFixed, psAfterSourceEvent, Registry);
    finally
      Registry.Free
    end;
  end
  else
  begin
{$IFNDEF FPC}PrepareVclProjectionLayout(Blueprint); {$ENDIF}
{$IFDEF FPC}LoadLclForm{$ELSE}LoadVclForm{$ENDIF}(Doc, Blueprint, '', rpmResponsive, psAfterSourceEvent);
  end;
end;

procedure TDebtSource.TryUnknown(Doc: TRuneHostController);
var
  Candidate: TForm;
  NewAction: TUnexpectedAction;
  Registry: TRuneProjectionAdapters;
  Before: UInt64;
begin
  Before := Doc.Generation;
  Candidate := TForm.CreateNew(nil);
  try
    NewAction := TUnexpectedAction.Create(Candidate);
    NewAction.Name := 'ExtraClass';
    NewAction.Parent := Candidate;
    Registry := TRuneProjectionAdapters.Create;
    try
      Registry.RegisterAdapter(TDomainAction, TActionAdapter.Create);
      try
{$IFDEF FPC}LoadLclForm{$ELSE}LoadVclForm{$ENDIF}(Doc, Candidate, '', rpmFixed, psAfterSourceEvent, Registry);
      except
        on ERuneSerializationError do
          Inc(Rejected)
      end;
    finally
      Registry.Free
    end;
  finally
    Candidate.Free
  end;
  if (Rejected <> 1) or (Before <> Doc.Generation) then
    raise Exception.Create('Unregistered derived class replaced the existing projection');
end;

function TDebtSource.ProtectedTextReads: Integer;
begin
  Result := ImplementationTextReads
end;

procedure TDebtSource.ReplaceImplementationChild;
begin
  if not FCustom then
    raise Exception.Create('Compound source required');
  Action.Internal.Free;
  Action.MakeInternal;
  Inc(ChildReplacements)
end;

procedure TDebtSource.HideOrShowDock(Doc: TRuneHostController);
begin
  Dock.Visible := not Dock.Visible;
  Doc.RefreshProjection;
end;

end.
