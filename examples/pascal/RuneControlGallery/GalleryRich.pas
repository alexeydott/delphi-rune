// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit GalleryRich;

{$IFDEF FPC}{$mode delphiunicode}{$codepage utf8}{$ENDIF}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

/// <summary>Return the child nodes for the Editors or Data gallery page, without an enclosing array. An unknown page returns an empty string.</summary>
function RichPage(const Page: string): string;

/// <summary>Build an empty native video page. The owner supplies the validated local clip and publishes its status.</summary>
function MediaPage: string;

implementation

uses RuneRichControls;

const
  // A real, editable Rust buffer. The sample is never compiled or executed.
  SampleCode =
    '// A clear day at North Station' + #10 +
    'fn classify(lux: u32) -> &' + #39 + 'static str {' + #10 +
    '    match lux {' + #10 +
    '        0..=24 => "low",' + #10 +
    '        25..=69 => "steady",' + #10 +
    '        _ => "bright",' + #10 +
    '    }' + #10 +
    '}' + #10#10 +
    'fn main() {' + #10 +
    '    println!("{}", classify(76));' + #10 +
    '}';

  // All content is local. Following the link notifies the Pascal owner;
  // the renderer is not asked to open a browser or access the network.
  FieldGuide =
    '# Station field guide' + #10#10 +
    'Use **illuminance** to describe the light at a sensor. We record it in `lux`.' + #10#10 +
    '| Class | Reading |' + #10 +
    '| --- | --- |' + #10 +
    '| Low | 0 to 24 lux |' + #10 +
    '| Steady | 25 to 69 lux |' + #10 +
    '| Bright | 70 lux or more |' + #10#10 +
    '## Taking a reading' + #10#10 +
    '- Keep the sensor level.' + #10 +
    '- Note any passing cloud.' + #10#10 +
    '[View station data](app:gallery/data)' + #10#10 +
    '```rust' + #10 +
    'let class = classify(76);' + #10 +
    '```';

function EditorsPage: string;
var Code, Document: TRuneRichSpec;
begin
  Code := TRuneRichSpec.CodeEditor('Editable sampling rule', SampleCode, 'rust');
  Code.Wrap := True;
  Document := TRuneRichSpec.Markdown('Station field guide', FieldGuide);
  Result :=
    '{"name":"GalleryCodeCaption","kind":"label","text":"Sampling rule / Rust","font_size":20,"x":20,"y":100,"w":510,"h":35},' +
    Code.ToNodeJson('GalleryCode', 20, 142, 520, 282) + ',' +
    '{"name":"GalleryNotesCaption","kind":"label","text":"Field notebook","font_size":20,"x":20,"y":435,"w":520,"h":33},' +
    '{"name":"GalleryNotes","kind":"edit","multiline":true,"input_label":"Field notebook","x":20,"y":475,"w":520,"h":145,' +
      '"text":"08:00  A thin band of cloud moved east.\n12:00  The sensor recorded 76 lux.\n\nAdd an observation here."},' +
    '{"name":"GalleryDocCaption","kind":"label","text":"Reference / Markdown","font_size":20,"x":562,"y":100,"w":516,"h":35},' +
    Document.ToNodeJson('GalleryMarkdown', 562, 142, 516, 478);
end;

function DataPage: string;
var Readings, Counts, Pipeline: TRuneRichSpec;
begin
  Readings := TRuneRichSpec.Chart('Station illuminance in lux', rchartLine, [
    TRuneChartCategory.Make('dawn', 'Dawn'),
    TRuneChartCategory.Make('morning', '08:00'),
    TRuneChartCategory.Make('noon', 'Noon'),
    TRuneChartCategory.Make('afternoon', '15:00'),
    TRuneChartCategory.Make('dusk', 'Dusk'),
    TRuneChartCategory.Make('night', 'Night')], [
    TRuneChartSeries.Make('measured', 'Measured', [12, 39, 76, 61, 28, 8]),
    TRuneChartSeries.Make('reference', 'Reference', [15, 49, 64, 51, 31, 11])]);
  Counts := TRuneRichSpec.Chart('Accepted samples by instrument', rchartBar, [
    TRuneChartCategory.Make('north', 'North'),
    TRuneChartCategory.Make('east', 'East'),
    TRuneChartCategory.Make('south', 'South'),
    TRuneChartCategory.Make('west', 'West')], [
    TRuneChartSeries.Make('accepted', 'Accepted samples', [18, 26, 32, 21])]);
  Pipeline := TRuneRichSpec.NodeGraph('Station data flow', [
    TRuneGraphNode.Make('sensor', 'Light sensor', -335, -42, [],
      [TRuneGraphPort.Make('lux', 'Lux', 'number')]),
    TRuneGraphNode.Make('average', 'Rolling mean', -78, -13,
      [TRuneGraphPort.Make('in', 'Reading', 'number')],
      [TRuneGraphPort.Make('out', 'Mean', 'number')]),
    TRuneGraphNode.Make('ledger', 'Field ledger', 181, -46,
      [TRuneGraphPort.Make('mean', 'Mean', 'number'),
       TRuneGraphPort.Make('raw', 'Raw', 'number')], [])], [
    TRuneGraphEdge.Make('to-average', 'sensor', 'lux', 'average', 'in'),
    TRuneGraphEdge.Make('to-ledger', 'average', 'out', 'ledger', 'mean')]);
  Result :=
    '{"name":"GalleryReadingsCaption","kind":"label","text":"Daylight profile / lux","font_size":20,"x":20,"y":100,"w":610,"h":35},' +
    Readings.ToNodeJson('GalleryReadings', 20, 140, 634, 216) + ',' +
    '{"name":"GalleryCountsCaption","kind":"label","text":"Accepted samples / station","font_size":20,"x":678,"y":100,"w":400,"h":35},' +
    Counts.ToNodeJson('GalleryCounts', 678, 140, 400, 216) + ',' +
    '{"name":"GalleryPipelineCaption","kind":"label","text":"Sensor pipeline","font_size":20,"x":20,"y":369,"w":270,"h":32},' +
    '{"name":"GalleryGraphHint","kind":"label","text":"Drag a node to move it. Connect Lux to Raw to add a second route.","font_size":14,"x":312,"y":369,"w":764,"h":32},' +
    Pipeline.ToNodeJson('GalleryPipeline', 20, 409, 1058, 211);
end;

function MediaPage: string;
var
  Video, Reference: TRuneRichSpec;
begin
  Video := TRuneRichSpec.Media('Beacon transit');
  Reference := TRuneRichSpec.Markdown('Playback notes',
    '## Playback notes' + #10#10 +
    'Follow the bright transit across the station grid. The sample has **no audio track**.' + #10#10 +
    '1. Select **Play** to open the local recording.' + #10 +
    '2. Select **Pause** to inspect a decoded frame.' + #10 +
    '3. Use the **seek slider** once the duration is known.' + #10#10 +
    '### Rendering' + #10#10 +
    'Video needs an available GPU surface. On CPU the player reports the limitation; the other controls still work.');
  Result :=
    '{"name":"GalleryMediaHeading","kind":"label","text":"Beacon transit / local video","font_size":20,"x":20,"y":100,"w":670,"h":35},' +
    Video.ToNodeJson('GalleryMedia', 20, 143, 650, 422) + ',' +
    '{"name":"GalleryMediaSource","kind":"label","font_size":14,"x":20,"y":576,"w":650,"h":36,"text":"' +
      'No video source is loaded."},' +
    Reference.ToNodeJson('GalleryPlaybackNotes', 704, 143, 374, 467);
end;

function RichPage(const Page: string): string;
begin
  if Page = 'editors' then Result := EditorsPage
  else if Page = 'data' then Result := DataPage
  else Result := '';
end;

end.
