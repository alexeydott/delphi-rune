// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneDataProbe;
{$APPTYPE CONSOLE}
{$IFDEF RUNE_PROJECT_MANIFEST}
{$R *.res}
{$ENDIF}

uses System.SysUtils, System.Classes, System.IOUtils, FMX.Types, FMX.Forms, FMX.Controls, FMX.TabControl, FMX.StdCtrls,
  RuneBridge, RuneDataNavigation, FmxToRuneJson, RuneEventDispatch, RuneErrors, RuneDataShowcase;

type
  TProbe = class(TForm)
  public
    Clicks: Integer;
    procedure CountClick(Sender: TObject);
  end;

var
  View: TProbe;
  Scene: TDataShowcaseFrame;
  Host: PRuneHost;
  Dispatch: TRuneDispatcher;
  Tree: UTF8String;
  Log: string;
  Item: TTabItem;
  I: Integer;
  B: TButton;

procedure TProbe.CountClick(Sender: TObject);
begin
  if Sender <> B then
    raise Exception.Create('Wrong nested click target');
  Inc(Clicks);
end;

procedure Capture(Context: Pointer; Name, Kind, Payload: PAnsiChar); cdecl;
begin
  try
    TFile.AppendAllText(Log, UTF8ToString(Name) + ' ' + UTF8ToString(Kind) + ' ' + UTF8ToString(Payload) + sLineBreak, TEncoding.UTF8);
    RuneEventTrampoline(Context, Name, Kind, Payload);
  except
    on E: Exception do
      TFile.AppendAllText(Log, 'ERROR ' + E.Message + sLineBreak, TEncoding.UTF8)
  end;
end;

begin
  try
    Log := ExpandFileName(ParamStr(1));
    Application.Initialize;
    View := TProbe.CreateNew(nil);
    try
      View.ClientWidth := 900;
      View.ClientHeight := 520;
      Scene := TDataShowcaseFrame.Create(View);
      Scene.Parent := View;
      Scene.Align := TAlignLayout.Contents;
      View.Realign;
      if (ParamCount > 1) and SameText(ParamStr(2), '--designer') then
      begin
        Scene.DataTabStrip.TagString := 'author tag';
        Scene.DataSplit.TagString := 'rune-fmx/drag/author';
        Scene.DataDetails.TagString := 'rune-fmx/pointer';
        ConfigureRuneTabStrip(Scene.DataTabStrip);
        ConfigureRuneSplitPane(Scene.DataSplit, 0.42, sdHorizontal, 'split');
        ConfigureRuneDisclosure(Scene.DataDetails, True, 'details');
        if (Scene.DataTabStrip.TagString <> 'author tag') or (Scene.DataSplit.TagString <> 'rune-fmx/drag/author') or (Scene.DataDetails.TagString <> 'rune-fmx/pointer') then
          raise Exception.Create('Configure overwrote application tags');
        Tree := UTF8String(SerializeFormToRuneJson(View, True));
        if (Pos('"drag_group":"author"', UTF8ToString(Tree)) = 0) or (Pos('"track_pointer":true', UTF8ToString(Tree)) = 0) then
          raise Exception.Create('Independent pointer/drag metadata missing');
        TFile.AppendAllText(Log, 'PRESERVED independent tags' + sLineBreak, TEncoding.UTF8);
        B := TButton.Create(Scene);
        B.Name := 'NestedNotesButton';
        B.Parent := Scene.DataTabNotes;
        B.OnClick := View.CountClick;
        // Inactive FMX style content is invisible. Its authored descendants must
        // still export, resolve for RTTI and be addressable by silent owner patches.
        Tree := UTF8String(SerializeFormToRuneJson(View, True));
        if (Pos('"page":"DataTabNotes"', UTF8ToString(Tree)) = 0) or (FindRuneControl(View, B.Name) <> B) then
          raise Exception.Create('Inactive designer tab body was not exported/resolved');
        Dispatch := TRuneDispatcher.Create(View);
        try
          Host := rune_host_create(@Capture, Dispatch);
          if Host = nil then
            raise Exception.Create('No Rune host');
          try
            CheckRune('load nested designer body', rune_bridge_load_tree(Host, PAnsiChar(Tree)));
            CheckRune('inactive button patch', rune_bridge_push_text(Host, 'NestedNotesButton', 'Owner text'));
            if rune_bridge_press(Host, 'NestedNotesButton') = RUNE_OK then
              raise Exception.Create('An inactive tab accepted a click');
            SetRuneActiveTab(Host, 'DataTabStrip', 'DataTabNotes');
            CheckRune('active button press', rune_bridge_press(Host, 'NestedNotesButton'));
            SetRuneActiveTab(Host, 'DataTabStrip', 'DataTabCatalogue');
            if (rune_bridge_press(Host, 'NestedNotesButton') = RUNE_OK) or (View.Clicks <> 1) then
              raise Exception.Create('A stale nested control dispatched, or FMX OnClick did not fire once');
            Dispatch.CheckCallbackError;
          finally
            rune_host_destroy(Host)
          end;
        finally
          Dispatch.Free
        end;
        Scene.DataTabStrip.TabPosition := TTabPosition.Bottom;
        View.Realign;
        Tree := UTF8String(SerializeFormToRuneJson(View, True));
        if Pos('"position":"bottom"', UTF8ToString(Tree)) = 0 then
          raise Exception.Create('Bottom FMX tab header missing');
        Scene.DataTabStrip.TabPosition := TTabPosition.None;
        View.Realign;
        Tree := UTF8String(SerializeFormToRuneJson(View, True));
        if Pos('"position":"none"', UTF8ToString(Tree)) = 0 then
          raise Exception.Create('Hidden FMX tab header missing');
        Scene.DataTabNotes.Visible := False;
        Tree := UTF8String(SerializeFormToRuneJson(View, True));
        if (Pos('"NestedNotesButton"', UTF8ToString(Tree)) <> 0) or (FindRuneControl(View, B.Name) <> nil) then
          raise Exception.Create('Explicitly hidden tab leaked its descendants');
        TFile.AppendAllText(Log, 'VERIFIED nested designer body, owner patch, active-only dispatch and OnClick' + sLineBreak, TEncoding.UTF8);
      end
      else
      begin
        if (ParamCount > 1) and SameText(ParamStr(2), '--four') then
          for I := 3 to 4 do
          begin
            Item := TTabItem.Create(Scene);
            Item.Name := 'DataTabExtra' + IntToStr(I);
            Item.Text := 'Group ' + IntToStr(I);
            Item.Parent := Scene.DataTabStrip;
          end;
        Dispatch := TRuneDispatcher.Create(View);
        try
          Host := rune_host_create(@Capture, Dispatch);
          if Host = nil then
            raise Exception.Create('No Rune host.');
          try
            Tree := UTF8String(SerializeFormToRuneJson(View, True));
            TFile.WriteAllText(Log + '.tree.json', UTF8ToString(Tree), TEncoding.UTF8);
            CheckRune('load data probe', rune_bridge_load_tree(Host, PAnsiChar(Tree)));
            Scene.Bind(Host, Dispatch);
            CheckRune('data probe window', rune_bridge_run_window(Host, 'Rune FMX - data acceptance', 900, 520));
            Dispatch.CheckCallbackError;
          finally
            rune_host_destroy(Host)
          end;
        finally
          Dispatch.Free
        end;
      end;
    finally
      View.Free
    end;
  except
    on E: Exception do
    begin
      TFile.AppendAllText(Log, 'ERROR ' + E.ClassName + ' ' + E.Message + sLineBreak, TEncoding.UTF8);
      System.ExitCode := 1;
    end
  end;

end.