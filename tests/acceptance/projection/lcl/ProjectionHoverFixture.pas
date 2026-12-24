// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit ProjectionHoverFixture;

{$mode objfpc}{$H+}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses Classes, Forms, Controls, StdCtrls, ExtCtrls, RuneHostController;

type
  TProjectionHoverForm = class(TForm)
    Field: TEdit;
    Commit: TButton;
    Flag: TCheckBox;
    Guide: TLabel;
    Group: TPanel;
    procedure LeafEnter(Sender: TObject);
    procedure LeafLeave(Sender: TObject);
    procedure Command(Sender: TObject);
  private
    Projected: Boolean;
    procedure LogLeaf(const EventName: string; Sender: TObject);
    procedure Unclaimed(Sender: TObject; const Event: TRuneHostEvent);
  end;

procedure RunHoverFixture(const Mode, TraceFile: string);
procedure RunShortcutFixture(const Mode, TraceFile: string);
procedure RunUpdateFixture(const Mode, TraceFile: string);

implementation

uses SysUtils, RuneBridge, RuneProjection, LclToRuneJson, ActnList, LCLType, Menus;

{$R *.lfm}

procedure TProjectionHoverForm.LogLeaf(const EventName: string; Sender: TObject);
begin
  if (Sender <> Field) and (Sender <> Commit) and (Sender <> Flag) and (Sender <> Guide) then
    raise Exception.Create('Projected callback has the wrong source identity');
  if Projected and Showing then
    raise Exception.Create('The hidden LFM became visible');
  WriteLn(EventName, ' ', TControl(Sender).Name);
  Flush(Output)
end;

procedure TProjectionHoverForm.LeafEnter(Sender: TObject);
begin
  LogLeaf('ENTER', Sender)
end;

procedure TProjectionHoverForm.LeafLeave(Sender: TObject);
begin
  LogLeaf('LEAVE', Sender)
end;

procedure TProjectionHoverForm.Command(Sender: TObject);
begin
  LogLeaf('ACTION', Sender)
end;

procedure TProjectionHoverForm.Unclaimed(Sender: TObject; const Event: TRuneHostEvent);
begin
  WriteLn('FALLBACK ', UTF8Encode(Event.ControlId), ' ', UTF8Encode(Event.Kind));
  Flush(Output)
end;

procedure RunHoverFixture(const Mode, TraceFile: string);
var
  F: TProjectionHoverForm;
  H: TRuneHostController;
  M: TRuneProjectionMode;
  Trace: TFileStream;
begin
  Trace := TFileStream.Create(TraceFile, fmCreate);
  Trace.Free;
  if Mode = '--hover-native' then
  begin
    // Same mapped library identity as the independent projected runs, but GTK draws the form and delivers events.
    LoadBridgeLib;
    Application.ShowMainForm := True;
    Application.CreateForm(TProjectionHoverForm, F);
    try
      WriteLn('SOURCE_PPI ', F.PixelsPerInch);
      Flush(Output);
      Application.Run
    finally
      F.Free
    end;
    Exit
  end;
  if Mode = '--hover-fixed' then
    M := rpmFixed
  else if Mode = '--hover-responsive' then
    M := rpmResponsive
  else
    raise Exception.Create('Unknown hover fixture mode');
  F := TProjectionHoverForm.Create(nil);
  try
    F.Projected := True;
    WriteLn('SOURCE_PPI ', F.PixelsPerInch);
    Flush(Output);
    H := TRuneHostController.Create(nil);
    try
      H.OnControlEvent := @F.Unclaimed;
      LoadLclForm(H, F, '', M);
      H.RunStandalone('LCL leaf boundaries', 480, 240);
      H.CheckCallbackError;
      if F.Showing then
        raise Exception.Create('The source form was shown')
    finally
      H.Free
    end
  finally
    F.Free
  end
end;

type
  TShortcutObserver = class(TComponent)
    procedure Invoked(Sender: TObject);
  end;

procedure TShortcutObserver.Invoked(Sender: TObject);
begin
  WriteLn('SHORTCUT ', TComponent(Sender).Name);
  Flush(Output)
end;

procedure RunShortcutFixture(const Mode, TraceFile: string);
var
  F: TProjectionHoverForm;
  H: TRuneHostController;
  M: TRuneProjectionMode;
  L: TActionList;
  A: TAction;
  O: TShortcutObserver;
  S: TFileStream;
  Native: Boolean;
begin
  Native := Mode = '--action-native';
  O := TShortcutObserver.Create(nil);
  try
    if Native then
    begin
      // The shared private-X11 Window driver attests the exact SDK module in
      // every process. GTK handles these keys itself; no Rune host is created.
      LoadBridgeLib;
      S := TFileStream.Create(TraceFile, fmCreate);
      S.Free;
      Application.ShowMainForm := True;
      Application.CreateForm(TProjectionHoverForm, F)
    end
    else
      F := TProjectionHoverForm.Create(nil);
    try
      L := TActionList.Create(F);
      L.Name := 'DocumentActions';
      A := TAction.Create(O);
      A.Name := 'ExportAction';
      A.ActionList := L;
      A.OnExecute := @O.Invoked;
      A.ShortCut := ShortCut(VK_F8, []);
      A.SecondaryShortCuts.Add('F9');
      if Native then
        Application.Run
      else
      begin
        if Mode = '--action-fixed' then
          M := rpmFixed
        else if Mode = '--action-responsive' then
          M := rpmResponsive
        else
          raise Exception.Create('Unknown action test mode');
        H := TRuneHostController.Create(nil);
        try
          LoadLclForm(H, F, '', M);
          raise Exception.Create('Unmapped native action shortcut unexpectedly accepted')
        finally
          H.Free
        end
      end
    finally
      F.Free
    end
  finally
    O.Free
  end
end;

type
  TActionUpdateWitness = class(TComponent)
  public
    Form: TProjectionHoverForm;
    A: TAction;
    Updates: Integer;
    procedure RunAction(Sender: TObject);
    procedure RefreshAction(Sender: TObject);
    procedure RefreshList(Action: TBasicAction; var Handled: Boolean);
  end;

procedure TActionUpdateWitness.RunAction(Sender: TObject);
begin
  WriteLn('ACTION_EXECUTE ', Form.Field.Text);
  Flush(Output)
end;

procedure TActionUpdateWitness.RefreshAction(Sender: TObject);
var
  Want: Boolean;
begin
  Inc(Updates);
  Want := Form.Field.Text = 'ready';
  if A.Enabled <> Want then
  begin
    A.Enabled := Want;
    WriteLn('ACTION_ENABLED ', Ord(Want));
    Flush(Output)
  end
end;

procedure TActionUpdateWitness.RefreshList(Action: TBasicAction; var Handled: Boolean);
begin
  if Action = A then
  begin
    RefreshAction(Action);
    Handled := True
  end
end;

procedure RunUpdateFixture(const Mode, TraceFile: string);
var
  F: TProjectionHoverForm;
  H: TRuneHostController;
  M: TRuneProjectionMode;
  OldApp: TActionEvent;
  L: TActionList;
  W: TActionUpdateWitness;
  S: TFileStream;
  Native, Normal: Boolean;
begin
  Native := Pos('--update-native-', Mode) = 1;
  Normal := Pos('-normal', Mode) > 0;
  OldApp := Application.OnActionUpdate;
  W := TActionUpdateWitness.Create(nil);
  try
    if Native then
    begin
      LoadBridgeLib;
      Application.ShowMainForm := True;
      Application.CreateForm(TProjectionHoverForm, F)
    end
    else
      F := TProjectionHoverForm.Create(nil);
    try
      W.Form := F;
      L := TActionList.Create(F);
      L.Name := 'DocumentActions';
      W.A := TAction.Create(L);
      W.A.ActionList := L;
      W.A.Name := 'ApplyAction';
      W.A.Caption := 'Apply';
      W.A.OnExecute := @W.RunAction;
      W.A.Enabled := Normal;
      F.Field.Text := '';
      F.Commit.OnClick := nil;
      F.Commit.Action := W.A;
      if (W.A.ActionList <> L) or (F.Commit.Action <> W.A) then
        raise Exception.Create('Fixture action link/list missing');
      if Pos('-action', Mode) > 0 then
        W.A.OnUpdate := @W.RefreshAction
      else if Pos('-list', Mode) > 0 then
        L.OnUpdate := @W.RefreshList
      else if Pos('-application', Mode) > 0 then
        Application.OnActionUpdate := @W.RefreshList
      else if not Normal then
        raise Exception.Create('Unknown update fixture kind');
      WriteLn('ACTION_INITIAL ', Ord(F.Commit.Enabled));
      Flush(Output);
      S := TFileStream.Create(TraceFile, fmCreate);
      S.Free;
      if Native then
        Application.Run
      else
      begin
        if Pos('--update-fixed-', Mode) = 1 then
          M := rpmFixed
        else if Pos('--update-responsive-', Mode) = 1 then
          M := rpmResponsive
        else
          raise Exception.Create('Unknown update fixture projection mode');
        F.Projected := True;
        H := TRuneHostController.Create(nil);
        try
          LoadLclForm(H, F, '', M);
          if not Normal then
            raise Exception.Create('Unsupported native action update unexpectedly accepted');
          H.RunStandalone('LCL leaf boundaries', 480, 240);
          H.CheckCallbackError
        finally
          H.Free
        end
      end;
      WriteLn('ACTION_UPDATES ', W.Updates);
      Flush(Output)
    finally
      Application.OnActionUpdate := OldApp;
      F.Free
    end
  finally
    W.Free
  end
end;

end.
