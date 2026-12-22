unit RuneRibbon;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}

interface

uses
{$IFDEF FPC}
  SysUtils, Classes,
{$ELSE}
  System.SysUtils, System.Classes,
{$ENDIF}
  RuneBridge, RuneErrors;

type
  /// <summary>A dropdown value with a stable item ID independent of its position or translated label.</summary>
  TRuneRibbonItem = record
    Id, LabelText: string;
    Visible, Enabled: Boolean;
    /// <summary>Construct an enabled, visible item.</summary>
    class function Make(const AnId, ALabel: string): TRuneRibbonItem; static;
  end;
  /// <summary>Ordered owned dropdown items.</summary>
  TRuneRibbonItems = array of TRuneRibbonItem;
  /// <summary>Ordered control or tab IDs.</summary>
  TRuneRibbonIds = array of string;
  /// <summary>Symbolic names declared in XML, never evaluated as Delphi methods by this wrapper.</summary>
  TRuneRibbonCallbacks = record
    OnAction, GetLabel, GetVisible, GetEnabled, GetPressed, GetItemCount, GetItemLabel,
      GetSelectedItemIndex: string;
  end;
  /// <summary>Copy of one ribbon control and its static metadata and current resolved state.</summary>
  TRuneRibbonControl = record
    Id, Parent, Kind, LabelText, Tag, Keytip, ImageMso, Size: string;
    Visible, Enabled, Pressed: Boolean;
    /// <summary>Zero-based index or -1 for no selection.</summary>
    SelectedIndex: Integer;
    Items: TRuneRibbonItems;
    Children: TRuneRibbonIds;
    Callbacks: TRuneRibbonCallbacks;
  end;
  /// <summary>An owned array of control descriptions; ordered children and tabs retain their XML order.</summary>
  TRuneRibbonControls = array of TRuneRibbonControl;
  /// <summary>Immutable copy of one atomic state, including XML load generation and monotonically changing revision.</summary>
  TRuneRibbonSnapshot = record
    Generation, Revision: UInt64;
    ActiveTab: string;
    Tabs: TRuneRibbonIds;
    Controls: TRuneRibbonControls;
    /// <summary>Find one exact, case-sensitive control ID, or raise ERuneRibbonError.</summary>
    function Control(const Id: string): TRuneRibbonControl;
  end;
  /// <summary>A single genuine user action or tab selection, delivered after the local state change.</summary>
  TRuneRibbonEvent = record
    EventKind, Id, Kind, Callback, Tag, ItemId: string;
    Generation, Revision: UInt64;
    HasPressed, Pressed: Boolean;
    /// <summary>Zero-based selected index, or -1 when the action has no list selection.</summary>
    SelectedIndex: Integer;
  end;
  /// <summary>State fields that a Delphi provider wants to replace together.</summary>
  TRuneRibbonField = (rrLabel, rrTag, rrKeytip, rrImage, rrEnabled, rrVisible,
    rrPressed, rrItems, rrSelection);
  /// <summary>Explicit field mask: false, an empty item list and clearing selection are distinct from omission.</summary>
  TRuneRibbonFields = set of TRuneRibbonField;
  /// <summary>Delta for a control. An empty SelectedId clears selection; an empty ImageMso removes the icon.</summary>
  TRuneRibbonDelta = record
    Fields: TRuneRibbonFields;
    LabelText, Tag, Keytip, ImageMso, SelectedId: string;
    Visible, Enabled, Pressed: Boolean;
    Items: TRuneRibbonItems;
  end;
  /// <summary>The application handles the action after Rune commits it; reentrant reads and patches are permitted.</summary>
  TRuneRibbonAction = procedure(const Event: TRuneRibbonEvent) of object;
  /// <summary>Supply only fields requested by registered Delphi logic. No callback is invoked during drawing.</summary>
  TRuneRibbonProvider = procedure(const Current: TRuneRibbonControl;
    var Delta: TRuneRibbonDelta) of object;
  /// <summary>A thread-confined controller of one named Ribbon node on a borrowed host, independent of FMX.</summary>
  /// <remarks>Keep the host alive through callbacks and controller use. Do not destroy/reload it inside an action.
  /// Dispatch an incoming copied event via HandleEvent from the host callback or a registered TRuneDispatcher handler.
  /// Programmatic updates do not echo user actions.</remarks>
  TRuneRibbon = class
  private
    FHost: PRuneHost;
    FName: string;
    FNameUtf8: UTF8String;
    FRefreshing: Boolean;
    FOnAction: TRuneRibbonAction;
    FOnResolve: TRuneRibbonProvider;
    procedure ApplyOne(const Id: string; const Delta: TRuneRibbonDelta);
    procedure ImportBytes(const Xml: UTF8String);
  public
    /// <summary>Attach to an existing named kind=ribbon node without loading or replacing the host tree.</summary>
    constructor Create(AHost: PRuneHost; const NodeName: string);
    /// <summary>Replace a host's entire tree with a form containing a single ribbon node. Call only when no other content needs preserving.</summary>
    class procedure PrepareStandalone(AHost: PRuneHost; const NodeName: string;
      ClientWidth: Integer = 960; ClientHeight: Integer = 220); static;
    /// <summary>Atomically import UTF-16 Delphi text. Unpaired surrogates, NUL and over-limit XML are rejected.</summary>
    procedure LoadXml(const Xml: string); overload;
    /// <summary>Read UTF-8 XML (optional BOM) from the current stream position to EOF. Supports nonseekable streams, up to 1 MiB; never closes or rewinds the stream.</summary>
    procedure LoadXml(Stream: TStream); overload;
    /// <summary>Read one consistent copy of the active tab, nodes, metadata and states.</summary>
    function ReadState: TRuneRibbonSnapshot;
    /// <summary>Read the current state and metadata of one exact XML control ID.</summary>
    function ReadControl(const Id: string): TRuneRibbonControl;
    /// <summary>Apply a schema-checked atomic JSON batch, optionally with expected generation and revision.</summary>
    procedure ApplyJson(const Patch: string);
    /// <summary>Activate a visible tab without simulating a click or emitting a user event.</summary>
    procedure SetActiveTab(const Id: string);
    /// <summary>Replace a command, tab or group's label.</summary>
    procedure SetLabel(const Id, Value: string);
    /// <summary>Enable or disable a control; inherited parent state still applies.</summary>
    procedure SetEnabled(const Id: string; Value: Boolean);
    /// <summary>Show or hide a control; hiding the active tab may choose another visible tab.</summary>
    procedure SetVisible(const Id: string; Value: Boolean);
    /// <summary>Replace a toggle's checked state.</summary>
    procedure SetPressed(const Id: string; Value: Boolean);
    /// <summary>Set or clear a dropdown selection by stable item ID; empty clears.</summary>
    procedure SelectItem(const Id, ItemId: string);
    /// <summary>Replace a dropdown's ordered items and selection in one transaction; empty selection clears it.</summary>
    procedure SetItems(const Id: string; const Items: TRuneRibbonItems; const SelectedId: string = '');
    /// <summary>Apply all selected fields atomically, including image, keytip and tag.</summary>
    procedure Update(const Id: string; const Delta: TRuneRibbonDelta);
    /// <summary>Collect symbolic XML getter results from OnResolve on the calling thread, and submit one version-checked patch. Failure leaves the patch unapplied.</summary>
    procedure Refresh;
    /// <summary>Route ribbon_action and ribbon_select_tab for this node to OnAction; return false for another node or event family.</summary>
    function HandleEvent(const NodeName, EventKind, Payload: string): Boolean;
    /// <summary>Explicit application event handler; XML never invokes Delphi methods by reflection.</summary>
    property OnAction: TRuneRibbonAction read FOnAction write FOnAction;
    /// <summary>Optional synchronous resolver for XML-declared getters, used only by an explicit Refresh. Its instance must outlive the current refresh; registration changes take effect on the next call.</summary>
    property OnResolve: TRuneRibbonProvider read FOnResolve write FOnResolve;
  end;

implementation

uses
{$IFDEF FPC}
  fpjson, jsonparser;
{$ELSE}
  System.JSON, System.Generics.Collections;
{$ENDIF}

const
  MaxXml = 1024 * 1024;

type
  // Free Pascal 3.2 TStringBuilder.Append uses RawByteString; do not pass
  // individual UTF-16 code units through a locale codepage (including surrogate pairs).
  TRibbonBuilder = class
  private
    Buffer: UnicodeString;
    Used: Integer;
  public
    procedure Append(const S: UnicodeString);
    function Finish: UnicodeString;
  end;

procedure TRibbonBuilder.Append(const S: UnicodeString);
var Needed, Cap: Integer;
begin
  if Length(S)=0 then Exit;
  if Length(S) > MaxInt-Used then raise ERangeError.Create('Ribbon JSON too long');
  Needed := Used+Length(S); Cap:=Length(Buffer);
  if Needed>Cap then begin
    if Cap<32 then Cap:=32;
    if Cap<=MaxInt div 2 then Cap:=Cap*2 else Cap:=MaxInt;
    if Needed>Cap then Cap:=Needed;
    SetLength(Buffer,Cap);
  end;
  Move(S[1],Buffer[Used+1],Length(S)*SizeOf(WideChar)); Used:=Needed;
end;

function TRibbonBuilder.Finish: UnicodeString;
begin
  Result:=Copy(Buffer,1,Used);
end;

procedure Bad(const Operation, Detail: string; Status: Integer = RUNE_BAD_ARGUMENT);
begin
  raise ERuneRibbonError.CreateStatus(Operation, Status, Detail);
end;

function Encoded(const S: string): UTF8String;
var I, Ch: Integer;
begin
  I := 1;
  while I <= Length(S) do
  begin
    Ch := Ord(S[I]);
    if Ch = 0 then Bad('ribbon text','Embedded NUL');
    if (Ch >= $D800) and (Ch <= $DFFF) then
    begin
      if (Ch > $DBFF) or (I >= Length(S)) or (Ord(S[I+1]) < $DC00) or (Ord(S[I+1]) > $DFFF) then
        Bad('ribbon text','Unpaired Unicode surrogate',RUNE_BAD_UTF8);
      Inc(I);
    end;
    Inc(I);
  end;
  Result := UTF8Encode(S);
end;

function Quoted(const S: string): string;
var I: Integer; B: TRibbonBuilder; C: Char;
begin
  B := TRibbonBuilder.Create;
  try
    B.Append('"');
    for I := 1 to Length(S) do begin
      C := S[I];
      case C of
        '"': B.Append('\"');
        '\': B.Append('\\');
        #0..#31: B.Append('\u' + string(IntToHex(Ord(C),4)));
      else B.Append(C)
      end;
    end;
    B.Append('"'); Result := B.Finish;
  finally B.Free end;
end;

function BoolText(V: Boolean): string;
begin
  if V then Result := 'true' else Result := 'false';
end;

procedure Checked(const Op: string; Code: Integer);
begin
  if Code = RUNE_RIBBON_UNAVAILABLE then CheckRune(Op,Code);
  if Code <> RUNE_OK then raise ERuneRibbonError.CreateStatus(Op,Code);
end;

class function TRuneRibbonItem.Make(const AnId, ALabel: string): TRuneRibbonItem;
begin
  Result.Id := AnId; Result.LabelText := ALabel; Result.Visible := True; Result.Enabled := True;
end;

function TRuneRibbonSnapshot.Control(const Id: string): TRuneRibbonControl;
var I: Integer;
begin
  for I := 0 to High(Controls) do if Controls[I].Id = Id then Exit(Controls[I]);
  Bad('ribbon control',Id,RUNE_BAD_TARGET);
  Result := Default(TRuneRibbonControl);
end;

constructor TRuneRibbon.Create(AHost: PRuneHost; const NodeName: string);
begin
  inherited Create;
  if (AHost = nil) or (NodeName = '') then Bad('bind ribbon','A host and a nonempty target name are required');
  FName := NodeName; FNameUtf8 := Encoded(NodeName); FHost := AHost;
end;

class procedure TRuneRibbon.PrepareStandalone(AHost: PRuneHost; const NodeName: string;
  ClientWidth, ClientHeight: Integer);
var Tree: UTF8String; RootName: string;
begin
  if (AHost = nil) or (NodeName = '') or (ClientWidth < 1) or (ClientHeight < 1) then
    Bad('standalone ribbon','Expected host, target and positive dimensions');
  if not RuneBridgeSupportsRibbon then Checked('standalone ribbon',RUNE_RIBBON_UNAVAILABLE);
  RootName := NodeName + '_window';
  Tree := Encoded('{"kind":"form","fmx_layout":true,"name":'+Quoted(RootName)+',"w":'+string(IntToStr(ClientWidth))+',"h":'+
    string(IntToStr(ClientHeight))+',"children":[{"kind":"ribbon","name":'+Quoted(NodeName)+
    ',"align":"client","w":'+string(IntToStr(ClientWidth))+',"h":'+string(IntToStr(ClientHeight))+'}]}');
  Checked('standalone ribbon',rune_bridge_load_tree(AHost,PAnsiChar(Tree)));
end;

procedure TRuneRibbon.ImportBytes(const Xml: UTF8String);
var I, Offset: Integer;
begin
  if (Length(Xml) = 0) or (Length(Xml) > MaxXml) then Bad('load ribbon XML','Expected 1..1048576 UTF-8 bytes',RUNE_BAD_RANGE);
  for I := 1 to Length(Xml) do if Xml[I] = #0 then Bad('load ribbon XML','Embedded NUL in UTF-8 XML');
  Offset := 0;
  if (Length(Xml) >= 3) and (Byte(Xml[1])=$EF) and (Byte(Xml[2])=$BB) and (Byte(Xml[3])=$BF) then Offset := 3;
  Checked('load ribbon XML',rune_bridge_ribbon_load_v1(FHost,PAnsiChar(FNameUtf8),PAnsiChar(Xml)+Offset));
end;

procedure TRuneRibbon.LoadXml(const Xml: string);
begin
  if Length(Xml)>MaxXml then Bad('load ribbon XML','XML exceeds 1 MiB',RUNE_BAD_RANGE);
  ImportBytes(Encoded(Xml));
end;

procedure TRuneRibbon.LoadXml(Stream: TStream);
var Bytes: UTF8String; Buf: array[0..8191] of Byte; Used, Got, Capacity: Integer;
begin
  if Stream = nil then Bad('load ribbon stream','Nil stream');
  Used := 0; Capacity := 0; Bytes := '';
  repeat
    try Got := Stream.Read(Buf[0],Longint(SizeOf(Buf)))
    except on E:EStreamError do raise ERuneRibbonError.CreateStatus('load ribbon stream',RUNE_IO_ERROR,string(E.Message)) end;
    if (Got < 0) or (Got > SizeOf(Buf)) then Bad('load ribbon stream','Invalid read count',RUNE_IO_ERROR);
    if Got = 0 then Break;
    if Used > MaxXml-Got then Bad('load ribbon stream','XML exceeds 1 MiB',RUNE_BAD_RANGE);
    if Used+Got > Capacity then begin
      if Capacity=0 then Capacity:=SizeOf(Buf) else Capacity:=Capacity*2;
      if Capacity<Used+Got then Capacity:=Used+Got;
      if Capacity>MaxXml then Capacity:=MaxXml;
      SetLength(Bytes,Capacity);
    end;
    Move(Buf[0],Bytes[Used+1],Got); Inc(Used,Got);
  until False;
  SetLength(Bytes,Used); ImportBytes(Bytes);
end;

type
{$IFDEF FPC}
  TNode = TJSONData;
{$ELSE}
  TNode = TJSONValue;
{$ENDIF}

procedure InvalidJson(const Field: string);
begin
  raise ERuneProtocolError.Create('Invalid ribbon JSON field: ' + Field);
end;

function Parse(const Text: string): TNode;
begin
  try
{$IFDEF FPC}
    Result := GetJSON(UTF8Encode(Text), True);
{$ELSE}
    Result := TJSONObject.ParseJSONValue(Text, True);
{$ENDIF}
  except on E: Exception do raise ERuneProtocolError.Create('Invalid ribbon JSON: ' + string(E.Message)) end;
  if not (Result is TJSONObject) then begin Result.Free; InvalidJson('root object') end;
end;

function Field(N: TNode; const Key: string): TNode;
begin
  if not (N is TJSONObject) then InvalidJson(Key);
{$IFDEF FPC}
  Result := TJSONObject(N).Find(UTF8Encode(Key));
{$ELSE}
  Result := TJSONObject(N).GetValue(Key);
{$ENDIF}
end;

function IsNull(N: TNode): Boolean;
begin
{$IFDEF FPC}
  Result := (N = nil) or (N.JSONType = jtNull);
{$ELSE}
  Result := (N = nil) or (N is TJSONNull);
{$ENDIF}
end;

function StrNode(N: TNode; const Key: string; Optional: Boolean): string;
begin
  if Optional and IsNull(N) then Exit('');
  if not (N is TJSONString) then InvalidJson(Key);
{$IFDEF FPC}
  Result := UTF8Decode(UTF8String(N.AsString));
{$ELSE}
  Result := N.Value;
{$ENDIF}
end;

function Str(N: TNode; const Key: string; Optional: Boolean = False): string;
begin
  Result := StrNode(Field(N,Key),Key,Optional);
end;

function Bool(N: TNode; const Key: string): Boolean;
var V: TNode;
begin
  V := Field(N,Key);
{$IFDEF FPC}
  if (V=nil) or (V.JSONType<>jtBoolean) then InvalidJson(Key);
  Result := V.AsBoolean;
{$ELSE}
  if not (V is TJSONBool) then InvalidJson(Key);
  Result := TJSONBool(V).AsBoolean;
{$ENDIF}
end;

function Number(N: TNode; const Key: string): UInt64;
var V: TNode; S: string;
begin
  V:=Field(N,Key);
{$IFDEF FPC}
  if (V=nil) or (V.JSONType<>jtNumber) then InvalidJson(Key);
  S := UTF8Decode(UTF8String(V.AsString));
{$ELSE}
  if not (V is TJSONNumber) then InvalidJson(Key);
  S := V.Value;
{$ENDIF}
  if (S='') or (S[1]<'0') or (S[1]>'9') or not TryStrToUInt64({$IFDEF FPC}UTF8Encode(S){$ELSE}S{$ENDIF},Result) then InvalidJson(Key);
end;

function OptIndex(N: TNode; const Key: string): Integer;
var U: UInt64;
begin
  if IsNull(Field(N,Key)) then Exit(-1);
  U := Number(N,Key); if U > UInt64(MaxInt) then InvalidJson(Key);
  Result := Integer(U);
end;

function ArraySize(N: TNode; const Key: string): Integer;
begin
  if not (N is TJSONArray) then InvalidJson(Key);
  Result := TJSONArray(N).Count;
end;

function Ids(N: TNode; const Key: string): TRuneRibbonIds;
var A: TNode; I: Integer;
begin
  A := Field(N,Key); Result := nil; SetLength(Result,ArraySize(A,Key));
  for I := 0 to High(Result) do Result[I] := StrNode(TJSONArray(A).Items[I],Key,False);
end;

function DecodeControl(N: TNode): TRuneRibbonControl;
var A, Item: TNode; I: Integer;
begin
  Result.Id := Str(N,'id'); Result.Parent := Str(N,'parent',True);
  Result.Kind := Str(N,'kind'); Result.LabelText := Str(N,'label');
  Result.Tag := Str(N,'tag',True); Result.Keytip := Str(N,'keytip',True);
  Result.ImageMso := Str(N,'image_mso',True); Result.Size := Str(N,'size',True);
  Result.Visible := Bool(N,'visible'); Result.Enabled := Bool(N,'enabled');
  Result.Pressed := Bool(N,'pressed'); Result.SelectedIndex := OptIndex(N,'selected_index');
  Result.Children := Ids(N,'children');
  A := Field(N,'items'); SetLength(Result.Items,ArraySize(A,'items'));
  for I := 0 to High(Result.Items) do begin
    Item := TJSONArray(A).Items[I]; Result.Items[I].Id := Str(Item,'id');
    Result.Items[I].LabelText := Str(Item,'label'); Result.Items[I].Visible := Bool(Item,'visible');
    Result.Items[I].Enabled := Bool(Item,'enabled');
  end;
  Result.Callbacks.OnAction := Str(N,'on_action',True);
  Result.Callbacks.GetLabel := Str(N,'get_label',True);
  Result.Callbacks.GetVisible := Str(N,'get_visible',True);
  Result.Callbacks.GetEnabled := Str(N,'get_enabled',True);
  Result.Callbacks.GetPressed := Str(N,'get_pressed',True);
  Result.Callbacks.GetItemCount := Str(N,'get_item_count',True);
  Result.Callbacks.GetItemLabel := Str(N,'get_item_label',True);
  Result.Callbacks.GetSelectedItemIndex := Str(N,'get_selected_item_index',True);
end;

function TRuneRibbon.ReadState: TRuneRibbonSnapshot;
var Root, Controls, Value: TNode; Obj: TJSONObject; I: Integer; S: string;
begin
  try S := ReadRuneRibbonJson(FHost,FNameUtf8)
  except
    on E: EBridgeLoadError do raise;
    on E: ERuneRibbonUnavailableError do raise;
    on E: ERuneBridgeError do raise ERuneRibbonError.CreateStatus('read ribbon',E.Status,string(E.Message));
  end;
  Root := Parse(S);
  try
    Result.Generation := Number(Root,'generation'); Result.Revision := Number(Root,'revision');
    Result.ActiveTab := Str(Root,'active_tab',True); Result.Tabs := Ids(Root,'tabs');
    Controls := Field(Root,'controls'); if not (Controls is TJSONObject) then InvalidJson('controls');
    Obj := TJSONObject(Controls); SetLength(Result.Controls,Obj.Count);
    for I := 0 to High(Result.Controls) do begin
{$IFDEF FPC}
      Value := Obj.Items[I];
{$ELSE}
      Value := Obj.Pairs[I].JsonValue;
{$ENDIF}
      Result.Controls[I] := DecodeControl(Value);
    end;
  finally Root.Free end;
end;

function TRuneRibbon.ReadControl(const Id: string): TRuneRibbonControl;
var State: TRuneRibbonSnapshot;
begin
  State := ReadState; Result := State.Control(Id);
end;

procedure TRuneRibbon.ApplyJson(const Patch: string);
var U: UTF8String;
begin
  U := Encoded(Patch);
  Checked('patch ribbon',rune_bridge_ribbon_patch_v1(FHost,PAnsiChar(FNameUtf8),PAnsiChar(U)));
end;

function DeltaJson(const Id: string; const D: TRuneRibbonDelta): string;
var I: Integer; B: TRibbonBuilder;
  procedure Add(const Key, Raw: string);
  begin B.Append(',"'); B.Append(Key); B.Append('":'); B.Append(Raw) end;
begin
  B := TRibbonBuilder.Create;
  try
    B.Append('{"id":'); B.Append(Quoted(Id));
    if rrLabel in D.Fields then Add('label',Quoted(D.LabelText));
    if rrTag in D.Fields then Add('tag',Quoted(D.Tag));
    if rrKeytip in D.Fields then Add('keytip',Quoted(D.Keytip));
    if rrImage in D.Fields then
      if D.ImageMso='' then Add('image_mso','null') else Add('image_mso',Quoted(D.ImageMso));
    if rrVisible in D.Fields then Add('visible',BoolText(D.Visible));
    if rrEnabled in D.Fields then Add('enabled',BoolText(D.Enabled));
    if rrPressed in D.Fields then Add('pressed',BoolText(D.Pressed));
    if rrItems in D.Fields then begin
      B.Append(',"items":[');
      for I := 0 to High(D.Items) do begin
        if I <> 0 then B.Append(',');
        B.Append('{"id":'); B.Append(Quoted(D.Items[I].Id)); Add('label',Quoted(D.Items[I].LabelText));
        Add('visible',BoolText(D.Items[I].Visible)); Add('enabled',BoolText(D.Items[I].Enabled));
        B.Append('}');
      end;
      B.Append(']');
    end;
    if rrSelection in D.Fields then
      if D.SelectedId='' then Add('selected_id','null') else Add('selected_id',Quoted(D.SelectedId));
    B.Append('}'); Result:=B.Finish;
  finally B.Free end;
end;

procedure TRuneRibbon.ApplyOne(const Id: string; const Delta: TRuneRibbonDelta);
begin
  ApplyJson('{"controls":['+DeltaJson(Id,Delta)+']}');
end;

procedure TRuneRibbon.Update(const Id: string; const Delta: TRuneRibbonDelta);
begin
  ApplyOne(Id,Delta);
end;

procedure TRuneRibbon.SetActiveTab(const Id: string);
begin
  ApplyJson('{"active_tab":'+Quoted(Id)+'}');
end;

procedure TRuneRibbon.SetLabel(const Id, Value: string);
var D: TRuneRibbonDelta;
begin D.Fields:=[rrLabel]; D.LabelText:=Value; ApplyOne(Id,D) end;

procedure TRuneRibbon.SetEnabled(const Id: string; Value: Boolean);
var D: TRuneRibbonDelta;
begin D.Fields:=[rrEnabled]; D.Enabled:=Value; ApplyOne(Id,D) end;

procedure TRuneRibbon.SetVisible(const Id: string; Value: Boolean);
var D: TRuneRibbonDelta;
begin D.Fields:=[rrVisible]; D.Visible:=Value; ApplyOne(Id,D) end;

procedure TRuneRibbon.SetPressed(const Id: string; Value: Boolean);
var D: TRuneRibbonDelta;
begin D.Fields:=[rrPressed]; D.Pressed:=Value; ApplyOne(Id,D) end;

procedure TRuneRibbon.SelectItem(const Id, ItemId: string);
var D: TRuneRibbonDelta;
begin D.Fields:=[rrSelection]; D.SelectedId:=ItemId; ApplyOne(Id,D) end;

procedure TRuneRibbon.SetItems(const Id: string; const Items: TRuneRibbonItems; const SelectedId: string);
var D: TRuneRibbonDelta;
begin D.Fields:=[rrItems,rrSelection]; D.Items:=Items; D.SelectedId:=SelectedId; ApplyOne(Id,D) end;

procedure TRuneRibbon.Refresh;
var S: TRuneRibbonSnapshot; B: TRibbonBuilder; I, N: Integer; D: TRuneRibbonDelta;
    C: TRuneRibbonCallbacks; Provider: TRuneRibbonProvider;
begin
  // The provider may unsubscribe or replace itself during its first call.
  // Capture the route for this one transaction; the new route applies on the next Refresh.
  Provider:=FOnResolve;
  if not Assigned(Provider) then Exit;
  if FRefreshing then Bad('refresh ribbon','Refresh is already in progress');
  FRefreshing:=True;
  try
    S:=ReadState;
    B:=TRibbonBuilder.Create;
    try
      B.Append('{"generation":'); B.Append(string(UIntToStr(S.Generation))); B.Append(',"revision":');
      B.Append(string(UIntToStr(S.Revision))); B.Append(',"controls":['); N:=0;
      for I:=0 to High(S.Controls) do begin
        C:=S.Controls[I].Callbacks;
        if (C.GetLabel='') and (C.GetVisible='') and (C.GetEnabled='') and (C.GetPressed='') and
           (C.GetItemCount='') and (C.GetItemLabel='') and (C.GetSelectedItemIndex='') then Continue;
        D:=Default(TRuneRibbonDelta); Provider(S.Controls[I],D);
        if D.Fields=[] then Continue;
        if N<>0 then B.Append(','); Inc(N); B.Append(DeltaJson(S.Controls[I].Id,D));
      end;
      B.Append(']}'); if N>0 then ApplyJson(B.Finish);
    finally B.Free end;
  finally FRefreshing:=False end;
end;

function TRuneRibbon.HandleEvent(const NodeName, EventKind, Payload: string): Boolean;
var N: TNode; E: TRuneRibbonEvent;
begin
  Result:=(NodeName=FName) and ((EventKind='ribbon_action') or (EventKind='ribbon_select_tab'));
  if not Result or not Assigned(FOnAction) then Exit;
  N:=Parse(Payload);
  try
    E.EventKind:=EventKind; E.Id:=Str(N,'id'); E.Kind:=Str(N,'kind');
    E.Callback:=Str(N,'callback',True); E.Tag:=Str(N,'tag',True); E.ItemId:=Str(N,'item_id',True);
    E.Generation:=Number(N,'generation'); E.Revision:=Number(N,'revision');
    E.HasPressed:=not IsNull(Field(N,'pressed')); E.Pressed:=E.HasPressed and Bool(N,'pressed');
    E.SelectedIndex:=OptIndex(N,'selected_index');
  finally N.Free end;
  FOnAction(E);
end;

end.
