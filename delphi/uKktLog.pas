unit uKktLog;

interface

uses
  Classes, System.SysUtils, System.IniFiles, System.DateUtils;

type
  TKktLogLevel = (llOff, llError, llInfo, llDebug);
  TKktLogLineEvent = procedure(Sender: TObject; const Line: string) of object;

  TKktLogger = class
  private
    FFileMutex: THandle;
    FLastCleanup: TDateTime;
    FEnabled: Boolean;
    FUiEnabled: Boolean;
    FLevel: TKktLogLevel;
    FPath: string;
    FMaxBodyLen: Integer;
    FLastHealthLog: TDateTime;
    FOnLogLine: TKktLogLineEvent;
    procedure LockFile;
    procedure PruneLog(const Timestamp: TDateTime);
    procedure WriteLine(const Prefix, Msg: string);
    function LevelEnabled(ALevel: TKktLogLevel): Boolean;
    function ShouldLogHealthRequest: Boolean;
  public
    constructor Create(ASettings: TCustomIniFile; const DefaultPath: string);
    destructor Destroy; override;

    procedure LogError(const Msg: string);
    procedure LogInfo(const Msg: string);
    procedure LogDebug(const Msg: string);
    procedure LogHttp(const Method, Path, Body, Response: string);
    procedure SaveArchive(const ZipName: string);

    property Enabled: Boolean read FEnabled;
    property UiEnabled: Boolean read FUiEnabled;
    property Path: string read FPath;
    property OnLogLine: TKktLogLineEvent read FOnLogLine write FOnLogLine;
  end;

// Скрываем только реквизиты покупателя, сохраняя позиции, оплаты и марки.
function ReceiptForLog(const Body: string): string;

implementation

uses
  Winapi.Windows, System.IOUtils, System.Hash, System.Zip, System.JSON;

const
  LogRetentionDays = 10;

function ReceiptForLog(const Body: string): string;
var
  Parsed: TJSONValue;
  Receipt: TJSONObject;
begin
  if Body = '' then Exit('');
  Result := '[некорректный JSON чека]';
  try
    Parsed := TJSONObject.ParseJSONValue(Body);
    try
      if not (Parsed is TJSONObject) then Exit;
      Receipt := TJSONObject(Parsed);
      if Receipt.GetValue('clientInfo') = nil then Exit(Body);
      repeat
        Receipt.RemovePair('clientInfo').Free;
      until Receipt.GetValue('clientInfo') = nil;
      Receipt.AddPair('clientInfo', '[скрыто]');
      Result := Receipt.ToJSON;
    finally
      Parsed.Free;
    end;
  except
    // При ошибке разбора в журнал не должен попасть исходный текст с контактом.
    Result := '[некорректный JSON чека]';
  end;
end;

{ TKktLogger }

constructor TKktLogger.Create(ASettings: TCustomIniFile; const DefaultPath: string);
var
  LevelStr: string;
begin
  inherited Create;
  FEnabled := ASettings.ReadBool('Log', 'Enabled', True);
  FUiEnabled := ASettings.ReadBool('Log', 'UiEnabled', True);
  FPath := ExpandFileName(ASettings.ReadString('Log', 'Path', DefaultPath));
  // Two configurations can point at the same log, including in different Windows sessions.
  FFileMutex := CreateMutex(nil, False, PChar('Global\CTO_KSM_Log_' +
    THashMD5.GetHashString(AnsiUpperCase(FPath))));
  FMaxBodyLen := ASettings.ReadInteger('Log', 'MaxBodyLen', 4096);
  FLastHealthLog := 0;

  LevelStr := LowerCase(Trim(ASettings.ReadString('Log', 'Level', 'info')));
  if LevelStr = 'off' then
    FLevel := llOff
  else if LevelStr = 'error' then
    FLevel := llError
  else if LevelStr = 'debug' then
    FLevel := llDebug
  else
    FLevel := llInfo;
  try
    LockFile;
    try
      PruneLog(Now);
    finally
      ReleaseMutex(FFileMutex);
    end;
  except
    // A locked or unavailable log must not prevent the service from starting.
    on E: Exception do OutputDebugString(PChar(E.Message));
  end;
end;

destructor TKktLogger.Destroy;
begin
  if FFileMutex <> 0 then
    CloseHandle(FFileMutex);
  inherited;
end;

procedure TKktLogger.LockFile;
begin
  case WaitForSingleObject(FFileMutex, INFINITE) of
    WAIT_OBJECT_0, WAIT_ABANDONED: Exit;
  else
    RaiseLastOSError;
  end;
end;

// Unstamped continuation lines belong to the preceding HTTP request or error.
function CopyRecentEntries(const Source, Dest: string; const Cutoff: TDateTime;
  out Removed: Boolean): Boolean;
var
  Reader: TStreamReader;
  Writer: TStreamWriter;
  Line: string;
  Stamp: TDateTime;
  Keep: Boolean;
begin
  Result := False;
  Removed := False;
  Keep := True;
  Reader := TStreamReader.Create(Source, TEncoding.UTF8, True);
  try
    Writer := TStreamWriter.Create(Dest, False, TEncoding.UTF8);
    try
      while not Reader.EndOfStream do
      begin
        Line := Reader.ReadLine;
        if (Length(Line) >= 25) and (Copy(Line, 24, 2) = ' [') and
           TryISO8601ToDate(Copy(Line, 1, 10) + 'T' + Copy(Line, 12, 12) + 'Z', Stamp, True) then
          Keep := Stamp >= Cutoff;
        if Keep then
        begin
          Writer.WriteLine(Line);
          Result := True;
        end
        else
          Removed := True;
      end;
    finally
      Writer.Free;
    end;
  finally
    Reader.Free;
  end;
end;

procedure ReplaceFromTemp(const TempName, Target: string);
begin
  if not MoveFileEx(PChar(TempName), PChar(Target), MOVEFILE_REPLACE_EXISTING or MOVEFILE_WRITE_THROUGH) then
    RaiseLastOSError;
end;

procedure TKktLogger.PruneLog(const Timestamp: TDateTime);
var
  TempName: string;
  Removed: Boolean;
begin
  if FLastCleanup = DateOf(Timestamp) then Exit;
  if FileExists(FPath) then
  begin
    TempName := FPath + '.' + TGUID.NewGuid.ToString + '.tmp';
    try
      CopyRecentEntries(FPath, TempName, IncDay(Timestamp, -LogRetentionDays), Removed);
      if Removed then
        ReplaceFromTemp(TempName, FPath);
    finally
      System.SysUtils.DeleteFile(TempName);
    end;
  end;
  FLastCleanup := DateOf(Timestamp);
end;

procedure TKktLogger.SaveArchive(const ZipName: string);
var
  Snapshot, ZipTemp: string;
  Zip: TZipFile;
  Removed: Boolean;
begin
  if not SameText(ExtractFileExt(ZipName), '.zip') or SameFileName(ExpandFileName(ZipName), FPath) then
    raise Exception.Create('Выберите отдельный файл с расширением .zip.');
  Snapshot := TPath.GetTempFileName;
  ZipTemp := ZipName + '.' + TGUID.NewGuid.ToString + '.tmp';
  try
    LockFile;
    try
      if not FileExists(FPath) then
        raise Exception.Create('Файл журнала ещё не создан: ' + FPath);
      if not CopyRecentEntries(FPath, Snapshot, IncDay(Now, -LogRetentionDays), Removed) then
        raise Exception.Create('За последние 10 дней в журнале нет записей.');
    finally
      ReleaseMutex(FFileMutex);
    end;
    Zip := TZipFile.Create;
    try
      Zip.Open(ZipTemp, zmWrite);
      Zip.Add(Snapshot, ExtractFileName(FPath));
      Zip.Close;
    finally
      Zip.Free;
    end;
    ReplaceFromTemp(ZipTemp, ZipName);
  finally
    System.SysUtils.DeleteFile(Snapshot);
    System.SysUtils.DeleteFile(ZipTemp);
  end;
end;

function TKktLogger.LevelEnabled(ALevel: TKktLogLevel): Boolean;
begin
  Result := FEnabled and (FLevel <> llOff) and (Ord(ALevel) <= Ord(FLevel));
end;

procedure TKktLogger.WriteLine(const Prefix, Msg: string);
var
  Line: string;
  Stream: TFileStream;
  Writer: TStreamWriter;
  Timestamp: TDateTime;
  Handler: TKktLogLineEvent;
begin
  Timestamp := Now;
  Line := FormatDateTime('yyyy-mm-dd hh:nn:ss.zzz', Timestamp) + ' [' + Prefix + '] ' + Msg;

  if FUiEnabled then
  begin
    Handler := FOnLogLine;
    if Assigned(Handler) then
      Handler(Self, Line);
  end;

  if not FEnabled or (FLevel = llOff) then
    Exit;

  try
    LockFile;
    try
      PruneLog(Timestamp);
      if FileExists(FPath) then
        Stream := TFileStream.Create(FPath, fmOpenWrite or fmShareDenyNone)
      else
      begin
        ForceDirectories(ExtractFileDir(FPath));
        Stream := TFileStream.Create(FPath, fmCreate or fmShareDenyNone);
      end;
      try
        Stream.Seek(0, soEnd);
        Writer := TStreamWriter.Create(Stream, TEncoding.UTF8);
        try
          Writer.WriteLine(Line);
        finally
          Writer.Free;
        end;
      finally
        Stream.Free;
      end;
    finally
      ReleaseMutex(FFileMutex);
    end;
  except
    on E: Exception do
      if FUiEnabled and Assigned(FOnLogLine) then
        FOnLogLine(Self, 'Ошибка записи журнала: ' + E.Message);
  end;
end;

procedure TKktLogger.LogError(const Msg: string);
begin
  if LevelEnabled(llError) then
    WriteLine('ERROR', Msg);
end;

procedure TKktLogger.LogInfo(const Msg: string);
begin
  if LevelEnabled(llInfo) then
    WriteLine('INFO', Msg);
end;

procedure TKktLogger.LogDebug(const Msg: string);
begin
  if LevelEnabled(llDebug) then
    WriteLine('DEBUG', Msg);
end;

function TKktLogger.ShouldLogHealthRequest: Boolean;
const
  // Proxy опрашивает /health ~каждые 15 с — на info не чаще раза в 5 мин
  HealthLogIntervalSec = 300;
begin
  // debug: каждый запрос; info: с троттлингом
  if LevelEnabled(llDebug) then
    Exit(True);

  TMonitor.Enter(Self);
  try
    Result := (FLastHealthLog = 0) or
      (SecondsBetween(Now, FLastHealthLog) >= HealthLogIntervalSec);
    if Result then
      FLastHealthLog := Now;
  finally
    TMonitor.Exit(Self);
  end;
end;

procedure TKktLogger.LogHttp(const Method, Path, Body, Response: string);
var
  BodyPart, RespPart: string;
begin
  if not LevelEnabled(llInfo) then
    Exit;

  // GET /health от proxy не засоряет UI/файл на уровне info
  if SameText(Method, 'GET') and SameText(Path, '/health') and
     not ShouldLogHealthRequest then
    Exit;

  if SameText(Path, '/print-check') then
    BodyPart := ReceiptForLog(Body)
  else
    BodyPart := Body;
  RespPart := Response;
  // Receipt items, marking codes and their decisions must survive export in full.
  if not (SameText(Path, '/print-check') or SameText(Path, '/check-marks') or
     SameText(Path, '/check-marks/status')) then
  begin
    if Length(BodyPart) > FMaxBodyLen then
      BodyPart := Copy(BodyPart, 1, FMaxBodyLen) + '...';
    if Length(RespPart) > FMaxBodyLen then
      RespPart := Copy(RespPart, 1, FMaxBodyLen) + '...';
  end;

  WriteLine('HTTP', Format('%s %s | body=%s | resp=%s',
    [Method, Path, BodyPart, RespPart]));
end;

end.
