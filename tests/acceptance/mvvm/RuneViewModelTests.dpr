// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneViewModelTests;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$IFNDEF FPC}{$APPTYPE CONSOLE}{$ENDIF}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}
{$B-}

uses
{$IFDEF UNIX}cthreads, {$ENDIF}
{$IFDEF FPC}
  Classes, SysUtils,
{$ELSE}
  System.Classes, System.SysUtils,
{$ENDIF}
  RuneViewModel;

type
  TModel = class(TRuneViewModel)
  private
    FTitle: UnicodeString;
    FDirty: Boolean;
    procedure SetTitle(const Value: UnicodeString);
    procedure SetDirty(Value: Boolean);
    function GetFirst: UnicodeString;
    function GetSecond: UnicodeString;
    function GetSummary: UnicodeString;
  published
    property TitleText: UnicodeString read FTitle write SetTitle;
    property Dirty: Boolean read FDirty write SetDirty;
    property First: UnicodeString read GetFirst;
    property Second: UnicodeString read GetSecond;
    property Summary: UnicodeString read GetSummary;
    property Other: UnicodeString read FTitle;
  public
    procedure Configure;
    procedure AddDependency(const Computed: string; const Dependencies: array of string);
    procedure InvalidSet;
  end;

  TObserver = class(TComponent)
  public
    Calls: string;
    Action: Integer;
    Model: TModel;
    Other: TObserver;
    Token, OtherToken, NewToken: UInt64;
    Threw: Boolean;
    procedure Receive(Sender: TObject; const PropertyName: string);
  end;

  TPlainObserver = class
    procedure Receive(Sender: TObject; const PropertyName: string);
  end;

  TWrongThread = class(TThread)
  public
    Model: TModel;
    Errors: Integer;
    procedure Execute; override;
  end;

var
  Assertions: Integer;

procedure Need(Condition: Boolean; const MessageText: string);
begin
  Inc(Assertions);
  if not Condition then
    raise ERuneViewModelError.Create('assert: ' + MessageText);
end;

procedure TModel.SetTitle(const Value: UnicodeString);
begin
  SetField(FTitle, Value, 'TitleText')
end;

procedure TModel.SetDirty(Value: Boolean);
begin
  SetField(FDirty, Value, 'Dirty')
end;

function TModel.GetFirst: UnicodeString;
begin
  Result := FTitle + FTitle
end;

function TModel.GetSecond: UnicodeString;
begin
  if FDirty then
    Result := '*'
  else
    Result := ''
end;

function TModel.GetSummary: UnicodeString;
begin
  Result := GetFirst + GetSecond
end;

procedure TModel.Configure;
begin
  // Reverse declaration order verifies sorting rather than source order.
  DependsOn('Summary', ['First', 'Second']);
  DependsOn('First', ['TitleText']);
  DependsOn('Second', ['titletext', 'Dirty']);
end;

procedure TModel.AddDependency(const Computed: string; const Dependencies: array of string);
begin
  DependsOn(Computed, Dependencies)
end;

procedure TModel.InvalidSet;
begin
  SetField(FTitle, 'bad', 'DoesNotExist')
end;

procedure TPlainObserver.Receive(Sender: TObject; const PropertyName: string);
begin
end;

procedure TObserver.Receive(Sender: TObject; const PropertyName: string);
begin
  if Sender <> Model then
    raise Exception.Create('Wrong sender');
  Calls := Calls + PropertyName + ';';
  case Action of
    1:
      begin
        // Added during a snapshot, removed token is never called later in that snapshot.
        Model.Unsubscribe(OtherToken);
        NewToken := Model.Subscribe(Other.Receive);
        Action := 0;
      end;
    2:
      begin
        Other.Free;
        Other := nil;
        Action := 0;
      end;
    3:
      raise Exception.Create('secret-input');
    4:
      begin
        try
          Model.Dirty := True
        except
          on ERuneViewModelError do
            Threw := True
        end;
      end;
    5:
      begin
        try
          Model.Free
        except
          on ERuneViewModelError do
            Threw := True
        end;
      end;
    6:
      begin
        Model.Unsubscribe(Token);
        Action := 0;
      end;
    7:
      begin
        // Receiver intentionally destroys itself; no access to Self after Free.
        Free;
        Exit
      end;
  end;
end;

procedure TWrongThread.Execute;
begin
  try
    Model.TitleText := 'foreign'
  except
    on ERuneViewModelError do
      Inc(Errors)
  end;
  try
    Model.Changed('Dirty')
  except
    on ERuneViewModelError do
      Inc(Errors)
  end;
  try
    Model.BeginUpdate
  except
    on ERuneViewModelError do
      Inc(Errors)
  end;
  try
    Model.EndUpdate
  except
    on ERuneViewModelError do
      Inc(Errors)
  end;
  try
    Model.Subscribe(nil)
  except
    on ERuneViewModelError do
      Inc(Errors)
  end;
  try
    Model.Unsubscribe(1)
  except
    on ERuneViewModelError do
      Inc(Errors)
  end;
  try
    Model.Free
  except
    on ERuneViewModelError do
      Inc(Errors)
  end;
end;

procedure CheckGraph;
var
  M: TModel;
  A, B: TObserver;
  Failed: Boolean;
begin
  M := TModel.Create(nil);
  A := TObserver.Create(nil);
  B := TObserver.Create(nil);
  try
    M.Configure;
    Failed := False;
    try
      M.AddDependency('TitleText', ['Summary'])
    except
      on ERuneViewModelError do
        Failed := True
    end;
    Need(Failed, 'transitive cycle rejected atomically');
    Failed := False;
    try
      M.AddDependency('Other', ['TitleText', 'titletext'])
    except
      on ERuneViewModelError do
        Failed := True
    end;
    Need(Failed, 'duplicate case-insensitive names rejected');
    Failed := False;
    try
      M.AddDependency('Other', ['Other'])
    except
      on ERuneViewModelError do
        Failed := True
    end;
    Need(Failed, 'self edge rejected');
    Failed := False;
    try
      M.AddDependency('Other', [])
    except
      on ERuneViewModelError do
        Failed := True
    end;
    Need(Failed, 'empty source list rejected');
    Failed := False;
    try
      M.AddDependency('Missing', ['TitleText'])
    except
      on ERuneViewModelError do
        Failed := True
    end;
    Need(Failed, 'unknown target rejected');
    A.Model := M;
    B.Model := M;
    A.Token := M.Subscribe(A.Receive);
    B.Token := M.Subscribe(B.Receive);
    Need((A.Token <> 0) and (B.Token > A.Token), 'monotonic subscription tokens');
    Need((A.Calls = '') and (B.Calls = ''), 'subscribe has no implicit delivery');
    Failed := False;
    try
      M.AddDependency('Other', ['TitleText'])
    except
      on ERuneViewModelError do
        Failed := True
    end;
    Need(Failed, 'dependency graph sealed');
    M.TitleText := WideChar($0416) + WideChar($D83D) + WideChar($DE42);
    Need(A.Calls = 'TitleText;First;Second;Summary;', 'canonical order, diamond dedup');
    Need(B.Calls = A.Calls, 'two subscribers');
    Need(M.Summary = M.TitleText + M.TitleText, 'computed reads correct Unicode');
    A.Calls := '';
    B.Calls := '';
    M.TitleText := M.TitleText;
    Need(A.Calls = '', 'equal field suppresses notification');
    M.BeginUpdate;
    M.BeginUpdate;
    try
      M.TitleText := 'x';
      M.Changed('TITLETEXT');
      M.Dirty := True;
      M.TitleText := 'y';
      M.EndUpdate;
      Need(A.Calls = '', 'nested batch not yet delivered');
      M.Changed('summary');
    finally
      M.EndUpdate
    end;
    Need(A.Calls = 'TitleText;Dirty;First;Second;Summary;', 'batch deterministic roots and derived topo order');
    Need(A.Calls = B.Calls, 'two batch subscribers');
    Need(M.Summary = 'yy*', 'new values read after batch');
    A.Calls := '';
    B.Calls := '';
    M.Changed('summary');
    Need(A.Calls = 'Summary;', 'direct dependency notification');
    Failed := False;
    try
      M.EndUpdate
    except
      on ERuneViewModelError do
        Failed := True
    end;
    Need(Failed, 'unmatched EndUpdate rejected');
    Failed := False;
    try
      M.InvalidSet
    except
      on ERuneViewModelError do
        Failed := True
    end;
    Need(Failed and (M.TitleText = 'y'), 'invalid property rejects before assignment');
    Failed := False;
    try
      M.Changed('Owner.Name')
    except
      on ERuneViewModelError do
        Failed := True
    end;
    Need(Failed, 'no traversal through owner or dotted path');
  finally
    B.Free;
    A.Free;
    M.Free
  end;
end;

procedure CheckObservers;
var
  M: TModel;
  Root: TComponent;
  A, B, C: TObserver;
  P: TPlainObserver;
  Failed: Boolean;
  Old: UInt64;
begin
  Root := TComponent.Create(nil);
  M := TModel.Create(Root);
  A := TObserver.Create(Root);
  B := TObserver.Create(Root);
  C := TObserver.Create(nil);
  P := TPlainObserver.Create;
  try
    M.Configure;
    A.Model := M;
    B.Model := M;
    C.Model := M;
    Failed := False;
    try
      M.Subscribe(P.Receive)
    except
      on ERuneViewModelError do
        Failed := True
    end;
    Need(Failed, 'unobservable method receiver rejected');
    A.Token := M.Subscribe(A.Receive);
    B.Token := M.Subscribe(B.Receive);
    Old := B.Token;
    A.Other := B;
    A.OtherToken := B.Token;
    A.Action := 1;
    M.TitleText := 'a';
    Need(B.Calls = '', 'removed and re-added observer does not receive active snapshot');
    Need(A.NewToken > Old, 're-added token never reused');
    B.Token := A.NewToken;
    M.Unsubscribe(Old);
    M.Dirty := True;
    Need(B.Calls = 'Dirty;Second;Summary;', 'old token cannot remove new subscription');
    A.Action := 2;
    M.TitleText := 'b'; // B is freed during A callback; same RTL owner.
    Need(A.Other = nil, 'other observer destroyed safely');
    C.Token := M.Subscribe(C.Receive);
    A.Action := 3;
    C.Calls := '';
    Failed := False;
    try
      M.TitleText := 'c'
    except
      on E: ERuneViewModelError do
      begin
        Failed := True;
        Need(Pos('secret-input', string(E.Message)) = 0, 'failure does not leak original message');
      end
    end;
    Need(Failed, 'observer error surfaced');
    Need(C.Calls = 'TitleText;First;Second;Summary;', 'other observers not starved by exception');
    Need(M.TitleText = 'c', 'committed update not rolled back because observer failed');
    A.Action := 0;
    M.TitleText := 'd'; // exception recovery
    C.Calls := '';
    A.Action := 6;
    M.TitleText := 'e';
    Need(C.Calls = 'TitleText;First;Second;Summary;', 'self-unsubscribe does not remove other receiver');
    M.Unsubscribe(A.Token);
    M.Unsubscribe(C.Token);
    M.Unsubscribe(C.Token);
    C.Token := M.Subscribe(C.Receive);
    C.Action := 7;
    M.TitleText := 'f';
    C := nil;
    M.Changed('Dirty'); // self destruction retired receiver
    Need(M.TitleText = 'f', 'destroyed observer not called');
  finally
    P.Free;
    C.Free;
    Root.Free
  end;
end;

procedure CheckReparent;
var
  R1, R2: TComponent;
  M: TModel;
  A, B: TObserver;
  Extra: UInt64;
begin
  R1 := TComponent.Create(nil);
  R2 := TComponent.Create(nil);
  M := TModel.Create(R1);
  A := TObserver.Create(R1);
  B := TObserver.Create(R1);
  try
    A.Model := M;
    B.Model := M;
    A.Token := M.Subscribe(A.Receive);
    Extra := M.Subscribe(A.Receive);
    M.Unsubscribe(Extra); // The other token still needs its weak receiver.
    B.Token := M.Subscribe(B.Receive);
    R1.RemoveComponent(M);
    R2.InsertComponent(M);
    M.Changed('TitleText');
    Need((A.Calls = 'TitleText;') and (B.Calls = 'TitleText;'), 'subscriptions survive model reparent');
    R1.RemoveComponent(A);
    R2.InsertComponent(A);
    M.Changed('Dirty');
    Need((A.Calls = 'TitleText;Dirty;') and (B.Calls = 'TitleText;Dirty;'), 'subscriptions survive receiver reparent');
    A.Free;
    A := nil;
    M.Changed('TitleText'); // Old shared owner can no longer broadcast removal.
    Need(B.Calls = 'TitleText;Dirty;TitleText;', 'reparented destroyed observer retired');
    B.Free;
    B := nil;
    M.Changed('Dirty');
    Need(M.Owner = R2, 'model stays live after all observed receivers disappear');
  finally
    R2.Free;
    R1.Free
  end;
end;

procedure CheckGuards;
var
  M: TModel;
  A: TObserver;
  W: TWrongThread;
begin
  M := TModel.Create(nil);
  A := TObserver.Create(nil);
  try
    A.Model := M;
    A.Token := M.Subscribe(A.Receive);
    A.Action := 4;
    M.Changed('TitleText');
    Need(A.Threw and not M.Dirty, 'recursive setter rejected before mutation');
    A.Threw := False;
    A.Action := 5;
    M.Changed('TitleText');
    Need(A.Threw, 'synchronous model free rejected');
    A.Action := 0;
    M.TitleText := 'still-live';
    Need(M.TitleText = 'still-live', 'model survives rejected free');
    W := TWrongThread.Create(True);
    try
      W.Model := M;
      W.Start;
      W.WaitFor;
      Need(W.Errors = 7, 'all worker-thread mutation/subscription/destruction rejected');
    finally
      W.Free
    end;
    Need(M.TitleText = 'still-live', 'worker-thread setter did not mutate');
    M.BeginUpdate;
    M.TitleText := 'pending'; // ordinary destruction discards batch
  finally
    A.Free;
    M.Free
  end;
end;

begin
  try
    CheckGraph;
    CheckObservers;
    CheckReparent;
    CheckGuards;
    Writeln('PASS RuneViewModelTests: ', Assertions, ' assertions');
  except
    on E: Exception do
    begin
      Writeln('FAIL ', E.ClassName, ': ', E.Message);
      Halt(1)
    end
  end

end.
