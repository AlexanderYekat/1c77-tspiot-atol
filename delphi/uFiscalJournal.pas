unit uFiscalJournal;

interface

uses
  System.SysUtils, System.Classes, System.IOUtils, System.JSON, Winapi.Windows;

type
  TFiscalJournal = class
  private
    FDirectory, FIdentity: string;
    function ReceiptFile(const ReceiptId: string): string;
    procedure WriteDurably(const Name, Text: string; Replace: Boolean);
  public
    constructor Create(const SettingsFile: string);
    function Identity: string;
    function Lookup(const ReceiptId: string): TJSONObject;
    procedure BeginFiscalization(const ReceiptId, Digest: string);
    procedure Complete(const ReceiptId, Digest, Reply: string);
  end;

implementation

function NewId: string;
var
  Id: TGUID;
begin
  if CreateGUID(Id) <> 0 then
    raise Exception.Create('Не удалось создать идентификатор журнала ККТ');
  Result := LowerCase(Copy(GUIDToString(Id), 2, 36));
end;

function CanonicalId(const Value: string): string;
var
  Id: TGUID;
begin
  try
    Id := StringToGUID('{' + Value + '}');
  except
    on E: EConvertError do
      raise Exception.Create('Некорректный идентификатор фискального запроса');
  end;
  if not SameText(Value, Copy(GUIDToString(Id), 2, 36)) then
    raise Exception.Create('Некорректный идентификатор фискального запроса');
  Result := LowerCase(Copy(GUIDToString(Id), 2, 36));
end;

constructor TFiscalJournal.Create(const SettingsFile: string);
begin
  inherited Create;
  FDirectory := ChangeFileExt(ExpandFileName(SettingsFile), '.receipts');
end;

procedure TFiscalJournal.WriteDurably(const Name, Text: string; Replace: Boolean);
var
  Temp: string;
  Bytes: TBytes;
  Stream: TFileStream;
  Flags: DWORD;
begin
  Temp := Name + '.' + NewId + '.tmp';
  try
    Bytes := TEncoding.UTF8.GetBytes(Text);
    Stream := TFileStream.Create(Temp, fmCreate or fmShareExclusive);
    try
      if Length(Bytes) > 0 then Stream.WriteBuffer(Bytes[0], Length(Bytes));
      if not FlushFileBuffers(Stream.Handle) then RaiseLastOSError;
    finally
      Stream.Free;
    end;
    Flags := MOVEFILE_WRITE_THROUGH;
    if Replace then Flags := Flags or MOVEFILE_REPLACE_EXISTING;
    if not MoveFileEx(PChar(Temp), PChar(Name), Flags) then RaiseLastOSError;
  finally
    if FileExists(Temp) then System.SysUtils.DeleteFile(Temp);
  end;
end;

function TFiscalJournal.Identity: string;
var
  Name: string;
begin
  TDirectory.CreateDirectory(FDirectory);
  Name := TPath.Combine(FDirectory, 'journal.id');
  if not TFile.Exists(Name) then
  begin
    if FIdentity <> '' then raise Exception.Create('Потерян журнал фискальных запросов');
    WriteDurably(Name, NewId, False);
  end;
  Result := CanonicalId(Trim(TFile.ReadAllText(Name, TEncoding.UTF8)));
  if (FIdentity <> '') and (Result <> FIdentity) then
    raise Exception.Create('Подменён журнал фискальных запросов');
  FIdentity := Result;
end;

function TFiscalJournal.ReceiptFile(const ReceiptId: string): string;
begin
  Result := TPath.Combine(FDirectory, CanonicalId(ReceiptId) + '.json');
end;

function TFiscalJournal.Lookup(const ReceiptId: string): TJSONObject;
var
  Name: string;
  Parsed: TJSONValue;
begin
  Name := ReceiptFile(ReceiptId);
  if not TFile.Exists(Name) then Exit(nil);
  Parsed := TJSONObject.ParseJSONValue(TFile.ReadAllText(Name, TEncoding.UTF8));
  if not (Parsed is TJSONObject) then
  begin
    Parsed.Free;
    raise Exception.Create('Повреждена запись фискального запроса. Требуется сверка с ФН.');
  end;
  Result := TJSONObject(Parsed);
end;

procedure TFiscalJournal.BeginFiscalization(const ReceiptId, Digest: string);
begin
  // A crash before recording the reply leaves a durable unknown outcome.
  WriteDurably(ReceiptFile(ReceiptId), '{"state":"submitted","digest":"' + Digest + '"}', False);
end;

procedure TFiscalJournal.Complete(const ReceiptId, Digest, Reply: string);
begin
  WriteDurably(ReceiptFile(ReceiptId), '{"state":"completed","digest":"' + Digest +
    '","reply":' + Reply + '}', True);
end;

end.
