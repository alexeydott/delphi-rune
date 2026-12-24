// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneAtlasView;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses System.Classes, FMX.Types, FMX.Controls, FMX.Forms, FMX.Layouts, FMX.StdCtrls, FMX.Edit, FMX.ListBox, FMX.Objects, FMX.Controls.Presentation, FMX.TabControl;

type
  /// <summary>Designer-authored hidden blueprint for the native Rune Field Atlas window.</summary>
  TAtlasForm = class(TForm)
    AtlasRibbon: TLayout;
    AddressBar: TRectangle;
    ProofInspector: TLayout;
    PageHost: TLayout;
    FeaturesPage: TLayout;
    FeatureTabs: TTabControl;
    TabInputs: TTabItem;
    TabData: TTabItem;
    TabOverlays: TTabItem;
    TabEvents: TTabItem;
    TabFieldLab: TTabItem;
    TabObservatory: TTabItem;
    AtlasPage: TLayout;
    FileHint: TLabel;
    edtPath: TEdit;
    lblStatus: TLabel;
    Foot: TRectangle;
    LibraryLabel: TLabel;
    lblCount: TLabel;
    lstCards: TListBox;
    LibraryPanel: TRectangle;
    InspectorLabel: TLabel;
    TitleLabel: TLabel;
    edtTitle: TEdit;
    CaptionLabel: TLabel;
    edtCaption: TEdit;
    chkReady: TCheckBox;
    ProgressLabel: TLabel;
    progressReady: TProgressBar;
    lblProgress: TLabel;
    MiniLabel: TLabel;
    imgMini: TImage;
    InspectEnd: TLabel;
    Inspector: TVertScrollBox;
    ProofLabel: TLabel;
    imgCard: TImage;
    lblCard: TLabel;
    lblCaption: TLabel;
    PanLegend: TLabel;
    ProofRule: TRectangle;
    ProofFooter: TLabel;
    Sheet: TRectangle;
    CanvasView: TScrollBox;
    Workspace: TLayout;
    LayoutPage: TRectangle;
    LayoutIntro: TRectangle;
    LayoutTitle: TLabel;
    LayoutHint: TLabel;
    DockFooter: TRectangle;
    DockFooterLabel: TLabel;
    DockWest: TRectangle;
    DockWestLabel: TLabel;
    DockWestHint: TLabel;
    DockEast: TRectangle;
    DockEastLabel: TLabel;
    DockEastHint: TLabel;
    DockMain: TRectangle;
    DockMainLabel: TLabel;
    LayoutStretch: TLayout;
    LayoutStretchBase: TRectangle;
    LayoutStretchAlt: TRectangle;
    LayoutStretchLabel: TLabel;
    LayoutWell: TRectangle;
    LayoutWellLabel: TLabel;
    LayoutCenterMark: TRectangle;
    LayoutCenterLabel: TLabel;
    LayoutActionHint: TLabel;
  end;

implementation

{$R *.fmx}

end.
