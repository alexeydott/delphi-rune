unit VclToRuneJson;
{$B-}

interface

uses
  System.Classes, System.Generics.Collections, Vcl.Controls, Vcl.Forms, RuneProjection, RuneHostController;

type
  /// <summary>Fixed or opt-in responsive snapshot of an existing, trusted VCL form. Keeps weak targets for typed Rune events.</summary>
  /// <remarks>Create and use on the VCL GUI thread. No DFM parser, class registration,
  /// layout mutation, RTTI invocation or file/stream loading. The caller owns the form.
  /// Recreate after changing structure or state. Named and anonymous dispatch targets
  /// must still match their exact snapshot name, path and owner form.</remarks>
  TVclRuneProjection = class(TComponent)
  private
    FForm: TForm;
    FDoc: TRuneProjectionDocument;
    FMode:TRuneProjectionMode;

    FTargets: TDictionary<string,TControl>;
    FClaims: TDictionary<string,string>;
    FScopes: string;
    FThread: Cardinal;
    procedure ConfigureLayout(C:TControl;Index:Integer;const Path:string;IsRoot:Boolean);
    function GetDiagnosticCount: Integer;
    function GetDiagnostic(Index: Integer): TRuneProjectionDiagnostic;
    procedure CheckThread;
    procedure Scan(ParentControl: TWinControl; ParentNode: Integer; const Path: string; Depth: Integer);
    function CanDispatch(C: TControl): Boolean;
    function MatchesIdentity(C:TControl;const AId:string):Boolean;
  protected
    procedure Notification(AComponent:TComponent; Operation:TOperation); override;
  public
    /// <summary>Inspect the control instances already owned by a normally constructed application form.</summary>
    constructor CreateProjection(AForm: TForm; const AScope: string = ''; Mode:TRuneProjectionMode=rpmFixed);
    /// <summary>Release the snapshot and weak references, never the VCL form or its children.</summary>
    destructor Destroy; override;
    /// <summary>Publish the Rune JSON snapshot only when there are no blocking diagnostics.</summary>
    function ToJson: string;
    /// <summary>Apply a recognized press/change to the exact live VCL control; false means unhandled, stale or blocked.</summary>
    /// <remarks>No generic method invocation. Only the typed component's ordinary authored handler may run.
    /// Do not destroy the projection synchronously from that handler. Duplicate values are idempotent.</remarks>
    function DispatchRuneEvent(const AId, AKind, APayload: string): Boolean;
    /// <summary>Classify an exact projected event, retaining blocked or retired interactive claims after source removal.</summary>
    function DispatchHostEvent(const Event:TRuneHostEvent):TRuneProjectionDecision;
    /// <summary>Number of retained blocking diagnostics. An invalid snapshot cannot be published or dispatched.</summary>
    property DiagnosticCount: Integer read GetDiagnosticCount;
    /// <summary>Read a diagnostic by zero-based index without exposing a mutable snapshot.</summary>
    property Diagnostics[Index: Integer]: TRuneProjectionDiagnostic read GetDiagnostic;
    /// <summary>Find an exactly spelled wire ID. Returns -1 if no such node exists.</summary>
    function FindWireId(const AId: string): Integer;
    /// <summary>Read a copy of the wire ID, original component name and structural path.</summary>
    function SourceInfo(ANode: Integer): TRuneProjectionSource;
  end;

/// <summary>Serialize a normally constructed trusted VCL form to fixed (default) or validated responsive Rune JSON.</summary>
/// <remarks>No live event binding is retained. Use TVclRuneProjection when dispatching Rune events.</remarks>
function SerializeVclFormToRuneJson(AForm:TForm;const AScope:string='';Mode:TRuneProjectionMode=rpmFixed):string;

/// <summary>Explicitly realize the native clients and settle their dock/anchor layout before projecting a hidden VCL form.</summary>
/// <remarks>Trusted VCL main thread only. Creates HWNDs for the form and nonempty panels, never calls Show or pumps messages.
/// Standard native creation and sizing callbacks may run. Keep the source alive, with alignment enabled, during the explicit operation.
/// The read-only serializer never calls this routine. Already prepared live forms need not be prepared again.</remarks>
procedure PrepareVclProjectionLayout(Blueprint:TForm);

/// <summary>Atomically load this trusted form with its typed event projection for the same document generation.</summary>
/// <remarks>Does not replace app event handlers. A failed load retains the preceding document and its event receiver.</remarks>
procedure LoadVclForm(Controller:TRuneHostController;Blueprint:TForm;const Scope:string='';Mode:TRuneProjectionMode=rpmFixed);

implementation

uses
  System.SysUtils, System.JSON, Winapi.Windows, Winapi.Messages, Vcl.StdCtrls, Vcl.ExtCtrls, RuneErrors, RuneWireUtf8;

/// <summary>Serialize a trusted VCL form to fixed or opt-in responsive Rune JSON without retaining event binding.</summary>
function SerializeVclFormToRuneJson(AForm:TForm;const AScope:string;Mode:TRuneProjectionMode):string;
var Projection:TVclRuneProjection;
begin
  Projection:=TVclRuneProjection.CreateProjection(AForm,AScope,Mode);
  try Result:=Projection.ToJson finally Projection.Free end;
end;

/// <summary>Realize container client HWNDs and resolve pending VCL geometry as an explicit owner operation.</summary>
/// <remarks>Does not show windows, but ordinary trusted VCL creation and layout callbacks may run.</remarks>
procedure PrepareVclProjectionLayout(Blueprint:TForm);
var Count,Work:Integer;
  procedure Tick;
  begin Inc(Work);if Work>RuneProjectionMaxNodes then raise ERuneSerializationError.Create('VCL projection topology grew during preparation') end;
  procedure Validate(W:TWinControl;Depth:Integer);
  var I:Integer;C:TControl;
  begin
    if (Depth>=RuneProjectionMaxDepth) or (W.ComponentState*[csLoading,csReading,csDestroying]<>[]) or W.AlignDisabled then
      raise ERuneSerializationError.Create('VCL projection needs a completed form with alignment enabled');
    Inc(Count);if Count>RuneProjectionMaxNodes then raise ERuneSerializationError.Create('VCL projection source is too large');
    for I:=0 to W.ControlCount-1 do begin
      C:=W.Controls[I];if C.ClassType=TPanel then Validate(TWinControl(C),Depth+1)
      else begin
        if not ((C.ClassType=TLabel) or (C.ClassType=TButton) or (C.ClassType=TEdit) or (C.ClassType=TCheckBox)) then
          raise ERuneSerializationError.CreateFmt('Unsupported VCL projection control %s (%s)',[C.Name,C.ClassName]);
        Inc(Count);if Count>RuneProjectionMaxNodes then raise ERuneSerializationError.Create('VCL projection source is too large');
      end;
    end;
  end;
  procedure Realize(W:TWinControl;Depth:Integer);
  var I:Integer;C:TControl;
  begin
    if (Depth>=RuneProjectionMaxDepth) or (W.ComponentState*[csLoading,csReading,csDestroying]<>[]) or W.AlignDisabled then
      raise ERuneSerializationError.Create('VCL projection layout was changed during preparation');
    Tick;W.HandleNeeded;W.Realign;
    I:=0;while I<W.ControlCount do begin
      C:=W.Controls[I];
      if (C.ClassType=TPanel) and (TWinControl(C).ControlCount>0) then Realize(TWinControl(C),Depth+1) else Tick;
      Inc(I);
    end;
  end;
begin
  if Blueprint=nil then raise EArgumentNilException.Create('Blueprint');
  if GetCurrentThreadId<>MainThreadID then raise ERuneSerializationError.Create('VCL projection preparation requires the main thread');
  Count:=0;Work:=0;Validate(Blueprint,0);Realize(Blueprint,0);Count:=0;Validate(Blueprint,0);
end;

/// <summary>Load the validated tree and transfer its typed event receiver only after a successful document replacement.</summary>
procedure LoadVclForm(Controller:TRuneHostController;Blueprint:TForm;const Scope:string;Mode:TRuneProjectionMode);
var P:TVclRuneProjection;
begin
  if Controller=nil then raise EArgumentNilException.Create('Controller');
  P:=TVclRuneProjection.CreateProjection(Blueprint,Scope,Mode);
  try Controller.LoadProjectedTree(P.ToJson,P,P.DispatchHostEvent);P:=nil finally P.Free end;
end;

type
  TLayoutControl = class(TControl);
  TLayoutContainer = class(TWinControl);

procedure TVclRuneProjection.ConfigureLayout(C:TControl;Index:Integer;const Path:string;IsRoot:Boolean);
var A:TRuneProjectionAlign; Edges:TRuneProjectionAnchors; Dpi,DockClients,I:Integer;
    Padding:TPadding; M:TMargins; Form:TForm; Panel:TPanel; W:TWinControl;
 procedure Reject(const Prop,Reason:string);
 begin FDoc.Reject('unsupported-layout',Path,C.ClassName,Prop,Reason) end;
 function Insets(L,T,R,B,D:Integer):TRuneProjectionInsets;
 begin Result:=RuneProjectionInsets(L*96.0/D,T*96.0/D,R*96.0/D,B*96.0/D) end;
begin
  if Assigned(TLayoutControl(C).OnResize) then begin Reject('OnResize','Rune does not replay custom native resizing logic');Exit end;
  if Assigned(TLayoutControl(C).OnCanResize) then begin Reject('OnCanResize','Native resize veto or size substitution is not portable');Exit end;
  if Assigned(TLayoutControl(C).OnConstrainedResize) then begin Reject('OnConstrainedResize','Native runtime constraints cannot be transferred');Exit end;
  if C is TWinControl then begin
    if Assigned(TLayoutContainer(C).OnAlignPosition) then begin Reject('OnAlignPosition','Native custom docking positions are not projected');Exit end;
    if Assigned(TLayoutContainer(C).OnAlignInsertBefore) then begin Reject('OnAlignInsertBefore','Native custom docking order is not projected');Exit end;
  end;
  if TLayoutControl(C).AutoSize or ((C.ClassType=TEdit) and TEdit(C).AutoSize) or ((C.ClassType=TLabel) and TLabel(C).AutoSize) then begin Reject('AutoSize','Runtime content sizing needs toolkit measurement');Exit end;
  if (C.Constraints.MinWidth<>0) or (C.Constraints.MaxWidth<>0) or
     (C.Constraints.MinHeight<>0) or (C.Constraints.MaxHeight<>0) then begin Reject('Constraints','A constrained control can redistribute its siblings');Exit end;
  if C.BiDiMode<>bdLeftToRight then begin Reject('BiDiMode','Mirrored native layout is not covered by this projection');Exit end;
  if IsRoot then begin
    Form:=TForm(C);
    if Form.AutoScroll or (Form.VertScrollBar.Position<>0) or (Form.HorzScrollBar.Position<>0) then begin Reject('AutoScroll','Native scrolling changes the form client origin');Exit end;
    if Form.BorderWidth<>0 then begin Reject('BorderWidth','Native client border insets are not projected');Exit end;
  end else begin
    case C.Align of
      alNone:A:=rpaNone;alTop:A:=rpaTop;alBottom:A:=rpaBottom;alLeft:A:=rpaLeft;
      alRight:A:=rpaRight;alClient:A:=rpaClient;
    else Reject('Align','Custom native docking requires application layout callbacks');Exit end;
    Edges:=[];
    if akLeft in C.Anchors then Include(Edges,rpaLeftEdge);
    if akTop in C.Anchors then Include(Edges,rpaTopEdge);
    if akRight in C.Anchors then Include(Edges,rpaRightEdge);
    if akBottom in C.Anchors then Include(Edges,rpaBottomEdge);
    if (A=rpaNone) and (((Edges*[rpaLeftEdge,rpaRightEdge])=[]) or ((Edges*[rpaTopEdge,rpaBottomEdge])=[])) then begin
      Reject('Anchors','An unanchored native axis uses integer proportional centering');Exit end;
    if (A<>rpaNone) and (Edges<>RuneProjectionDockAnchors(A)) then begin
      Reject('Anchors','Noncanonical anchors on an aligned VCL control change its native pre-layout');Exit end;
    if C.AlignWithMargins then begin
      M:=C.Margins;
      if (A=rpaNone) and ((M.Left<>0) or (M.Top<>0) or (M.Right<>0) or (M.Bottom<>0)) then begin
        Reject('AlignWithMargins','Margins on an undocked control alter native anchor rules');Exit end;
    end;
    FDoc.SetNodeLayout(Index,A,Edges);
    if C.AlignWithMargins and (A<>rpaNone) then begin
      Dpi:=C.Parent.PixelsPerInch;M:=C.Margins;
      FDoc.SetMargins(Index,Insets(M.Left,M.Top,M.Right,M.Bottom,Dpi));
    end;
  end;
  if IsRoot or (C.ClassType=TPanel) then begin
    W:=TWinControl(C);
    if (W.ControlCount>0) and (not W.HandleAllocated or W.AlignDisabled) then begin
      Reject('HandleAllocated','Call PrepareVclProjectionLayout after completing native layout; no source HWND is created by the serializer');Exit end;
    if C.ClassType=TPanel then begin
      Panel:=TPanel(C);
      if (Panel.BorderWidth<>0) or (Panel.BevelInner<>bvNone) or (Panel.BevelOuter<>bvNone) then begin
        Reject('Bevel','Native panel borders/bevels add client offsets');Exit end;
    end;
    DockClients:=0;
    for I:=0 to W.ControlCount-1 do if W.Controls[I].Visible and (W.Controls[I].Align=alClient) then Inc(DockClients);
    if DockClients>1 then begin Reject('Align','Multiple visible client-fill siblings are ambiguous');Exit end;
    Padding:=TLayoutContainer(W).Padding;
    FDoc.SetPadding(Index,Insets(Padding.Left,Padding.Top,Padding.Right,Padding.Bottom,W.PixelsPerInch));
  end;
end;

function ProtectedEdit(E: TEdit): Boolean;
begin
  Result := E.PasswordChar <> #0;
  if (not Result) and E.HandleAllocated then
    Result := ((GetWindowLongPtr(E.Handle,GWL_STYLE) and ES_PASSWORD) <> 0) or
      (SendMessage(E.Handle,EM_GETPASSWORDCHAR,0,0) <> 0);
end;

// VCL captions use '&' for access keys (except labels with ShowAccelChar disabled).
// Rendering it literally would change both the visible label and keyboard semantics.
function RuneCaption(const Source:string; UsesAccelerators:Boolean;out VisibleCaption:string):Boolean;
var I,N:Integer;
begin
  if not UsesAccelerators then begin VisibleCaption:=Source;Exit(True) end;
  SetLength(VisibleCaption,Length(Source)); I:=1;N:=0;
  while I<=Length(Source) do begin
    if Source[I]='&' then begin
      if (I=Length(Source)) or (Source[I+1]<>'&') then Exit(False);
      Inc(I);
    end;
    Inc(N);VisibleCaption[N]:=Source[I]; Inc(I)
  end;
  SetLength(VisibleCaption,N);Result:=True;
end;

function PlainButton(B:TButton):Boolean; inline;
begin
  Result:=(B.Style=TCustomButton.TButtonStyle.bsPushButton) and not B.Default and not B.Cancel and
    (B.ModalResult=0) and (B.DropDownMenu=nil);
end;

constructor TVclRuneProjection.CreateProjection(AForm: TForm; const AScope: string;Mode:TRuneProjectionMode);
var Index: Integer;
begin
  inherited Create(nil);
  if AForm=nil then raise EArgumentNilException.Create('AForm');
  FThread:=GetCurrentThreadId; CheckThread;
  FForm:=AForm; FScopes:=AScope; FMode:=Mode;
  FDoc:=TRuneProjectionDocument.Create;
  if FMode=rpmResponsive then FDoc.EnableResponsiveLayout;
  FTargets:=TDictionary<string,TControl>.Create;
  FClaims:=TDictionary<string,string>.Create;
  FForm.FreeNotification(Self);
  if (Mode=rpmResponsive) and (not FForm.HandleAllocated or FForm.AlignDisabled or (FForm.ComponentState*[csLoading,csReading,csDestroying]<>[])) then begin
    FDoc.Reject('unprepared-layout','root',FForm.ClassName,'HandleAllocated','Call PrepareVclProjectionLayout after completing source setup');Exit end;
  if FForm.PixelsPerInch<=0 then begin
    FDoc.Reject('invalid-dpi','root',FForm.ClassName,'PixelsPerInch','The form has no usable layout DPI');Exit;
  end;
  // The window is deliberately allowed to stay unshown. Child Visible flags remain meaningful.
  try
  Index:=FDoc.AddNode(-1,rpkForm,RuneProjectionId(FScopes,FForm.Name,'root'),0,0,
    FForm.ClientWidth*96.0/FForm.PixelsPerInch,FForm.ClientHeight*96.0/FForm.PixelsPerInch,True,FForm.Enabled);
  FDoc.SetSource(Index,FForm.Name,'root');
  if FMode=rpmResponsive then ConfigureLayout(FForm,Index,'root',True);
  Scan(FForm,Index,'root',0);
  except on ERuneSerializationError do begin
    // The validated IR has retained the first failing invariant. Never publish or dispatch a partial tree.
    if FDoc.DiagnosticCount=0 then FDoc.Reject('invalid-form','root',FForm.ClassName,'Name','Invalid source identity or tree');
  end end;
end;

procedure TVclRuneProjection.CheckThread;
begin
  if (GetCurrentThreadId<>FThread) or (GetCurrentThreadId<>MainThreadID) then
    raise ERuneSerializationError.Create('VCL projection requires its owning main thread');
end;

procedure TVclRuneProjection.Scan(ParentControl:TWinControl; ParentNode:Integer; const Path:string; Depth:Integer);
var I,N,Dpi:Integer; C:TControl; K:TRuneProjectionKind; P,Id,Caption:string;
    E:TEdit; B:TCheckBox; Panel:TPanel;
begin
  if Depth>=60 then begin FDoc.Reject('depth',Path,ParentControl.ClassName,'Controls','Control tree too deep');Exit end;
  // VCL PixelsPerInch is the actual layout DPI. CurrentPPI may instead return the hidden HWND's monitor DPI
  // after ScaleForPPI targets another DPI. Child offsets are in the PARENT client's logical coordinate basis.
  Dpi:=ParentControl.PixelsPerInch;
  if Dpi<=0 then begin FDoc.Reject('invalid-dpi',Path,ParentControl.ClassName,'PixelsPerInch','Invalid parent DPI');Exit end;
  for I:=0 to ParentControl.ControlCount-1 do begin
    C:=ParentControl.Controls[I]; P:=Path+'/'+IntToStr(I);
    if C.ClassType=TPanel then K:=rpkPanel
    else if C.ClassType=TLabel then K:=rpkLabel
    else if C.ClassType=TButton then K:=rpkButton
    else if C.ClassType=TEdit then K:=rpkEdit
    else if C.ClassType=TCheckBox then K:=rpkCheckBox
    else begin FDoc.Reject('unsupported-class',P,C.ClassName,'','This VCL class is not part of the reference-layout projection'); Continue end;
    if K in [rpkLabel,rpkButton,rpkCheckBox] then begin
      case K of
        rpkLabel: begin
          if TLabel(C).FocusControl<>nil then begin FDoc.Reject('unsupported-property',P,C.ClassName,'FocusControl','Native label focus association is not projected');Continue end;
          if not RuneCaption(TLabel(C).Caption,TLabel(C).ShowAccelChar,Caption) then begin FDoc.Reject('unsupported-property',P,C.ClassName,'Caption','An authored mnemonic requires keyboard binding');Continue end;
        end;
        rpkButton: begin
          if not PlainButton(TButton(C)) then begin FDoc.Reject('unsupported-property',P,C.ClassName,'Style','Only plain, non-modal push buttons are projected');Continue end;
          if not RuneCaption(TButton(C).Caption,True,Caption) then begin FDoc.Reject('unsupported-property',P,C.ClassName,'Caption','An authored mnemonic requires keyboard binding');Continue end;
        end;
        rpkCheckBox: if not RuneCaption(TCheckBox(C).Caption,True,Caption) then begin FDoc.Reject('unsupported-property',P,C.ClassName,'Caption','An authored mnemonic requires keyboard binding');Continue end;
      end;
    end;
    if K=rpkEdit then begin
      E:=TEdit(C);
      // Check before reading any potentially protected contents, even in an invisible ancestor.
      if ProtectedEdit(E) then begin FDoc.Reject('protected-edit',P,C.ClassName,'PasswordChar','A protected edit cannot be projected');Continue end;
      if E.CharCase<>ecNormal then begin FDoc.Reject('unsupported-property',P,C.ClassName,'CharCase','Rune input does not mirror native case conversion');Continue end;
      if E.NumbersOnly then begin FDoc.Reject('unsupported-property',P,C.ClassName,'NumbersOnly','Numeric filtering is not part of this projection');Continue end;
    end;
    if K=rpkPanel then begin
      Panel:=TPanel(C);
      if Panel.ShowCaption and (Panel.Caption<>'') then begin FDoc.Reject('unsupported-property',P,C.ClassName,'Caption','Use a separate label for text inside a projected panel');Continue end;
      if (Panel.BorderStyle<>bsNone) or (Panel.BevelKind<>bkNone) then begin FDoc.Reject('unsupported-property',P,C.ClassName,'BorderStyle','Native non-client frame is not projected');Continue end;
    end;
    if (K=rpkCheckBox) and (TCheckBox(C).AllowGrayed or (TCheckBox(C).State=cbGrayed)) then begin
      FDoc.Reject('unsupported-property',P,C.ClassName,'AllowGrayed','Tri-state selection is not a two-state checkbox');Continue
    end;
    if (K<>rpkPanel) and (C is TWinControl) and (TWinControl(C).ControlCount<>0) then begin
      FDoc.Reject('unsupported-children',P,C.ClassName,'Controls','Projected leaf cannot contain child controls');Continue
    end;
    Id:=RuneProjectionId(FScopes,C.Name,P);
    N:=FDoc.AddNode(ParentNode,K,Id,C.Left*96.0/Dpi,C.Top*96.0/Dpi,C.Width*96.0/Dpi,C.Height*96.0/Dpi,C.Visible,C.Enabled);
    FDoc.SetSource(N,C.Name,P);
    if FMode=rpmResponsive then ConfigureLayout(C,N,P,False);
    // Only the document may decide whether publication is valid. Store the first exact ID until validated.
    if not FTargets.ContainsKey(Id) then begin
      FTargets.Add(Id,C);C.FreeNotification(Self);
      if K=rpkButton then FClaims.Add(Id,'press') else if K in [rpkEdit,rpkCheckBox] then FClaims.Add(Id,'change');
    end;
    case K of
      rpkPanel: Scan(TPanel(C),N,P,Depth+1);
      rpkLabel,rpkButton: FDoc.SetCaption(N,Caption);
      rpkEdit: begin E:=TEdit(C);FDoc.SetEdit(N,E.Text,E.TextHint,E.ReadOnly,E.MaxLength) end;
      rpkCheckBox: begin B:=TCheckBox(C);FDoc.SetCaption(N,Caption);FDoc.SetChecked(N,B.Checked) end;
    end;
  end;
end;

function TVclRuneProjection.GetDiagnosticCount:Integer;
begin CheckThread; Result:=FDoc.DiagnosticCount end;

function TVclRuneProjection.GetDiagnostic(Index:Integer):TRuneProjectionDiagnostic;
begin CheckThread; Result:=FDoc.Diagnostics[Index] end;

function TVclRuneProjection.FindWireId(const AId:string):Integer;
begin CheckThread; Result:=FDoc.FindWireId(AId) end;

function TVclRuneProjection.SourceInfo(ANode:Integer):TRuneProjectionSource;
begin CheckThread; Result:=FDoc.SourceInfo(ANode) end;

function TVclRuneProjection.ToJson:string;
begin CheckThread; Result:=FDoc.ToJson end;

function TVclRuneProjection.CanDispatch(C:TControl):Boolean;
begin
  if (FDoc.DiagnosticCount<>0) or (FForm=nil) or (C=nil) then Exit(False);
  while C<>nil do begin
    if (csDestroying in C.ComponentState) or not C.Enabled then Exit(False);
    if C=FForm then Exit(True);
    if not C.Visible then Exit(False);
    C:=C.Parent
  end;
  Result:=False;
end;

function TVclRuneProjection.MatchesIdentity(C:TControl;const AId:string):Boolean;
var I,Depth,Node:Integer; Parent:TWinControl; Path,NameAtEvent:string; Source:TRuneProjectionSource;
begin
  // The ID of a named control survives a rebuilt snapshot; an obsolete snapshot
  // must not route events after any rename, reparent or change of sibling order.
  Node:=FDoc.FindWireId(AId);if Node<0 then Exit(False);
  Source:=FDoc.SourceInfo(Node);NameAtEvent:=C.Name;
  if Source.SourceName<>NameAtEvent then Exit(False);
  Path:='';Depth:=0;
  while C<>FForm do begin
    Parent:=C.Parent; if (Parent=nil) or (Depth>=RuneProjectionMaxDepth) then Exit(False);
    I:=0;while (I<Parent.ControlCount) and (Parent.Controls[I]<>C) do Inc(I);
    if I=Parent.ControlCount then Exit(False);
    Path:='/'+IntToStr(I)+Path;Inc(Depth);C:=Parent;
  end;
  Path:='root'+Path;
  Result:=(Source.SourcePath=Path) and (RuneProjectionId(FScopes,NameAtEvent,Path)=AId);
end;

function UniqueValue(O:TJSONObject;const Field:string):TJSONValue;
var I:Integer; P:TJSONPair;
begin
  Result:=nil;
  for I:=0 to O.Count-1 do begin
    P:=O.Pairs[I];
    if P.JsonString.Value=Field then begin if Result<>nil then Exit(nil);Result:=P.JsonValue end;
  end;
end;

function TVclRuneProjection.DispatchRuneEvent(const AId,AKind,APayload:string):Boolean;
var C:TControl; V:TJSONValue;J:TJSONObject; E:TEdit; B:TCheckBox; T:string; Checked:Boolean; Raw:UTF8String; Bytes:TBytes;
begin
  CheckThread; Result:=False;
  if not FTargets.TryGetValue(AId,C) or not CanDispatch(C) then Exit;
  if not MatchesIdentity(C,AId) then Exit;
  if (C.ClassType=TButton) and (AKind='press') then begin
    if not PlainButton(TButton(C)) then Exit;
    // A native ordinary button has no payload fields; parsing precedes any authored action.
  end else if (AKind<>'change') or ((C.ClassType<>TEdit) and (C.ClassType<>TCheckBox)) then Exit;
  if (Length(APayload)>RuneProjectionMaxBytes) or (Pos(#0,APayload)>0) then Exit;
  try Raw:=WireEncode(APayload) except on ERuneProtocolError do Exit end;
  if (Length(Raw)=0) or (Length(Raw)>RuneProjectionMaxBytes) then Exit;
  // ParseJSONValue may accept a valid prefix. Parse on an object returns the consumed bytes, including trailing JSON whitespace.
  SetLength(Bytes,Length(Raw));Move(PAnsiChar(Raw)^,Bytes[0],Length(Raw));J:=TJSONObject.Create;
  try
    if J.Parse(Bytes,0,Length(Bytes),True)<>Length(Bytes) then Exit;
    if C.ClassType=TButton then begin
      if J.Count<>0 then Exit;
      TButton(C).Click;Exit(True)
    end;
    if C.ClassType=TEdit then begin
      E:=TEdit(C); if E.ReadOnly or ProtectedEdit(E) or (E.CharCase<>ecNormal) or E.NumbersOnly then Exit;
      V:=UniqueValue(J,'text'); if (V=nil) or (V.ClassType<>TJSONString) then Exit; // RAD 23 TJSONNumber is a TJSONString subclass.
      T:=V.Value;
      // Includes escaped unpaired surrogate/NUL coming from an otherwise valid ASCII envelope.
      try WireEncode(T) except on ERuneProtocolError do Exit end;
      if (Pos(#0,T)<>0) or (Pos(#13,T)<>0) or (Pos(#10,T)<>0) or ((E.MaxLength>0) and (Length(T)>E.MaxLength)) then Exit;
      if E.Text<>T then begin
        // The actual VCL TEdit emits its Windows EN_CHANGE from the hidden peer. Creating this
        // child never shows an unshown form. Do not call its event explicitly as well.
        E.HandleNeeded; E.Text:=T;
      end;
    end else begin
      V:=UniqueValue(J,'checked');if not (V is TJSONBool) then Exit;
      B:=TCheckBox(C); if B.AllowGrayed or (B.State=cbGrayed) then Exit;
      Checked:=TJSONBool(V).AsBoolean; if B.Checked<>Checked then B.Checked:=Checked;
    end;
    Result:=True;
  finally J.Free end;
end;

function TVclRuneProjection.DispatchHostEvent(const Event:TRuneHostEvent):TRuneProjectionDecision;
var Claim:string;
begin
  CheckThread;
  if not FClaims.TryGetValue(Event.ControlId,Claim) or (Claim<>Event.Kind) then Exit(rpdUnclaimed);
  if DispatchRuneEvent(Event.ControlId,Event.Kind,Event.Payload) then Result:=rpdHandled else Result:=rpdRejected;
end;

procedure TVclRuneProjection.Notification(AComponent:TComponent;Operation:TOperation);
var Pair:TPair<string,TControl>;Key:string;
begin
  inherited;
  if (Operation<>opRemove) or (FTargets=nil) then Exit;
  if AComponent=FForm then begin FForm:=nil; FTargets.Clear;Exit end;
  if not (AComponent is TControl) then Exit;
  Key:='';for Pair in FTargets do if Pair.Value=AComponent then begin Key:=Pair.Key;Break end;
  if Key<>'' then FTargets.Remove(Key);
end;

destructor TVclRuneProjection.Destroy;
begin
  FreeAndNil(FClaims);FreeAndNil(FTargets);FreeAndNil(FDoc);inherited;
end;

end.
