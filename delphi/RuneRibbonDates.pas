// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneRibbonDates;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ENDIF}
{$B-}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses RuneControls, RuneBindingJson, RuneErrors;

type
  /// <summary>Authoritative civil date state for one Ribbon DateField. Empty means JSON null, not a date at midnight.</summary>
  /// <remarks>Use TRuneCivil.Date or TRuneCivil.Empty; no time-of-day or time zone is serialized. Minimum,
  /// maximum and Today override may be empty. Locale is a bounded authored locale tag or empty for the SDK default.
  /// SourceOwned and Getter are structural metadata, not a mutable application permission or callback invocation.</remarks>
  TRuneRibbonDateState = record
    Value, Minimum, Maximum, Today: TRuneCivil;
    Locale, Getter: string;
    AllowEmpty, ReadOnly, ShowToday, SourceOwned: Boolean;
    /// <summary>Validate exact civil values, optional bounds and the current null policy.</summary>
    procedure Validate;
  end;

  /// <summary>Explicit change flags for a DateField. Source ownership and getter identity require a new import.</summary>
  TRuneRibbonDateField = (rdfValue, rdfMinimum, rdfMaximum, rdfToday, rdfLocale, rdfAllowEmpty, rdfReadOnly, rdfShowToday);
  /// <summary>Only selected fields are written; an empty civil value explicitly clears that field.</summary>
  TRuneRibbonDateFields = set of TRuneRibbonDateField;
  /// <summary>One bounded typed date delta inside the normal checked Ribbon control/model transaction.</summary>
  TRuneRibbonDateDelta = record
    Fields: TRuneRibbonDateFields;
    Value, Minimum, Maximum, Today: TRuneCivil;
    Locale: string;
    AllowEmpty, ReadOnly, ShowToday: Boolean;
    /// <summary>Construct an explicit civil-date or null assignment. The native model validates the final combined state.</summary>
    class function SetValue(const AValue:TRuneCivil):TRuneRibbonDateDelta; static;
    /// <summary>Preflight supplied fields without guessing the omitted authoritative state.</summary>
    procedure Validate;
  end;

  /// <summary>Actual explicit date commit reason. Enter on an untouched draft, incidental blur and calendar dismissal do not commit.</summary>
  TRuneRibbonDateIntent = (rdiTyped, rdiCalendar, rdiToday, rdiClear);
  /// <summary>Typed date event data. On a source-owned proposal Changed compares civil candidate with prior authoritative value.</summary>
  /// <remarks>A same displayed civil day may be an explicit commit (e.g. the external source has a time component).
  /// HasPrevious is true only for a source-owned proposal. This record never proves native or owner source-action permission.</remarks>
  TRuneRibbonDateChange = record
    Value, Previous: TRuneCivil;
    Intent: TRuneRibbonDateIntent;
    Changed, HasPrevious: Boolean;
  end;

/// <summary>Encode a typed DateField delta; an empty field mask is an empty object.</summary>
function RuneRibbonDateDeltaJson(const Delta:TRuneRibbonDateDelta):string;
/// <summary>Parse an exact canonical YYYY-MM-DD civil value. No alternate separators or locale conversion.</summary>
function RuneRibbonCivilDate(const Text:string):TRuneCivil;
/// <summary>Decode one explicit native-local DateField commit, rejecting duplicate or ambiguous wire fields.</summary>
function ReadRuneRibbonDateCommit(const Payload:string):TRuneRibbonDateChange;
/// <summary>Decode typed DateField data of a source-owned request. This pure codec grants no source permission.</summary>
/// <remarks>The common owner source receipt scheduler must independently verify, reserve, post and consume the exact actual receipt.
/// Never call an owner setter from this decoder or infer acceptance from the proposal.</remarks>
function ReadRuneRibbonDateProposal(const Payload:string):TRuneRibbonDateChange;

implementation

uses
{$IFDEF FPC} SysUtils, {$ELSE} System.SysUtils, {$ENDIF}
  RuneWireUtf8;

procedure Invalid(const Detail:string);
begin
  raise ERuneProtocolError.Create('Invalid Ribbon civil date: '+Detail)
end;

function RuneRibbonCivilDate(const Text:string):TRuneCivil;
begin
  Result:=TRuneCivil.Parse(rckCivilDate,Text);
  // TRuneCivil.Parse already rejects noncanonical spelling. Keep the
  // explicit Ribbon wire equality fence at this typed profile boundary.
  if Result.Text<>Text then Invalid('canonical YYYY-MM-DD')
end;

procedure RequireCivil(const V:TRuneCivil);
var Decoded:TRuneCivil;
begin
  if not (V.Kind in [rckEmptyCivil,rckCivilDate]) then Invalid('date or empty expected');
  if V.Kind=rckCivilDate then Decoded:=RuneRibbonCivilDate(V.Text) else Decoded:=TRuneCivil.Empty;
  if Decoded.Text<>V.Text then Invalid('canonical civil value')
end;

function LocaleValid(const S:string):Boolean;
var I,Len:Integer;First:Boolean;C:Char;
begin
  if S='' then Exit(True); // optional clear, never an empty literal on the wire
  if (Length(S)<2) or (Length(S)>64) then Exit(False);
  Len:=0;First:=True;
  for I:=1 to Length(S) do
  begin
    C:=S[I];
    if C='-' then
    begin
      if (Len=0) or (First and (Len<2)) then Exit(False);
      First:=False;Len:=0
    end
    else
    begin
      if not (((C>='a') and (C<='z')) or ((C>='A') and (C<='Z')) or
        (not First and (C>='0') and (C<='9'))) then Exit(False);
      Inc(Len);if Len>8 then Exit(False)
    end
  end;
  Result:=(Len<>0) and (not First or (Len>=2))
end;

procedure RequireSymbol(const S:string);
var I,N:Integer;
begin
  if (S='') or (Length(S)>256) or (Length(WireEncode(S))>256) then Invalid('symbol length');
  // The exact Unicode alphanumeric predicate belongs to the native Ribbon
  // model. Do not narrow valid identities with a different RTL Unicode
  // version. Check well-formed UTF-8, exact ASCII grammar and stable
  // Unicode control/whitespace ranges here, without granting authority.
  for I:=1 to Length(S) do
  begin
    N:=Ord(S[I]);
    if N<$80 then
    begin
      if not (((N>=Ord('0')) and (N<=Ord('9'))) or
        ((N>=Ord('A')) and (N<=Ord('Z'))) or
        ((N>=Ord('a')) and (N<=Ord('z'))) or
        (S[I]='_') or (S[I]='-') or (S[I]='.') or (S[I]=':')) then Invalid('symbol ASCII grammar')
    end
    else if ((N>=$80) and (N<=$9F)) or (N=$A0) or (N=$1680) or
      ((N>=$2000) and (N<=$200A)) or (N=$2028) or (N=$2029) or (N=$202F) or
      (N=$205F) or (N=$3000) then Invalid('symbol whitespace or control')
  end
end;

procedure RequireBounds(const Min,Max:TRuneCivil);
begin
  if (Min.Kind<>rckEmptyCivil) and (Max.Kind<>rckEmptyCivil) and (Min.Text>Max.Text) then
    Invalid('inverted date bounds')
end;

procedure RequireWithin(const V,Min,Max:TRuneCivil);
begin
  if V.Kind=rckEmptyCivil then Exit;
  if ((Min.Kind<>rckEmptyCivil) and (V.Text<Min.Text)) or
    ((Max.Kind<>rckEmptyCivil) and (V.Text>Max.Text)) then Invalid('date outside bounds')
end;

procedure TRuneRibbonDateState.Validate;
begin
  RequireCivil(Value);RequireCivil(Minimum);RequireCivil(Maximum);RequireCivil(Today);
  if not LocaleValid(Locale) then Invalid('locale tag');
  // Native import owns the complete symbolic Unicode grammar and identity.
  if Getter<>'' then RequireSymbol(Getter);
  RequireBounds(Minimum,Maximum);RequireWithin(Value,Minimum,Maximum);
  if (Value.Kind=rckEmptyCivil) and not AllowEmpty then Invalid('null disallowed')
end;

class function TRuneRibbonDateDelta.SetValue(const AValue:TRuneCivil):TRuneRibbonDateDelta;
begin
  Result:=Default(TRuneRibbonDateDelta);Result.Fields:=[rdfValue];Result.Value:=AValue;Result.Validate
end;

procedure TRuneRibbonDateDelta.Validate;
var Min,Max:TRuneCivil;
begin
  Min:=TRuneCivil.Empty;Max:=TRuneCivil.Empty;
  if rdfMinimum in Fields then begin RequireCivil(Minimum);Min:=Minimum end;
  if rdfMaximum in Fields then begin RequireCivil(Maximum);Max:=Maximum end;
  RequireBounds(Min,Max);
  if rdfValue in Fields then
  begin
    RequireCivil(Value);RequireWithin(Value,Min,Max);
    if (rdfAllowEmpty in Fields) and not AllowEmpty and (Value.Kind=rckEmptyCivil) then
      Invalid('explicit null disallowed by same delta')
  end;
  if rdfToday in Fields then RequireCivil(Today);
  if (rdfLocale in Fields) and not LocaleValid(Locale) then Invalid('locale tag')
end;

function CivilJson(const V:TRuneCivil):string;
begin
  RequireCivil(V);
  if V.Kind=rckEmptyCivil then Result:='null' else Result:=RuneBindingQuote(V.Text)
end;

function Flag(B:Boolean):string;
begin
  if B then Result:='true' else Result:='false'
end;

function RuneRibbonDateDeltaJson(const Delta:TRuneRibbonDateDelta):string;
var Sep:string;
  procedure Add(const Key,Raw:string);
  begin Result:=Result+Sep+RuneBindingQuote(Key)+':'+Raw;Sep:=',' end;
begin
  Delta.Validate;Result:='{';Sep:='';
  if rdfValue in Delta.Fields then Add('value',CivilJson(Delta.Value));
  if rdfMinimum in Delta.Fields then Add('min',CivilJson(Delta.Minimum));
  if rdfMaximum in Delta.Fields then Add('max',CivilJson(Delta.Maximum));
  if rdfToday in Delta.Fields then Add('today',CivilJson(Delta.Today));
  if rdfLocale in Delta.Fields then
    if Delta.Locale='' then Add('locale','null') else Add('locale',RuneBindingQuote(Delta.Locale));
  if rdfAllowEmpty in Delta.Fields then Add('allow_empty',Flag(Delta.AllowEmpty));
  if rdfReadOnly in Delta.Fields then Add('read_only',Flag(Delta.ReadOnly));
  if rdfShowToday in Delta.Fields then Add('show_today',Flag(Delta.ShowToday));
  Result:=Result+'}'
end;

function Need(R:TRuneJsonValue;const Key:string):TRuneJsonValue;
begin
  if (R=nil) or (R.Kind<>jkObject) then Invalid('event object');
  Result:=R.Field(Key);if Result=nil then Invalid(Key)
end;

function StringField(R:TRuneJsonValue;const Key:string):string;
var V:TRuneJsonValue;
begin
  V:=Need(R,Key);if V.Kind<>jkString then Invalid(Key);Result:=V.Text
end;

function DateField(R:TRuneJsonValue;const Key:string):TRuneCivil;
var V:TRuneJsonValue;
begin
  V:=Need(R,Key);
  case V.Kind of
    jkNull:Result:=TRuneCivil.Empty;
    jkString:Result:=RuneRibbonCivilDate(V.Text);
  else Invalid(Key);Result:=TRuneCivil.Empty end
end;

function BoolField(R:TRuneJsonValue;const Key:string):Boolean;
var V:TRuneJsonValue;
begin
  V:=Need(R,Key);if V.Kind<>jkBoolean then Invalid(Key);
  Result:=V.Text='true'
end;

function ReadDateEvent(const Payload:string;SourceProposal:Boolean):TRuneRibbonDateChange;
var Doc:TRuneBindingJson;R,V,Declared:TRuneJsonValue;Intent,Phase:string;
begin
  Result:=Default(TRuneRibbonDateChange);
  Doc:=TRuneBindingJson.Create(Payload);
  try
    R:=Doc.Root;
    if (R.Kind<>jkObject) or (StringField(R,'kind')<>'dateField') or
      (RuneBindingUInt(Need(R,'generation'))=0) or
      (RuneBindingUInt(Need(R,'revision'))=0) then Invalid('date event identity');
    RequireSymbol(StringField(R,'id'));
    Phase:=StringField(R,'phase');Intent:=StringField(R,'date_intent');
    if Intent='typed' then Result.Intent:=rdiTyped
    else if Intent='calendar' then Result.Intent:=rdiCalendar
    else if Intent='today' then Result.Intent:=rdiToday
    else if Intent='clear' then Result.Intent:=rdiClear
    else Invalid('date intent');
    Result.Value:=DateField(R,'date_value');
    if (Result.Intent=rdiClear)<>(Result.Value.Kind=rckEmptyCivil) then Invalid('date intent and null');
    if SourceProposal then
    begin
      if (Phase<>'request') or (R.Count<>13) then Invalid('source request envelope');
      V:=Need(R,'source_receipt');
      // Syntax only. Neither decoded numbers nor the family name establish
      // current source permission or expose a bearer token to this codec.
      if (V.Kind<>jkObject) or (V.Count<>3) or
        (RuneBindingUInt(Need(V,'receiver'))=0) or (RuneBindingUInt(Need(V,'serial'))=0) or
        (StringField(V,'kind')<>'date') then Invalid('source receipt shape');
      Result.HasPrevious:=True;Result.Previous:=DateField(R,'previous_date_value');
      Result.Changed:=BoolField(R,'candidate_differs');
      if Result.Changed<>((Result.Value.Kind<>Result.Previous.Kind) or (Result.Value.Text<>Result.Previous.Text)) then
        Invalid('candidate difference')
    end
    else
    begin
      if (Phase<>'commit') or (R.Count<>11) or (R.Field('source_receipt')<>nil) then Invalid('native-local commit envelope');
      Result.Changed:=BoolField(R,'date_changed')
    end;
    // Same-day explicit valid actions are meaningful; an unchanged clear is
    // never an event in the native model.
    if (Result.Intent=rdiClear) and not Result.Changed then Invalid('unchanged clear');
    // The common event metadata are nullable, but a missing member is invalid.
    V:=Need(R,'tag');if not (V.Kind in [jkNull,jkString]) then Invalid('tag');
    V:=Need(R,'callback');if not (V.Kind in [jkNull,jkString]) then Invalid('callback');
    Declared:=Need(R,'on_change');if not (Declared.Kind in [jkNull,jkString]) then Invalid('on_change');
    if (Declared.Kind<>V.Kind) or ((V.Kind=jkString) and (Declared.Text<>V.Text)) then Invalid('declared date callback');
    if V.Kind=jkString then RequireSymbol(V.Text)
  finally Doc.Free end
end;

function ReadRuneRibbonDateCommit(const Payload:string):TRuneRibbonDateChange;
begin Result:=ReadDateEvent(Payload,False) end;

function ReadRuneRibbonDateProposal(const Payload:string):TRuneRibbonDateChange;
begin Result:=ReadDateEvent(Payload,True) end;

end.
