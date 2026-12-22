unit RuSignsFmxView;

interface

uses System.Classes,System.SysUtils,System.Types,System.UITypes,System.Generics.Collections,
  FMX.Types,FMX.Forms,FMX.Controls,FMX.Graphics,FMX.StdCtrls,FMX.Edit,FMX.Layouts,RuneSignCatalog;

type
  /// <summary>Windows FMX specimen with a searchable, keyboard-accessible two-glyph gallery and independently scrollable GSUB and PUA previews.</summary>
  /// <remarks>The catalog and private UI face must remain alive while this form is shown. No Rune DLL is used.</remarks>
  TRuSignsFmxForm=class(TForm)
  private
    FCatalog:TRuneSignCatalog;
    FUiFamily:string;
    FCodes,FFilter:TEdit;
    FDown,FUp:TButton;
    FTitle,FFamily,FCodeLabel,FFilterLabel,FErrors,FSizeText,FCount,FRawTitle,FDirectTitle:TLabel;
    FView:TScrollBox;FRaw,FDirect:THorzScrollBox;FGrid,FRawRun,FDirectRun:TControl;
    FCodesValid:TArray<string>;FIndices:TArray<Integer>;
    FSelection,FColumns,FCellW,FCellH,FSize,FGlyphH,FPreviewH,FPreviewEm:Integer;
    FBusy:Boolean;
    FTimer:TTimer;FRecent:TQueue<Int64>;FTotal:UInt64;FWithinPaint,FSawPaint:Boolean;
    function LabelControl(const Id,Text:string;Size:Single;Color:TAlphaColor):TLabel;
    function Field(const Id:string):TEdit;
    function StepButton(const Id,Text:string;Delta:Integer):TButton;
    procedure StyleControls;
    procedure TextChanged(Sender:TObject);
    procedure FilterChanged(Sender:TObject);
    procedure SizeChanged(Sender:TObject);
    procedure Relayout(Sender:TObject);
    procedure ViewChanged(Sender:TObject;const A,B:TPointF;const SizeChanged:Boolean);
    procedure UpdateGridExtent;
    procedure UpdatePreviewExtent;
    procedure PaintGrid(ACanvas:TCanvas);
    procedure PaintStrip(ACanvas:TCanvas;Direct:Boolean);
    procedure SelectCell(Index:Integer);
    procedure Pick(Index:Integer);
    procedure MoveSelection(var Key:Word);
    procedure PruneFrames(Now:Int64);
    procedure PublishFrames(Sender:TObject);
  protected
    /// <summary>Record that a display canvas entered drawing; offscreen screenshots are explicitly excluded.</summary>
    procedure DoPaint(const ACanvas:TCanvas;const ARect:TRectF);override;
    /// <summary>Count a frame only after the actual display canvas completed FMX EndScene, not on invalidation.</summary>
    procedure PaintRects(const UpdateRects:array of TRectF);override;
  public
    /// <summary>Build the shared 1040x730 specimen layout with real FMX input and the caller's verified private UI typeface.</summary>
    constructor CreateSpecimen(AOwner:TComponent;ACatalog:TRuneSignCatalog;const UiFamily:string);
    destructor Destroy;override;
  end;

implementation

uses System.Math,System.Diagnostics,FMX.Objects,FMX.Ani,RuSignsFmxDrawing;

const
  Ink=$FF17202F;Muted=$FF425370;Paper=$FFFFFFFF;Surface=$FFF2F4F8;
  GridSurface=$FFE2E7EE;EditSurface=$FFE9EEF7;Blue=$FF315EAB;Problem=$FFAD2D43;
  DesignWidth=1040; DesignHeight=730;MaxInput=512;

type
  TPart=(ptGrid,ptRaw,ptDirect);
  TSignSurface=class(TControl)
  private Host:TRuSignsFmxForm;Part:TPart;
  protected
    procedure Paint;override;
    procedure MouseDown(Button:TMouseButton;Shift:TShiftState;X,Y:Single);override;
    procedure KeyDown(var Key:Word;var KeyChar:WideChar;Shift:TShiftState);override;
  end;

procedure TSignSurface.Paint;
begin
  if Host=nil then Exit;
  case Part of ptGrid:Host.PaintGrid(Canvas);ptRaw:Host.PaintStrip(Canvas,False);ptDirect:Host.PaintStrip(Canvas,True) end
end;
procedure TSignSurface.MouseDown(Button:TMouseButton;Shift:TShiftState;X,Y:Single);
var Id,Col,Row:Integer;
begin
  inherited;
  if (Part<>ptGrid) or (Button<>TMouseButton.mbLeft) or (Host.FCellW<=0) or (Host.FCellH<=0) then Exit;
  X:=X-8;Y:=Y-6;if (X<0) or (Y<0) then Exit;
  Col:=Floor(X/(Host.FCellW+6));Row:=Floor(Y/(Host.FCellH+6));
  if (Col>=Host.FColumns) or (X-Col*(Host.FCellW+6)>=Host.FCellW) or (Y-Row*(Host.FCellH+6)>=Host.FCellH) then Exit;
  Id:=Row*Host.FColumns+Col;if Id<Length(Host.FIndices) then begin SetFocus;Host.Pick(Id) end
end;
procedure TSignSurface.KeyDown(var Key:Word;var KeyChar:WideChar;Shift:TShiftState);
var Box:THorzScrollBox;MaxX,Next:Single;
begin
  inherited;
  if Part=ptGrid then Host.MoveSelection(Key)
  else begin
    if Part=ptRaw then Box:=Host.FRaw else Box:=Host.FDirect;
    MaxX:=Max(0,Width-Box.Width+2);Next:=Box.ViewportPosition.X;
    case Key of
      vkLeft: Next:=Next-Host.FPreviewEm;
      vkRight: Next:=Next+Host.FPreviewEm;
      vkHome: Next:=0;
      vkEnd: Next:=MaxX;
      else Exit;
    end;
    Box.ViewportPosition:=PointF(EnsureRange(Next,0.0,Double(MaxX)),0);Key:=0;
  end;
end;

function TRuSignsFmxForm.LabelControl(const Id,Text:string;Size:Single;Color:TAlphaColor):TLabel;
begin
  Result:=TLabel.Create(Self);Result.Name:=Id;Result.Parent:=Self;Result.Text:=Text;
  Result.StyledSettings:=[];Result.TextSettings.Font.Family:=FUiFamily;Result.TextSettings.Font.Size:=Size;
  Result.TextSettings.FontColor:=Color;Result.TextSettings.VertAlign:=TTextAlign.Center;Result.HitTest:=False;
end;

procedure TRuSignsFmxForm.StyleControls;
var B:TStyleBook;Root,Content:TLayout;Back:TRectangle;Txt:TText;
  procedure Basic(const Key:string;Col:TAlphaColor);
  begin
    Root:=TLayout.Create(B);Root.StyleName:=Key;Root.Parent:=B.Style;Root.Width:=120;Root.Height:=34;
    Back:=TRectangle.Create(Root);Back.Parent:=Root;Back.HitTest:=False;Back.Align:=TAlignLayout.Contents;
    Back.Fill.Color:=Col;Back.Stroke.Kind:=TBrushKind.None;Back.XRadius:=5;Back.YRadius:=5;
  end;
begin
  B:=TStyleBook.Create(Self);
  Basic('rusignscodeedit',EditSurface);Back.Stroke.Kind:=TBrushKind.Solid;Back.Stroke.Color:=$FF42526D;
  Content:=TLayout.Create(Root);Content.StyleName:='content';Content.Parent:=Root;Content.Align:=TAlignLayout.Client;
  Content.Margins.Rect:=RectF(9,1,7,1);Content.HitTest:=False;Content.ClipChildren:=True;
  Basic('rusignsstepbutton',Blue);
  Txt:=TText.Create(Root);Txt.Parent:=Root;Txt.StyleName:='text';Txt.Align:=TAlignLayout.Contents;
  Txt.HitTest:=False;Txt.Color:=Paper;Txt.TextSettings.Font.Family:=FUiFamily;Txt.TextSettings.Font.Size:=15;
  StyleBook:=B;
end;

function TRuSignsFmxForm.Field(const Id:string):TEdit;
begin
  Result:=TEdit.Create(Self);Result.Name:=Id;Result.Parent:=Self;Result.StyleLookup:='rusignscodeedit';
  Result.MaxLength:=MaxInput;Result.StyledSettings:=[];Result.TextSettings.Font.Family:=FUiFamily;
  Result.TextSettings.Font.Size:=16;Result.TextSettings.FontColor:=Ink;Result.TextSettings.VertAlign:=TTextAlign.Center;
end;
function TRuSignsFmxForm.StepButton(const Id,Text:string;Delta:Integer):TButton;
begin
  Result:=TButton.Create(Self);Result.Name:=Id;Result.Parent:=Self;Result.StyleLookup:='rusignsstepbutton';Result.Text:=Text;
  Result.StyledSettings:=[];Result.TextSettings.Font.Family:=FUiFamily;Result.TextSettings.Font.Size:=15;
  Result.TextSettings.FontColor:=Paper;Result.Tag:=Delta;Result.OnClick:=SizeChanged;Result.CanFocus:=True;
  if Delta<0 then Result.Hint:='Уменьшить знаки' else Result.Hint:='Увеличить знаки';Result.ShowHint:=True;
end;

constructor TRuSignsFmxForm.CreateSpecimen(AOwner:TComponent;ACatalog:TRuneSignCatalog;const UiFamily:string);
  function SignObject(Container:TFmxObject;const Id:string;Part:TPart):TSignSurface;
  begin
    Result:=TSignSurface.Create(Self);Result.Name:=Id;Result.Host:=Self;Result.Part:=Part;Result.Parent:=Container;
    Result.HitTest:=True;Result.CanFocus:=True;Result.TabStop:=True;
  end;
  function Strip(const Id:string):THorzScrollBox;
  begin Result:=THorzScrollBox.Create(Self);Result.Name:=Id;Result.Parent:=Self;Result.ClipChildren:=True;Result.ShowScrollBars:=True;Result.OnViewportPositionChange:=ViewChanged end;
begin
  inherited CreateNew(AOwner);FBusy:=True;FCatalog:=ACatalog;FUiFamily:=UiFamily;FSelection:=-1;FSize:=64;
  Name:='RuSignsFmx';Caption:='Road Signs - FMX';Position:=TFormPosition.ScreenCenter;
  Fill.Kind:=TBrushKind.Solid;Fill.Color:=Surface;
  ClientWidth:=DesignWidth;ClientHeight:=DesignHeight;Constraints.MinWidth:=550;Constraints.MinHeight:=360;
  StyleControls;
  FTitle:=LabelControl('Heading','Дорожные знаки · RuSignsFont',26,Ink);
  FFamily:=LabelControl('FontStatus',Format('%s · %d знака · локальный TrueType, без установки',[FCatalog.Family,FCatalog.Count]),14,Muted);
  FCodeLabel:=LabelControl('CodeLabel','Коды знаков (через пробел)',13,Muted);
  FFilterLabel:=LabelControl('FilterLabel','Фильтр по коду',13,Muted);
  FCodes:=Field('CodeInput');FCodes.Text:='1.1';FCodes.OnChangeTracking:=TextChanged;
  FFilter:=Field('CodeFilter');FFilter.OnChangeTracking:=FilterChanged;
  FDown:=StepButton('SizeDown','−',-8);FUp:=StepButton('SizeUp','+',8);
  FSizeText:=LabelControl('SizeLabel','64 px',16,Ink);FCount:=LabelControl('ShownCount','',14,Muted);
  FRawTitle:=LabelControl('RawTitle','GSUB',12,Muted);FDirectTitle:=LabelControl('DirectTitle','PUA',12,Muted);
  FRaw:=Strip('RawScroll');FDirect:=Strip('DirectScroll');
  FRawRun:=SignObject(FRaw,'LigaturePreview',ptRaw);FDirectRun:=SignObject(FDirect,'PuaPreview',ptDirect);
  FErrors:=LabelControl('Validation','',14,Problem);FErrors.ShowHint:=True;FErrors.HitTest:=True;
  FView:=TScrollBox.Create(Self);FView.Name:='GridViewport';FView.Parent:=Self;FView.ClipChildren:=True;
  FView.OnViewportPositionChange:=ViewChanged;FView.ShowScrollBars:=True;
  FGrid:=SignObject(FView,'SignGrid',ptGrid);
  FRecent:=TQueue<Int64>.Create;FTimer:=TTimer.Create(Self);FTimer.Enabled:=False;FTimer.Interval:=250;
  FTimer.OnTimer:=PublishFrames;
  FBusy:=False;OnResize:=Relayout;Relayout(Self);FilterChanged(Self);TextChanged(Self);FTimer.Enabled:=True;
end;

destructor TRuSignsFmxForm.Destroy;
begin
  FBusy:=True;if FTimer<>nil then FTimer.Enabled:=False;FreeAndNil(FRecent);inherited
end;

procedure TRuSignsFmxForm.TextChanged(Sender:TObject);
var Bad:TArray<string>;
begin
  if FBusy then Exit;FCatalog.Validate(FCodes.Text,FCodesValid,Bad);
  if Length(Bad)>0 then FErrors.Text:='Неизвестный код: '+string.Join(', ',Bad)+'. Эти знаки не показаны.' else FErrors.Text:='';
  FErrors.Hint:=FErrors.Text;UpdatePreviewExtent;FRawRun.Repaint;FDirectRun.Repaint;
end;

procedure TRuSignsFmxForm.FilterChanged(Sender:TObject);
begin
  if FBusy then Exit;FIndices:=FCatalog.Filter(FFilter.Text);FSelection:=-1;
  FCount.Text:=Format('Показано %d из %d',[Length(FIndices),FCatalog.Count]);
  FView.ViewportPosition:=PointF(0,0);UpdateGridExtent;FGrid.Repaint;
end;
procedure TRuSignsFmxForm.SizeChanged(Sender:TObject);
var Sz:Integer;
begin
  if FBusy then Exit;Sz:=EnsureRange(FSize+TButton(Sender).Tag,16,256);if Sz=FSize then Exit;
  FSize:=Sz;FSizeText.Text:=IntToStr(FSize)+' px';Relayout(Self);
  if FSelection>=0 then SelectCell(FSelection);FGrid.Repaint;FRawRun.Repaint;FDirectRun.Repaint;
end;

procedure TRuSignsFmxForm.UpdatePreviewExtent;
var Advance,Actual:Integer;
  procedure SizeStrip(Box:THorzScrollBox;Run:TControl);
  begin
    Run.SetBounds(0,0,Max(Trunc(Box.Width)-2,Actual),FPreviewH);Box.RealignContent;
  end;
begin
  if FPreviewEm<=0 then Exit;Advance:=FPreviewEm+FPreviewEm div 2;
  if Length(FCodesValid)=0 then Actual:=0 else Actual:=(Length(FCodesValid)-1)*Advance+FPreviewEm+1;
  SizeStrip(FRaw,FRawRun);SizeStrip(FDirect,FDirectRun);
end;

procedure TRuSignsFmxForm.UpdateGridExtent;
var W,N:Integer;
begin
  if (FGrid=nil) or (FCellW<=0) then Exit;
  { Reserve 16 DIP of padding; the scrollbar may overlay the last empty gutter. }
  W:=Max(1,Trunc(FView.Width)-16);
  FColumns:=Max(1,W div (FCellW+6));N:=(Length(FIndices)+FColumns-1) div FColumns;
  FGrid.SetBounds(0,0,Max(W,8+FColumns*(FCellW+6)-6),Max(Trunc(FView.Height)-4,6+N*(FCellH+6)));
  FView.RealignContent;
end;

procedure TRuSignsFmxForm.Relayout(Sender:TObject);
var W,H,TabY,Anchor:Single;
begin
  if FBusy or (FGrid=nil) then Exit;
  W:=ClientWidth;H:=ClientHeight;Anchor:=W-DesignWidth;
  FTitle.SetBounds(20,8,W-40,38);FFamily.SetBounds(20,45,W-40,24);FCodeLabel.SetBounds(20,74,Min(340.0,Max(60.0,644+Anchor)),20);
  FCodes.SetBounds(20,96,Max(60,644+Anchor),34);FFilterLabel.SetBounds(680+Anchor,74,162,20);
  FFilter.SetBounds(680+Anchor,96,155,34);FDown.SetBounds(850+Anchor,96,44,34);FUp.SetBounds(903+Anchor,96,44,34);
  FSizeText.SetBounds(958+Anchor,96,72,34);FCount.SetBounds(848+Anchor,72,188,24);
  FPreviewEm:=Min(FSize,80);FPreviewH:=Ceil(FPreviewEm*1.6)+8;FGlyphH:=Ceil(FSize*1.6)+8;
  FRawTitle.SetBounds(Round(W*20/DesignWidth),136,Max(49.0,W*54/DesignWidth),22);FRaw.SetBounds(W*76/DesignWidth,132,W*410/DesignWidth,FPreviewH);
  FDirectTitle.SetBounds(Round(W*510/DesignWidth),136,Max(34.0,W*44/DesignWidth),22);FDirect.SetBounds(W*556/DesignWidth,132,W*410/DesignWidth,FPreviewH);
  FErrors.SetBounds(20,134+FPreviewH,W-40,28);
  TabY:=175+FPreviewH;FView.SetBounds(16,TabY,W-32,Max(24,H-TabY-14));
  FCellW:=Max(140,2*FSize+30);FCellH:=FGlyphH+44;
  UpdatePreviewExtent;UpdateGridExtent;
end;

procedure TRuSignsFmxForm.ViewChanged(Sender:TObject;const A,B:TPointF;const SizeChanged:Boolean);
begin
  if FBusy then Exit;
  if Sender=FView then begin if FGrid<>nil then FGrid.Repaint end
  else if Sender=FRaw then begin if FRawRun<>nil then FRawRun.Repaint end
  else if Sender=FDirect then begin if FDirectRun<>nil then FDirectRun.Repaint end
end;

procedure TRuSignsFmxForm.SelectCell(Index:Integer);
var Top,Y:Single;
begin
  if (Index<0) or (Index>=Length(FIndices)) then Exit;FSelection:=Index;
  Top:=6+(Index div FColumns)*(FCellH+6);Y:=FView.ViewportPosition.Y;
  if Top<Y then Y:=Top else if Top+FCellH>Y+FView.Height-8 then Y:=Top+FCellH-FView.Height+8;
  FView.ViewportPosition:=PointF(FView.ViewportPosition.X,Max(0,Y));FGrid.Repaint;
end;
procedure TRuSignsFmxForm.Pick(Index:Integer);
begin
  if (Index<0) or (Index>=Length(FIndices)) then Exit;SelectCell(Index);FCodes.Text:=FCatalog[FIndices[Index]].Code;
end;
procedure TRuSignsFmxForm.MoveSelection(var Key:Word);
var N:Integer;
begin
  if Length(FIndices)=0 then Exit;N:=FSelection;
  case Key of
    vkLeft:Dec(N);vkRight:Inc(N);vkUp:Dec(N,FColumns);vkDown:Inc(N,FColumns);
    vkHome:N:=0;vkEnd:N:=High(FIndices);
    vkPrior:Dec(N,FColumns*Max(1,Trunc(FView.Height/(FCellH+6))));
    vkNext:Inc(N,FColumns*Max(1,Trunc(FView.Height/(FCellH+6))));
    vkReturn:begin Pick(Max(0,N));Key:=0;Exit end;
    else Exit;
  end;
  SelectCell(EnsureRange(N,0,High(FIndices)));Key:=0;
end;

procedure TRuSignsFmxForm.PaintStrip(ACanvas:TCanvas;Direct:Boolean);
var Box:THorzScrollBox;Run:TControl;I,Start,Stop,Advance:Integer;S:string;
begin
  if Direct then begin Box:=FDirect;Run:=FDirectRun end else begin Box:=FRaw;Run:=FRawRun end;
  if (Run=nil) or (FPreviewEm<=0) then Exit;
  ACanvas.Fill.Kind:=TBrushKind.Solid;ACanvas.Fill.Color:=Surface;ACanvas.FillRect(Run.LocalRect,1);
  Advance:=FPreviewEm+FPreviewEm div 2;Start:=Max(0,Floor(Box.ViewportPosition.X/Advance));
  Stop:=Min(High(FCodesValid),Ceil((Box.ViewportPosition.X+Box.Width)/Advance));
  for I:=Start to Stop do begin
    S:=FCodesValid[I];if Direct then S:=FCatalog.PuaText(S);
    PaintSign(ACanvas,RectF(I*Advance,0,I*Advance+FPreviewEm+1,FPreviewH),FCatalog.Family,S,FPreviewEm,False,TTextAlign.Leading);
  end;
end;
procedure TRuSignsFmxForm.PaintGrid(ACanvas:TCanvas);
var Id,First,Last,X,Y,Half:Integer;E:TRuneSignEntry;B:TRectF;
  procedure DrawText(const Str:string;Left,Top,W,H,Size:Integer;Color:TAlphaColor);
  begin
    ACanvas.Fill.Kind:=TBrushKind.Solid;ACanvas.Fill.Color:=Color;ACanvas.Font.Family:=FUiFamily;
    ACanvas.Font.Size:=Size;ACanvas.Font.Style:=[];
    ACanvas.FillText(RectF(X+Left,Y+Top,X+Left+W,Y+Top+H),Str,False,1,[],TTextAlign.Leading,TTextAlign.Center)
  end;
begin
  if (FCellH<=0) or (FColumns<=0) then Exit;
  ACanvas.Fill.Kind:=TBrushKind.Solid;ACanvas.Fill.Color:=GridSurface;ACanvas.FillRect(FGrid.LocalRect,1);
  First:=Max(0,Floor((FView.ViewportPosition.Y-6)/(FCellH+6))-1)*FColumns;
  Last:=Min(High(FIndices),(Ceil((FView.ViewportPosition.Y+FView.Height+4)/(FCellH+6))+1)*FColumns-1);
  Half:=FCellW div 2;
  for Id:=First to Last do begin
    E:=FCatalog[FIndices[Id]];X:=8+(Id mod FColumns)*(FCellW+6);Y:=6+(Id div FColumns)*(FCellH+6);
    B:=RectF(X,Y,X+FCellW,Y+FCellH);ACanvas.Fill.Color:=Paper;ACanvas.FillRect(B,1);
    if Id=FSelection then begin ACanvas.Stroke.Kind:=TBrushKind.Solid;ACanvas.Stroke.Color:=Blue;ACanvas.Stroke.Thickness:=1;ACanvas.DrawRect(B,1) end;
    DrawText(E.Code,8,2,Half-8,20,13,Ink);DrawText('U+'+IntToHex(E.Codepoint,4),Half,2,Half-4,20,11,Muted);
    PaintSign(ACanvas,RectF(X+8,Y+23,X+Half,Y+23+FGlyphH),FCatalog.Family,E.Code,FSize,False,TTextAlign.Leading);
    PaintSign(ACanvas,RectF(X+Half,Y+23,X+FCellW-4,Y+23+FGlyphH),FCatalog.Family,FCatalog.PuaText(E.Code),FSize,False,TTextAlign.Leading);
    DrawText('лига',8,FCellH-20,Half-8,16,10,Muted);DrawText('PUA',Half,FCellH-20,Half-4,16,10,Muted);
  end;
end;

procedure TRuSignsFmxForm.PruneFrames(Now:Int64);
begin
  while (FRecent.Count<>0) and (FRecent.Peek<=Now-TStopwatch.Frequency) do FRecent.Dequeue;
end;
procedure TRuSignsFmxForm.DoPaint(const ACanvas:TCanvas;const ARect:TRectF);
begin
  inherited;
  if FWithinPaint and (ACanvas<>nil) and (ACanvas.Bitmap=nil) then FSawPaint:=True;
end;
procedure TRuSignsFmxForm.PaintRects(const UpdateRects:array of TRectF);
var Now:Int64;
begin
  if FWithinPaint or (FRecent=nil) then begin inherited;Exit end;
  FWithinPaint:=True;FSawPaint:=False;
  try
    inherited;
    if FSawPaint then begin Now:=TStopwatch.GetTimeStamp;PruneFrames(Now);FRecent.Enqueue(Now);Inc(FTotal) end;
  finally FWithinPaint:=False end;
end;
procedure TRuSignsFmxForm.PublishFrames(Sender:TObject);
var NewTitle,Backend:string;
begin
  if FRecent=nil then Exit;PruneFrames(TStopwatch.GetTimeStamp);
  if Canvas=nil then Backend:='pending' else if SameText(Canvas.ClassName,'TCanvasD2D') then Backend:='Direct2D' else if SameText(Canvas.ClassName,'TCanvasGdiPlus') then Backend:='GDI+' else Backend:=Canvas.ClassName;
  NewTitle:=Format('Road Signs - FMX | %s | FPS (painted): %d | frames: %s',[Backend,FRecent.Count,UIntToStr(FTotal)]);
  if Caption<>NewTitle then Caption:=NewTitle;
end;
end.
