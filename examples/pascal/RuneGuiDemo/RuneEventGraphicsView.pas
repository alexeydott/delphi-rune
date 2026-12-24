// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneEventGraphicsView;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses System.Classes, FMX.Types, FMX.Controls, FMX.Forms, FMX.Layouts, FMX.StdCtrls, FMX.Objects;

type
  /// <summary>Designer-authored page for native drops, shortcuts, graphics and motion.</summary>
  TEventGraphicsView = class(TFrame)
    egScroll: TVertScrollBox;
    egTitle, egDropGuide, egDropResult, egActionResult, egCanvasCaption, egSvgCaption, egHint: TLabel;
    egDrop, egTrack, egMotion: TRectangle;
    egMove, egDraw, egPlay, egPause, egResume, egSeek, egStop, egPose: TButton;
    egCanvas, egSvg: TPaintBox;
  public
    /// <summary>Load the FMX layout and declare its events and vector assets before the snapshot.</summary>
    constructor Create(AOwner: TComponent); override;
  end;

  /// <summary>Return one of two vector scenes; coordinates are in the scene's view box.</summary>
function EventCanvasScene(Alternate: Boolean): string;

implementation

uses System.JSON, RuneEventGraphics;

{$R *.fmx}

function EventCanvasScene(Alternate: Boolean): string;
begin
  if Alternate then
    Result := '{"size":[200,100],"paths":[{"points":[[2,98],[2,80],[54,25],[91,64],[130,20],[198,82],[198,98]],"fill":"#FDAB66"},{"points":[[4,76],[54,21],[91,60],[130,16],[196,78]],"stroke":"#FFF1C7","width":3}]}'
  else
    Result := '{"size":[200,100],"paths":[{"points":[[2,98],[2,64],[43,19],[91,64],[143,33],[198,77],[198,98]],"fill":"#46BCB2"},{"points":[[4,59],[43,15],[91,60],[143,29],[196,72]],"stroke":"#AFECEB","width":3}]}';
end;

constructor TEventGraphicsView.Create(AOwner: TComponent);
const
  Compass = '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100" viewBox="0 0 100 100">' + '<circle cx="50" cy="50" r="44" fill="#243f5c" stroke="#67d5ce" stroke-width="4"/>' +
    '<path d="M66 19 L56 56 L34 81 L43 43 Z" fill="#ffb965"/>' + '<path d="M66 19 L50 50 L34 81 L44 43 Z" fill="#ffffff"/><circle cx="50" cy="50" r="4" fill="#173249"/></svg>';
var
  O: TJSONObject;
begin
  inherited Create(AOwner);
  egScroll.TagString := 'rune-fmx/scroll-width';
  ConfigureRuneEventGraphics(egDrop, '{"file_drop":true}');
  ConfigureRuneEventGraphics(egMove, '{"shortcuts":["ctrl+shift+j","F7"]}');
  ConfigureRuneEventGraphics(egMotion, '{"motion":[352,0]}');
  ConfigureRuneEventGraphics(egCanvas, '{"canvas":' + EventCanvasScene(False) + '}');
  O := TJSONObject.Create;
  try
    O.AddPair('svg', Compass);
    ConfigureRuneEventGraphics(egSvg, O.ToJSON)
  finally
    O.Free
  end;
end;

end.
