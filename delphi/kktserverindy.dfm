object kktServerIndyForm: TkktServerIndyForm
  Left = 0
  Top = 0
  Caption = #1050#1050#1058#32#1089#1077#1088#1074#1077#1088
  ClientHeight = 599
  ClientWidth = 1031
  Color = clBtnFace
  Constraints.MinHeight = 480
  Constraints.MinWidth = 800
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -12
  Font.Name = 'Segoe UI'
  Font.Style = []
  WindowState = wsMinimized
  OnActivate = FormActivate
  OnCloseQuery = FormCloseQuery
  OnCreate = FormCreate
  OnDestroy = FormDestroy
  TextHeight = 15
  object HeaderLabel: TLabel
    Left = 24
    Top = 20
    Width = 160
    Height = 15
    Caption = #1050#1050#1058' '#1089#1077#1088#1074#1077#1088' '#1076#1083#1103' '#1087#1077#1095#1072#1090#1080' '#1095#1077#1082#1086#1074
  end
  object VersionLabel: TLabel
    Left = 24
    Top = 50
    Width = 42
    Height = 15
    Caption = #1042#1077#1088#1089#1080#1103':'
    Font.Charset = DEFAULT_CHARSET
    Font.Color = clGrayText
    Font.Height = -12
    Font.Name = 'Segoe UI'
    Font.Style = []
    ParentFont = False
  end
  object ButtonStartServer: TButton
    Left = 680
    Top = 16
    Width = 153
    Height = 28
    Anchors = [akTop, akRight]
    Caption = #1057#1090#1072#1088#1090
    TabOrder = 0
    OnClick = ButtonStartServerClick
  end
  object ButtonStopServer: TButton
    Left = 854
    Top = 16
    Width = 153
    Height = 28
    Anchors = [akTop, akRight]
    Caption = #1057#1090#1086#1087
    TabOrder = 1
    OnClick = ButtonStopServerClick
  end
  object LogArea: TPanel
    Left = 24
    Top = 282
    Width = 983
    Height = 293
    Anchors = [akLeft, akTop, akRight, akBottom]
    BevelOuter = bvNone
    ShowCaption = False
    TabOrder = 4
    object MarkTimeoutPanel: TPanel
      AlignWithMargins = True
      Left = 0
      Top = 0
      Width = 983
      Height = 60
      Margins.Left = 0
      Margins.Top = 0
      Margins.Right = 0
      Margins.Bottom = 12
      Align = alTop
      BevelOuter = bvNone
      Color = 14086655
      ParentBackground = False
      ShowCaption = False
      ShowHint = True
      TabOrder = 0
      Visible = False
      object MarkTimeoutTitle: TLabel
        Left = 16
        Top = 10
        Width = 760
        Height = 18
        Anchors = [akLeft, akTop, akRight]
        AutoSize = False
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 1325410
        Font.Height = -12
        Font.Name = 'Segoe UI'
        Font.Style = [fsBold]
        ParentFont = False
      end
      object MarkTimeoutHelp: TLabel
        Left = 16
        Top = 32
        Width = 760
        Height = 18
        Anchors = [akLeft, akTop, akRight]
        AutoSize = False
      end
      object RaiseMarkTimeoutButton: TButton
        Left = 807
        Top = 14
        Width = 160
        Height = 32
        Anchors = [akTop, akRight]
        TabOrder = 0
        OnClick = RaiseMarkTimeoutButtonClick
      end
    end
    object LogsMemo: TMemo
      Left = 0
      Top = 0
      Width = 983
      Height = 293
      Align = alClient
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -11
      Font.Name = 'Consolas'
      Font.Style = []
      ParentFont = False
      ReadOnly = True
      ScrollBars = ssVertical
      TabOrder = 1
      WordWrap = False
    end
  end
  object OptionsButton: TButton
    Left = 854
    Top = 52
    Width = 153
    Height = 28
    Anchors = [akTop, akRight]
    Caption = #1053#1072#1089#1090#1088#1086#1081#1082#1080
    TabOrder = 2
    OnClick = OptionsButtonClick
  end
  object SaveLogsButton: TButton
    Left = 680
    Top = 52
    Width = 153
    Height = 28
    Anchors = [akTop, akRight]
    Caption = #1057#1086#1073#1088#1072#1090#1100' '#1083#1086#1075#1080' '#1074' ZIP'
    TabOrder = 5
    OnClick = SaveLogsButtonClick
  end
  object KktInfoGroup: TGroupBox
    Left = 24
    Top = 96
    Width = 983
    Height = 166
    Anchors = [akLeft, akTop, akRight]
    Caption = #1050#1050#1058#32#1101#1090#1086#1075#1086#32#1101#1082#1079#1077#1084#1087#1083#1103#1088#1072
    TabOrder = 3
    object KktOrganizationLabel: TLabel
      Left = 16
      Top = 29
      Width = 78
      Height = 15
      Caption = #1054#1088#1075#1072#1085#1080#1079#1072#1094#1080#1103#58
    end
    object KktInnLabel: TLabel
      Left = 16
      Top = 61
      Width = 28
      Height = 15
      Caption = #1048#1053#1053#58
    end
    object KktSerialLabel: TLabel
      Left = 16
      Top = 93
      Width = 109
      Height = 15
      Caption = #1047#1072#1074#1086#1076#1089#1082#1086#1081#32#1085#1086#1084#1077#1088#58
    end
    object KktOrganizationEdit: TEdit
      Left = 152
      Top = 24
      Width = 815
      Height = 23
      Anchors = [akLeft, akTop, akRight]
      ReadOnly = True
      ShowHint = True
      TabOrder = 0
      Text = #1053#1077#32#1087#1086#1083#1091#1095#1077#1085#1086
    end
    object KktInnEdit: TEdit
      Left = 152
      Top = 56
      Width = 815
      Height = 23
      Anchors = [akLeft, akTop, akRight]
      ReadOnly = True
      TabOrder = 1
      Text = #1053#1077#32#1087#1086#1083#1091#1095#1077#1085#1086
    end
    object KktSerialEdit: TEdit
      Left = 152
      Top = 88
      Width = 815
      Height = 23
      Anchors = [akLeft, akTop, akRight]
      ReadOnly = True
      TabOrder = 2
      Text = #1053#1077#32#1087#1086#1083#1091#1095#1077#1085#1086
    end
    object KktInfoStatusLabel: TLabel
      Left = 16
      Top = 131
      Width = 770
      Height = 18
      Anchors = [akLeft, akTop, akRight]
      AutoSize = False
      Caption = #1057#1077#1088#1074#1077#1088#32#1085#1077#32#1079#1072#1087#1091#1097#1077#1085
      EllipsisPosition = epEndEllipsis
      ShowHint = True
    end
    object RefreshKktInfoButton: TButton
      Left = 807
      Top = 124
      Width = 160
      Height = 28
      Anchors = [akTop, akRight]
      Caption = #1054#1073#1085#1086#1074#1080#1090#1100
      Enabled = False
      TabOrder = 3
      OnClick = RefreshKktInfoButtonClick
    end
  end
  object KktInfoTimer: TTimer
    Enabled = False
    Interval = 200
    OnTimer = KktInfoTimerTimer
    Left = 632
    Top = 16
  end
end
