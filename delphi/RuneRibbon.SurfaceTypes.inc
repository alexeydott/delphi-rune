// Copyright (c) 2026 <alexeydott (alexeydott@https://github.com)>
// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
  /// <summary>A color is RGB, without alpha or platform-specific BGR ordering. Its wire form is #RRGGBB.</summary>
  TRuneRibbonColor = record
  private
    FRgb: Cardinal;
  public
    /// <summary>Build a color from its individual 8-bit components.</summary>
    class function RGB(R,G,B: Byte): TRuneRibbonColor; static;
    /// <summary>Parse exactly six hexadecimal RGB digits preceded by #; invalid input raises ERuneRibbonError.</summary>
    class function FromHex(const Hex: string): TRuneRibbonColor; static;
    /// <summary>Return the invariant uppercase #RRGGBB spelling.</summary>
    function Hex: string;
    /// <summary>Packed 24-bit RGB. Black is a real color, not an empty selection.</summary>
    property Value: Cardinal read FRgb;
  end;
  /// <summary>A nullable RGB value: HasValue distinguishes no color from black.</summary>
  TRuneRibbonOptionalColor = record
    HasValue: Boolean;
    Color: TRuneRibbonColor;
    /// <summary>Wrap a present color, including black.</summary>
    class function Some(const AColor: TRuneRibbonColor): TRuneRibbonOptionalColor; static;
    /// <summary>An absent color, serialized as null only when its patch field is selected.</summary>
    class function None: TRuneRibbonOptionalColor; static;
  end;
  /// <summary>Recognized collection and structural controls. A structural surface need not itself be a command.</summary>
  TRuneRibbonSurfaceKind = (rskNone, rskColorPalette, rskGallery, rskUndoList, rskContextGroup, rskBackstage, rskPage);
  /// <summary>Where an occurrence originated. The unmodified SourceName is retained for forward compatibility.</summary>
  TRuneRibbonEventSource = (rsoUnspecified, rsoControl, rsoQuickAccess, rsoBackstage, rsoOther, rsoUtilities);
  /// <summary>Discriminates supported command-surface actions without comparing wire strings.</summary>
  TRuneRibbonSurfaceAction = (rsaNone,rsaOtherColor,rsaPin,rsaMove,rsaPosition,rsaOpen,rsaPage,rsaUnknown,rsaNoColor,rsaApplyCurrent);
  /// <summary>Which axes its owner allows a collection popup to resize on.</summary>
  TRuneRibbonMenuResize = (rmrNone, rmrVertical, rmrBoth);
  /// <summary>An authored collection grouping. ID is stable and independent of its translated label.</summary>
  TRuneRibbonCollectionGroup = record
    Id, LabelText: string;
    /// <summary>Create one group without deriving identity from the label.</summary>
    class function Make(const AnId, ALabel: string): TRuneRibbonCollectionGroup; static;
  end;
  /// <summary>Ordered owned collection groups.</summary>
  TRuneRibbonCollectionGroups = array of TRuneRibbonCollectionGroup;
  /// <summary>One stable row of a palette, gallery, undo history or recent list. ResourceRef is inert metadata, not a path or fetch instruction.</summary>
  TRuneRibbonCollectionEntry = record
    Id, LabelText, Tag, GroupId, ResourceRef, ImageMso: string;
    Visible, Enabled: Boolean;
    Color: TRuneRibbonOptionalColor;
    Icon: TRuneRibbonIcon;
    /// <summary>Create a visible, enabled entry with no group, color or asset.</summary>
    class function Make(const AnId, ALabel: string): TRuneRibbonCollectionEntry; static;
  end;
  /// <summary>Ordered owned collection entries. Undo history is newest first.</summary>
  TRuneRibbonCollectionEntries = array of TRuneRibbonCollectionEntry;
  /// <summary>Committed collection and its optional presentation. A preview never overwrites these fields.</summary>
  TRuneRibbonCollection = record
    Groups: TRuneRibbonCollectionGroups;
    Entries: TRuneRibbonCollectionEntries;
    SelectedId: string;
    Color, AutomaticColor: TRuneRibbonOptionalColor;
    Automatic, InlineMode, AutomaticTop, AutomaticBorder, SimpleLook: Boolean;
    /// <summary>Explicit No Color binding. When false a null Color may simply mean no selection.</summary>
    NoColor: Boolean;
    /// <summary>Show a separate primary command for applying the current selection. The disclosure arrow still browses the collection.</summary>
    DefaultCommand: Boolean;
    NoneLabel, NoneTooltip: string;
    Columns, ItemWidth, ItemHeight: Integer;
    ResourceRef, AutomaticLabel, AutomaticTooltip, OtherLabel, OtherTooltip: string;
    MenuResize: TRuneRibbonMenuResize;
    /// <summary>Find one exact stable entry ID. Returns -1 if absent; duplicate labels do not affect lookup.</summary>
    function EntryIndex(const EntryId: string): Integer;
  end;
  /// <summary>Nested collection fields to replace in one transaction. Explicit clearing is different from omission.</summary>
  TRuneRibbonCollectionField = (rcfGroups, rcfEntries, rcfSelectedId, rcfColor, rcfAutomatic,
    rcfColumns, rcfItemWidth, rcfItemHeight, rcfInline, rcfResourceRef, rcfAutomaticLabel,
    rcfAutomaticColor, rcfAutomaticTooltip, rcfOtherLabel, rcfOtherTooltip,
    rcfAutomaticTop, rcfAutomaticBorder, rcfSimpleLook, rcfMenuResize, rcfNoColor, rcfNoneLabel, rcfNoneTooltip, rcfDefaultCommand);
  /// <summary>Explicit field mask for a collection change.</summary>
  TRuneRibbonCollectionFields = set of TRuneRibbonCollectionField;
  /// <summary>A collection patch; pick at most one selection discriminator (selected ID, color, automatic, or No Color).</summary>
  TRuneRibbonCollectionDelta = record
    Fields: TRuneRibbonCollectionFields;
    Data: TRuneRibbonCollection;
  end;
  /// <summary>A fixed utility occurrence. Id identifies its placement; CommandId refers to the canonical button, toggle or hyperlink.</summary>
  TRuneRibbonUtilityItem = record
    Id, CommandId: string;
  end;
  /// <summary>Authored order of utility command references, including currently invisible targets.</summary>
  TRuneRibbonUtilityItems = array of TRuneRibbonUtilityItem;
  /// <summary>Optional, owner-authored top-level command group. It has no QAT pinning or local copy of command state.</summary>
  TRuneRibbonUtilities = record
    Present, Visible: Boolean;
    Id, LabelText, Keytip: string;
    Items: TRuneRibbonUtilityItems;
    /// <summary>Find the exact placement ID in authored order. Returns -1 for an absent placement or undeclared group.</summary>
    function PlacementIndex(const PlacementId: string): Integer;
  end;
  /// <summary>Location of the Quick Access Toolbar with respect to the ribbon.</summary>
  TRuneRibbonQatPosition = (rqpAbove, rqpBelow);
  /// <summary>A Quick Access placement, not a copied command. Id identifies the occurrence; CommandId is its target.</summary>
  TRuneRibbonQatItem = record
    Id, CommandId: string;
    Pinned: Boolean;
    /// <summary>Create a reference to a real existing command.</summary>
    class function Make(const PlacementId, TargetId: string; IsPinned: Boolean = True): TRuneRibbonQatItem; static;
  end;
  /// <summary>Ordered placements, including unpinned entries.</summary>
  TRuneRibbonQatItems = array of TRuneRibbonQatItem;
  /// <summary>One model-wide quick-access toolbar. Present=false means the document does not declare one.</summary>
  TRuneRibbonQat = record
    Present: Boolean;
    Id, LabelText, OnAction: string;
    /// <summary>Actual toolbar visibility; a hidden toolbar retains its placement order.</summary>
    Visible: Boolean;
    Position: TRuneRibbonQatPosition;
    Items: TRuneRibbonQatItems;
    /// <summary>Look up the stable placement ID, not its target. Returns -1 if missing.</summary>
    function PlacementIndex(const PlacementId: string): Integer;
  end;
  /// <summary>Committed Backstage navigation. It contains page IDs, not opened system files.</summary>
  TRuneRibbonBackstage = record
    Present, Open: Boolean;
    Id, ActivePage: string;
    Pages: TRuneRibbonIds;
  end;
