// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneOwnerEditors;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}
interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
{$IFDEF FPC}Classes,SysUtils,{$ELSE}System.Classes,System.SysUtils,{$ENDIF}
  RuneBridge,RuneErrors,RuneBindingJson;

type
  /// <summary>Typed owner-editor selection, measured in UTF-16 units.</summary>
  TRuneOwnerEditorSelection=record
    Anchor,Focus:Cardinal; // exact forward UTF-16 boundaries
  end;
  /// <summary>One authoritative source field and its draft, raw, committed, display, selection and validation state.</summary>
  TRuneOwnerEditorField=record
    Name:string;
    Occurrence:UInt64;
    Editable:Boolean;
    MaxUnits:Cardinal;
    Draft,RawValue,Committed,Display:string;
    HasSelection:Boolean;
    Selection:TRuneOwnerEditorSelection;
    ErrorText:string; // empty means no validation error
  end;
  /// <summary>Exactly two related fields in this source-owned model profile.</summary>
  TRuneOwnerEditorGroup=record
    Generation,Revision:UInt64;
    Dirty:Boolean;
    Fields:array[0..1]of TRuneOwnerEditorField;
  end;
  /// <summary>Independent actual focused retained observation, not the desired model or a synthetic input receipt.</summary>
  TRuneOwnerEditorPresented=record
    SessionId,Binding,Viewport,Frame,Generation,Revision,Occurrence,FocusEpoch:UInt64;
    Text:string;
    Selection:TRuneOwnerEditorSelection;
  end;
  /// <summary>Portable exact model snapshot with an optional actual focused presentation.</summary>
  TRuneOwnerEditorSnapshot=record
    DocumentEpoch:UInt64;
    Retired,HasGroup,HasPresented:Boolean;
    Group:TRuneOwnerEditorGroup; // canonical desired model, not actual presented caret
    Presented:TRuneOwnerEditorPresented; // independent actual retained focused Drawn observation
  end;
  /// <summary>Exact current native source offer captured by the one shared dispatcher.</summary>
  TRuneOwnerEditorOffer=record
    Id:string;
    Generation,Revision,Occurrence,Receiver,Serial,SourceToken:UInt64;
    BeforeText,Text:string;
    BeforeSelection,Selection:TRuneOwnerEditorSelection;
  end;
  /// <summary>No independently attested effect, authoritative applied result, or indeterminate source effect.</summary>
  TRuneOwnerEditorOutcome=(reoKnownNoEffect,reoApplied,reoIndeterminate);
  /// <summary>Weak owner-thread source provider for one exact editor dispatcher.</summary>
  TRuneOwnerEditorProvider=class abstract(TComponent)
  strict private
    FOwnerThread:NativeUInt;
    FActive:Boolean;
    procedure BeginCallback;
  public
    /// <summary>Capture the creator thread before component construction.</summary>
    constructor Create(AOwner:TComponent);override;
    /// <summary>Reject alien or active disposal before synchronous weak notifications.</summary>
    procedure BeforeDestruction;override;
    /// <summary>Internal dispatcher registration check, never source or raw permission.</summary>
    procedure RequireCreatorThread;
    /// <summary>Internal exact eligible callback lease, not a source claim.</summary>
    function InvokeEligible(Source:TComponent;const Offer:TRuneOwnerEditorOffer):Boolean;
    /// <summary>Internal callback lease after the dispatcher's exact native Consume.</summary>
    /// <remarks>Does not claim input or publish; the dispatcher alone owns terminal debt.</remarks>
    function InvokeDeliver(Source:TComponent;const Offer:TRuneOwnerEditorOffer;
      out Group:TRuneOwnerEditorGroup):TRuneOwnerEditorOutcome;
    /// <summary>Exact pure weak-owner permission, without a message pump or source setter.</summary>
    function EditorEligible(Source:TComponent;const Offer:TRuneOwnerEditorOffer):Boolean;virtual;abstract;
    /// <summary>Run the original authorized source operation once, after exact native Consume.</summary>
    /// <remarks>Return the whole authoritative cohort. KnownNoEffect independently attests absence of local or irreversible effect; equal text is insufficient.</remarks>
    function DeliverEditor(Source:TComponent;const Offer:TRuneOwnerEditorOffer;
      out Group:TRuneOwnerEditorGroup):TRuneOwnerEditorOutcome;virtual;abstract;
  end;
  // Full-host native witness is a distinct record, NEVER a fake applied mask.
  /// <summary>Exact full-host native editor witness; not a fabricated applied ribbon mask or independent source receipt.</summary>
  TRuneOwnerEditorNativeWitness=record
    Child,Root:NativeUInt;
    SessionId,InputEpoch,Drawn:UInt64;
    Binding,Dpi,Width,Height:Cardinal;
  end;

/// <summary>Decode and validate one bounded native editor offer, including its UTF-16 selections and exact receipt identity.</summary>
function ReadRuneOwnerEditorOffer(const Id,Payload:string):TRuneOwnerEditorOffer;
/// <summary>Decode the bounded owner-editor model and optional independent focused presentation without granting input authority.</summary>
function ReadRuneOwnerEditorSnapshot(const Payload:string):TRuneOwnerEditorSnapshot;
/// <summary>Validate and encode the complete two-field owner cohort, using the stricter initial-install profile when requested.</summary>
function RuneOwnerEditorGroupJson(const Group:TRuneOwnerEditorGroup;Initial:Boolean):string;
/// <summary>Build the explicit owner-editor model read request; zero omits the expected document epoch.</summary>
function RuneOwnerEditorGetJson(const Id:string;Epoch:UInt64):string;
/// <summary>Build an initial install request for the exact document epoch and named owner field.</summary>
function RuneOwnerEditorInstallJson(const Id:string;Epoch:UInt64;const Group:TRuneOwnerEditorGroup):string;
/// <summary>Encode the exact receipt reply for applied, independently known-no-effect or indeterminate owner outcomes.</summary>
function RuneOwnerEditorReplyJson(const Offer:TRuneOwnerEditorOffer;Outcome:TRuneOwnerEditorOutcome;
  const Group:TRuneOwnerEditorGroup):string;
/// <summary>Compare the current authoritative group and first editable field with the expected offer; this model check is not native authorization.</summary>
function RuneOwnerEditorExactOffer(const Current:TRuneOwnerEditorSnapshot;const Offer:TRuneOwnerEditorOffer):Boolean;
// Exact matched raw import only. No fake or injectable transport.
/// <summary>Read and validate the exact matched owner-editor model through the raw bridge, with bounded two-step UTF-8 readback.</summary>
function RuneOwnerEditorGet(Host:PRuneHost;const Id:string;Epoch:UInt64):TRuneOwnerEditorSnapshot;
/// <summary>Install the exact initial owner-editor cohort through the matched bridge at the specified document epoch.</summary>
procedure RuneOwnerEditorInstallAt(Host:PRuneHost;const Id:string;Epoch:UInt64;const Group:TRuneOwnerEditorGroup);
/// <summary>Reply once to the exact owner-editor receipt through the matched bridge; the caller must own the dispatcher phase.</summary>
procedure RuneOwnerEditorReply(Host:PRuneHost;const Offer:TRuneOwnerEditorOffer;Outcome:TRuneOwnerEditorOutcome;
  const Group:TRuneOwnerEditorGroup);

implementation
uses RuneWireUtf8{$IF DEFINED(MSWINDOWS)},{$IFDEF FPC}Windows{$ELSE}Winapi.Windows{$ENDIF}{$ENDIF};
const MaxWire=1024*1024;MaxUnits=4096;
function EditorThreadNow:NativeUInt;
begin
{$IF DEFINED(MSWINDOWS)}Result:=GetCurrentThreadId
{$ELSEIF DEFINED(FPC)}Result:=System.GetCurrentThreadID
{$ELSE}Result:=TThread.CurrentThread.ThreadID{$ENDIF}
end;
constructor TRuneOwnerEditorProvider.Create(AOwner:TComponent);
begin FOwnerThread:=EditorThreadNow;inherited Create(AOwner)end;
procedure TRuneOwnerEditorProvider.RequireCreatorThread;
begin if EditorThreadNow<>FOwnerThread then raise ERuneBridgeThreadError.CreateStatus('owner editor provider',RUNE_WRONG_THREAD)end;
procedure TRuneOwnerEditorProvider.BeforeDestruction;
begin
  RequireCreatorThread;
  if FActive then raise ERuneBridgeBusyError.CreateStatus('owner editor provider disposal',RUNE_BUSY);
  inherited
end;
procedure TRuneOwnerEditorProvider.BeginCallback;
begin
  RequireCreatorThread;
  if FActive or(csDestroying in ComponentState)then raise ERuneBridgeBusyError.CreateStatus('owner editor provider callback',RUNE_BUSY);
  FActive:=True
end;
function TRuneOwnerEditorProvider.InvokeEligible(Source:TComponent;const Offer:TRuneOwnerEditorOffer):Boolean;
begin BeginCallback;try Result:=EditorEligible(Source,Offer)finally FActive:=False end end;
function TRuneOwnerEditorProvider.InvokeDeliver(Source:TComponent;const Offer:TRuneOwnerEditorOffer;
  out Group:TRuneOwnerEditorGroup):TRuneOwnerEditorOutcome;
begin BeginCallback;try Result:=DeliverEditor(Source,Offer,Group)finally FActive:=False end end;

procedure Bad(const Detail:string);
begin raise ERuneProtocolError.Create('Owner editor: '+Detail) end;
procedure Shape(N:TRuneJsonValue;K:TRuneJsonKind;Count:Integer=-1);
begin if (N=nil)or(N.Kind<>K)or((Count>=0)and(N.Count<>Count)) then Bad('record shape') end;
function Need(N:TRuneJsonValue;const Key:string):TRuneJsonValue;
begin Shape(N,jkObject);Result:=N.Field(Key);if Result=nil then Bad('missing field') end;
function Str(N:TRuneJsonValue;const Key:string):string;
var V:TRuneJsonValue;
begin V:=Need(N,Key);Shape(V,jkString);Result:=V.Text end;
function UInt(N:TRuneJsonValue;const Key:string):UInt64;
begin Result:=RuneBindingUInt(Need(N,Key)) end;
function SmallUInt(N:TRuneJsonValue;const Key:string):Cardinal;
var V:UInt64;
begin V:=UInt(N,Key);if V>MaxUnits then Bad('UTF16 bound');Result:=Cardinal(V) end;
function Bool(N:TRuneJsonValue;const Key:string):Boolean;
var V:TRuneJsonValue;
begin V:=Need(N,Key);Shape(V,jkBoolean);Result:=V.Text='true' end;
function Meaningful(const S:string):Boolean;
var I,C:Integer;
begin
  for I:=1 to Length(S)do begin C:=Ord(S[I]);
    if not ((((C>=9)and(C<=13))or(C=32))or(C=$85)or(C=$A0)or(C=$1680)or
       ((C>=$2000)and(C<=$200A))or(C=$2028)or(C=$2029)or(C=$202F)or(C=$205F)or(C=$3000)) then Exit(True)
  end;Result:=False
end;
procedure Plain(const S:string;Limit:Cardinal);
var I,C:Integer;
begin
  if UInt64(Length(S))>Limit then Bad('text budget');
  for I:=1 to Length(S) do begin C:=Ord(S[I]);if (C<32)or((C>=$7F)and(C<=$9F))then Bad('control character') end;
  if Length(WireEncode(S))>Integer(Limit)*4 then Bad('UTF8 budget')
end;
procedure Name(const S:string);
begin
  Plain(S,256);if not Meaningful(S)or(Length(WireEncode(S))>256)then Bad('field identity')
end;
function Boundary(const S:string;At:Cardinal):Boolean;
begin
  Result:=(At<=Cardinal(Length(S)))and
    ((At=0)or(At=Cardinal(Length(S)))or not((Ord(S[Integer(At)])>=$D800)and(Ord(S[Integer(At)])<=$DBFF)))
end;
procedure SelectionValid(const S:string;const V:TRuneOwnerEditorSelection);
begin if(V.Anchor>V.Focus)or not Boundary(S,V.Anchor)or not Boundary(S,V.Focus)then Bad('UTF16 selection') end;
function ReadSelection(N:TRuneJsonValue;const S:string):TRuneOwnerEditorSelection;
begin Shape(N,jkObject,2);Result.Anchor:=SmallUInt(N,'anchor');Result.Focus:=SmallUInt(N,'focus');SelectionValid(S,Result) end;
procedure ValidateGroup(const G:TRuneOwnerEditorGroup;Initial:Boolean);
var I:Integer;F:TRuneOwnerEditorField;
begin
  if (Initial<>(G.Generation=0))or(G.Revision=0)or(G.Revision=High(UInt64))or
    (not G.Fields[0].Editable)or G.Fields[1].Editable or(G.Fields[0].Name=G.Fields[1].Name) then Bad('group identity');
  if not Initial and(G.Fields[0].Occurrence=G.Fields[1].Occurrence)then Bad('duplicate occurrence');
  for I:=0 to 1 do begin
    F:=G.Fields[I];Name(F.Name);
    if (Initial<>(F.Occurrence=0))or(F.MaxUnits=0)or(F.MaxUnits>MaxUnits)or(F.HasSelection<>F.Editable)then Bad('field profile');
    Plain(F.Draft,F.MaxUnits);Plain(F.RawValue,F.MaxUnits);Plain(F.Committed,F.MaxUnits);Plain(F.Display,F.MaxUnits);
    if F.HasSelection then SelectionValid(F.Display,F.Selection);
    if F.ErrorText<>'' then begin Plain(F.ErrorText,MaxUnits);if not Meaningful(F.ErrorText)then Bad('validation error') end
  end
end;
function U(V:UInt64):string;begin Result:=string(UIntToStr(V))end;
function B(V:Boolean):string;begin if V then Result:='true' else Result:='false'end;
function SJson(const V:TRuneOwnerEditorSelection):string;
begin Result:='{"anchor":'+U(V.Anchor)+',"focus":'+U(V.Focus)+'}'end;
function RuneOwnerEditorGroupJson(const Group:TRuneOwnerEditorGroup;Initial:Boolean):string;
var I:Integer;F:TRuneOwnerEditorField;S,E:string;
begin
  ValidateGroup(Group,Initial);
  Result:='{"generation":'+U(Group.Generation)+',"revision":'+U(Group.Revision)+',"dirty":'+B(Group.Dirty)+',"fields":[';
  for I:=0 to 1 do begin
    F:=Group.Fields[I];if I>0 then Result:=Result+',';
    if F.HasSelection then S:=SJson(F.Selection) else S:='null';
    if F.ErrorText='' then E:='null' else E:=RuneBindingQuote(F.ErrorText);
    Result:=Result+'{"name":'+RuneBindingQuote(F.Name)+',"occurrence":'+U(F.Occurrence)+',"editable":'+B(F.Editable)+
      ',"max_units":'+U(F.MaxUnits)+',"draft":'+RuneBindingQuote(F.Draft)+',"raw":'+RuneBindingQuote(F.RawValue)+
      ',"committed":'+RuneBindingQuote(F.Committed)+',"display":'+RuneBindingQuote(F.Display)+',"selection":'+S+',"error":'+E+'}'
  end;Result:=Result+']}'
end;
function ReadGroup(N:TRuneJsonValue):TRuneOwnerEditorGroup;
var A,V,W:TRuneJsonValue;I:Integer;F:TRuneOwnerEditorField;
begin
  Result:=Default(TRuneOwnerEditorGroup);Shape(N,jkObject,4);
  Result.Generation:=UInt(N,'generation');Result.Revision:=UInt(N,'revision');Result.Dirty:=Bool(N,'dirty');
  A:=Need(N,'fields');Shape(A,jkArray,2);
  for I:=0 to 1 do begin
    V:=A.Child(I);Shape(V,jkObject,10);F:=Default(TRuneOwnerEditorField);
    F.Name:=Str(V,'name');F.Occurrence:=UInt(V,'occurrence');F.Editable:=Bool(V,'editable');F.MaxUnits:=SmallUInt(V,'max_units');
    F.Draft:=Str(V,'draft');F.RawValue:=Str(V,'raw');F.Committed:=Str(V,'committed');F.Display:=Str(V,'display');
    W:=Need(V,'selection');F.HasSelection:=W.Kind<>jkNull;if F.HasSelection then F.Selection:=ReadSelection(W,F.Display);
    W:=Need(V,'error');if W.Kind<>jkNull then begin Shape(W,jkString);F.ErrorText:=W.Text;if F.ErrorText='' then Bad('empty error') end;
    Result.Fields[I]:=F
  end;ValidateGroup(Result,False)
end;
function ReadRuneOwnerEditorSnapshot(const Payload:string):TRuneOwnerEditorSnapshot;
var D:TRuneBindingJson;R,V:TRuneJsonValue;
begin
  Result:=Default(TRuneOwnerEditorSnapshot);
  if(Length(Payload)>MaxWire)or(Length(WireEncode(Payload))>MaxWire)then Bad('readback bound');
  D:=TRuneBindingJson.Create(Payload);try
    R:=D.Root;Shape(R,jkObject,4);Result.DocumentEpoch:=UInt(R,'document_epoch');Result.Retired:=Bool(R,'retired');
    if Result.DocumentEpoch=0 then Bad('document epoch');
    V:=Need(R,'group');Result.HasGroup:=V.Kind<>jkNull;
    if Result.HasGroup then Result.Group:=ReadGroup(V) else if Result.Retired then Bad('absent retired group');
    V:=Need(R,'presented');Result.HasPresented:=V.Kind<>jkNull;
    if Result.HasPresented then begin
      Shape(V,jkObject,10);if not Result.HasGroup or Result.Retired then Bad('alien presentation');
      Result.Presented.SessionId:=UInt(V,'session');Result.Presented.Binding:=UInt(V,'binding');
      Result.Presented.Viewport:=UInt(V,'viewport');Result.Presented.Frame:=UInt(V,'frame');
      Result.Presented.Generation:=UInt(V,'generation');Result.Presented.Revision:=UInt(V,'revision');
      Result.Presented.Occurrence:=UInt(V,'occurrence');Result.Presented.FocusEpoch:=UInt(V,'focus_epoch');
      Result.Presented.Text:=Str(V,'text');Plain(Result.Presented.Text,Result.Group.Fields[0].MaxUnits);
      Result.Presented.Selection:=ReadSelection(Need(V,'selection'),Result.Presented.Text);
      if(Result.Presented.SessionId=0)or(Result.Presented.Binding=0)or(Result.Presented.Viewport=0)or
        (Result.Presented.Frame=0)or(Result.Presented.FocusEpoch=0)or
        (Result.Presented.Generation<>Result.Group.Generation)or(Result.Presented.Revision<>Result.Group.Revision)or
        (Result.Presented.Occurrence<>Result.Group.Fields[0].Occurrence)or(Result.Presented.Text<>Result.Group.Fields[0].Display)or
        (Result.Presented.Selection.Anchor<>Result.Group.Fields[0].Selection.Anchor)or
        (Result.Presented.Selection.Focus<>Result.Group.Fields[0].Selection.Focus)then Bad('stale actual presentation')
    end
  finally D.Free end
end;
function ReadRuneOwnerEditorOffer(const Id,Payload:string):TRuneOwnerEditorOffer;
var D:TRuneBindingJson;R,V:TRuneJsonValue;
begin
  Result:=Default(TRuneOwnerEditorOffer);Name(Id);Result.Id:=Id;
  if(Length(Payload)>256*1024)or(Length(WireEncode(Payload))>256*1024)then Bad('source offer bound');
  D:=TRuneBindingJson.Create(Payload);try
    R:=D.Root;Shape(R,jkObject,8);
    Result.Generation:=UInt(R,'generation');Result.Revision:=UInt(R,'revision');Result.Occurrence:=UInt(R,'occurrence');
    Result.BeforeText:=Str(R,'before');Result.Text:=Str(R,'text');Plain(Result.BeforeText,MaxUnits);Plain(Result.Text,MaxUnits);
    Result.BeforeSelection:=ReadSelection(Need(R,'before_selection'),Result.BeforeText);
    Result.Selection:=ReadSelection(Need(R,'selection'),Result.Text);
    V:=Need(R,'source_receipt');Shape(V,jkObject,3);if Str(V,'kind')<>'editor_draft'then Bad('wrong source kind');
    Result.Receiver:=UInt(V,'receiver');Result.Serial:=UInt(V,'serial');
    if(Result.Generation=0)or(Result.Revision=0)or(Result.Occurrence=0)or(Result.Receiver=0)or(Result.Serial=0)or
      (Result.BeforeText=Result.Text)then Bad('inert offer identity')
  finally D.Free end
end;
function RuneOwnerEditorGetJson(const Id:string;Epoch:UInt64):string;
begin Name(Id);Result:='{"op":"get","target":'+RuneBindingQuote(Id);
  if Epoch<>0 then Result:=Result+',"expected_epoch":'+U(Epoch);Result:=Result+'}'
end;
function RuneOwnerEditorInstallJson(const Id:string;Epoch:UInt64;const Group:TRuneOwnerEditorGroup):string;
begin
  Name(Id);if(Epoch=0)or(Group.Fields[0].Name<>Id)then Bad('initial target');
  Result:='{"op":"install_at","target":'+RuneBindingQuote(Id)+',"expected_epoch":'+U(Epoch)+',"group":'+RuneOwnerEditorGroupJson(Group,True)+'}'
end;
function RuneOwnerEditorReplyJson(const Offer:TRuneOwnerEditorOffer;Outcome:TRuneOwnerEditorOutcome;
  const Group:TRuneOwnerEditorGroup):string;
var R:string;
begin
  if(Offer.Receiver=0)or(Offer.Serial=0)then Bad('receipt');
  R:='"receipt":{"receiver":'+U(Offer.Receiver)+',"serial":'+U(Offer.Serial)+',"kind":"editor_draft"}';
  case Outcome of
    reoApplied:Result:='{"op":"publish",'+R+',"group":'+RuneOwnerEditorGroupJson(Group,False)+'}';
    reoKnownNoEffect:Result:='{"op":"resolve_no_publication",'+R+',"outcome":"known_no_effect","group":'+RuneOwnerEditorGroupJson(Group,False)+'}';
    reoIndeterminate:Result:='{"op":"resolve_no_publication",'+R+',"outcome":"indeterminate"}';
  end
end;
function RuneOwnerEditorExactOffer(const Current:TRuneOwnerEditorSnapshot;const Offer:TRuneOwnerEditorOffer):Boolean;
var F:TRuneOwnerEditorField;
begin
  F:=Current.Group.Fields[0];
  Result:=Current.HasGroup and not Current.Retired and(Current.Group.Generation=Offer.Generation)and
    (Current.Group.Revision=Offer.Revision)and(F.Name=Offer.Id)and(F.Occurrence=Offer.Occurrence)and
    F.Editable and F.HasSelection and(F.Display=Offer.BeforeText)and
    (F.Selection.Anchor=Offer.BeforeSelection.Anchor)and(F.Selection.Focus=Offer.BeforeSelection.Focus)and
    (Length(Offer.Text)<=Integer(F.MaxUnits))
end;

// This transport requires the matched owner-data ABI. No injected callback
// or alternate transport; never fall back to the legacy ordinary edit API.
procedure Mutation(Host:PRuneHost;const Text:string);
var R:UTF8String;
begin R:=WireEncode(Text);if Length(R)>MaxWire then Bad('wire bound');
  CheckRune('owner editor exact publication',rune_bridge_owner_editor_v1(Host,PByte(PAnsiChar(R)),Cardinal(Length(R)),nil,0,nil))
end;
function RuneOwnerEditorGet(Host:PRuneHost;const Id:string;Epoch:UInt64):TRuneOwnerEditorSnapshot;
var R,Bytes:UTF8String;Required,Actual:Cardinal;Text:string;
begin
  R:=WireEncode(RuneOwnerEditorGetJson(Id,Epoch));Required:=0;
  CheckRune('owner editor model size',rune_bridge_owner_editor_v1(Host,PByte(PAnsiChar(R)),Cardinal(Length(R)),nil,0,@Required));
  if(Required=0)or(Required>MaxWire)then Bad('readback length');
  SetLength(Bytes,Required);Actual:=0;
  CheckRune('owner editor model read',rune_bridge_owner_editor_v1(Host,PByte(PAnsiChar(R)),Cardinal(Length(R)),PByte(PAnsiChar(Bytes)),Required,@Actual));
  if Actual<>Required then Bad('readback changed');
{$IFDEF FPC}Text:=UTF8Decode(Bytes);{$ELSE}Text:=UTF8ToString(Bytes);{$ENDIF}
  if WireEncode(Text)<>Bytes then Bad('readback UTF8');Result:=ReadRuneOwnerEditorSnapshot(Text)
end;
procedure RuneOwnerEditorInstallAt(Host:PRuneHost;const Id:string;Epoch:UInt64;const Group:TRuneOwnerEditorGroup);
begin Mutation(Host,RuneOwnerEditorInstallJson(Id,Epoch,Group))end;
procedure RuneOwnerEditorReply(Host:PRuneHost;const Offer:TRuneOwnerEditorOffer;Outcome:TRuneOwnerEditorOutcome;
  const Group:TRuneOwnerEditorGroup);
begin Mutation(Host,RuneOwnerEditorReplyJson(Offer,Outcome,Group))end;
end.
