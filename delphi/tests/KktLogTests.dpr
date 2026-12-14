program KktLogTests;

{$APPTYPE CONSOLE}

uses
  System.SysUtils, System.Classes, System.DateUtils, System.IOUtils,
  System.IniFiles, System.Zip, uKktLog in '..\uKktLog.pas';

procedure Check(Value: Boolean; const MessageText: string);
begin
  if not Value then raise Exception.Create(MessageText);
end;

function Entry(Stamp: TDateTime; const Text: string): string;
begin
  Result := FormatDateTime('yyyy-mm-dd hh:nn:ss.zzz', Stamp) + ' [INFO] ' + Text + sLineBreak;
end;

procedure Run;
var
  Dir, LogName, ForeignName, Archive, Contents, Mark, Receipt: string;
  Settings: TMemIniFile;
  Logger: TKktLogger;
  Zip: TZipFile;
  Data: TBytes;
  Cutoff: TDateTime;
begin
  Dir := TPath.Combine(TPath.GetTempPath, TGUID.NewGuid.ToString);
  TDirectory.CreateDirectory(Dir);
  LogName := TPath.Combine(Dir, 'custom.log');
  ForeignName := TPath.Combine(Dir, 'other.log');
  Archive := TPath.Combine(Dir, 'support.zip');
  Settings := TMemIniFile.Create('');
  try
    Cutoff := IncDay(Now, -10);
    TFile.WriteAllText(LogName, Entry(IncMinute(Cutoff, -1), 'expired') + 'old body' + sLineBreak +
      Entry(IncMinute(Cutoff, 1), 'retained') + 'recent body' + sLineBreak, TEncoding.UTF8);
    TFile.WriteAllText(ForeignName, 'other application');
    Settings.WriteString('Log', 'Path', LogName);
    Settings.WriteInteger('Log', 'MaxBodyLen', 20);
    Logger := TKktLogger.Create(Settings, LogName);
    try
      Logger.LogInfo('appended');
      Mark := '010460000000000021TEST' + '\u001d' + '91TEST92FULLCODE';
      Receipt := '{"items":[{"name":"Обувь","mark":"' + Mark + '","price":125}],"payments":[{"sum":125}]}';
      Logger.LogHttp('POST', '/check-marks', '{"mark":"' + Mark + '"}', '{"result":1,"accepted":true}');
      Logger.LogHttp('POST', '/print-check', Receipt, '{"result":1,"fiscalDocumentNumber":123}');
      Logger.LogHttp('POST', '/print-check',
        '{"clientInfo":{"emailOrPhone":"buyer@example.org","name":"PrivateName","vatin":"0012345678",' +
        '"address":"PrivateAddress"},"electronically":true,"items":[{"mark":"MARK-AFTER-CLIENT"}]}',
        '{"result":1}');
      Logger.LogHttp('POST', '/print-check', '{"clientInfo":{"emailOrPhone":"partial@example.org"', '{"result":0}');
      Contents := TFile.ReadAllText(LogName, TEncoding.UTF8);
      Check(not Contents.Contains('example.org') and not Contents.Contains('PrivateName') and
        not Contents.Contains('0012345678') and not Contents.Contains('PrivateAddress'), 'buyer data in log');
      Check(Contents.Contains('"electronically":true') and Contents.Contains('MARK-AFTER-CLIENT'),
        'receipt details missing after client redaction');
      Check(not Contents.Contains('expired') and not Contents.Contains('old body'), 'expired record on disk');
      Check(Contents.Contains('retained') and Contents.Contains('recent body') and
        Contents.Contains('appended'), 'recent records missing on disk');
      TFile.AppendAllText(LogName, Entry(IncDay(Cutoff, -1), 'late old entry'), TEncoding.UTF8);
      TFile.WriteAllText(Archive, 'previous archive');
      Logger.SaveArchive(Archive);
      Zip := TZipFile.Create;
      try
        Zip.Open(Archive, zmRead);
        Check((Zip.FileCount = 1) and (Zip.FileNames[0] = 'custom.log'), 'unexpected ZIP members');
        Zip.Read('custom.log', Data);
        Contents := TEncoding.UTF8.GetString(Data);
        Check(not Contents.Contains('example.org') and Contents.Contains('MARK-AFTER-CLIENT'),
          'customer redaction in support archive');
        Check(Contents.Contains('recent body') and Contents.Contains('appended') and
          not Contents.Contains('late old entry'), 'wrong archive contents');
        Check(Contents.Contains('POST /check-marks | body={"mark":"' + Mark + '"}') and
          Contents.Contains(Receipt) and Contents.Contains('"fiscalDocumentNumber":123'), 'incomplete mark or receipt');
      finally
        Zip.Free;
      end;
      Check(TFile.ReadAllText(ForeignName) = 'other application', 'foreign log changed');
    finally
      Logger.Free;
    end;
  finally
    Settings.Free;
    DeleteFile(Archive);
    DeleteFile(LogName);
    DeleteFile(ForeignName);
    RemoveDir(Dir);
  end;
end;

begin
  try
    Run;
    Writeln('KktLogTests passed');
  except
    on E: Exception do
    begin
      Writeln(E.Message);
      ExitCode := 1;
    end;
  end;
end.
