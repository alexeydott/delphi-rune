// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneButtonFaceWireTests;
{$IFDEF FPC}{$MODE DELPHIUNICODE}{$ELSE}{$APPTYPE CONSOLE}{$ENDIF}
{$IFDEF RUNE_PROJECT_MANIFEST}{$R *.res}{$ENDIF}
{$B-}
uses
{$IFDEF FPC} SysUtils, {$ELSE} System.SysUtils, {$ENDIF}
  RuneRibbon, RuneButtonFaces, RuneErrors, RuneWireUtf8;
const Svg = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><rect width="24" height="24"/></svg>';
var Passed, I: Integer; Face: TRuneButtonFace; Icon: TRuneRibbonIcon; P: TRuneButtonFacePatches;
    S, Before, Blank, Supplementary, BoundedCaption: string; Raised: Boolean; Bytes: TBytes;
    EncodedCaption: UTF8String;
procedure Check(B: Boolean; const Name: string);
begin
  if not B then raise Exception.Create({$IFDEF FPC}UTF8Encode('FAIL '+Name){$ELSE}'FAIL '+Name{$ENDIF});
  Inc(Passed)
end;
begin
  try
    Face := TRuneButtonFace.Make(TRuneRibbonIcon.Svg(Svg), 28, 6, rbipRight, False, 'Open details');
    S := Face.ToJson;
    Check((Pos('"kind":"svg"',S)>0) and (Pos('"position":"right"',S)>0) and
      (Pos('"caption_visible":false',S)>0) and (Pos('"accessible_name":"Open details"',S)>0),'typed face fields');
    Check(TRuneButtonFace.None.ToJson='null','explicit patch clear');
    SetLength(Bytes,3); Bytes[0]:=$90; Bytes[1]:=$AB; Bytes[2]:=$F0;
    Icon:=TRuneRibbonIcon.Png(Bytes);
    Face:=TRuneButtonFace.Make(Icon);
    Before:=Face.ToJson; Icon.PngBytes[0]:=0;
    Check((Face.ToJson=Before) and (Pos('90abf0',LowerCase(Before))>0),'copy source bytes');
    Face:=Face.WithDisabledIcon(TRuneRibbonIcon.Svg(Svg));
    Check(Pos('"disabled_icon":{"kind":"svg"',Face.ToJson)>0,'distinct disabled source');
    SetLength(P,2);
    P[0]:=TRuneButtonFacePatch.SetFaceAndText('A',Face,'Save "as"');
    P[1]:=TRuneButtonFacePatch.SetFace('B',TRuneButtonFace.None);
    S:=RuneButtonFacesPatchJson(P);
    Check((Pos('{"buttons":[',S)=1) and (Pos('"text":"Save \"as\""',S)>0) and
      (Pos('{"id":"B","face":null}',S)>0),'bounded typed batch and escaping');
    P[0]:=TRuneButtonFacePatch.SetFaceAndText('A',Face,'');
    Check(Pos('"text":""',RuneButtonFacesPatchJson(P))>0,'explicit empty caption distinct');
    Raised:=False;
    try P[0].Text:='line'+#10+'break'; S:=RuneButtonFacesPatchJson(P)
    except on ERuneProtocolError do Raised:=True end;
    Check(Raised,'reject multiline captions');
    Raised:=False;
    try Face:=TRuneButtonFace.Make(TRuneRibbonIcon.Svg(Svg),3)
    except on ERuneProtocolError do Raised:=True end;
    Check(Raised,'logical size cap');
    Raised:=False;
    try Face:=TRuneButtonFace.Make(TRuneRibbonIcon.Svg(string(StringOfChar('x',65537))))
    except on ERuneProtocolError do Raised:=True end;
    Check(Raised,'SVG preflight cap');
    // Construct Unicode code units independently of the source-file codepage.
    Blank:=WideChar($00A0);
    Raised:=False;
    try Face:=TRuneButtonFace.Make(TRuneRibbonIcon.Svg(Svg),16,4,rbipLeft,False,Blank)
    except on ERuneProtocolError do Raised:=True end;
    Check(Raised,'reject NBSP-only accessible name');
    Face:=TRuneButtonFace.Make(TRuneRibbonIcon.Svg(Svg));
    Raised:=False;
    try Face.ValidateCaption(Blank) except on ERuneProtocolError do Raised:=True end;
    Check(Raised,'reject NBSP-only caption without accessible name');
    Blank:=Blank+WideChar($1680)+WideChar($2000)+WideChar($2007)+WideChar($200A)+
      WideChar($202F)+WideChar($205F)+WideChar($3000);
    Raised:=False;
    try Face.ValidateCaption(Blank) except on ERuneProtocolError do Raised:=True end;
    Check(Raised,'reject Unicode White_Space-only caption');
    Raised:=False;
    try Face:=TRuneButtonFace.Make(TRuneRibbonIcon.Svg(Svg),16,4,rbipLeft,False,Blank)
    except on ERuneProtocolError do Raised:=True end;
    Check(Raised,'reject Unicode White_Space-only accessible name');
    SetLength(Supplementary,2); Supplementary[1]:=WideChar($D83D); Supplementary[2]:=WideChar($DE42);
    Face:=TRuneButtonFace.Make(TRuneRibbonIcon.Svg(Svg),16,4,rbipLeft,False,Supplementary);
    Face.ValidateCaption(Blank);
    Check(Pos('"accessible_name":"'+Supplementary+'"',Face.ToJson)>0,'supplementary name allows blank caption');
    SetLength(P,1);
    P[0]:=TRuneButtonFacePatch.SetFace(Blank,TRuneButtonFace.None);
    Raised:=False;
    try S:=RuneButtonFacesPatchJson(P) except on ERuneProtocolError do Raised:=True end;
    Check(Raised,'reject Unicode White_Space-only ID');
    SetLength(BoundedCaption,2048);
    for I:=1 to Length(BoundedCaption) do BoundedCaption[I]:=WideChar($00A0);
    EncodedCaption:=WireEncode(BoundedCaption);
    Check(Length(EncodedCaption)=4096,'exact 4096-byte Unicode caption');
    for I:=1 to Length(BoundedCaption) do
      if (Byte(EncodedCaption[I*2-1])<>$C2) or (Byte(EncodedCaption[I*2])<>$A0) then
        raise Exception.Create('NBSP UTF-8 code units changed');
    Inc(Passed);
    P[0]:=TRuneButtonFacePatch.SetFaceAndText('B',TRuneButtonFace.None,BoundedCaption);
    Check(Pos('"face":null,"text":"'+P[0].Text+'"',RuneButtonFacesPatchJson(P))>0,'clear face with 4096-byte caption');
    Raised:=False;
    try P[0].Text:=P[0].Text+WideChar($00A0); S:=RuneButtonFacesPatchJson(P)
    except on ERuneProtocolError do Raised:=True end;
    Check(Raised,'clear face rejects 4098 UTF-8 bytes');
    Raised:=False;
    try P[0].Text:=string(StringOfChar('x',4097)); S:=RuneButtonFacesPatchJson(P)
    except on ERuneProtocolError do Raised:=True end;
    Check(Raised,'clear face rejects 4097 UTF-8 bytes');
    Raised:=False;
    try P[0].Text:='line'+#10+'break'; S:=RuneButtonFacesPatchJson(P)
    except on ERuneProtocolError do Raised:=True end;
    Check(Raised,'clear face still rejects multiline caption');
    SetLength(P,0);
    Check(RuneButtonFacesPatchJson(P)='{"buttons":[]}','empty batch');
    Writeln('PASS TOTAL ',Passed);
  except on E: Exception do begin Writeln(E.ClassName,': ',E.Message); Halt(1) end end;
end.
