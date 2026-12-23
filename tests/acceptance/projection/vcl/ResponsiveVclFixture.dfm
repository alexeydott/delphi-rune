object ResponsiveBlueprint: TResponsiveBlueprint
  Left = 0
  Top = 0
  Caption = 'Hidden VCL responsive oracle'
  ClientWidth = 840
  ClientHeight = 560
  AutoScroll = False
  PixelsPerInch = 96
  Padding.Left = 7
  Padding.Top = 5
  Padding.Right = 11
  Padding.Bottom = 9
  OnShow = SourceShown
  object Roof: TPanel
    Left = 7
    Top = 5
    Width = 822
    Height = 32
    Align = alTop
    Caption = ''
    ShowCaption = False
    BevelOuter = bvNone
    Padding.Left = 5
    Padding.Top = 3
    Padding.Right = 7
    Padding.Bottom = 4
    AlignWithMargins = True
    Margins.Left = 4
    Margins.Top = 2
    Margins.Right = 6
    Margins.Bottom = 3
    object TopMark: TButton
      Left = 5
      Top = 3
      Width = 800
      Height = 25
      Align = alClient
      Caption = ''
    end
  end
  object SecondRoof: TPanel
    Left = 7
    Top = 42
    Width = 822
    Height = 24
    Align = alTop
    Caption = ''
    ShowCaption = False
    BevelOuter = bvNone
    Padding.Left = 5
    Padding.Top = 3
    Padding.Right = 7
    Padding.Bottom = 4
    object SecondTopMark: TButton
      Left = 5
      Top = 3
      Width = 810
      Height = 17
      Align = alClient
      Caption = ''
    end
  end
  object Foot: TPanel
    Left = 7
    Top = 500
    Width = 822
    Height = 44
    Align = alBottom
    Caption = ''
    ShowCaption = False
    BevelOuter = bvNone
    Padding.Left = 5
    Padding.Top = 3
    Padding.Right = 7
    Padding.Bottom = 4
    object BottomMark: TButton
      Left = 5
      Top = 3
      Width = 810
      Height = 37
      Align = alClient
      Caption = ''
    end
  end
  object Nav: TPanel
    Left = 7
    Top = 66
    Width = 93
    Height = 435
    Align = alLeft
    Caption = ''
    ShowCaption = False
    BevelOuter = bvNone
    Padding.Left = 5
    Padding.Top = 3
    Padding.Right = 7
    Padding.Bottom = 4
    object LeftMark: TButton
      Left = 5
      Top = 3
      Width = 81
      Height = 428
      Align = alClient
      Caption = ''
    end
  end
  object Tools: TPanel
    Left = 740
    Top = 66
    Width = 84
    Height = 435
    Align = alRight
    Caption = ''
    ShowCaption = False
    BevelOuter = bvNone
    Padding.Left = 5
    Padding.Top = 3
    Padding.Right = 7
    Padding.Bottom = 4
    AlignWithMargins = True
    Margins.Left = 3
    Margins.Top = 2
    Margins.Right = 4
    Margins.Bottom = 3
    object RightMark: TButton
      Left = 5
      Top = 3
      Width = 72
      Height = 425
      Align = alClient
      Caption = ''
    end
  end
  object MainArea: TPanel
    Left = 100
    Top = 66
    Width = 630
    Height = 440
    Align = alClient
    Caption = ''
    ShowCaption = False
    BevelOuter = bvNone
    Padding.Left = 4
    Padding.Top = 6
    Padding.Right = 8
    Padding.Bottom = 5
    object Canvas: TPanel
      Left = 4
      Top = 6
      Width = 615
      Height = 429
      Align = alClient
      Caption = ''
      ShowCaption = False
      BevelOuter = bvNone
      AlignWithMargins = True
      Margins.Left = 2
      Margins.Top = 4
      Margins.Right = 3
      Margins.Bottom = 2
      object Anchor00: TButton
        Left = 14
        Top = 19
        Width = 96
        Height = 42
        Align = alNone
        Caption = ''
        Anchors = [akLeft, akTop]
      end
      object Anchor01: TButton
        Left = 209
        Top = 19
        Width = 141
        Height = 42
        Align = alNone
        Caption = ''
        Anchors = [akLeft, akRight, akTop]
      end
      object Anchor02: TButton
        Left = 460
        Top = 19
        Width = 88
        Height = 42
        Align = alNone
        Caption = ''
        Anchors = [akRight, akTop]
      end
      object StretchEdit: TEdit
        Left = 14
        Top = 82
        Width = 536
        Height = 30
        AutoSize = False
        Anchors = [akLeft, akTop, akRight]
        Text = 'Edit stays live'
        OnChange = EditChanged
      end
      object Anchor10: TButton
        Left = 14
        Top = 151
        Width = 96
        Height = 92
        Align = alNone
        Caption = ''
        Anchors = [akLeft, akTop, akBottom]
      end
      object Anchor11: TButton
        Left = 209
        Top = 151
        Width = 141
        Height = 92
        Align = alNone
        Caption = ''
        Anchors = [akLeft, akRight, akTop, akBottom]
      end
      object Anchor12: TButton
        Left = 460
        Top = 151
        Width = 88
        Height = 92
        Align = alNone
        Caption = ''
        Anchors = [akRight, akTop, akBottom]
      end
      object Anchor20: TButton
        Left = 14
        Top = 309
        Width = 96
        Height = 49
        Align = alNone
        Caption = ''
        Anchors = [akLeft, akBottom]
      end
      object Anchor21: TButton
        Left = 209
        Top = 309
        Width = 141
        Height = 49
        Align = alNone
        Caption = ''
        Anchors = [akLeft, akRight, akBottom]
      end
      object Anchor22: TButton
        Left = 460
        Top = 309
        Width = 88
        Height = 49
        Align = alNone
        Caption = ''
        Anchors = [akRight, akBottom]
      end
    end
  end
end
