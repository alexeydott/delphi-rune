// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneOwnerDataModelExample;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ELSE}{$APPTYPE CONSOLE}{$ENDIF}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}
uses
{$IF DEFINED(FPC) AND DEFINED(UNIX)}cthreads,{$IFEND}
{$IFDEF FPC}Classes, SysUtils,{$ELSE}System.Classes, System.SysUtils,{$ENDIF}
  RuneHostController, RuneTreeController, RuneTreeModel, RuneTreePages, RuneOwnerEditors;

var Doc: TRuneHostController; Tree: TRuneTreeController; Layout: TFileStream;
    Outline: TRuneTreeSnapshot; Publication: TRuneTreePublishResult; Readback: TRuneTreeReadResult;
    Editor: TRuneOwnerEditorSnapshot; Group: TRuneOwnerEditorGroup;

procedure Need(Condition: Boolean; const Detail: string);
begin
  if not Condition then raise Exception.Create(Detail);
end;

begin
  if ParamCount <> 1 then raise EArgumentException.Create('Pass the path to Layout.json');
  Doc := TRuneHostController.Create(nil);
  try
    Layout := TFileStream.Create(ParamStr(1), fmOpenRead or fmShareDenyWrite);
    try Doc.LoadTree(Layout) finally Layout.Free end;
    Tree := TRuneTreeController.Create(Doc, 'Outline');
    try
      Outline := Default(TRuneTreeSnapshot);
      SetLength(Outline.Nodes, 2);
      Outline.Nodes[0] := TRuneTreeNode.Root(TRuneTreeKey.Text('folder'), 'Folder',
        TRuneTreeChildren.Complete, True);
      Outline.Nodes[1] := TRuneTreeNode.Child(TRuneTreeKey.Text('entry'), TRuneTreeKey.Text('folder'),
        'Entry', TRuneTreeChildren.Leaf);
      Outline.Selection := TRuneTreeSelection.Clear;
      Publication := Tree.Install(Outline);
      Need(Publication.Outcome = rtrAccepted, 'Owner tree installation not accepted');
      Readback := Tree.ReadState;
      Need((Readback.Outcome = rtrAccepted) and not Readback.State.Interactive and
        (Length(Readback.State.Snapshot.Nodes) = 2), 'Passive owner tree readback unavailable');
      Writeln('Read-only outline: ', Length(Readback.State.Snapshot.Nodes), ' occurrences');

      // The Pascal application owns both field values and their relationship.
      Editor := Doc.OwnerEditorModel('Plain', Doc.Generation, 0);
      Group := Default(TRuneOwnerEditorGroup);
      Group.Revision := 1;
      Group.Fields[0].Name := 'Plain';
      Group.Fields[0].Editable := True;
      Group.Fields[0].MaxUnits := 64;
      Group.Fields[0].Draft := 'seed';
      Group.Fields[0].RawValue := 'seed';
      Group.Fields[0].Committed := 'seed';
      Group.Fields[0].Display := 'seed';
      Group.Fields[0].HasSelection := True;
      Group.Fields[0].Selection.Focus := 4;
      Group.Fields[1].Name := 'Derived';
      Group.Fields[1].MaxUnits := 64;
      Group.Fields[1].Draft := 'SEED';
      Group.Fields[1].RawValue := 'SEED';
      Group.Fields[1].Committed := 'SEED';
      Group.Fields[1].Display := 'SEED';
      Doc.InstallOwnerEditorAt('Plain', Doc.Generation, Editor.DocumentEpoch, Group);
      Editor := Doc.OwnerEditorModel('Plain', Doc.Generation, Editor.DocumentEpoch);
      Need(Editor.HasGroup and not Editor.HasPresented, 'Expected model-only editor readback');
      Writeln('Owner editor model: ', Editor.Group.Fields[1].Display);
      // Headless installation is not an actual keyboard gesture or focus claim.
    finally Tree.Free end;
  finally Doc.Free end;
end.
