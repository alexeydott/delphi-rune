object MigrationDocument: TMigrationDocument
  Left = 0
  Top = 0
  Caption = 'Migration filename document'
  ClientWidth = 480
  ClientHeight = 278
  Font.Name = 'Segoe UI'
  Font.Height = -13
  Position = poScreenCenter
  OnCloseQuery = CheckDirty
  PixelsPerInch = 96
  TextHeight = 17
  object Feedback: TLabel
    Left = 24
    Top = 241
    Width = 415
    Height = 23
    AutoSize = False
    Caption = 'Saved: memo.txt'
  end
  object Filename: TEdit
    Left = 24
    Top = 150
    Width = 372
    Height = 25
    Text = 'memo.txt'
    TabOrder = 0
    OnChange = FilenameChange
    OnKeyPress = FilenameKeyPress
  end
  object CommitName: TButton
    Left = 24
    Top = 193
    Width = 132
    Height = 33
    Caption = 'Apply filename'
    TabOrder = 1
    OnClick = CommitClick
  end
end
