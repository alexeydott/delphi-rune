// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneDemoSurfaceDocument;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$CODEPAGE UTF8}{$ENDIF}
{$B-}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
{$IFDEF FPC}SysUtils, {$ELSE}System.SysUtils, {$ENDIF}
  RuneRibbon;

type
  /// <summary>In-memory model of one authored Studio surfaces example. No file or system document is opened.</summary>
  TStudioObjectState = record
    Present: Boolean;
    Name: string;
    X, Y: Integer;
    /// <summary>Plain text suitable for the document's passive Ribbon label.</summary>
    function Description: string;
  end;

  /// <summary>Example application-owned undo journal, independent of the displayed Ribbon rows.</summary>
  TStudioSurfaceDocument = record
  private type
    TEntry = record
      Id: string;
      Before: TStudioObjectState;
    end;
  private
    FState: TStudioObjectState;
    FCount: Integer;
    FJournal: array [0 .. 2] of TEntry;
    procedure Apply(const Id: string; const Next: TStudioObjectState);
  public
    /// <summary>Create, rename and move a local shape, preserving the real prior state of each operation.</summary>
    procedure Reset;
    /// <summary>Return a proposed undo result only when the visible oldest/newest ordering and requested prefix match the actual document journal. Does not mutate Self.</summary>
    function TryUndo(const Rows: TRuneRibbonCollectionEntries; const Requested: TRuneRibbonIds; out Next: TStudioSurfaceDocument): Boolean;
    /// <summary>The current local object. Applying an undo candidate is a separate owner decision.</summary>
    property State: TStudioObjectState read FState;
    /// <summary>Number of remaining real operations, not a cursor into a visual list.</summary>
    property Count: Integer read FCount;
  end;

implementation

function TStudioObjectState.Description: string;
begin
  if not Present then
    Exit('Blank document');
  Result := Name + ' at (' + string(IntToStr(X)) + ', ' + string(IntToStr(Y)) + ')';
end;

procedure TStudioSurfaceDocument.Apply(const Id: string; const Next: TStudioObjectState);
begin
  if FCount >= Length(FJournal) then
    raise ERangeError.Create('Studio undo journal is full');
  FJournal[FCount].Id := Id;
  FJournal[FCount].Before := FState;
  Inc(FCount);
  FState := Next;
end;

procedure TStudioSurfaceDocument.Reset;
var
  N: TStudioObjectState;
  I: Integer;
begin
  FCount := 0;
  FState := Default (TStudioObjectState);
  for I := 0 to High(FJournal) do
    FJournal[I] := Default (TEntry);
  N := FState;
  N.Present := True;
  N.Name := 'Untitled';
  Apply('surface_create', N);
  N.Name := 'Cover proof';
  Apply('surface_rename', N);
  N.X := 24;
  N.Y := 12;
  Apply('surface_move', N);
end;

function TStudioSurfaceDocument.TryUndo(const Rows: TRuneRibbonCollectionEntries; const Requested: TRuneRibbonIds; out Next: TStudioSurfaceDocument): Boolean;
var
  I, Left: Integer;
begin
  Next := Self;
  Result := False;
  if (Length(Rows) <> FCount) or (Length(Requested) = 0) or (Length(Requested) > FCount) then
    Exit;
  for I := 0 to FCount - 1 do
  begin
    if Rows[I].Id <> FJournal[FCount - 1 - I].Id then
      Exit;
    if I < Length(Requested) then
      if (Rows[I].Id <> Requested[I]) or not Rows[I].Visible or not Rows[I].Enabled then
        Exit;
  end;
  Left := FCount - Length(Requested);
  Next.FState := FJournal[Left].Before;
  for I := Left to FCount - 1 do
    Next.FJournal[I] := Default (TEntry);
  Next.FCount := Left;
  Result := True;
end;

end.
