object Blueprint: TProjectionVclForm
  Left = 0
  Top = 0
  Caption = 'Hidden VCL projection fixture'
  ClientWidth = 510
  ClientHeight = 300
  AutoScroll = False
  Color = clBtnFace
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -12
  Font.Name = 'Segoe UI'
  Font.Style = []
  Position = poScreenCenter
  OnShow = SourceShow
  PixelsPerInch = 96
  object Body: TPanel
    Left = 12
    Top = 14
    Width = 480
    Height = 258
    Anchors = [akLeft, akTop, akRight, akBottom]
    BevelOuter = bvNone
    Caption = ''
    ShowCaption = False
    TabOrder = 0
    object Heading: TLabel
      Left = 16
      Top = 9
      Width = 420
      Height = 23
      AutoSize = False
      Caption = 'Compiled VCL form rendered by Rune'
    end
    object Draft: TEdit
      Left = 16
      Top = 42
      Width = 302
      Height = 28
      Anchors = [akLeft, akTop, akRight]
      AutoSize = False
      MaxLength = 32
      TabOrder = 0
      Text = 'Blueprint title'
      TextHint = 'Document title'
      OnChange = DraftChange
    end
    object Apply: TButton
      Left = 336
      Top = 42
      Width = 112
      Height = 30
      Anchors = [akTop, akRight]
      Caption = 'Apply'
      TabOrder = 1
      OnClick = ApplyClick
    end
    object Included: TCheckBox
      Left = 16
      Top = 91
      Width = 200
      Height = 28
      Caption = 'Include in report'
      TabOrder = 2
      OnClick = IncludeClick
    end
    object Details: TLabel
      Left = 16
      Top = 140
      Width = 430
      Height = 28
      Anchors = [akLeft, akTop, akRight]
      AutoSize = False
      Caption = 'Waiting for input'
    end
    object HiddenGroup: TPanel
      Left = 12
      Top = 186
      Width = 120
      Height = 42
      BevelOuter = bvNone
      Caption = ''
      ShowCaption = False
      TabOrder = 3
      Visible = False
      object HiddenButton: TButton
        Left = 2
        Top = 2
        Width = 110
        Height = 32
        Caption = 'Never visible'
        OnClick = ForbiddenClick
      end
    end
    object DisabledGroup: TPanel
      Left = 160
      Top = 186
      Width = 200
      Height = 42
      BevelOuter = bvNone
      Caption = ''
      Enabled = False
      ShowCaption = False
      TabOrder = 4
      object BlockedButton: TButton
        Left = 2
        Top = 2
        Width = 150
        Height = 32
        Caption = 'Unavailable'
        OnClick = ForbiddenClick
      end
    end
  end
end
