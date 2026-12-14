program AtolReceiptClientTests;

{$APPTYPE CONSOLE}

uses
  System.SysUtils, System.JSON,
  uAtolReceiptClient in '..\uAtolReceiptClient.pas';

procedure Run;
var
  Client: TAtolReceiptClient;

  procedure Check(const Input, Expected: string; const ErrorField: string = '');
  var
    Request, Job, ExpectedJob: TJSONObject;
    Error: string;
  begin
    Request := TJSONObject.ParseJSONValue(Input) as TJSONObject;
    try
      if Request = nil then raise Exception.Create('Invalid input fixture');
      Error := Client.ReadFrom(Request);
    finally
      Request.Free;
    end;
    if ErrorField <> '' then
    begin
      if Pos(ErrorField, Error) = 0 then
        raise Exception.Create('Expected rejection of ' + ErrorField);
      Exit;
    end;
    if Error <> '' then raise Exception.Create(Error);
    Job := TJSONObject.Create;
    try
      Client.AddTo(Job);
      ExpectedJob := TJSONObject.ParseJSONValue(Expected) as TJSONObject;
      try
        if Job.ToJSON <> ExpectedJob.ToJSON then
          raise Exception.CreateFmt('Expected %s, got %s', [Expected, Job.ToJSON]);
      finally
        ExpectedJob.Free;
      end;
    finally
      Job.Free;
    end;
  end;

begin
  Check('{"type":"sell","electronically":true,"clientInfo":{"emailOrPhone":" +70000000000 "}}',
    '{"electronically":true,"clientInfo":{"emailOrPhone":"+70000000000"}}');
  Check('{"type":"sellReturn","electronically":false,"clientInfo":{"emailOrPhone":"buyer@example.org"}}',
    '{"electronically":false,"clientInfo":{"emailOrPhone":"buyer@example.org"}}');
  Check('{"clientInfo":{"name":"ООО \"Пример\"","vatin":"0012345678","address":"г. Екатеринбург"}}',
    '{"clientInfo":{"name":"ООО \"Пример\"","vatin":"0012345678","address":"г. Екатеринбург"}}');
  Check('{"clientInfo":{"emailOrPhone":"buyer@example.org"}}',
    '{"clientInfo":{"emailOrPhone":"buyer@example.org"}}');
  Check('{"payments":[{"type":"electronically","sum":100}]}', '{}');
  Check('{"electronically":false,"clientInfo":{"emailOrPhone":"  ","name":null}}',
    '{"electronically":false}');
  Check('{"electronically":true}', '{"electronically":true}');
  Check('{"electronically":null,"clientInfo":null}', '{}');
  Check('{"electronically":"false"}', '', 'electronically');
  Check('{"clientInfo":[]}', '', 'clientInfo');
  Check('{"clientInfo":{"vatin":123}}', '', 'clientInfo.vatin');
  Check('{}', '{}');
end;

begin
  try
    Run;
    Writeln('AtolReceiptClientTests passed');
  except
    on E: Exception do
    begin
      Writeln(E.Message);
      ExitCode := 1;
    end;
  end;
end.
