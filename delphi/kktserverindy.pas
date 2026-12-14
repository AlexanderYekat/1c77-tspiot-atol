unit kktserverindy;

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Variants, System.Classes,
  System.IniFiles, System.DateUtils, System.UITypes, System.JSON, Vcl.Graphics, Vcl.Controls, Vcl.Forms, Vcl.Dialogs,
  Vcl.ExtCtrls, Vcl.Menus, uHttpServerFmu, Vcl.StdCtrls, uVariantPrint, uKktLog, uFormSettings,
  uAppInstance;

type
  TKktInfoThread = class(TThread)
  private
    FPrinter: TVariantPrint;
    FResponseJson: string;
    FErrorMessage: string;
  protected
    procedure Execute; override;
  public
    constructor Create(APrinter: TVariantPrint);
    property ResponseJson: string read FResponseJson;
    property ErrorMessage: string read FErrorMessage;
  end;

  TkktServerIndyForm = class(TForm)
    ButtonStartServer: TButton;
    ButtonStopServer: TButton;
    LogArea: TPanel;
    MarkTimeoutPanel: TPanel;
    MarkTimeoutTitle: TLabel;
    MarkTimeoutHelp: TLabel;
    RaiseMarkTimeoutButton: TButton;
    LogsMemo: TMemo;
    HeaderLabel: TLabel;
    VersionLabel: TLabel;
    OptionsButton: TButton;
    SaveLogsButton: TButton;
    KktInfoGroup: TGroupBox;
    KktOrganizationLabel: TLabel;
    KktInnLabel: TLabel;
    KktSerialLabel: TLabel;
    KktOrganizationEdit: TEdit;
    KktInnEdit: TEdit;
    KktSerialEdit: TEdit;
    KktInfoStatusLabel: TLabel;
    RefreshKktInfoButton: TButton;
    KktInfoTimer: TTimer;
    procedure RefreshKktInfoButtonClick(Sender: TObject);
    procedure KktInfoTimerTimer(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure FormActivate(Sender: TObject);
    procedure RaiseMarkTimeoutButtonClick(Sender: TObject);
    procedure ButtonStartServerClick(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure ButtonStopServerClick(Sender: TObject);
    procedure OptionsButtonClick(Sender: TObject);
    procedure SaveLogsButtonClick(Sender: TObject);
    procedure FormCloseQuery(Sender: TObject; var CanClose: Boolean);
  private
    HttpServer: TFmuHttpServer;
    FVariantPrint: TVariantPrint;
    FSettings: TIniFile;
    FListenPort: Integer;
    FUiLogMaxLines: Integer;
    FFirstRunMessage: string;
    FTrayIcon: TTrayIcon;
    FTrayMenu: TPopupMenu;
    FVersion: string;
    FAllowClose: Boolean;
    FKktInfoThread: TKktInfoThread;
    procedure ClearKktIdentity(const StatusText: string);
    procedure SetKktInfoStatus(const StatusText: string; IsError: Boolean = False);
    procedure RefreshKktInfo;
    procedure StopKktInfoRefresh;
    procedure ApplyKktInfo(const InfoJson: string);
    procedure AppendLogLine(const Line: string);
    procedure HandleLogLine(Sender: TObject; const Line: string);
    procedure BindLoggerUi;
    procedure UnbindLoggerUi;
    function ServerIsRunning: Boolean;
    procedure EnsureSettings;
    function HasShortMarkTimeout: Boolean;
    procedure RefreshMarkTimeoutWarning;
    procedure HideToTray;
    procedure RestoreFromTray;
    procedure TrayIconDblClick(Sender: TObject);
    procedure TrayMenuOpenClick(Sender: TObject);
    procedure TrayMenuExitClick(Sender: TObject);
    procedure CreateTrayMenu;
    procedure HandleHttpExitRequest(Sender: TObject);
    procedure RequestRealExit;
    procedure WMQueryEndSession(var Msg: TWMQueryEndSession); message WM_QUERYENDSESSION;
  public
    { Public declarations }
  end;

var
  kktServerIndyForm: TkktServerIndyForm;

implementation

{$R *.dfm}

constructor TKktInfoThread.Create(APrinter: TVariantPrint);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FPrinter := APrinter;
end;

procedure TKktInfoThread.Execute;
begin
  // KktInfoJson serializes access to the driver and uses its existing COM thread.
  try
    FResponseJson := FPrinter.KktInfoJson;
  except
    on E: Exception do
      FErrorMessage := E.Message;
  end;
end;

function KktInfoText(Obj: TJSONObject; const Name: string): string;
var
  Value: TJSONValue;
begin
  Result := '';
  Value := Obj.GetValue(Name);
  if (Value <> nil) and not (Value is TJSONNull) then
    Result := Trim(Value.Value);
end;

procedure TkktServerIndyForm.SetKktInfoStatus(const StatusText: string;
  IsError: Boolean);
begin
  KktInfoStatusLabel.Caption := StatusText;
  KktInfoStatusLabel.Hint := StatusText;
  if IsError then
    KktInfoStatusLabel.Font.Color := clMaroon
  else
    KktInfoStatusLabel.Font.Color := clGrayText;
end;

procedure TkktServerIndyForm.ClearKktIdentity(const StatusText: string);
begin
  KktOrganizationEdit.Text := 'Не получено';
  KktOrganizationEdit.Hint := '';
  KktInnEdit.Text := 'Не получено';
  KktSerialEdit.Text := 'Не получено';
  Caption := Format('ККТ сервер — порт %d', [FListenPort]);
  SetKktInfoStatus(StatusText);
end;

procedure TkktServerIndyForm.RefreshKktInfo;
begin
  if Assigned(FKktInfoThread) then
    Exit;
  if not ServerIsRunning or not Assigned(FVariantPrint) then
    Exit;
  ClearKktIdentity('Получение реквизитов ККТ...');
  RefreshKktInfoButton.Enabled := False;
  try
    FKktInfoThread := TKktInfoThread.Create(FVariantPrint);
    FKktInfoThread.Start;
    KktInfoTimer.Enabled := True;
  except
    on E: Exception do
    begin
      FreeAndNil(FKktInfoThread);
      RefreshKktInfoButton.Enabled := True;
      SetKktInfoStatus('Не удалось прочитать реквизиты: ' + E.Message, True);
    end;
  end;
end;

procedure TkktServerIndyForm.StopKktInfoRefresh;
begin
  KktInfoTimer.Enabled := False;
  RefreshKktInfoButton.Enabled := False;
  // The worker must finish before FVariantPrint is replaced or destroyed.
  if Assigned(FKktInfoThread) then
  begin
    if FKktInfoThread.Started then
      FKktInfoThread.WaitFor;
    FreeAndNil(FKktInfoThread);
  end;
end;

procedure TkktServerIndyForm.RefreshKktInfoButtonClick(Sender: TObject);
begin
  RefreshKktInfo;
end;

procedure TkktServerIndyForm.ApplyKktInfo(const InfoJson: string);
var
  Value: TJSONValue;
  Root: TJSONObject;
  OrganizationName, Inn, Serial, StatusText, Description: string;
  MissingFields: Boolean;
begin
  Value := TJSONObject.ParseJSONValue(InfoJson);
  try
    if not (Value is TJSONObject) then
      raise Exception.Create('Некорректный ответ при чтении реквизитов ККТ');
    Root := TJSONObject(Value);
    if KktInfoText(Root, 'result') <> '1' then
    begin
      Description := KktInfoText(Root, 'description');
      if Description = '' then
        Description := 'ККТ не вернула реквизиты';
      raise Exception.Create(Description);
    end;
    OrganizationName := KktInfoText(Root, 'organizationName');
    Inn := KktInfoText(Root, 'inn');
    Serial := KktInfoText(Root, 'serialNumber');
    if OrganizationName <> '' then
    begin
      KktOrganizationEdit.Text := OrganizationName;
      KktOrganizationEdit.Hint := OrganizationName;
    end;
    if Inn <> '' then
      KktInnEdit.Text := Inn;
    if Serial <> '' then
    begin
      KktSerialEdit.Text := Serial;
      Caption := Format('ККТ № %s — порт %d', [Serial, FListenPort]);
    end;
    MissingFields := (OrganizationName = '') or (Inn = '') or (Serial = '');
    if MissingFields then
      StatusText := 'Часть реквизитов не получена. Проверьте связь и нажмите «Обновить».'
    else
      StatusText := 'Реквизиты получены в ' + FormatDateTime('hh:nn:ss', Now);
    if SameText(KktInfoText(Root, 'emulation'), 'true') then
      StatusText := 'ЭМУЛЯЦИЯ ККТ. ' + StatusText;
    SetKktInfoStatus(StatusText, MissingFields);
  finally
    Value.Free;
  end;
end;

procedure TkktServerIndyForm.KktInfoTimerTimer(Sender: TObject);
var
  InfoJson, ErrorMessage: string;
begin
  if not Assigned(FKktInfoThread) then
    Exit;
  if not FKktInfoThread.Finished then
    Exit;
  KktInfoTimer.Enabled := False;
  FKktInfoThread.WaitFor;
  InfoJson := FKktInfoThread.ResponseJson;
  ErrorMessage := FKktInfoThread.ErrorMessage;
  FreeAndNil(FKktInfoThread);
  RefreshKktInfoButton.Enabled := ServerIsRunning;
  try
    if ErrorMessage <> '' then
      raise Exception.Create(ErrorMessage);
    ApplyKktInfo(InfoJson);
  except
    on E: Exception do
    begin
      ClearKktIdentity('');
      SetKktInfoStatus('Не удалось прочитать реквизиты: ' + E.Message, True);
    end;
  end;
end;

procedure TkktServerIndyForm.FormCreate(Sender: TObject);
begin
  FAllowClose := False;
  FVersion := TFmuHttpServer.ReadExeFileVersion;
  FTrayIcon := TTrayIcon.Create(Self);
  FTrayIcon.Visible := False;
  FTrayIcon.Hint := 'ККТ сервер ' + FVersion;
  FTrayIcon.OnDblClick := TrayIconDblClick;
  CreateTrayMenu;
  if not Application.Icon.Empty then
    FTrayIcon.Icon.Assign(Application.Icon)
  else if not Icon.Empty then
    FTrayIcon.Icon.Assign(Icon);

  VersionLabel.Caption := 'Версия: ' + FVersion;
  MarkTimeoutTitle.Caption := 'На проверку марки отведено 15 с. ККТ может не успеть ответить.';
  MarkTimeoutHelp.Caption := 'Увеличьте лимит до 180 с. Если ККТ ответит раньше, ожидание сразу закончится.';
  RaiseMarkTimeoutButton.Caption := 'Установить 180 с';
  ClearKktIdentity('Сервер не запущен');
  ButtonStartServerClick(nil);
end;

procedure TkktServerIndyForm.AppendLogLine(const Line: string);
begin
  while LogsMemo.Lines.Count >= FUiLogMaxLines do
    LogsMemo.Lines.Delete(0);
  LogsMemo.Lines.Add(Line);
  SendMessage(LogsMemo.Handle, EM_LINESCROLL, 0, LogsMemo.Lines.Count);
  LogsMemo.SelStart := Length(LogsMemo.Text);
  LogsMemo.SelLength := 0;
end;

procedure TkktServerIndyForm.HandleLogLine(Sender: TObject; const Line: string);
begin
  if GetCurrentThreadId = MainThreadID then
    AppendLogLine(Line)
  else
    TThread.Queue(nil,
      procedure
      begin
        AppendLogLine(Line);
      end);
end;

procedure TkktServerIndyForm.BindLoggerUi;
begin
  if not Assigned(FVariantPrint) then
    Exit;
  FVariantPrint.Logger.OnLogLine := HandleLogLine;
end;

procedure TkktServerIndyForm.UnbindLoggerUi;
begin
  if Assigned(FVariantPrint) then
    FVariantPrint.Logger.OnLogLine := nil;
end;

function TkktServerIndyForm.ServerIsRunning: Boolean;
begin
  Result := Assigned(HttpServer) and HttpServer.Active;
end;

procedure TkktServerIndyForm.EnsureSettings;
var
  IniPath: string;
  IsFirstRun: Boolean;
begin
  if Assigned(FSettings) then
    Exit;

  // ProgramData — без прав админа (в Program Files писать нельзя)
  IniPath := TFormSettings.GetSettingsFileName;
  IsFirstRun := not FileExists(IniPath);
  FSettings := TIniFile.Create(IniPath);

  if not IsFirstRun then
    Exit;

  // Первый запуск: настройки АТОЛ по умолчанию (ConnectionType=usb)
  TFormSettings.WriteDefaultSettings(FSettings);
  FFirstRunMessage := Format(
    'Первый запуск: создан %s (АТОЛ, подключение USB по умолчанию)',
    [IniPath]);
end;

function TkktServerIndyForm.HasShortMarkTimeout: Boolean;
begin
  Result := Assigned(FSettings) and (FSettings.ReadInteger(
    ATOL_MARK_TIMEOUT_SECTION, ATOL_MARK_TIMEOUT_KEY, 0) = 15);
end;

procedure TkktServerIndyForm.RefreshMarkTimeoutWarning;
begin
  MarkTimeoutPanel.Visible := HasShortMarkTimeout;
  if MarkTimeoutPanel.Visible then
    MarkTimeoutPanel.Hint := FSettings.FileName + sLineBreak +
      '[FRCash] MarkValidationTimeout=15';
end;

procedure TkktServerIndyForm.FormActivate(Sender: TObject);
begin
  RefreshMarkTimeoutWarning;
end;

procedure TkktServerIndyForm.RaiseMarkTimeoutButtonClick(Sender: TObject);
begin
  try
    // Файл мог измениться, пока окно было открыто.
    if not HasShortMarkTimeout then
    begin
      RefreshMarkTimeoutWarning;
      MessageDlg('Лимит уже изменён. Настройки оставлены без изменений.',
        mtInformation, [mbOK], 0);
      Exit;
    end;
    FSettings.WriteInteger(ATOL_MARK_TIMEOUT_SECTION, ATOL_MARK_TIMEOUT_KEY,
      ATOL_MARK_DEFAULT_TIMEOUT_SEC);
    if FSettings.ReadInteger(ATOL_MARK_TIMEOUT_SECTION, ATOL_MARK_TIMEOUT_KEY,
      0) <> ATOL_MARK_DEFAULT_TIMEOUT_SEC then
      raise EInOutError.Create('Не удалось подтвердить запись в INI.');
  except
    on E: Exception do
    begin
      MessageDlg('Не удалось установить лимит 180 с. ' + E.Message +
        sLineBreak + sLineBreak + 'Откройте файл ' + FSettings.FileName +
        sLineBreak + 'В разделе [FRCash] укажите MarkValidationTimeout=180 и сохраните файл.',
        mtError, [mbOK], 0);
      Exit;
    end;
  end;
  RefreshMarkTimeoutWarning;
  MessageDlg('Лимит увеличен до 180 с. Он действует со следующей проверки марки.' +
    sLineBreak + 'Перезапускать сервер не нужно.', mtInformation, [mbOK], 0);
end;

procedure TkktServerIndyForm.HideToTray;
begin
  if Assigned(FTrayIcon) then
  begin
    if FTrayIcon.Icon.Handle = 0 then
    begin
      if not Application.Icon.Empty then
        FTrayIcon.Icon.Assign(Application.Icon)
      else if not Icon.Empty then
        FTrayIcon.Icon.Assign(Icon);
    end;
    FTrayIcon.Visible := True;
  end;
  Hide;
  if Assigned(FVariantPrint) and Assigned(FVariantPrint.Logger) then
    FVariantPrint.Logger.LogInfo(
      'Окно скрыто в трей (процесс работает; выход: меню значка в трее или POST/GET /exit)');
end;

procedure TkktServerIndyForm.RestoreFromTray;
begin
  Show;
  WindowState := wsNormal;
  Application.BringToFront;
  SetForegroundWindow(Handle);
  if Assigned(FTrayIcon) then
    FTrayIcon.Visible := False;
  RefreshKktInfo;
end;

procedure TkktServerIndyForm.TrayIconDblClick(Sender: TObject);
begin
  RestoreFromTray;
end;

procedure TkktServerIndyForm.CreateTrayMenu;
var
  Item: TMenuItem;
begin
  FTrayMenu := TPopupMenu.Create(Self);

  Item := TMenuItem.Create(FTrayMenu);
  Item.Caption := 'Открыть';
  Item.Default := True;
  Item.OnClick := TrayMenuOpenClick;
  FTrayMenu.Items.Add(Item);

  FTrayMenu.Items.Add(NewLine);

  Item := TMenuItem.Create(FTrayMenu);
  Item.Caption := 'Выход';
  Item.OnClick := TrayMenuExitClick;
  FTrayMenu.Items.Add(Item);

  FTrayIcon.PopupMenu := FTrayMenu;
end;

procedure TkktServerIndyForm.TrayMenuOpenClick(Sender: TObject);
begin
  RestoreFromTray;
end;

procedure TkktServerIndyForm.TrayMenuExitClick(Sender: TObject);
begin
  // Закрытие окна прячет в трей; реальный выход — только явно, с подтверждением
  if MessageDlg(Format(
    'Завершить ККТ сервер (порт %d)?'#13#10 +
    'Печать чеков из 1С будет недоступна до следующего запуска.', [FListenPort]),
    mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
    Exit;
  if Assigned(FVariantPrint) and Assigned(FVariantPrint.Logger) then
    FVariantPrint.Logger.LogInfo('Выход из меню трея: завершение процесса');
  RequestRealExit;
end;

procedure TkktServerIndyForm.RequestRealExit;
begin
  FAllowClose := True;
  if Assigned(FTrayIcon) then
    FTrayIcon.Visible := False;
  Application.Terminate;
end;

procedure TkktServerIndyForm.HandleHttpExitRequest(Sender: TObject);
begin
  // Indy вызывает из своего потока — Terminate только в UI-потоке.
  TThread.Queue(nil,
    procedure
    begin
      if Assigned(FVariantPrint) and Assigned(FVariantPrint.Logger) then
        FVariantPrint.Logger.LogInfo('HTTP /exit: завершение процесса');
      RequestRealExit;
    end);
end;

procedure TkktServerIndyForm.FormCloseQuery(Sender: TObject; var CanClose: Boolean);
begin
  if FAllowClose then
  begin
    CanClose := True;
    Exit;
  end;
  CanClose := False;
  HideToTray;
end;

procedure TkktServerIndyForm.WMQueryEndSession(var Msg: TWMQueryEndSession);
begin
  // Завершение сеанса Windows — разрешаем реальный выход.
  FAllowClose := True;
  inherited;
end;

procedure TkktServerIndyForm.OptionsButtonClick(Sender: TObject);
begin
  EnsureSettings;
  if TFormSettings.Execute(FSettings, ServerIsRunning) then
    FUiLogMaxLines := FSettings.ReadInteger('Log', 'UiMaxLines', 2000);
  RefreshMarkTimeoutWarning;
end;

procedure TkktServerIndyForm.SaveLogsButtonClick(Sender: TObject);
var
  Dialog: TSaveDialog;
  Logger, TemporaryLogger: TKktLogger;
begin
  Dialog := TSaveDialog.Create(Self);
  TemporaryLogger := nil;
  try
    Dialog.Title := 'Сохранить логи Delphi-АТОЛ за последние 10 дней';
    Dialog.Filter := 'ZIP (*.zip)|*.zip';
    Dialog.DefaultExt := 'zip';
    Dialog.FileName := 'DelphiATOL-KKT-' + FormatDateTime('yyyymmdd-hhnnss', Now) + '.zip';
    Dialog.Options := [ofOverwritePrompt, ofPathMustExist, ofNoChangeDir];
    if not Dialog.Execute then Exit;
    try
      if Assigned(FVariantPrint) then
        Logger := FVariantPrint.Logger
      else
      begin
        EnsureSettings;
        TemporaryLogger := TKktLogger.Create(FSettings, TFormSettings.GetDefaultLogFileName);
        Logger := TemporaryLogger;
      end;
      Logger.SaveArchive(Dialog.FileName);
      ShowMessage('Архив сохранён: ' + Dialog.FileName);
    except
      on E: Exception do MessageDlg(E.Message, mtError, [mbOK], 0);
    end;
  finally
    TemporaryLogger.Free;
    Dialog.Free;
  end;
end;

procedure TkktServerIndyForm.ButtonStartServerClick(Sender: TObject);
var
  KktPort: Integer;
begin
  if Assigned(HttpServer) then
  begin
    if HttpServer.Active then
    begin
      ShowMessage(Format('HTTP-сервер уже запущен на порту %d', [FListenPort]));
      Exit;
    end;
  end;

  EnsureSettings;
  RefreshMarkTimeoutWarning;
  KktPort := TFormSettings.GetHttpPort(FSettings);
  // Порт мог смениться в настройках — он не должен совпадать с портом другого экземпляра
  if not TAppInstance.TryLockPort(KktPort) then
  begin
    ShowMessage(Format(
      'HTTP-порт %d занят другим экземпляром ККТ сервера. Укажите другой порт в настройках.',
      [KktPort]));
    Exit;
  end;
  FListenPort := KktPort;
  FTrayIcon.Hint := Format('ККТ сервер %s, порт %d', [FVersion, KktPort]);
  FUiLogMaxLines := FSettings.ReadInteger('Log', 'UiMaxLines', 2000);

  // Пересоздаём ядро ККТ при каждом старте — иначе Emulation/АТОЛ из INI
  // не подхватятся после Stop → Настройки → Start (без перезапуска exe).
  StopKktInfoRefresh;
  ClearKktIdentity('Сервер запускается...');
  UnbindLoggerUi;
  FreeAndNil(HttpServer);
  FreeAndNil(FVariantPrint);
  FVariantPrint := TVariantPrint.Create(FSettings);
  BindLoggerUi;

  HttpServer := TFmuHttpServer.Create(KktPort, FVariantPrint);
  HttpServer.OnExitRequest := HandleHttpExitRequest;
  LogsMemo.Lines.BeginUpdate;
  try
    LogsMemo.Clear;
    LogsMemo.Lines.Add('--- ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', Now) + ' ---');
  finally
    LogsMemo.Lines.EndUpdate;
  end;
  HttpServer.Start;
  if FFirstRunMessage <> '' then
  begin
    FVariantPrint.Logger.LogInfo(FFirstRunMessage);
    FFirstRunMessage := '';
  end;
  FVariantPrint.Logger.LogInfo(Format('HTTP-сервер запущен на порту %d', [KktPort]));
  if FVariantPrint.Emulation then
    FVariantPrint.Logger.LogInfo('Режим эмуляции ККТ: ВКЛ')
  else
    FVariantPrint.Logger.LogInfo('Режим эмуляции ККТ: выкл');

  ButtonStartServer.Caption := Format('Сервер запущен (%d)', [KktPort]);
  ButtonStartServer.Enabled := False;
  ButtonStopServer.Enabled := True;
  RefreshKktInfo;
end;

procedure TkktServerIndyForm.ButtonStopServerClick(Sender: TObject);
begin
  if not Assigned(HttpServer) then Exit;
  if not HttpServer.Active then Exit;
  StopKktInfoRefresh;
  HttpServer.Stop;
  ClearKktIdentity('Сервер остановлен. Реквизиты будут обновлены после запуска.');
  if Assigned(FVariantPrint) then
    FVariantPrint.Logger.LogInfo(Format('HTTP-сервер остановлен (порт %d)', [FListenPort]));
  ButtonStartServer.Caption := 'Старт';
  ButtonStopServer.Caption := Format('Сервер остановлен (%d)', [FListenPort]);
  ButtonStopServer.Enabled := False;
  ButtonStartServer.Enabled := True;
end;

procedure TkktServerIndyForm.FormDestroy(Sender: TObject);
begin
  UnbindLoggerUi;
  StopKktInfoRefresh;
  FreeAndNil(HttpServer);
  FreeAndNil(FVariantPrint);
  FreeAndNil(FSettings);
end;

end.
