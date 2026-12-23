unit LclToRuneJson;

{$mode objfpc}{$H+}{$codepage utf8}{$B-}
interface

uses Classes, Controls, Forms, RuneProjection;

type
  /// <summary>Project an already instantiated, trusted LCL form as a Rune reference-layout snapshot.</summary>
  /// <remarks>Use only on the owner GUI thread. The caller owns the normally compiled form.
  /// No LFM streams, class factories, RTTI method invocation, arbitrary components or pixel capture.</remarks>
  TLclRuneProjection = class(TComponent)
  private
    FForm: TForm;
    FDoc: TRuneProjectionDocument;
    FTargets: TStringList;
    FScope: UnicodeString;
    FThread: TThreadID;
    function GetDiagnosticCount:Integer;
    function GetDiagnostic(Index:Integer):TRuneProjectionDiagnostic;
    procedure CheckThread;
    procedure Scan(AParent: TWinControl; AParentNode: Integer; const APath: UnicodeString; ADepth: Integer);
    function CanDispatch(AControl: TControl; const AId: UnicodeString): Boolean;
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    /// <summary>Take the current client geometry and authored flags, including children of unshown forms.</summary>
    constructor CreateProjection(AForm:TForm; const AScope:UnicodeString = '');
    /// <summary>Drop the component map; ownership of the source form never transfers.</summary>
    destructor Destroy; override;
    /// <summary>Publish a complete validated JSON snapshot, or raise with structured diagnostics.</summary>
    function ToJson: UnicodeString;
    /// <summary>Forward recognized Rune press/change events to an unblocked, still-live real control.</summary>
    /// <remarks>Assigning an identical value is idempotent. Handlers own their native business logic;
    /// queue disposal until they return. Rebuild after any change to structure or projected properties.</remarks>
    function DispatchRuneEvent(const AId, AKind, APayload: UnicodeString): Boolean;
    /// <summary>Resolve a case-sensitive wire ID to the index in this snapshot, or -1.</summary>
    function FindWireId(const AId:UnicodeString):Integer;
    /// <summary>Read a source-control identity and structural path by snapshot index.</summary>
    function SourceInfo(ANode:Integer):TRuneProjectionSource;
    /// <summary>Number of blocking compatibility or validation diagnostics for this snapshot.</summary>
    property DiagnosticCount:Integer read GetDiagnosticCount;
    /// <summary>Read a checked diagnostic; component text is never included in error details.</summary>
    property Diagnostics[Index:Integer]:TRuneProjectionDiagnostic read GetDiagnostic;
  end;

/// <summary>Serialize a trusted, already loaded LCL form as a one-shot snapshot with an optional encoded scope.</summary>
/// <remarks>Use TLclRuneProjection instead when the caller also needs event dispatch or structured diagnostics.</remarks>
function SerializeLclFormToRuneJson(AForm:TForm; const AScope:UnicodeString=''):UnicodeString;

implementation

uses SysUtils, ExtCtrls, StdCtrls, FPJSON, JSONParser, JSONScanner, RuneErrors, RuneWireUtf8, Gtk2;

type
  ELclProjectionEncoding = class(ERuneSerializationError);
  TButtonAccess = class(TButton);

function U(const S:string):UnicodeString;
var R:UTF8String;
begin
  Result:=UTF8Decode(UTF8String(S)); R:=UTF8Encode(Result);
  if (Length(R)<>Length(S)) or ((S<>'') and (CompareByte(R[1],S[1],Length(S))<>0)) then
    raise ELclProjectionEncoding.Create('LCL source text is not valid UTF-8');
end;

function ProtectedEdit(E:TEdit):Boolean;
var W:PGtkWidget;
begin
  Result:=(E.PasswordChar<>#0) or (E.EchoMode<>emNormal);
  if Result or not E.HandleAllocated then Exit;
  W:=PGtkWidget(E.Handle);
  // GTK private entry masking can be applied directly without changing the LCL properties.
  // Never inspect native contents, nor create any widget to discover its mode.
  Result:=(W=nil) or not GTK_IS_ENTRY(W) or not gtk_entry_get_visibility(PGtkEntry(W));
end;

constructor TLclRuneProjection.CreateProjection(AForm:TForm; const AScope:UnicodeString);
var Root,Dpi:Integer;
begin
  inherited Create(nil);
  FThread:=GetCurrentThreadId;CheckThread;
  if AForm=nil then raise ERuneSerializationError.Create('Missing trusted LCL source form');
  FForm:=AForm;FScope:=AScope;FDoc:=TRuneProjectionDocument.Create;
  FTargets:=TStringList.Create;FTargets.CaseSensitive:=True;FTargets.Sorted:=True;
  FForm.FreeNotification(Self);
  Dpi:=FForm.PixelsPerInch;
  if Dpi<=0 then begin FDoc.Reject('invalid-dpi','root',U(FForm.ClassName),'PixelsPerInch','The LCL form has no usable reference DPI');Exit end;
  try
    Root:=FDoc.AddNode(-1,rpkForm,RuneProjectionId(FScope,U(FForm.Name),'root'),0,0,
      FForm.ClientWidth*96.0/Dpi,FForm.ClientHeight*96.0/Dpi,True,FForm.Enabled);
    FDoc.SetSource(Root,U(FForm.Name),'root');Scan(FForm,Root,'root',0);
  except on ELclProjectionEncoding do FDoc.Reject('invalid-utf8','root',U(FForm.ClassName),'Name','LCL source name is not valid UTF-8');
    on ERuneSerializationError do begin
    if FDoc.DiagnosticCount=0 then FDoc.Reject('invalid-form','root',U(FForm.ClassName),'Name','Invalid source identity or tree');
  end end;
end;

procedure TLclRuneProjection.CheckThread;
begin
  if (GetCurrentThreadId<>FThread) or (FThread<>MainThreadID) then
    raise ERuneSerializationError.Create('LCL projection requires the owning GUI thread');
end;

procedure TLclRuneProjection.Scan(AParent:TWinControl;AParentNode:Integer;const APath:UnicodeString;ADepth:Integer);
var I,N,Dpi:Integer;C:TControl;K:TRuneProjectionKind;P,Id:UnicodeString; E:TEdit; B:TCheckBox; Panel:TPanel;
  procedure Reject(const Code,Prop,Reason:UnicodeString);
  begin FDoc.Reject(Code,P,U(C.ClassName),Prop,Reason) end;
begin
  if (AParent.ControlCount<>0) and (ADepth>=RuneProjectionMaxDepth-1) then begin FDoc.Reject('depth',APath,U(AParent.ClassName),'Controls','Control tree too deep');Exit end;
  // LCL scales client coordinates for the whole form; use the form's layout DPI, not the screen's,
  // which can differ while a loaded form is deliberately unshown.
  Dpi:=FForm.PixelsPerInch;
  for I:=0 to AParent.ControlCount-1 do begin
    C:=AParent.Controls[I];P:=APath+'/'+U(IntToStr(I));
    try
    if C.ClassType=TPanel then K:=rpkPanel
    else if C.ClassType=TLabel then K:=rpkLabel
    else if C.ClassType=TButton then K:=rpkButton
    else if C.ClassType=TEdit then K:=rpkEdit
    else if C.ClassType=TCheckBox then K:=rpkCheckBox
    else begin Reject('unsupported-class','','This LCL class is not part of the reference-layout projection');Continue end;
    if K=rpkEdit then begin
      E:=TEdit(C);
      if ProtectedEdit(E) then begin Reject('protected-edit','EchoMode','A protected edit cannot be projected');Continue end;
      if E.CharCase<>ecNormal then begin Reject('unsupported-property','CharCase','Character case conversion is not represented');Continue end;
      if E.NumbersOnly then begin Reject('unsupported-property','NumbersOnly','Native numeric filtering is not projected');Continue end;
    end;
    if (K=rpkButton) and (TButton(C).Default or TButton(C).Cancel or (TButton(C).ModalResult<>mrNone)) then begin
      Reject('unsupported-property','ModalResult','Implicit default, cancel and modal form behavior are not projected');Continue end;
    if K=rpkPanel then begin
      Panel:=TPanel(C);
      if Panel.Caption<>'' then begin Reject('unsupported-property','Caption','Use a child label for panel captions');Continue end;
      if (Panel.BorderStyle<>bsNone) or (Panel.BevelInner<>bvNone) or (Panel.BevelOuter<>bvNone) or (Panel.BorderWidth<>0) then begin
        Reject('unsupported-property','BorderStyle','Nonzero panel frame insets are not represented by a Rune layout');Continue end;
    end;
    if K=rpkCheckBox then begin B:=TCheckBox(C); if B.AllowGrayed or (B.State=cbGrayed) then begin
      Reject('unsupported-property','AllowGrayed','A tri-state control cannot be projected as a two-state checkbox');Continue end end;
    if (K<>rpkPanel) and (C is TWinControl) and (TWinControl(C).ControlCount<>0) then begin
      Reject('unsupported-children','Controls','A projected leaf cannot contain child controls');Continue end;
    Id:=RuneProjectionId(FScope,U(C.Name),P);
    N:=FDoc.AddNode(AParentNode,K,Id,C.Left*96.0/Dpi,C.Top*96.0/Dpi,C.Width*96.0/Dpi,C.Height*96.0/Dpi,C.Visible,C.Enabled);
    FDoc.SetSource(N,U(C.Name),P);
    FTargets.AddObject(UTF8Encode(Id),C);C.FreeNotification(Self);
    case K of
      rpkPanel: Scan(TPanel(C),N,P,ADepth+1);
      rpkLabel: FDoc.SetCaption(N,U(TLabel(C).Caption));
      rpkButton: FDoc.SetCaption(N,U(TButton(C).Caption));
      rpkCheckBox: begin B:=TCheckBox(C); FDoc.SetCaption(N,U(B.Caption)); FDoc.SetChecked(N,B.Checked) end;
      rpkEdit: begin E:=TEdit(C); FDoc.SetEdit(N,U(E.Text),U(E.TextHint),E.ReadOnly,E.MaxLength) end;
    end;
    except on ELclProjectionEncoding do Reject('invalid-utf8','Name/Text','LCL component text is not valid UTF-8') end;
  end;
end;

function SerializeLclFormToRuneJson(AForm:TForm;const AScope:UnicodeString):UnicodeString;
var P:TLclRuneProjection;
begin P:=TLclRuneProjection.CreateProjection(AForm,AScope);try Result:=P.ToJson finally P.Free end end;

function TLclRuneProjection.FindWireId(const AId:UnicodeString):Integer;
begin CheckThread;Result:=FDoc.FindWireId(AId) end;
function TLclRuneProjection.SourceInfo(ANode:Integer):TRuneProjectionSource;
begin CheckThread;Result:=FDoc.SourceInfo(ANode) end;
function TLclRuneProjection.GetDiagnosticCount:Integer;
begin CheckThread;Result:=FDoc.DiagnosticCount end;
function TLclRuneProjection.GetDiagnostic(Index:Integer):TRuneProjectionDiagnostic;
begin CheckThread;Result:=FDoc.Diagnostics[Index] end;
function TLclRuneProjection.ToJson:UnicodeString;
begin CheckThread;Result:=FDoc.ToJson end;

function TLclRuneProjection.CanDispatch(AControl:TControl;const AId:UnicodeString):Boolean;
var C:TControl; P:TWinControl; I,N,Depth:Integer; Path:UnicodeString; Info:TRuneProjectionSource;
begin
  if (FDoc.DiagnosticCount<>0) or (FForm=nil) or (AControl=nil) then Exit(False);
  N:=FDoc.FindWireId(AId);if N<0 then Exit(False);
  Info:=FDoc.SourceInfo(N);try if Info.SourceName<>U(AControl.Name) then Exit(False) except on ELclProjectionEncoding do Exit(False) end;
  C:=AControl;Path:='';Depth:=1;
  while (C<>nil) and (C<>FForm) do begin
    Inc(Depth);if Depth>RuneProjectionMaxDepth then Exit(False);
    if (csDestroying in C.ComponentState) or not C.Visible or not C.Enabled then Exit(False);
    P:=C.Parent;if P=nil then Exit(False);
    I:=0;while (I<P.ControlCount) and (P.Controls[I]<>C) do Inc(I);
    if I=P.ControlCount then Exit(False);
    Path:='/'+U(IntToStr(I))+Path; C:=P;
  end;
  Result:=(C=FForm) and not (csDestroying in FForm.ComponentState) and FForm.Enabled and ('root'+Path=Info.SourcePath);
end;

function TLclRuneProjection.DispatchRuneEvent(const AId,AKind,APayload:UnicodeString):Boolean;
var I:Integer; C:TControl; J,V:TJSONData; E:TEdit; B:TCheckBox; T:UnicodeString; Want,IsPress:Boolean; Raw:UTF8String; Parser:TJSONParser;
begin
  CheckThread;Result:=False;
  if not FTargets.Find(UTF8Encode(AId),I) then Exit;
  C:=TControl(FTargets.Objects[I]);if not CanDispatch(C,AId) then Exit;
  IsPress:=(C.ClassType=TButton) and (AKind='press');
  if not IsPress and ((AKind<>'change') or ((C.ClassType<>TEdit) and (C.ClassType<>TCheckBox))) then Exit;
  if (Length(APayload)>RuneProjectionMaxBytes) or (Pos(#0,APayload)>0) then Exit;
  try Raw:=WireEncode(APayload); if Length(Raw)>RuneProjectionMaxBytes then Exit;
    if Pos('\u',APayload)>0 then Raw:=WireJsonUtf8(APayload); Parser:=TJSONParser.Create(Raw,[joStrict]);try J:=Parser.Parse finally Parser.Free end;
  except on EScannerError do Exit; on EJSONParser do Exit; on EJSON do Exit; on ERuneProtocolError do Exit end;
  try
    if (J=nil) or (J.JSONType<>jtObject) then Exit;
    if IsPress then begin
      if TButton(C).Default or TButton(C).Cancel or (TButton(C).ModalResult<>mrNone) then Exit;
      TButtonAccess(C).Click;Exit(True) end;
    if C.ClassType=TEdit then begin
      E:=TEdit(C);if E.ReadOnly or ProtectedEdit(E) or (E.CharCase<>ecNormal) or E.NumbersOnly then Exit;
      V:=TJSONObject(J).Find('text');if (V=nil) or (V.JSONType<>jtString) then Exit;
      try T:=WireJsonString(UTF8String(V.AsString)); except on ERuneProtocolError do Exit end;
      if (Pos(#0,T)>0) or (Pos(#13,T)>0) or (Pos(#10,T)>0) or ((E.MaxLength>0) and (Length(T)>E.MaxLength)) then Exit;
      if U(E.Text)<>T then E.Text:=UTF8Encode(T);
    end else begin
      B:=TCheckBox(C);if B.AllowGrayed or (B.State=cbGrayed) then Exit;
      V:=TJSONObject(J).Find('checked');if (V=nil) or (V.JSONType<>jtBoolean) then Exit;
      Want:=V.AsBoolean;if B.Checked<>Want then B.Checked:=Want;
    end;
    Result:=True;
  finally J.Free end;
end;

procedure TLclRuneProjection.Notification(AComponent:TComponent;Operation:TOperation);
var I:Integer;
begin
  inherited;
  if (Operation<>opRemove) or (FTargets=nil) then Exit;
  if AComponent=FForm then begin FForm:=nil;FTargets.Clear;Exit end;
  I:=FTargets.IndexOfObject(AComponent);if I>=0 then FTargets.Delete(I);
end;

destructor TLclRuneProjection.Destroy;
begin FreeAndNil(FTargets);FreeAndNil(FDoc);inherited end;

end.
