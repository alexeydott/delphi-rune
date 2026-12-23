
type
  TWireBuilder=record
    Buf:string;
    Used:Integer;
    procedure Put(const S:string);
    function Done:string;
  end;
procedure TWireBuilder.Put(const S:string);
var Cap,N:Integer;
begin
  N:=Length(S);if N=0 then Exit;
  if N>JsonLimit-Used then Bad('Control JSON exceeds size limit');
  if Used+N>Length(Buf) then begin
    Cap:=Length(Buf)*2; if Cap<64 then Cap:=64; if Cap<Used+N then Cap:=Used+N; if Cap>JsonLimit then Cap:=JsonLimit;
    SetLength(Buf,Cap);
  end;
  Move(S[1],Buf[Used+1],N*SizeOf(Char)); Inc(Used,N);
end;
function TWireBuilder.Done:string; begin Result:=Copy(Buf,1,Used) end;
function InputUtf8(const S:string):UTF8String;
begin
  try Result:=WireEncode(S)
  except on E:ERuneProtocolError do raise ERuneBridgeInputError.Create(string(E.Message)) end;
end;
function Quoted(const S:string; MaxBytes:Integer=JsonLimit):string;
var B:TWireBuilder; I,Start,Ch:Integer; E:string; U:UTF8String;
begin
  if Length(S)>MaxBytes then Bad('Control text too long'); U:=InputUtf8(S);
  if Length(U)>MaxBytes then Bad('Control text is too long in UTF-8 bytes');
  B:=Default(TWireBuilder);B.Put('"');Start:=1;
  for I:=1 to Length(S) do begin
    Ch:=Ord(S[I]); case Ch of
      8:E:='\b'; 9:E:='\t'; 10:E:='\n'; 12:E:='\f'; 13:E:='\r'; 34:E:='\"'; 92:E:='\\';
    else if Ch<32 then E:='\u00'+string(IntToHex(Ch,2)) else Continue end;
    B.Put(Copy(S,Start,I-Start));B.Put(E);Start:=I+1;
  end;
  B.Put(Copy(S,Start,MaxInt));B.Put('"');Result:=B.Done;
end;
procedure NeedLine(const S,Name:string);
var I,C:Integer; HasText:Boolean;
begin
  HasText:=False;
  for I:=1 to Length(S) do begin
    C:=Ord(S[I]);if not(((C>=9) and (C<=13)) or (C=32) or (C=$85) or (C=$A0) or (C=$1680)
      or ((C>=$2000) and (C<=$200A)) or (C=$2028) or (C=$2029) or (C=$202F) or (C=$205F) or (C=$3000)) then begin HasText:=True;Break end;
  end;
  if not HasText or (Pos(#10,S)<>0) or (Pos(#13,S)<>0) or (Pos(WideChar($85),S)<>0) or (Pos(WideChar($2028),S)<>0) or (Pos(WideChar($2029),S)<>0) then Bad(Name+' must be nonempty and single-line');
end;
function Flag(B:Boolean):string;
begin if B then Result:='true' else Result:='false' end;
function Decimal(D:Double):string;
var F:TFormatSettings;
begin
  if IsNan(D) or IsInfinite(D) then Bad('Expected a finite number');
  {$IFDEF FPC}F:=DefaultFormatSettings;{$ELSE}F:=TFormatSettings.Invariant;{$ENDIF}
  F.DecimalSeparator:='.'; Result:=string(FloatToStr(D,F));
end;
function Nullable(const S:string):string;
begin if S='' then Result:='null' else Result:=Quoted(S) end;
function CivilKind(K:TRuneControlKind):TRuneCivilKind;
begin
  case K of rckDateRange:Result:=rckCivilDate; rckTime:Result:=rckCivilTime; rckDateTime:Result:=rckCivilDateTime;
  else Bad('Temporal field on a non-temporal control');Result:=rckEmptyCivil end;
end;
function CivilText(const V:TRuneCivil;K:TRuneControlKind):string;
begin
  if V.Kind=rckEmptyCivil then Exit('null');
  if V.Kind<>CivilKind(K) then Bad('Wrong civil value type');
  Result:=Quoted(V.Text);
end;
procedure CheckAccent(const S:string);
var I:Integer;
begin if S='' then Exit; if (Length(S)<>7) or (S[1]<>'#') then Bad('Expected #RRGGBB');
  for I:=2 to 7 do if not (((S[I]>='0') and (S[I]<='9')) or ((S[I]>='A') and (S[I]<='F')) or ((S[I]>='a') and (S[I]<='f'))) then Bad('Expected #RRGGBB') end;
procedure CheckTemporal(const S:TRuneControlSpec);
  procedure Bound(const V:TRuneCivil);
  begin
    if V.Kind=rckEmptyCivil then Exit;
    if V.Kind<>CivilKind(S.Kind) then Bad('Wrong civil type');
    if ((S.Minimum.Text<>'') and (V.Text<S.Minimum.Text)) or ((S.Maximum.Text<>'') and (V.Text>S.Maximum.Text)) then
      Bad('Civil value is outside inclusive bounds');
  end;
begin
  if not(S.Kind in [rckTime,rckDateTime,rckDateRange]) then Exit;
  if ((S.Minimum.Kind<>rckEmptyCivil) and (S.Minimum.Kind<>CivilKind(S.Kind)))
    or ((S.Maximum.Kind<>rckEmptyCivil) and (S.Maximum.Kind<>CivilKind(S.Kind))) then Bad('Wrong civil limit type');
  if (S.Minimum.Text<>'') and (S.Maximum.Text<>'') and (S.Minimum.Text>S.Maximum.Text) then Bad('Reversed civil bounds');
  if S.Kind=rckDateRange then begin
    if (S.StartDate.Text='')<>(S.EndDate.Text='') then Bad('Both date range endpoints must be present, or both empty');
    if (S.StartDate.Text<>'') and (S.StartDate.Text>S.EndDate.Text) then Bad('Reversed date range');
    Bound(S.StartDate);Bound(S.EndDate);
  end else Bound(S.Value);
end;
type
  TKeySet=record
    Slots:array of string;
    procedure Reserve(Count:Integer);
    procedure Add(const Key:string);
  end;
procedure TKeySet.Reserve(Count:Integer);
var Cap:Integer;
begin
  if Count>4096 then Bad('Too many widget entries');
  Cap:=4;while Cap<Count*2 do Cap:=Cap*2;SetLength(Slots,Cap);
end;
procedure TKeySet.Add(const Key:string);
var H:Cardinal;I,Index,Mask:Integer;
begin
  NeedLine(Key,'entry key');
  H:=2166136261;
  for I:=1 to Length(Key) do H:=Cardinal((UInt64(H xor Ord(Key[I]))*16777619) and UInt64($FFFFFFFF));
  Mask:=Length(Slots)-1;Index:=Integer(H and Cardinal(Mask));
  while Slots[Index]<>'' do begin
    if Slots[Index]=Key then Bad('Duplicate collection key or child: '+Key);
    Index:=(Index+1) and Mask;
  end;
  Slots[Index]:=Key;
end;
procedure ValidateSpec(const S:TRuneControlSpec);
var Keys,Children:TKeySet; I,N:Integer; Found:Boolean;
begin
  if S.Kind=rckSkeleton then begin
    if S.Circle and (S.Lines<>1) then Bad('A circular skeleton has exactly one line');
  end else if S.Kind=rckAccordion then begin
    Keys.Reserve(Length(S.Sections));Children.Reserve(Length(S.Sections));N:=0;
    for I:=0 to High(S.Sections) do begin
      Keys.Add(S.Sections[I].Key);Children.Add(S.Sections[I].ChildName);
      if S.Sections[I].Expanded then begin Inc(N);if not S.Sections[I].Visible then Bad('Hidden section cannot be expanded') end;
    end;
    if not S.Multiple and (N>1) then Bad('Only one accordion section may be expanded');
  end else if S.Kind=rckSegmented then begin
    Keys.Reserve(Length(S.Options));Found:=S.SelectedKey='';
    for I:=0 to High(S.Options) do begin
      Keys.Add(S.Options[I].Key);
      if (S.Options[I].Key=S.SelectedKey) and S.Options[I].Enabled and S.Options[I].Visible then Found:=True;
    end;
    if not Found then Bad('Initial selection is not an available visible segment');
  end;
  CheckTemporal(S);
end;
function Rows(const S:TRuneControlSpec; IsSection:Boolean):string;
var B:TWireBuilder; I,N:Integer; K,L,C:string; En,Vi,Ex:Boolean;
begin
  if IsSection then N:=Length(S.Sections) else N:=Length(S.Options);
  if N>4096 then Bad('Too many widget entries');
  B:=Default(TWireBuilder);B.Put('[');
  for I:=0 to N-1 do begin
    if IsSection then begin
      K:=S.Sections[I].Key;L:=S.Sections[I].LabelText;C:=S.Sections[I].ChildName;
      En:=S.Sections[I].Enabled;Vi:=S.Sections[I].Visible;Ex:=S.Sections[I].Expanded;
    end else begin K:=S.Options[I].Key;L:=S.Options[I].LabelText;En:=S.Options[I].Enabled;Vi:=S.Options[I].Visible;C:='';Ex:=False end;
    NeedLine(K,'key');NeedLine(L,'label'); if I<>0 then B.Put(',');
    B.Put('{"key":'+Quoted(K,512)+',"label":'+Quoted(L,4096)+',"enabled":'+Flag(En)+',"visible":'+Flag(Vi));
    if IsSection then begin NeedLine(C,'child');B.Put(',"child":'+Quoted(C,512)+',"expanded":'+Flag(Ex)) end;
    B.Put('}');
  end; B.Put(']');Result:=B.Done;
end;
function FieldsJson(const S:TRuneControlSpec; Fields:TRuneControlFields; WithType:Boolean):string;
var B:TWireBuilder; F:TRuneControlField; V:string; Has:Boolean;
begin
  if Ord(S.Kind)>Ord(High(Allowed)) then Bad('Unknown widget kind');
  if (Fields-Allowed[S.Kind])<>[] then Bad('Property does not belong to '+KindNames[S.Kind]);
  B:=Default(TWireBuilder);B.Put('{');Has:=WithType;
  if WithType then begin B.Put('"type":'+Quoted(KindNames[S.Kind]));ValidateSpec(S) end;
  for F:=Low(F) to High(F) do if F in Fields then begin
    case F of
      rcfLabel:begin NeedLine(S.LabelText,'label');V:=Quoted(S.LabelText,4096) end;
      rcfHref:begin NeedLine(S.Href,'href');V:=Quoted(S.Href,4096) end;
      rcfTone:begin if Ord(S.Tone)>Ord(High(ToneNames)) then Bad('Unknown badge tone');V:=Quoted(ToneNames[S.Tone]) end;
      rcfOrientation:begin if Ord(S.Orientation)>Ord(High(OrientationNames)) then Bad('Unknown orientation');V:=Quoted(OrientationNames[S.Orientation]) end;
      rcfTitle:begin NeedLine(S.Title,'title');V:=Quoted(S.Title,4096) end; rcfDescription:V:=Quoted(S.Description,65536); rcfBody:V:=Quoted(S.Body,65536);
      rcfAccent:begin CheckAccent(S.Accent);V:=Nullable(S.Accent) end;
      rcfMultiple:V:=Flag(S.Multiple);rcfSections:V:=Rows(S,True);rcfOptions:V:=Rows(S,False);
      rcfSelected:if S.SelectedKey='' then V:='null' else begin NeedLine(S.SelectedKey,'selected');V:=Quoted(S.SelectedKey,512) end;rcfRunning:V:=Flag(S.Running);rcfCircle:V:=Flag(S.Circle);
      rcfLines:begin if (S.Lines<1) or (S.Lines>4096) then Bad('Expected 1..4096 skeleton lines');V:=string(IntToStr(S.Lines)) end;
      rcfValue:if S.Kind=rckProgressCircle then begin
        if (S.Progress<0) or (S.Progress>1) then Bad('Expected progress between 0 and 1');V:=Decimal(S.Progress) end
        else V:=CivilText(S.Value,S.Kind);
      rcfStart:V:=CivilText(S.StartDate,S.Kind);rcfEnd:V:=CivilText(S.EndDate,S.Kind);
      rcfMin:V:=CivilText(S.Minimum,S.Kind);rcfMax:V:=CivilText(S.Maximum,S.Kind);
      rcfOpen:V:=Flag(S.IsOpen); rcfEdge:begin if Ord(S.Edge)>Ord(High(EdgeNames)) then Bad('Unknown drawer edge');V:=Quoted(EdgeNames[S.Edge]) end;
    else Bad('Unknown widget property') end;
    if Has then B.Put(',');Has:=True;B.Put('"'+FieldNames[F]+'":');B.Put(V);
  end;
  B.Put('}');Result:=B.Done;
end;
function TRuneControlSpec.ToWidgetJson:string;
begin
  if Ord(Kind)>Ord(High(Allowed)) then Bad('Unknown widget kind');
  Result:=FieldsJson(Self,Allowed[Kind],True);
end;
function TRuneControlSpec.ToNodeJson(const Name:string; X,Y,Width,Height:Double):string;
begin
  NeedLine(Name,'node name');if (Width<0) or (Height<0) then Bad('Negative widget extent');
  Result:='{"kind":"widget","name":'+Quoted(Name)+',"x":'+Decimal(X)+',"y":'+Decimal(Y)+',"w":'+Decimal(Width)+',"h":'+Decimal(Height)+',"widget":'+ToWidgetJson+'}';
end;
class procedure TRuneControl.ApplyAt(Host:PRuneHost;const Desired:TRuneControlState;Fields:TRuneControlFields);
var Name,U:UTF8String;Code:Integer;Op:string;
begin
  NeedLine(Desired.Id,'target');if (Desired.Version.Generation=0) or (Desired.Version.Revision=0) then Bad('Missing widget version');
  Name:=InputUtf8(Desired.Id);
  U:=WireEncode('{"generation":'+string(UIntToStr(Desired.Version.Generation))+',"revision":'+string(UIntToStr(Desired.Version.Revision))+',"set":'+FieldsJson(Desired.Widget,Fields,False)+'}');
  Op:='patch control '+Desired.Id;Code:=rune_bridge_control_patch_v1(Host,PAnsiChar(Name),PAnsiChar(U));
  if Code=RUNE_STALE then raise ERuneControlStaleError.CreateStatus(Op,Code,'Read current state before retrying');
  CheckRune(Op,Code);
end;
