// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneQATrace;
{$IFNDEF AUTOPILOT}{$MESSAGE FATAL 'Test-only dispatcher observer'}{$ENDIF}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses System.JSON;
procedure QAObserved(const Control, Kind, Payload, Route: string);
function QAEventsAfter(Since: Int64): TJSONObject;

implementation

uses System.SysUtils, Winapi.Windows;

const
  Slots = 192;

type
  TObservation = record
    Seq: Int64;
    Control, Kind, Payload, Route: string;
    Truncated: Boolean end;

  var
    E: array [0 .. Slots - 1] of TObservation;
    Last: Int64;
    procedure QAObserved(const Control, Kind, Payload, Route: string);

  var
    I: Integer;
  begin
    Inc(Last);
    I := (Last - 1) mod Slots;
    E[I].Seq := Last;
    E[I].Control := Control;
    E[I].Kind := Kind;
    E[I].Route := Route;
    E[I].Truncated := Length(Payload) > 8192;
    E[I].Payload := Copy(Payload, 1, 8192);
  end;
  function QAEventsAfter(Since: Int64): TJSONObject;

  var
    K, Start: Int64;
    I: Integer;
    Arr: TJSONArray;
    O: TJSONObject;
  begin
    if (Since < 0) or (Since > Last) then
      raise EArgumentOutOfRangeException.Create('Invalid fixture trace cursor');
    Start := Since + 1;
    if Start <= Last - Slots then
      Start := Last - Slots + 1;
    Result := TJSONObject.Create;
    Result.AddPair('pid', Int64(GetCurrentProcessId));
    Result.AddPair('last', Last);
    Result.AddPair('gap', TJSONBool.Create(Start <> Since + 1));
    Arr := TJSONArray.Create;
    Result.AddPair('events', Arr);
    for K := Start to Last do
    begin
      I := (K - 1) mod Slots;
      if E[I].Seq <> K then
        raise EInvalidOpException.Create('Corrupt fixture ring');
      O := TJSONObject.Create;
      Arr.AddElement(O);
      O.AddPair('seq', K);
      O.AddPair('control', E[I].Control);
      O.AddPair('kind', E[I].Kind);
      O.AddPair('payload', E[I].Payload);
      O.AddPair('route', E[I].Route);
      O.AddPair('truncated', TJSONBool.Create(E[I].Truncated));
    end;
  end;

end.