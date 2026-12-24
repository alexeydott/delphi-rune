// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneMfcParserContract;
{$IFDEF FPC}{$mode delphiunicode}{$H+}{$ENDIF}
{$IFNDEF FPC}{$APPTYPE CONSOLE}{$ENDIF}

uses {$IFDEF FPC} SysUtils, Classes, {$ELSE} System.SysUtils, System.Classes, Winapi.ActiveX, {$ENDIF}
  RuneMfcXml, RuneMfcDigest;

function Load(const Path: string): TBytes;
var
  S: TFileStream;
begin
  Result := nil;
  S := TFileStream.Create({$IFDEF FPC}UTF8Encode(Path){$ELSE}Path{$ENDIF}, fmOpenRead or fmShareDenyNone);
  try
    SetLength(Result, S.Size);
    if S.Size > 0 then
      S.ReadBuffer(Result[0], S.Size)
  finally
    S.Free
  end
end;

procedure Add(S: TMemoryStream; const V: UnicodeString);
var
  A: UTF8String;
begin
  A := UTF8Encode(V);
  if Length(A) > 0 then
    S.WriteBuffer(A[1], Length(A))
end;

procedure Visit(Node: TMfcNode; S: TMemoryStream; var Count: Integer; Signature: Boolean);
var
  I: Integer;
begin
  Inc(Count);
  if Signature then
  begin
    Add(S, Node.Name + #1 + Node.Text + #2 + Node.Location + #3)
  end;
  for I := 0 to Node.Count - 1 do
    Visit(Node.Children[I], S, Count, Signature);
end;

var
  N: TMfcNode;
  D: TBytes;
  S: TMemoryStream;
  Count: Integer;
  Q: TMfcNode;
  Signature: Boolean;

begin
  try
    if ParamCount = 0 then
    begin
      Writeln(MfcSHA256(nil));
      Halt(0)
    end;
    D := Load(ParamStr(1));
{$IFNDEF FPC}
    if ParamStr(2) = '--sta' then
    begin
      if OleInitialize(nil) < 0 then
        raise Exception.Create('Cannot enter caller STA');
      try
        N := ParseMfcBytes(D)
      finally
        OleUninitialize
      end;
    end
    else
{$ENDIF}
      N := ParseMfcBytes(D);
    try
      S := TMemoryStream.Create;
      try
        Count := 0;
        Signature := ParamStr(2) <> '--only-count';
        Visit(N, S, Count, Signature);
        Writeln('source=', MfcSHA256(D));
        Writeln('count=', Count);
        if Signature then
        begin
          S.Position := 0;
          SetLength(D, S.Size);
          if S.Size > 0 then
            S.ReadBuffer(D[0], S.Size);
          Writeln('tree=', MfcSHA256(D));
        end;
        if ParamStr(2) = '--paths' then
        begin
          Q := N.Find('RIBBON_BAR/CAT');
          if (Q = nil) or (Q.Ordinal <> 1) or (Q.Parent <> N.Find('RIBBON_BAR')) or (Q.Text <> 'ab&') or (Q.Value('NAME') <> UnicodeString('home')) or (N.Find('RIBBON_BAR/CAT/') <> nil) or
            (N.Find('/RIBBON_BAR') <> nil) or (N.Value('RIBBON_BAR/G/TARGET', 'missing') <> 'found') or (N.Find('ribbon_bar') <> nil) or (Q.Find('NO') <> nil) or (Q.Value('MISSING', 'fb') <> 'fb') or
            (Q.Children[1].Ordinal <> 2) or (Q.Children[1].Location <> 'AFX_RIBBON/RIBBON_BAR[1]/CAT[1]/NAME[2]') then
            raise Exception.Create('node API mismatch');
          Writeln('api=ok');
        end;
      finally
        S.Free
      end;
    finally
      N.Free
    end;
  except
    on E: Exception do
    begin
      Writeln(ErrOutput, 'ERROR: ', E.ClassName, ': ', E.Message);
      Halt(3)
    end
  end;

end.
