unit uAtolReceiptClient;

interface

uses
  System.JSON;

type
  // Электронный чек и контакт покупателя задаются независимо.
  TAtolReceiptClient = record
  private
    FHasElectronically, FElectronically: Boolean;
    FEmailOrPhone, FName, FVatin, FAddress: string;
  public
    function ReadFrom(Req: TJSONObject): string;
    procedure AddTo(Job: TJSONObject);
  end;

implementation

uses
  System.SysUtils;

function TAtolReceiptClient.ReadFrom(Req: TJSONObject): string;
var
  Flag, Info: TJSONValue;

  function ReadField(const Key: string; out Text: string): Boolean;
  var
    Field: TJSONValue;
  begin
    Field := TJSONObject(Info).GetValue(Key);
    if (Field = nil) or (Field is TJSONNull) then
      Exit(True);
    // Нужна именно строка, чтобы сохранить плюс в телефоне и ведущие нули ИНН.
    Result := Field.ClassType = TJSONString;
    if Result then
      Text := Trim(Field.Value);
  end;

begin
  Self := Default(TAtolReceiptClient);
  Result := '';
  Flag := Req.GetValue('electronically');
  if (Flag <> nil) and not (Flag is TJSONNull) then
  begin
    if not (Flag is TJSONBool) then
      Exit('Поле electronically должно содержать true или false');
    FHasElectronically := True;
    FElectronically := TJSONBool(Flag).AsBoolean;
  end;

  Info := Req.GetValue('clientInfo');
  if (Info = nil) or (Info is TJSONNull) then Exit;
  if not (Info is TJSONObject) then
    Exit('clientInfo должен быть объектом');
  if not ReadField('emailOrPhone', FEmailOrPhone) then
    Exit('clientInfo.emailOrPhone должен быть строкой');
  if not ReadField('name', FName) then
    Exit('clientInfo.name должен быть строкой');
  if not ReadField('vatin', FVatin) then
    Exit('clientInfo.vatin должен быть строкой');
  if not ReadField('address', FAddress) then
    Exit('clientInfo.address должен быть строкой');
end;

procedure TAtolReceiptClient.AddTo(Job: TJSONObject);
var
  Info: TJSONObject;
begin
  if FHasElectronically then
    Job.AddPair('electronically', TJSONBool.Create(FElectronically));

  if (FEmailOrPhone = '') and (FName = '') and (FVatin = '') and (FAddress = '') then
    Exit;
  Info := TJSONObject.Create;
  Job.AddPair('clientInfo', Info);
  if FEmailOrPhone <> '' then Info.AddPair('emailOrPhone', FEmailOrPhone);
  if FName <> '' then Info.AddPair('name', FName);
  if FVatin <> '' then Info.AddPair('vatin', FVatin);
  if FAddress <> '' then Info.AddPair('address', FAddress);
end;

end.
