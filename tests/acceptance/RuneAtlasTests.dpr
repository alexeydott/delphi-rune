// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
program RuneAtlasTests;
{$APPTYPE CONSOLE}
{$IFDEF RUNE_PROJECT_MANIFEST}
{$R *.res}
{$ENDIF}

uses
  System.SysUtils, System.Classes, System.IOUtils, System.JSON,
  RuneAtlasDocument in '..\..\examples\pascal\RuneGuiDemo\RuneAtlasDocument.pas',
  RuneBridge in '..\..\delphi\RuneBridge.pas',
  RuneErrors in '..\..\delphi\RuneErrors.pas';

procedure Check(OK: Boolean; const Why: string);
begin
  if not OK then
    raise Exception.Create(Why);
end;

procedure Run;
var
  Source, Dest, Dir, Bad, Old: string;
  A, B: TAtlasDocument;
  C: TAtlasCard;
  Bytes: TBytes;
  I: Integer;
begin
  if ParamCount <> 2 then
    raise Exception.Create('Expected sample file and private scratch location');
  Source := ParamStr(1);
  Dir := TPath.Combine(ParamStr(2), TGUID.NewGuid.ToString);
  ForceDirectories(Dir);
  Dest := TPath.Combine(Dir, 'atlas-' + #$4E2D + '.atlas.json');
  Bad := TPath.Combine(Dir, 'invalid.atlas.json');
  A := TAtlasDocument.Load(Source);
  try
    Check((A.Count = 3) and (A[0].Key = 'alpine') and A[0].Ready, 'sample metadata');
    ValidateAtlasPng(A[1].Png);
    C := A[1];
    C.Title := #$0416 + #$D83C + #$DF04;
    C.Caption := '';
    C.Ready := True;
    A.Update(1, C);
    I := A.Add('Blank');
    Check((I = 3) and (Length(A[I].Png) = 0), 'no-picture card');
    A.SaveAs(Dest);
    B := TAtlasDocument.Load(Dest);
    try
      Check(B.Count = 4, 'round-trip count');
      Check((B[1].Title = C.Title) and (B[1].Key = C.Key) and (B[1].Caption = '') and B[1].Ready, 'Unicode metadata');
      Check((Length(B[1].Png) = Length(C.Png)) and CompareMem(@B[1].Png[0], @C.Png[0], Length(C.Png)), 'embedded PNG unchanged');
      Check(Length(B[3].Png) = 0, 'empty image preserved');
    finally
      B.Free
    end;
    Old := TFile.ReadAllText(Dest, TEncoding.UTF8);
    C.Title := '';
    try
      A.Update(1, C);
      raise Exception.Create('Accepted missing title')
    except
      on E: EAtlasDocument do;
    end;
    Check(A[1].Title <> '', 'failed edit transactional');
    TFile.WriteAllText(Bad, '{"format":"rune-field-atlas","version":1,"cards":[]}', TEncoding.UTF8);
    try
      B := TAtlasDocument.Load(Bad);
      B.Free;
      raise Exception.Create('Accepted no cards')
    except
      on E: EAtlasDocument do;
    end;
    B := TAtlasDocument.Create;
    try
      try
        B.SaveAs(Dest);
        raise Exception.Create('An empty in-memory atlas replaced a valid file');
      except
        on E: EAtlasDocument do;
      end;
    finally
      B.Free
    end;
    Bytes := TBytes.Create($89, $50, $4E, $47);
    try
      ValidateAtlasPng(Bytes);
      raise Exception.Create('Accepted bad PNG')
    except
      on E: EAtlasDocument do;
    end;
    Check(TFile.ReadAllText(Dest, TEncoding.UTF8) = Old, 'rejection changed saved file');
    C := A[0];
    C.Ready := False;
    A.Update(0, C);
    A.SaveAs(Dest);
    B := TAtlasDocument.Load(Dest);
    try
      Check(not B[0].Ready, 'atomic replace existing document');
    finally
      B.Free
    end;
    Writeln('PASS atlas: sample, Unicode, static image, stable keys, empty image, validation and atomic reopen.');
  finally
    A.Free
  end;
end;

begin
  try
    Run;
  except
    on E: Exception do
    begin
      Writeln(E.ClassName, ': ', E.Message);
      ExitCode := 1
    end
  end

end.
