
type
  {$IFDEF FPC}TWireNode=TJSONData;{$ELSE}TWireNode=TJSONValue;{$ENDIF}

function ParseObject(const Text:string):TWireNode;
begin
  if (Length(Text)=0) or (Length(Text)>JsonLimit) then Protocol('empty/oversized payload');
  try
    {$IFDEF FPC}Result:=GetJSON(WireJsonUtf8(Text),False);
    {$ELSE}Result:=TJSONObject.ParseJSONValue(Text,True);{$ENDIF}
  except on E:Exception do raise ERuneProtocolError.Create('Invalid control v1 JSON: '+string(E.Message)) end;
  if not(Result is TJSONObject) then begin Result.Free;Protocol('object required') end;
end;
function Field(N:TWireNode;const Key:string):TWireNode;
begin
  if not (N is TJSONObject) then Protocol(Key+' requires an object');
  {$IFDEF FPC}Result:=TJSONObject(N).Find(UTF8Encode(Key));{$ELSE}Result:=TJSONObject(N).GetValue(Key);{$ENDIF}
end;
function NullNode(N:TWireNode):Boolean;
begin {$IFDEF FPC}Result:=(N<>nil) and (N.JSONType=jtNull);{$ELSE}Result:=N is TJSONNull;{$ENDIF} end;
function SValue(N:TWireNode;const K:string;Opt:Boolean=False; const Fallback:string=''):string;
var V:TWireNode; U:UTF8String;
begin
  V:=Field(N,K);if (V=nil) and Opt then Exit(Fallback);
  if not(V is TJSONString) then Protocol(K+' requires a string');
  {$IFDEF FPC}Result:=WireJsonString(UTF8String(V.AsString));{$ELSE}Result:=V.Value;{$ENDIF}
  U:=WireEncode(Result); if Length(U)>JsonLimit then Protocol('oversized '+K);
end;
function NullText(N:TWireNode;const K:string;MissingOK:Boolean):string;
var V:TWireNode;
begin V:=Field(N,K);if NullNode(V) or ((V=nil) and MissingOK) then Exit(''); Result:=SValue(N,K);
  if Result='' then Protocol(K+' requires a nonempty string or null') end;
function BoolValue(N:TWireNode;const K:string;DefaultValue:Boolean; Optional:Boolean=True):Boolean;
var V:TWireNode;
begin
  V:=Field(N,K); if (V=nil) and Optional then Exit(DefaultValue);
  {$IFDEF FPC}if (V=nil) or (V.JSONType<>jtBoolean) then Protocol(K+' requires a boolean');Result:=V.AsBoolean;
  {$ELSE}if not(V is TJSONBool) then Protocol(K+' requires a boolean');Result:=TJSONBool(V).AsBoolean;{$ENDIF}
end;
function NumText(N:TWireNode;const K:string):string;
var V:TWireNode;
begin V:=Field(N,K);
  {$IFDEF FPC}if (V=nil) or (V.JSONType<>jtNumber) then Protocol(K+' requires a number');Result:=UTF8Decode(UTF8String(V.AsString));
  {$ELSE}if not(V is TJSONNumber) then Protocol(K+' requires a number');Result:=V.Value;{$ENDIF}
end;
function UIntField(N:TWireNode;const K:string):UInt64;
var S:string;I:Integer;
begin
  S:=NumText(N,K);if S='' then Protocol(K);
  for I:=1 to Length(S) do if (S[I]<'0') or (S[I]>'9') then Protocol(K+' requires unsigned integer');
  if not TryStrToUInt64({$IFDEF FPC}UTF8Encode(S){$ELSE}S{$ENDIF},Result) then Protocol('unsigned range '+K);
end;
function RealField(N:TWireNode;const K:string):Double;
var S:string;F:TFormatSettings;
begin
  S:=NumText(N,K);{$IFDEF FPC}F:=DefaultFormatSettings;{$ELSE}F:=TFormatSettings.Invariant;{$ENDIF}F.DecimalSeparator:='.';
  if not TryStrToFloat({$IFDEF FPC}UTF8Encode(S){$ELSE}S{$ENDIF},Result,F) or IsNan(Result) or IsInfinite(Result) then Protocol(K+' requires a finite number');
end;
function EnumOf(const Names:array of string;const S,K:string):Integer;
var I:Integer;
begin for I:=0 to High(Names) do if Names[I]=S then Exit(I);Protocol('Unknown '+K+': '+S);Result:=0 end;
procedure ReadVersion(N:TWireNode;out V:TRuneControlVersion);
begin
  if UIntField(N,'version')<>1 then Protocol('unsupported protocol version');
  V.Generation:=UIntField(N,'generation');V.Revision:=UIntField(N,'revision');if (V.Generation=0) or (V.Revision=0) then Protocol('zero generation or revision');
end;
function ReadCivil(N:TWireNode; const K:string; CK:TRuneControlKind;MissingOK:Boolean):TRuneCivil;
var S:string;
begin S:=NullText(N,K,MissingOK);if S='' then Exit(TRuneCivil.Empty);Result:=TRuneCivil.Parse(CivilKind(CK),S) end;
procedure ReadRows(N:TWireNode;const K:string;var S:TRuneControlSpec;IsSection:Boolean);
var V,E:TWireNode; X:TJSONArray; I:Integer; Key,L,C:string;En,Vi,Ex:Boolean;
begin
  V:=Field(N,K);if not(V is TJSONArray) then Protocol(K+' requires an array');X:=TJSONArray(V);
  if X.Count>4096 then Protocol('too many '+K);
  if IsSection then SetLength(S.Sections,X.Count) else SetLength(S.Options,X.Count);
  for I:=0 to X.Count-1 do begin
    E:=X.Items[I];Key:=SValue(E,'key');L:=SValue(E,'label');NeedLine(Key,'key');NeedLine(L,'label');
    En:=BoolValue(E,'enabled',True,False);Vi:=BoolValue(E,'visible',True,False);
    if IsSection then begin C:=SValue(E,'child');NeedLine(C,'child');Ex:=BoolValue(E,'expanded',False,False);
      if Ex and not Vi then Protocol('a hidden section is expanded');S.Sections[I]:=TRuneControlSection.Make(Key,L,C,Ex,En,Vi) end
    else S.Options[I]:=TRuneControlChoice.Make(Key,L,En,Vi);
  end;
end;
function ReadSpec(N:TWireNode):TRuneControlSpec;
var S:TRuneControlSpec;K:TRuneControlKind; F:TRuneControlField; U:UInt64;
begin
  K:=TRuneControlKind(EnumOf(KindNames,SValue(N,'type'),'widget kind'));S:=NewSpec(K,'');
  for F:=Low(F) to High(F) do if F in Allowed[K] then begin
    if Field(N,FieldNames[F])=nil then Protocol('missing canonical widget field '+FieldNames[F]);
    case F of
    rcfLabel:begin S.LabelText:=SValue(N,'label');NeedLine(S.LabelText,'label') end;
    rcfHref:begin S.Href:=SValue(N,'href');NeedLine(S.Href,'href') end;
    rcfTone:S.Tone:=TRuneBadgeTone(EnumOf(ToneNames,SValue(N,'tone',True,'neutral'),'tone'));
    rcfOrientation:S.Orientation:=TRuneControlOrientation(EnumOf(OrientationNames,SValue(N,'orientation',True,'horizontal'),'orientation'));
    rcfTitle:S.Title:=SValue(N,'title',True);rcfDescription:S.Description:=SValue(N,'description',True);rcfBody:S.Body:=SValue(N,'body',True);
    rcfAccent:begin S.Accent:=NullText(N,'accent',True);CheckAccent(S.Accent) end;
    rcfMultiple:S.Multiple:=BoolValue(N,'multiple',False);rcfSections:ReadRows(N,'sections',S,True);rcfOptions:ReadRows(N,'options',S,False);
    rcfSelected:S.SelectedKey:=NullText(N,'selected',True);rcfRunning:S.Running:=BoolValue(N,'running',True);
    rcfCircle:S.Circle:=BoolValue(N,'circle',False);rcfOpen:S.IsOpen:=BoolValue(N,'open',False);
    rcfLines:begin if Field(N,'lines')<>nil then begin U:=UIntField(N,'lines'); if (U<1) or (U>4096) then Protocol('invalid line count');S.Lines:=Integer(U) end end;
    rcfValue: if K=rckProgressCircle then begin S.Progress:=RealField(N,'value');if (S.Progress<0) or (S.Progress>1) then Protocol('progress fraction') end else S.Value:=ReadCivil(N,'value',K,True);
    rcfStart:S.StartDate:=ReadCivil(N,'start',K,True);rcfEnd:S.EndDate:=ReadCivil(N,'end',K,True);
    rcfMin:S.Minimum:=ReadCivil(N,'min',K,True);rcfMax:S.Maximum:=ReadCivil(N,'max',K,True);
    rcfEdge:S.Edge:=TRuneDrawerEdge(EnumOf(EdgeNames,SValue(N,'edge',True,'left'),'drawer edge'));
  end;
  end;
  if (K=rckSkeleton) and S.Circle and (S.Lines<>1) then Protocol('circular skeleton with multiple lines');
  ValidateSpec(S);Result:=S;
end;
class function TRuneControl.ReadState(Host:PRuneHost;const TargetId:string):TRuneControlState;
var N:TWireNode; S:TRuneControlState;
begin
  NeedLine(TargetId,'target');N:=ParseObject(ReadRuneControlJson(Host,WireEncode(TargetId)));
  try
    try
      S.Id:=SValue(N,'id');if S.Id<>TargetId then Protocol('snapshot target mismatch');ReadVersion(N,S.Version); S.Widget:=ReadSpec(Field(N,'widget'));Result:=S;
    except on E:ERuneBridgeInputError do raise ERuneProtocolError.Create('Invalid widget snapshot: '+string(E.Message)) end;
  finally N.Free end;
end;
class function TRuneControl.IsEvent(const EventName:string):Boolean;
begin Result:=(EventName='control_action') or (EventName='control_change') end;
procedure CheckEventFields(N:TWireNode; K:TRuneControlKind);
const Names:array[0..8] of string=('href','key','expanded','value','start','end','open','reason','selected');
var I:Integer; Accept:set of 0..8;
begin
  // Future unrelated metadata is allowed; mutually exclusive v1 shapes are not.
  case K of
    rckLink:Accept:=[0];rckSegmented:Accept:=[1];rckAccordion:Accept:=[1,2];
    rckTime,rckDateTime:Accept:=[3];rckDateRange:Accept:=[4,5];
    rckHoverCard,rckDrawer,rckSheet:Accept:=[6,7];
  else Accept:=[] end;
  for I:=Low(Names) to High(Names) do if not(I in Accept) and (Field(N,Names[I])<>nil) then Protocol('unexpected callback field '+Names[I]);
end;
class function TRuneControl.DecodeEvent(const RoutedName,EventName,Payload:string):TRuneControlEvent;
var N:TWireNode;E:TRuneControlEvent;K:TRuneControlKind;A:TRuneControlAction;
begin
  if not IsEvent(EventName) then Protocol('unknown event name');
  N:=ParseObject(Payload);
  try
    try
      E:=Default(TRuneControlEvent);ReadVersion(N,E.Version);
      E.TargetId:=SValue(N,'id');NeedLine(E.TargetId,'target');if E.TargetId<>RoutedName then Protocol('callback target mismatch');
      if SValue(N,'phase')<>'commit' then Protocol('unsupported callback phase');
      K:=TRuneControlKind(EnumOf(KindNames,SValue(N,'type'),'type')); E.Kind:=K;
      A:=TRuneControlAction(EnumOf(ActionNames,SValue(N,'action'),'action'));E.Action:=A;
      if (EventName='control_action')<>(K=rckLink) then Protocol('event source/action mismatch');
      CheckEventFields(N,K);
      case K of
        rckLink:begin if A<>rcaActivate then Protocol('link action'); E.Href:=SValue(N,'href');NeedLine(E.Href,'href') end;
        rckSegmented:begin if A<>rcaSelect then Protocol('segment action');E.Key:=SValue(N,'key');NeedLine(E.Key,'key') end;
        rckAccordion:begin if A<>rcaToggle then Protocol('section action');E.Key:=SValue(N,'key');NeedLine(E.Key,'key');E.Expanded:=BoolValue(N,'expanded',False,False) end;
        rckDateRange:begin if A<>rcaCommit then Protocol('range action');E.StartDate:=ReadCivil(N,'start',K,False);E.EndDate:=ReadCivil(N,'end',K,False);
          if ((E.StartDate.Text='')<>(E.EndDate.Text='')) or (E.StartDate.Text>E.EndDate.Text) then Protocol('partial or reversed committed range') end;
        rckTime,rckDateTime:begin if A<>rcaCommit then Protocol('temporal action');E.Value:=ReadCivil(N,'value',K,False) end;
        rckHoverCard,rckDrawer,rckSheet:begin if not(A in [rcaOpen,rcaClose]) then Protocol('overlay action');
          E.IsOpen:=BoolValue(N,'open',False,False);if E.IsOpen<>(A=rcaOpen) then Protocol('contradictory open state');
          E.Reason:=TRuneControlReason(EnumOf(ReasonNames,SValue(N,'reason'),'reason'));if E.Reason=rcrNone then Protocol('missing overlay reason') end;
      else Protocol('passive control sent an activation') end;
      Result:=E;
    except on X:ERuneBridgeInputError do raise ERuneProtocolError.Create('Invalid control event: '+string(X.Message)) end;
  finally N.Free end;
end;
