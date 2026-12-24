// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit GalleryStandard;

{$IFDEF FPC}{$MODE DELPHIUNICODE}{$CODEPAGE UTF8}{$ENDIF}
{$B-}

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}
/// <summary>Return the real Rune scene children for one of the inputs, navigation or widgets pages, without enclosing array brackets. Unknown pages return an empty string.</summary>
function StandardPage(const Page: string): string;

implementation

uses
{$IFDEF FPC} SysUtils, {$ELSE} System.SysUtils, {$ENDIF}
  RuneControls;

{ All IDs are stable strings owned by the Pascal demo. Rune lays out and draws
  the controls, validates changes, and sends their events to the shared host. }
function Q(const S: string): string;
var
  I: Integer;
  C: Char;
begin
  Result := '"';
  for I := 1 to Length(S) do
  begin
    C := S[I];
    case C of
      '"', '\':
        Result := Result + '\' + C;
      #8:
        Result := Result + '\b';
      #9:
        Result := Result + '\t';
      #10:
        Result := Result + '\n';
      #12:
        Result := Result + '\f';
      #13:
        Result := Result + '\r';
    else
      if Ord(C) < 32 then
        Result := Result + '\u' + string(IntToHex(Ord(C), 4))
      else
        Result := Result + C;
    end;
  end;
  Result := Result + '"';
end;

function Node(const Id, Kind: string; X, Y, W, H: Integer; const Props: string): string;
begin
  Result := '{"name":' + Q(Id) + ',"kind":' + Q(Kind) + ',"x":' + string(IntToStr(X)) + ',"y":' + string(IntToStr(Y)) + ',"w":' + string(IntToStr(W)) + ',"h":' + string(IntToStr(H));
  if Props <> '' then
    Result := Result + ',' + Props;
  Result := Result + '}';
end;

function Group(const Id: string; const Spec: TRuneControlSpec; X, Y, W, H: Integer; const Children: string): string;
begin
  Result := Node(Id, 'widget', X, Y, W, H, '"widget":' + Spec.ToWidgetJson + ',"children":[' + Children + ']');
end;

function Card(const Id, Title, Description: string; X, Y, W, H: Integer; const Children: string): string;
begin
  Result := Group(Id, TRuneControlSpec.Card(Title, Description), X, Y, W, H, Children);
end;

function Text(const Id, Caption: string; X, Y, W, H: Integer; Size: Integer = 14): string;
begin
  Result := Node(Id, 'label', X, Y, W, H, '"text":' + Q(Caption) + ',"font_size":' + string(IntToStr(Size)));
end;

function Input(const Id, LabelText, Spec: string; X, Y, W, H: Integer; const More: string = ''): string;
var
  P: string;
begin
  P := '"input_label":' + Q(LabelText) + ',"input":' + Spec;
  if More <> '' then
    P := P + ',' + More;
  Result := Node(Id, 'input', X, Y, W, H, P);
end;

function InputsPage: string;
const
  Locations = '[{"key":"dock","label":"Harbor studio"},{"key":"garden","label":"Garden annex"},' + '{"key":"press","label":"Print room"},{"key":"loft","label":"North loft"}]';
  Modes = '[{"key":"draft","label":"Draft"},{"key":"proof","label":"Proof"},{"key":"final","label":"Final"}]';
var
  Project, Output, Color: string;
begin
  Project := Text('TitleCaption', 'Project title', 16, 72, 306, 22) + ',' + Node('ProjectTitle', 'edit', 16, 99, 306, 36, '"text":"Tidal atlas","input_label":"Project title"') + ',' +
    Text('NotesCaption', 'Production notes', 16, 157, 306, 22) + ',' + Node('ProductionNotes', 'edit', 16, 184, 306, 102, '"multiline":true,"input_label":"Production notes","text":' +
    Q('Keep the shoreline detail.' + #10 + 'Review the proof before printing.')) + ',' + Text('StudioCaption', 'Find a studio', 16, 307, 306, 22) + ',' +
    Input('StudioLocation', 'Studio location', '{"type":"combo","options":' + Locations + ',"selected":"dock"}', 16, 336, 306, 50, '"input_search":"Filter studios","input_empty":"No matching studio"')
    + ',' + TRuneControlSpec.Divider.ToNodeJson('ProjectRule', 16, 400, 306, 2) + ',' + Node('CropMarks', 'checkbox', 16, 419, 305, 32, '"text":"Include crop marks","value":1') + ',' +
    Node('EmbedNotes', 'checkbox', 16, 461, 305, 32, '"text":"Embed notes in export","value":0');
  Output := Text('ProfileCaption', 'Print profile', 16, 72, 312, 22) + ',' + Input('PrintProfile', 'Print profile', '{"type":"radio","options":' + Modes + ',"selected":"proof"}', 16, 100, 312, 37) +
    ',' + Text('QualityCaption', 'Image quality', 16, 157, 312, 22) + ',' + Input('ImageQuality', 'Image quality', '{"type":"slider","min":0,"max":100,"step":1,"value":72}', 16, 184, 312, 40) + ',' +
    Text('PrintRangeCaption', 'Tonal range', 16, 247, 312, 22) + ',' + Input('TonalRange', 'Tonal range', '{"type":"range","min":0,"max":100,"step":1,"low":18,"high":82}', 16, 274, 312, 38) + ',' +
    Text('CopiesCaption', 'Number of copies', 16, 329, 312, 22) + ',' + Input('CopyCount', 'Number of copies', '{"type":"number","integer":true,"min":1,"max":999,"step":1,"value":24}', 16, 355, 312,
    43) + ',' + TRuneControlSpec.Divider.ToNodeJson('OutputRule', 16, 408, 312, 2) + ',' + Input('LiveProof', 'Live proof preview', '{"type":"switch","checked":true}', 16, 433, 62, 38) + ',' +
    Text('LiveProofCaption', 'Live proof preview', 90, 432, 214, 38);
  Color := Text('InkCaption', 'Cover ink', 16, 72, 328, 22) + ',' + Input('CoverInk', 'Cover ink', '{"type":"color","value":"#368A92"}', 16, 100, 325, 180) + ',' +
    TRuneControlSpec.Divider.ToNodeJson('FinishRule', 16, 307, 325, 2) + ',' + Text('PrintDateCaption', 'Proof date', 16, 332, 325, 22) + ',' +
    Input('PrintDate', 'Proof date', '{"type":"date","value":"2026-06-18"}', 16, 360, 325, 54) + ',' + TRuneControlSpec.Badge('Private draft', rbtSubtle).ToNodeJson('DraftBadge', 16, 441, 125, 29);
  Result := Card('InputProject', 'Project brief', 'Write notes and choose a studio.', 16, 102, 338, 520, Project) + ',' + Card('InputOutput', 'Print settings', 'Set the profile and output values.',
    366, 102, 344, 520, Output) + ',' + Card('InputFinish', 'Color and date', 'Pick an ink and schedule a proof.', 722, 102, 362, 520, Color);
end;

function NavigationPage: string;
const
  Branches = '"data_nav":{"title":"Atlas collections","active":"coast","entries":[' + '{"key":"atlas","label":"Field atlas","expanded":true},' +
    '{"key":"coast","label":"Coastal prints","parent":"atlas","expanded":true},' + '{"key":"harbor","label":"Harbor studies","parent":"coast"},' +
    '{"key":"capes","label":"Cape sketches","parent":"coast"},' + '{"key":"inland","label":"Inland prints","parent":"atlas"},' + '{"key":"archive","label":"Archive","expanded":false},' +
    '{"key":"winter","label":"Winter edition","parent":"archive"}]}';
  Rows = '"data_nav":{"title":"Print inventory","active":"r1","columns":[' + '{"key":"name","label":"Print title","width":223,"editable":true},' +
    '{"key":"stock","label":"Paper stock","width":154,"editable":true},' + '{"key":"stage","label":"Stage","width":133,"editable":true},' + '{"key":"sheets","label":"Sheets","width":83}],"rows":[' +
    '{"key":"r1","cells":["Low tide","Cotton rag","In proof","24"]},' + '{"key":"r2","cells":["Harbor light","Matte white","Ready","12"]},' +
    '{"key":"r3","cells":["North head","Natural linen","Draft","16"]},' + '{"key":"r4","cells":["Outer reef","Cotton rag","In proof","24"]},' +
    '{"key":"r5","cells":["Soundings","Smooth ivory","Ready","18"]},' + '{"key":"r6","cells":["West inlet","Matte white","Draft","10"]}]}';
var
  Tree, Table, Split, Queue, Notes, Keys, Tabs: string;
begin
  Tree := Node('CollectionTree', 'tree', 0, 0, 280, 224, Branches);
  Table := Node('PrintInventory', 'table', 0, 0, 734, 224, Rows);
  Split := Node('InventorySplit', 'split', 16, 65, 1036, 225, '"data_nav":{"ratio":0.28,"title":"Resize collection tree"},"children":[' + Tree + ',' + Table + ']');
  Queue := Node('PrintQueue', 'list', 16, 63, 448, 92, '"item_height":30,"selected_index":1,"items":[' + '{"key":"press","text":"Press check","detail":"Today"},' +
    '{"key":"color","text":"Color match","detail":"In progress","selected":true},' + '{"key":"ship","text":"Ready for dispatch","detail":"Next"}]');
  Notes := Node('InventoryNotesPage', 'layout', 0, 34, 531, 94, '"children":[' + Text('InventoryNotesLine1', 'Proofs are grouped by paper stock.', 10, 5, 495, 25) + ',' + Text('InventoryNotesLine2',
    'Sort a column or adjust its width.', 10, 39, 495, 25) + ']');
  Keys := Node('InventoryKeysPage', 'layout', 0, 34, 531, 94, '"children":[' + Text('InventoryKeysLine1', 'F2 or double-click: edit a cell.', 10, 5, 495, 25) + ',' + Text('InventoryKeysLine2',
    'Enter: save. Escape: cancel.', 10, 39, 495, 25) + ']');
  Tabs := Node('InventoryTabs', 'tabs', 16, 63, 535, 130, '"data_nav":{"active":"notes","tab_header":{"height":32,"position":"top"},"entries":[' +
    '{"key":"notes","label":"Notes","page":"InventoryNotesPage"},' + '{"key":"keys","label":"Keyboard","page":"InventoryKeysPage"}]},"children":[' + Notes + ',' + Keys + ']');
  Result := Card('InventoryCard', 'Print inventory', 'Browse the tree, drag the divider, or edit a cell in the table.', 16, 102, 1068, 299, Split) + ',' +
    Card('QueueCard', 'Production queue', 'Select a task by mouse or keyboard.', 16, 414, 482, 209, Queue) + ',' + Card('TabCard', 'Desk notes', 'Switch between two native tab pages.', 511, 414, 573,
    209, Tabs);
end;

function WidgetsPage: string;
var
  Planning, Status, Panels, Sections, AnswerA, AnswerB: string;
begin
  Planning := Text('DeadlineLabel', 'Date range', 16, 66, 480, 20) + ',' + TRuneControlSpec.DateRange('Production window', TRuneCivil.Date(2026, 6, 15), TRuneCivil.Date(2026, 6, 23))
    .ToNodeJson('ProductionWindow', 16, 90, 481, 42) + ',' + Text('ClockLabel', 'Local time', 16, 145, 210, 20) + ',' + TRuneControlSpec.Time('Press time', TRuneCivil.Time(9, 30, 0))
    .ToNodeJson('PressTime', 16, 170, 205, 44) + ',' + Text('DeadlineTimestampLabel', 'Delivery date and time', 238, 145, 257, 20) + ',' +
    TRuneControlSpec.DateTime('Delivery time', TRuneCivil.DateTime(2026, 6, 23, 17, 45, 0)).ToNodeJson('DeliveryTime', 238, 170, 256, 44) + ',' +
    TRuneControlSpec.Segmented('Review level', [TRuneControlChoice.Make('rough', 'Rough'), TRuneControlChoice.Make('proof', 'Proof'), TRuneControlChoice.Make('final', 'Final')], 'proof')
    .ToNodeJson('ReviewLevel', 16, 227, 480, 40);
  Status := TRuneControlSpec.Badge('Approved', rbtSuccess).ToNodeJson('ApprovedBadge', 16, 67, 109, 29) + ',' + TRuneControlSpec.Badge('Needs proof', rbtWarning)
    .ToNodeJson('PendingBadge', 148, 67, 122, 29) + ',' + TRuneControlSpec.Badge('Edition 03', rbtAccent).ToNodeJson('EditionBadge', 297, 67, 138, 29) + ',' +
    TRuneControlSpec.Divider.ToNodeJson('StatusRule', 16, 112, 500, 2) + ',' + TRuneControlSpec.ProgressCircle('Run progress', 0.68).ToNodeJson('RunProgress', 16, 131, 79, 79) + ',' +
    Text('ProgressValue', '68% booked', 108, 136, 139, 28, 17) + ',' + TRuneControlSpec.Spinner('Checking proof', True).ToNodeJson('ProofSpinner', 114, 178, 28, 28) + ',' +
    Text('SpinnerTitle', 'Checking proof', 149, 175, 140, 34) + ',' + TRuneControlSpec.Skeleton(3, False, True).ToNodeJson('PageSkeleton', 309, 138, 183, 65) + ',' +
    TRuneControlSpec.Loader('Indexing', True).ToNodeJson('IndexLoader', 16, 224, 106, 31) + ',' + Node('RunBar', 'progress', 146, 232, 352, 16, '"value":0.68');
  AnswerA := Node('PageTiming', 'layout', 0, 0, 472, 48, '"children":[' + Text('TimingText', 'Color proof: Thursday at 09:30.', 12, 4, 439, 32) + ']');
  AnswerB := Node('PageStock', 'layout', 0, 0, 472, 48, '"children":[' + Text('StockText', 'Cotton rag, 300 gsm. Uncoated finish.', 12, 4, 439, 32) + ']');
  Sections := Group('ProofSections', TRuneControlSpec.Accordion('Production notes', False, [TRuneControlSection.Make('schedule', 'Schedule', 'PageTiming', True),
    TRuneControlSection.Make('paper', 'Paper stock', 'PageStock')]), 16, 64, 482, 132, AnswerA + ',' + AnswerB);
  Panels := TRuneControlSpec.HoverCard('Inspect ink', 'Ocean ink', 'A blue-green spot color for coastal prints.').ToNodeJson('InspectInk', 16, 68, 143, 42) + ',' +
    TRuneControlSpec.Drawer('Stock drawer', 'Paper stock', 'Cotton rag / 300 gsm / matte finish.', rdeRight).ToNodeJson('StockDrawer', 173, 68, 144, 42) + ',' +
    TRuneControlSpec.Sheet('Press sheet', 'Production sheet', 'Edition 03: twenty-four prints are queued.').ToNodeJson('PressSheet', 331, 68, 160, 42) + ',' +
    TRuneControlSpec.Divider.ToNodeJson('PanelRule', 16, 129, 496, 2) + ',' + TRuneControlSpec.Link('Open press notes', 'app:press-notes').ToNodeJson('PressNotesLink', 16, 151, 256, 38);
  Result := Card('PlanningCard', 'Production calendar', 'Use the native civil-date and time editors.', 16, 102, 514, 281, Planning) + ',' +
    Card('ProgressCard', 'Run status', 'Semantic badges and real progress indicators.', 542, 102, 542, 281, Status) + ',' + Card('AccordionCard', 'Job details', 'Expand an item to inspect the proof.',
    16, 396, 514, 227, Sections) + ',' + Card('InspectorCard', 'Inspect the edition', 'Open a contextual surface without leaving the page.', 542, 396, 542, 227, Panels);
end;

function StandardPage(const Page: string): string;
begin
  if Page = 'inputs' then
    Result := InputsPage
  else if Page = 'navigation' then
    Result := NavigationPage
  else if Page = 'widgets' then
    Result := WidgetsPage
  else
    Result := '';
end;

end.
