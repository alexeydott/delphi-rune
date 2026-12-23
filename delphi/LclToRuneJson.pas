unit LclToRuneJson;

{$mode objfpc}{$H+}{$codepage utf8}{$B-}
interface

uses Classes, Controls, Forms, RuneProjection, RuneHostController;

type
  /// <summary>Project an already instantiated, trusted LCL form as a Rune reference-layout snapshot.</summary>
  /// <remarks>Use only on the owner GUI thread. The caller owns the normally compiled form.
  /// Fixed snapshots read current positions. Responsive snapshots use the authored parent-anchor baseline and validated docks; they do not realize, show or rearrange a hidden form.
  /// No LFM streams, class factories, RTTI method invocation, arbitrary components or pixel capture.</remarks>
  TLclRuneProjection = class(TComponent)
  private
    FForm: TForm;
    FDoc: TRuneProjectionDocument;
    FTargets: TStringList;
    FScope: UnicodeString;
    FThread: TThreadID;
    FMode:TRuneProjectionMode;
    FSourceCount:Integer;
    FScanLimit:Boolean;
    FKinds:array of TRuneProjectionKind;
    procedure CheckLayout(C:TControl;const Path:UnicodeString);
    procedure ApplyLayout(C:TControl;Node:Integer;const Path:UnicodeString);
    function GetDiagnosticCount:Integer;
    function GetDiagnostic(Index:Integer):TRuneProjectionDiagnostic;
    procedure CheckThread;
    procedure Scan(AParent: TWinControl; AParentNode: Integer; const APath: UnicodeString; ADepth: Integer; ParentW,ParentH:Int64);
    function CanDispatch(AControl: TControl; const AId: UnicodeString): Boolean;
  protected
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    /// <summary>Take a fixed or opt-in responsive snapshot of a trusted, fully loaded source form, including unshown children.</summary>
    constructor CreateProjection(AForm:TForm; const AScope:UnicodeString = '';AMode:TRuneProjectionMode=rpmFixed);
    /// <summary>Drop the component map; ownership of the source form never transfers.</summary>
    destructor Destroy; override;
    /// <summary>Publish a complete validated JSON snapshot, or raise with structured diagnostics.</summary>
    function ToJson: UnicodeString;
    /// <summary>Forward recognized Rune press/change events to an unblocked, still-live real control.</summary>
    /// <remarks>Assigning an identical value is idempotent. Handlers own their native business logic;
    /// queue disposal until they return. Rebuild after any change to structure or projected properties.</remarks>
    function DispatchRuneEvent(const AId, AKind, APayload: UnicodeString): Boolean;
    /// <summary>Offer a copied host event to this projection. Unsupported event kinds remain available to the application.</summary>
    /// <remarks>A matching authored interaction that is stale, malformed, or disabled is consumed as rejected; it never falls through.</remarks>
    function DispatchHostEvent(const Event:TRuneHostEvent):TRuneProjectionDecision;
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
/// <remarks>Use TLclRuneProjection for structured diagnostics or LoadLclForm to bind authored native events to a controller.</remarks>
function SerializeLclFormToRuneJson(AForm:TForm; const AScope:UnicodeString='';AMode:TRuneProjectionMode=rpmFixed):UnicodeString;

/// <summary>Load a trusted, compiled LCL form and its events into a Rune controller in one validated operation.</summary>
/// <remarks>The controller owns the projection after success, never the caller's form. Existing content survives a rejected replacement.</remarks>
procedure LoadLclForm(Controller:TRuneHostController;Blueprint:TForm;const Scope:UnicodeString='';Mode:TRuneProjectionMode=rpmFixed);

implementation

uses SysUtils, Types, ExtCtrls, StdCtrls, FPJSON, JSONParser, JSONScanner, RuneErrors, RuneWireUtf8, Gtk2;

type
  ELclProjectionEncoding = class(ERuneSerializationError);
  TButtonAccess = class(TButton);
  TLclProjectionControlAccess = class(TControl);
  TLclProjectionWinAccess = class(TWinControl);
  TReferenceBox=record X,Y,W,H:Int64 end;
  TDockReserve=record L,T,R,B:Int64 end;

function Nonnegative(V:Int64):Int64;inline;
begin if V<0 then Result:=0 else Result:=V end;

function ReferenceBox(C:TControl;ParentW,ParentH:Int64;const Z:TDockReserve):TReferenceBox;
var B:TRect;PS:TSize;NearX,FarX,NearY,FarY:Boolean;
begin
  // Gtk2 deliberately postpones normal layout until a form is shown.
  // BaseBounds and BaseParentClientSize are Lazarus' authored anchor baseline, already PPI-adjusted.
  // Resolve only our audited subset without creating a widget, running a callback or changing source geometry.
  Result.X:=C.Left;Result.Y:=C.Top;Result.W:=C.Width;Result.H:=C.Height;
  case C.Align of
    alTop:begin Result.X:=0;Result.Y:=0;Result.W:=ParentW end;
    alBottom:begin Result.X:=0;Result.Y:=ParentH-Result.H;Result.W:=ParentW end;
    alLeft:begin Result.X:=0;Result.Y:=Z.T;Result.H:=Nonnegative(ParentH-Z.T-Z.B) end;
    alRight:begin Result.X:=ParentW-Result.W;Result.Y:=Z.T;Result.H:=Nonnegative(ParentH-Z.T-Z.B) end;
    alClient:begin Result.X:=Z.L;Result.Y:=Z.T;Result.W:=Nonnegative(ParentW-Z.L-Z.R);Result.H:=Nonnegative(ParentH-Z.T-Z.B) end;
    alNone:begin
      B:=TLclProjectionControlAccess(C).BaseBounds;PS:=TLclProjectionControlAccess(C).BaseParentClientSize;
      // A zero baseline on a dynamically created undocked control is not an authored reference.
      // CheckLayout rejects it instead of guessing the hidden-versus-realized widget size.
      if (PS.cx<=0) or (PS.cy<=0) then Exit;
      NearX:=akLeft in C.Anchors;FarX:=akRight in C.Anchors;NearY:=akTop in C.Anchors;FarY:=akBottom in C.Anchors;
      if NearX then begin Result.X:=B.Left;if FarX then Result.W:=Nonnegative(ParentW-PS.cx+B.Right-Result.X) end
      else if FarX then Result.X:=ParentW-PS.cx+B.Right-Result.W;
      if NearY then begin Result.Y:=B.Top;if FarY then Result.H:=Nonnegative(ParentH-PS.cy+B.Bottom-Result.Y) end
      else if FarY then Result.Y:=ParentH-PS.cy+B.Bottom-Result.H;
    end;
  end;
end;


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

constructor TLclRuneProjection.CreateProjection(AForm:TForm; const AScope:UnicodeString;AMode:TRuneProjectionMode);
var Root,Dpi:Integer;
begin
  inherited Create(nil);
  FThread:=GetCurrentThreadId;CheckThread;
  if AForm=nil then raise ERuneSerializationError.Create('Missing trusted LCL source form');
  FForm:=AForm;FSourceCount:=1;FScope:=AScope;FMode:=AMode;FDoc:=TRuneProjectionDocument.Create;
  if FMode=rpmResponsive then FDoc.EnableResponsiveLayout;
  FTargets:=TStringList.Create;FTargets.CaseSensitive:=True;FTargets.Sorted:=True;
  FForm.FreeNotification(Self);
  Dpi:=FForm.PixelsPerInch;
  if Dpi<=0 then begin FDoc.Reject('invalid-dpi','root',U(FForm.ClassName),'PixelsPerInch','The LCL form has no usable reference DPI');Exit end;
  try
    Root:=FDoc.AddNode(-1,rpkForm,RuneProjectionId(FScope,U(FForm.Name),'root'),0,0,
      FForm.ClientWidth*96.0/Dpi,FForm.ClientHeight*96.0/Dpi,True,FForm.Enabled);
    FDoc.SetSource(Root,U(FForm.Name),'root');if FMode=rpmResponsive then CheckLayout(FForm,'root');Scan(FForm,Root,'root',0,FForm.ClientWidth,FForm.ClientHeight);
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

procedure TLclRuneProjection.Scan(AParent:TWinControl;AParentNode:Integer;const APath:UnicodeString;ADepth:Integer;ParentW,ParentH:Int64);
var I,N,Dpi:Integer;C:TControl;K:TRuneProjectionKind;P,Id:UnicodeString; E:TEdit; B:TCheckBox; Panel:TPanel; Bounds:TReferenceBox; Z:TDockReserve;Seen:set of TAlign;
  procedure Reject(const Code,Prop,Reason:UnicodeString);
  begin FDoc.Reject(Code,P,U(C.ClassName),Prop,Reason) end;
begin
  if FScanLimit then Exit;
  if AParent.ControlCount>RuneProjectionMaxNodes-FSourceCount then begin
    FScanLimit:=True;FDoc.Reject('node-limit',APath,U(AParent.ClassName),'Controls','Too many input controls');Exit;
  end;
  Inc(FSourceCount,AParent.ControlCount);
  if (AParent.ControlCount<>0) and (ADepth>=RuneProjectionMaxDepth-1) then begin FDoc.Reject('depth',APath,U(AParent.ClassName),'Controls','Control tree too deep');Exit end;
  // LCL scales client coordinates for the whole form; use the form's layout DPI, not the screen's,
  // which can differ while a loaded form is deliberately unshown.
  Dpi:=FForm.PixelsPerInch;Z:=Default(TDockReserve);Seen:=[];
  if FMode=rpmResponsive then for I:=0 to AParent.ControlCount-1 do begin
    C:=AParent.Controls[I];if not (C.Align in [alTop,alBottom,alLeft,alRight,alClient]) then Continue;
    P:=APath+'/'+U(IntToStr(I));
    if not C.Visible then Reject('unsupported-layout','Visible','A hidden dock has no stable reference allocation');
    if C.Align in Seen then Reject('unsupported-layout','Align','Only one control may dock to each side or client of a parent')
    else Include(Seen,C.Align);
    case C.Align of alTop:Z.T:=C.Height;alBottom:Z.B:=C.Height;alLeft:Z.L:=C.Width;alRight:Z.R:=C.Width else ;end;
  end;
  if (FMode=rpmResponsive) and ((Z.L+Z.R>ParentW) or (Z.T+Z.B>ParentH)) then
    FDoc.Reject('unsupported-layout',APath,U(AParent.ClassName),'Bounds','Docked reference controls do not fit their parent');
  for I:=0 to AParent.ControlCount-1 do begin
    if FScanLimit then Exit;C:=AParent.Controls[I];P:=APath+'/'+U(IntToStr(I));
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
    if FMode=rpmResponsive then Bounds:=ReferenceBox(C,ParentW,ParentH,Z)
    else begin Bounds.X:=C.Left;Bounds.Y:=C.Top;Bounds.W:=C.Width;Bounds.H:=C.Height end;
    N:=FDoc.AddNode(AParentNode,K,Id,Bounds.X*96.0/Dpi,Bounds.Y*96.0/Dpi,Bounds.W*96.0/Dpi,Bounds.H*96.0/Dpi,C.Visible,C.Enabled);
    if N>=Length(FKinds) then SetLength(FKinds,2*(N+1));FKinds[N]:=K;
    FDoc.SetSource(N,U(C.Name),P);if FMode=rpmResponsive then ApplyLayout(C,N,P);
    FTargets.AddObject(UTF8Encode(Id),C);C.FreeNotification(Self);
    case K of
      rpkPanel: Scan(TPanel(C),N,P,ADepth+1,Bounds.W,Bounds.H);
      rpkLabel: FDoc.SetCaption(N,U(TLabel(C).Caption));
      rpkButton: FDoc.SetCaption(N,U(TButton(C).Caption));
      rpkCheckBox: begin B:=TCheckBox(C); FDoc.SetCaption(N,U(B.Caption)); FDoc.SetChecked(N,B.Checked) end;
      rpkEdit: begin E:=TEdit(C); FDoc.SetEdit(N,U(E.Text),U(E.TextHint),E.ReadOnly,E.MaxLength) end;
    end;
    except on ELclProjectionEncoding do Reject('invalid-utf8','Name/Text','LCL component text is not valid UTF-8') end;
  end;
end;

function SerializeLclFormToRuneJson(AForm:TForm;const AScope:UnicodeString;AMode:TRuneProjectionMode):UnicodeString;
var P:TLclRuneProjection;
begin P:=TLclRuneProjection.CreateProjection(AForm,AScope,AMode);try Result:=P.ToJson finally P.Free end end;

procedure LoadLclForm(Controller:TRuneHostController;Blueprint:TForm;const Scope:UnicodeString;Mode:TRuneProjectionMode);
var P:TLclRuneProjection;
begin
  if Controller=nil then raise ERuneSerializationError.Create('Missing Rune host controller for LCL projection');
  P:=TLclRuneProjection.CreateProjection(Blueprint,Scope,Mode);
  try Controller.LoadProjectedTree(P.ToJson,P,@P.DispatchHostEvent);P:=nil finally P.Free end;
end;

function TLclRuneProjection.DispatchHostEvent(const Event:TRuneHostEvent):TRuneProjectionDecision;
var N:Integer;
begin
  CheckThread;N:=FDoc.FindWireId(Event.ControlId);Result:=rpdUnclaimed;
  if (N<1) or (N>=Length(FKinds)) then Exit;
  case FKinds[N] of
    rpkButton:if Event.Kind<>'press' then Exit;
    rpkEdit,rpkCheckBox:if Event.Kind<>'change' then Exit;
    else Exit;
  end;
  if DispatchRuneEvent(Event.ControlId,Event.Kind,Event.Payload) then Result:=rpdHandled else Result:=rpdRejected;
end;

function TLclRuneProjection.FindWireId(const AId:UnicodeString):Integer;
begin CheckThread;Result:=FDoc.FindWireId(AId) end;
function TLclRuneProjection.SourceInfo(ANode:Integer):TRuneProjectionSource;
begin CheckThread;Result:=FDoc.SourceInfo(ANode) end;
function TLclRuneProjection.GetDiagnosticCount:Integer;
begin CheckThread;Result:=FDoc.DiagnosticCount end;
function TLclRuneProjection.GetDiagnostic(Index:Integer):TRuneProjectionDiagnostic;
begin CheckThread;Result:=FDoc.Diagnostics[Index] end;
{ Responsive reference-layout subset for normal LCL controls. The source owns its native layout. }
procedure TLclRuneProjection.CheckLayout(C:TControl;const Path:UnicodeString);
var Side:TAnchorKind; W:TWinControl;
  procedure Reject(const Prop,Reason:UnicodeString);
  begin FDoc.Reject('unsupported-layout',Path,U(C.ClassName),Prop,Reason) end;
begin
  if C.BiDiMode<>bdLeftToRight then Reject('BiDiMode','Mirrored or contextual native layouts are not projected');
  if (C=FForm) and (FForm.BorderWidth<>0) then Reject('BorderWidth','Nonzero native client border insets are not supported');
  if Assigned(TLclProjectionControlAccess(C).OnResize) or Assigned(TLclProjectionControlAccess(C).OnChangeBounds) or
     Assigned(TLclProjectionControlAccess(C).OnConstrainedResize) then
    Reject('OnResize','A native layout callback cannot be replayed by the Rune layout engine');
  if (C<>FForm) and (C.Align=alNone) and ((TLclProjectionControlAccess(C).BaseParentClientSize.cx<=0) or
     (TLclProjectionControlAccess(C).BaseParentClientSize.cy<=0)) then
    Reject('BaseParentClientSize','The control has no positive authored parent anchor baseline');
  if C.AutoSize then Reject('AutoSize','Intrinsic size negotiation is not available in a responsive projection');
  if (C.Constraints.MinWidth<>0) or (C.Constraints.MinHeight<>0) or
     (C.Constraints.MaxWidth<>0) or (C.Constraints.MaxHeight<>0) then
    Reject('Constraints','Native min/max constraints are not part of this layout mode');
  if (C.BorderSpacing.Left<>0) or (C.BorderSpacing.Top<>0) or
     (C.BorderSpacing.Right<>0) or (C.BorderSpacing.Bottom<>0) or (C.BorderSpacing.Around<>0) or
     (C.BorderSpacing.InnerBorder<>0) or (C.BorderSpacing.CellAlignHorizontal<>ccaFill) or (C.BorderSpacing.CellAlignVertical<>ccaFill) then
    Reject('BorderSpacing','Nonzero Lazarus border spacing requires a separate layout contract');
  for Side:=Low(TAnchorKind) to High(TAnchorKind) do if (C.AnchorSide[Side]<>nil) and (C.AnchorSide[Side].Control<>nil) then begin
    Reject('AnchorSide','Linked anchors depend on native sibling layout'); Break end;
  if C is TWinControl then begin
    W:=TWinControl(C);
    if Assigned(TLclProjectionWinAccess(W).OnAlignPosition) or Assigned(TLclProjectionWinAccess(W).OnAlignInsertBefore) then
      Reject('OnAlignPosition','Custom alignment handlers cannot be projected');
    if (C=FForm) and (FForm.AutoScroll or (FForm.HorzScrollBar.Position<>0) or (FForm.VertScrollBar.Position<>0)) then
      Reject('AutoScroll','Scrolled native form coordinates are not part of responsive layout');
    if (W.ChildSizing.Layout<>cclNone) or (W.ChildSizing.LeftRightSpacing<>0) or (W.ChildSizing.TopBottomSpacing<>0) or
       (W.ChildSizing.HorizontalSpacing<>0) or (W.ChildSizing.VerticalSpacing<>0) then
      Reject('ChildSizing','Non-default Lazarus child layout and spacing are not mapped');
  end;
end;

procedure TLclRuneProjection.ApplyLayout(C:TControl;Node:Integer;const Path:UnicodeString);
var Align:TRuneProjectionAlign;Anchors,Authored:TRuneProjectionAnchors;
begin
  CheckLayout(C,Path);Authored:=[];
  if akLeft in C.Anchors then Include(Authored,rpaLeftEdge);
  if akTop in C.Anchors then Include(Authored,rpaTopEdge);
  if akRight in C.Anchors then Include(Authored,rpaRightEdge);
  if akBottom in C.Anchors then Include(Authored,rpaBottomEdge);
  case C.Align of
    alNone:Align:=rpaNone;alTop:Align:=rpaTop;alBottom:Align:=rpaBottom;alLeft:Align:=rpaLeft;
    alRight:Align:=rpaRight;alClient:Align:=rpaClient;
    else begin FDoc.Reject('unsupported-layout',Path,U(C.ClassName),'Align','Custom alignment requires the native layout engine'); exit end;
  end;
  if Align=rpaNone then begin
    Anchors:=Authored;
    if (Anchors*[rpaLeftEdge,rpaRightEdge]=[]) or (Anchors*[rpaTopEdge,rpaBottomEdge]=[]) then begin
      FDoc.Reject('unsupported-layout',Path,U(C.ClassName),'Anchors','At least one edge per axis must be anchored'); Exit end;
  end else begin
    Anchors:=RuneProjectionDockAnchors(Align);
    if Authored<>Anchors then begin FDoc.Reject('unsupported-layout',Path,U(C.ClassName),'Anchors','Noncanonical dock anchors are not mapped'); Exit end;
  end;
  FDoc.SetNodeLayout(Node,Align,Anchors);
end;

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
      if TJSONObject(J).Count<>0 then Exit;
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
