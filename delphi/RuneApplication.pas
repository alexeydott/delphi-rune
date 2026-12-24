// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneApplication;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses {$IFDEF FPC}Classes, SysUtils, {$ELSE}System.Classes, System.SysUtils, {$ENDIF}
  RuneHostController;

type
  /// <summary>Optional component owner for independent Rune documents, with no GUI framework, global singleton or hidden event loop.</summary>
  /// <remarks>Create on the UI thread. For a native toolkit application keep its ordinary Application.Run and bind a document to its view.
  /// A pure Rune program may explicitly run one blocking standalone window. Documents and the native library remain lazy until used.</remarks>
  TRuneApplication = class(TComponent)
  private
    FOwnerThread: NativeUInt;
    procedure CheckOwner;
    function GetCount: Integer;
    function GetDocument(Index: Integer): TRuneHostController;
  public
    /// <summary>Create an empty application owner; does not load the Rune library.</summary>
    constructor Create(AOwner: TComponent); override;
    /// <summary>Reject teardown from a Rune callback, during a blocking window, or while a toolkit still borrows any document.</summary>
    procedure BeforeDestruction; override;
    /// <summary>Create a lazy document owned by this application. Free an individual document early only after detaching its views.</summary>
    function NewDocument: TRuneHostController; overload;
    /// <summary>Create and load a Unicode JSON tree; failure removes the incomplete document and preserves all other documents.</summary>
    function NewDocument(const TreeJson: string): TRuneHostController; overload;
    /// <summary>Run one owned document as a blocking native Rune window; no hidden message loop and no process-global hooks.</summary>
    procedure Run(Document: TRuneHostController; const Title: string; Width, Height: Cardinal);
    /// <summary>Number of direct, live document children; unrelated components owned by this application are excluded.</summary>
    property Count: Integer read GetCount;
    /// <summary>Return a borrowed document by zero-based index. Removing a document may shift later indices; an out-of-range index raises EListError.</summary>
    property Documents[Index: Integer]: TRuneHostController read GetDocument;
  end;

implementation

uses RuneErrors, RuneBridge
{$IF DEFINED(MSWINDOWS)}
    , {$IFDEF FPC}Windows{$ELSE}Winapi.Windows{$ENDIF}
{$ENDIF}
    ;

function CurrentOwner: NativeUInt; inline;
begin
{$IF DEFINED(MSWINDOWS)}
  Result := GetCurrentThreadId;
{$ELSEIF DEFINED(FPC)}
  Result := System.GetCurrentThreadID;
{$ELSE}
  Result := TThread.CurrentThread.ThreadID;
{$ENDIF}
end;

constructor TRuneApplication.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FOwnerThread := CurrentOwner
end;

procedure TRuneApplication.CheckOwner;
begin
  if CurrentOwner <> FOwnerThread then
    raise ERuneBridgeThreadError.CreateStatus('use Rune application', RUNE_WRONG_THREAD, 'application owner thread required')
end;

function TRuneApplication.GetCount: Integer;
var
  I: Integer;
begin
  CheckOwner;
  Result := 0;
  for I := 0 to ComponentCount - 1 do
    if Components[I] is TRuneHostController then
      Inc(Result)
end;

function TRuneApplication.GetDocument(Index: Integer): TRuneHostController;
var
  I: Integer;
begin
  CheckOwner;
  if Index >= 0 then
    for I := 0 to ComponentCount - 1 do
      if Components[I] is TRuneHostController then
      begin
        if Index = 0 then
          Exit(TRuneHostController(Components[I]));
        Dec(Index)
      end;
  raise EListError.Create('Rune document index out of range');
end;

function TRuneApplication.NewDocument: TRuneHostController;
begin
  CheckOwner;
  if RuneHostCallbackActive then
    raise ERuneBridgeBusyError.CreateStatus('new document', RUNE_BUSY, 'defer document creation until after dispatch');
  Result := TRuneHostController.Create(Self)
end;

function TRuneApplication.NewDocument(const TreeJson: string): TRuneHostController;
var
  D: TRuneHostController;
begin
  CheckOwner;
  D := NewDocument;
  try
    D.LoadTree(TreeJson);
    Result := D
  except
    D.Free;
    raise
  end;
end;

procedure TRuneApplication.Run(Document: TRuneHostController; const Title: string; Width, Height: Cardinal);
begin
  CheckOwner;
  if (Document = nil) or (Document.Owner <> Self) then
    raise ERuneBridgeInputError.CreateStatus('run document', RUNE_BAD_TARGET, 'document is not owned by this application');
  Document.RunStandalone(Title, Width, Height)
end;

procedure TRuneApplication.BeforeDestruction;
var
  I: Integer;
  D: TRuneHostController;
begin
  if FOwnerThread <> 0 then
  begin
    CheckOwner;
    // Check every child before TComponent starts removing any of them.
    for I := 0 to ComponentCount - 1 do
      if Components[I] is TRuneHostController then
      begin
        D := TRuneHostController(Components[I]);
        D.CheckCanClose
      end;
    // Native checked destroy also sees callbacks from third-party raw hosts; check
    // before TComponent starts removing any child from the ownership list.
    for I := 0 to ComponentCount - 1 do
      if Components[I] is TRuneHostController then
        TRuneHostController(Components[I]).Close;
  end;
  inherited BeforeDestruction
end;

end.
