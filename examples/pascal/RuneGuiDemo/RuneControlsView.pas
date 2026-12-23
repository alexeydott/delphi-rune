// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
unit RuneControlsView;

interface
{$IFDEF USER_DEFINES_INC}{$I user_defines.inc}{$ENDIF}

uses
  System.Classes, FMX.Types, FMX.Controls, FMX.Forms, FMX.Layouts, FMX.ListBox,
  FMX.Edit, FMX.Objects, FMX.StdCtrls, FMX.Controls.Presentation;

type
  /// <summary>Designer-authored blueprint for the standalone controls gallery.</summary>
  /// <remarks>Delphi streams this frame into the hidden FMX form; the Rune window renders it.</remarks>
  TControlsView = class(TFrame)
    GalleryPageScroll: TVertScrollBox;
    GallerySurface: TRectangle;
    GalleryHeading: TLabel;
    GalleryIntro: TLabel;
    GalleryInputCard: TRectangle;
    GalleryInputHeading: TLabel;
    edtGalleryText: TEdit;
    btnGalleryCaption: TButton;
    btnGalleryDisabled: TButton;
    chkGalleryReady: TCheckBox;
    prgGalleryReady: TProgressBar;
    lblGalleryProgress: TLabel;
    lstGallerySamples: TListBox;
    GalleryAlpine: TListBoxItem;
    GalleryDunes: TListBoxItem;
    GalleryTides: TListBoxItem;
    GalleryLocked: TListBoxItem;
    imgGallerySample: TImage;
    lblGalleryCaption: TLabel;
    GalleryScrollCard: TRectangle;
    GalleryScrollHeading: TLabel;
    GalleryScrollHelp: TLabel;
    GalleryXLabel: TLabel;
    GalleryX: THorzScrollBox;
    GalleryXContent: TLayout;
    GalleryStrip0: TRectangle;
    GalleryStripLabel0: TLabel;
    GalleryStrip1: TRectangle;
    GalleryStripLabel1: TLabel;
    GalleryStrip2: TRectangle;
    GalleryStripLabel2: TLabel;
    GalleryStrip3: TRectangle;
    GalleryStripLabel3: TLabel;
    GalleryStrip4: TRectangle;
    GalleryStripLabel4: TLabel;
    GalleryStrip5: TRectangle;
    GalleryStripLabel5: TLabel;
    GalleryStrip6: TRectangle;
    GalleryStripLabel6: TLabel;
    GalleryStrip7: TRectangle;
    GalleryStripLabel7: TLabel;
    GalleryYLabel: TLabel;
    GalleryXYLabel: TLabel;
    GalleryY: TVertScrollBox;
    GalleryYContent: TLayout;
    GalleryYCell0: TRectangle;
    GalleryYText0: TLabel;
    GalleryYCell1: TRectangle;
    GalleryYText1: TLabel;
    GalleryYCell2: TRectangle;
    GalleryYText2: TLabel;
    GalleryYCell3: TRectangle;
    GalleryYText3: TLabel;
    GalleryYCell4: TRectangle;
    GalleryYText4: TLabel;
    GalleryYCell5: TRectangle;
    GalleryYText5: TLabel;
    GalleryYCell6: TRectangle;
    GalleryYText6: TLabel;
    GalleryXY: TScrollBox;
    GalleryXYContent: TLayout;
    GallerySquare0: TRectangle;
    GallerySquareText0: TLabel;
    GallerySquare1: TRectangle;
    GallerySquareText1: TLabel;
    GallerySquare2: TRectangle;
    GallerySquareText2: TLabel;
    GallerySquare3: TRectangle;
    GallerySquareText3: TLabel;
    GallerySquare4: TRectangle;
    GallerySquareText4: TLabel;
    GallerySquare5: TRectangle;
    GallerySquareText5: TLabel;
    GallerySquare6: TRectangle;
    GallerySquareText6: TLabel;
    GallerySquare7: TRectangle;
    GallerySquareText7: TLabel;
    GallerySquare8: TRectangle;
    GallerySquareText8: TLabel;
    GallerySquare9: TRectangle;
    GallerySquareText9: TLabel;
    GallerySquare10: TRectangle;
    GallerySquareText10: TLabel;
    GallerySquare11: TRectangle;
    GallerySquareText11: TLabel;
    GallerySquare12: TRectangle;
    GallerySquareText12: TLabel;
    GallerySquare13: TRectangle;
    GallerySquareText13: TLabel;
    GallerySquare14: TRectangle;
    GallerySquareText14: TLabel;
    GallerySquare15: TRectangle;
    GallerySquareText15: TLabel;
    GallerySquare16: TRectangle;
    GallerySquareText16: TLabel;
    GallerySquare17: TRectangle;
    GallerySquareText17: TLabel;
    GallerySquare18: TRectangle;
    GallerySquareText18: TLabel;
    GallerySquare19: TRectangle;
    GallerySquareText19: TLabel;
    DragCard: TRectangle;
    lblDragHeading: TLabel;
    lblDragGuide: TLabel;
    btnDragSample: TButton;
    DragDropA: TRectangle;
    DragDropB: TRectangle;
    lblDropA: TLabel;
    lblDropB: TLabel;
    markHoverA: TRectangle;
    markHoverB: TRectangle;
    markPlacedA: TRectangle;
    markPlacedB: TRectangle;
    btnDragToA: TButton;
    btnDragToB: TButton;
    btnDragReset: TButton;
    lblDragPoint: TLabel;
    lblDragMouse: TLabel;
    lblDragEvent: TLabel;
    lblGalleryStatus: TLabel;
  public
    /// <summary>Load the Designer frame and opt its drag controls into native Rune input.</summary>
    constructor Create(AOwner: TComponent); override;
  end;

implementation

{$R *.fmx}

constructor TControlsView.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  GalleryPageScroll.TagString := 'rune-fmx/scroll-width';
  DragCard.TagString := 'rune-fmx/pointer';
  btnDragSample.TagString := 'rune-fmx/drag/field-atlas-gallery';
  DragDropA.TagString := 'rune-fmx/drop/field-atlas-gallery';
  DragDropB.TagString := 'rune-fmx/drop/field-atlas-gallery';
end;

end.
