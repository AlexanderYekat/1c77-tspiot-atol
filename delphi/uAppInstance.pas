unit uAppInstance;

{ Параметры командной строки и защита от второго экземпляра.

  kktserverindyProject.exe [/dir=<каталог>] [/ini=<файл>] [/port=<N>]
    /dir  — каталог настроек и лога вместо %ProgramData%\CTO_KSM\kktserver
    /ini  — файл настроек (имя без пути — в каталоге настроек)
    /port — HTTP-порт поверх [HttpServer] Port из INI

  Один файл настроек и один HTTP-порт — один экземпляр (мьютексы Global\,
  чтобы учесть и другие сеансы Windows). Второй экземпляр запускается только
  со своим каталогом/файлом настроек и своим портом. }

interface

type
  TAppInstance = class
  private
    class var FParsed: Boolean;
    class var FDataDir: string;
    class var FIniFile: string;
    class var FPort: Integer;
    class var FParamsError: string;
    class var FSettingsLock: THandle;
    class var FPortLock: THandle;
    class var FLockedPort: Integer;
    class procedure ParseCommandLine;
    class function UsageText: string;
  public
    /// <summary>/dir= — развёрнутый путь или ''.</summary>
    class function DataDirParam: string;
    /// <summary>/ini= — развёрнутый путь, голое имя файла или ''.</summary>
    class function IniFileParam: string;
    /// <summary>/port= — порт или 0, если не задан.</summary>
    class function PortParam: Integer;
    /// <summary>Проверка при старте процесса: параметры, файл настроек, порт.
    /// False — сообщение уже показано, процесс нужно завершить.</summary>
    class function Acquire(const SettingsFileName: string; Port: Integer): Boolean;
    /// <summary>Захват HTTP-порта (повторно — при смене порта в настройках).
    /// False — порт держит другой экземпляр.</summary>
    class function TryLockPort(Port: Integer): Boolean;
  end;

implementation

uses
  Winapi.Windows, System.SysUtils, System.Hash;

const
  LockPrefix = 'Global\CTO_KSM_kktserver_';

// True — имя свободно (Handle держим до выхода), False — занято другим процессом.
function TryCreateLock(const Name: string; out Handle: THandle): Boolean;
begin
  Handle := CreateMutex(nil, False, PChar(Name));
  if Handle = 0 then
    // ACCESS_DENIED — мьютекс создан под другим пользователем, т.е. занят.
    // Прочие ошибки не должны мешать запуску сервера.
    Exit(GetLastError <> ERROR_ACCESS_DENIED);
  Result := GetLastError <> ERROR_ALREADY_EXISTS;
  if not Result then
  begin
    CloseHandle(Handle);
    Handle := 0;
  end;
end;

procedure ShowStartError(const Text: string);
begin
  MessageBox(0, PChar(Text), 'ККТ сервер', MB_OK or MB_ICONWARNING or MB_SETFOREGROUND);
end;

class procedure TAppInstance.ParseCommandLine;
var
  I, P: Integer;
  Arg, Name, Value: string;
begin
  if FParsed then
    Exit;
  FParsed := True;

  for I := 1 to ParamCount do
  begin
    Arg := ParamStr(I);
    if (Length(Arg) < 2) or not CharInSet(Arg[1], ['/', '-']) then
      Continue;
    P := Pos('=', Arg);
    if P = 0 then
      Continue;
    Name := LowerCase(Copy(Arg, 2, P - 2));
    Value := Trim(Copy(Arg, P + 1, MaxInt));

    if Name = 'dir' then
    begin
      if Value = '' then
        FParamsError := 'Пустое значение /dir='
      else
        FDataDir := ExpandFileName(Value);
    end
    else if Name = 'ini' then
    begin
      if Value = '' then
        FParamsError := 'Пустое значение /ini='
      else if ExtractFilePath(Value) <> '' then
        FIniFile := ExpandFileName(Value)
      else
        FIniFile := Value;
    end
    else if Name = 'port' then
    begin
      FPort := StrToIntDef(Value, 0);
      if (FPort < 1) or (FPort > 65535) then
      begin
        FParamsError := Format('Неверный порт /port=%s (допустимо 1..65535)', [Value]);
        FPort := 0;
      end;
    end;
  end;
end;

class function TAppInstance.UsageText: string;
begin
  Result :=
    'Второй экземпляр запускается только со своим каталогом или файлом ' +
    'настроек и своим HTTP-портом, например:'#13#10 +
    ExtractFileName(ParamStr(0)) + ' /dir=C:\ProgramData\CTO_KSM\kktserver2 /port=2581'#13#10 +
    ExtractFileName(ParamStr(0)) + ' /ini=kassa2.ini /port=2581';
end;

class function TAppInstance.DataDirParam: string;
begin
  ParseCommandLine;
  Result := FDataDir;
end;

class function TAppInstance.IniFileParam: string;
begin
  ParseCommandLine;
  Result := FIniFile;
end;

class function TAppInstance.PortParam: Integer;
begin
  ParseCommandLine;
  Result := FPort;
end;

class function TAppInstance.Acquire(const SettingsFileName: string; Port: Integer): Boolean;
var
  LockName: string;
begin
  ParseCommandLine;
  if FParamsError <> '' then
  begin
    ShowStartError(FParamsError + #13#10#13#10 +
      'Параметры: /dir=<каталог> /ini=<файл> /port=<порт>'#13#10#13#10 + UsageText);
    Exit(False);
  end;

  // Путь в имени мьютекса недопустим ('\', длина) — берём хеш от нормализованного пути
  LockName := LockPrefix + 'ini_' +
    THashMD5.GetHashString(AnsiUpperCase(ExpandFileName(SettingsFileName)));
  if not TryCreateLock(LockName, FSettingsLock) then
  begin
    ShowStartError(Format(
      'ККТ сервер с файлом настроек'#13#10'%s'#13#10'уже запущен ' +
      '(значок в трее, двойной щелчок — открыть окно).', [SettingsFileName]) +
      #13#10#13#10 + UsageText);
    Exit(False);
  end;

  if not TryLockPort(Port) then
  begin
    ShowStartError(Format(
      'HTTP-порт %d уже занят другим экземпляром ККТ сервера.', [Port]) +
      #13#10#13#10 + UsageText);
    Exit(False);
  end;

  Result := True;
end;

class function TAppInstance.TryLockPort(Port: Integer): Boolean;
var
  Handle: THandle;
begin
  if (FPortLock <> 0) and (FLockedPort = Port) then
    Exit(True);
  Result := TryCreateLock(LockPrefix + 'port_' + IntToStr(Port), Handle);
  if not Result then
    Exit;
  if FPortLock <> 0 then
    CloseHandle(FPortLock);
  FPortLock := Handle;
  FLockedPort := Port;
end;

end.
