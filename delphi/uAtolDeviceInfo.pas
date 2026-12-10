unit uAtolDeviceInfo;

interface

// getDeviceInfo may return the fields at the root or inside deviceInfo.
function ExtractAtolSerialNumber(const ResponseJson: string): string;

implementation

uses
  System.SysUtils, System.JSON;

function SerialFromObject(Obj: TJSONObject): string;
var
  Value: TJSONValue;
begin
  Result := '';
  Value := Obj.GetValue('serial');
  if (Value is TJSONString) or (Value is TJSONNumber) then
    Result := Trim(Value.Value);
  if Result = '' then
  begin
    Value := Obj.GetValue('serialNumber');
    if (Value is TJSONString) or (Value is TJSONNumber) then
      Result := Trim(Value.Value);
  end;
end;

function ExtractAtolSerialNumber(const ResponseJson: string): string;
var
  Value, DeviceInfo: TJSONValue;
  Root: TJSONObject;
begin
  Result := '';
  Value := TJSONObject.ParseJSONValue(ResponseJson);
  try
    if not (Value is TJSONObject) then
      Exit;
    Root := TJSONObject(Value);
    Result := SerialFromObject(Root);
    if Result <> '' then
      Exit;
    DeviceInfo := Root.GetValue('deviceInfo');
    if DeviceInfo is TJSONObject then
      Result := SerialFromObject(TJSONObject(DeviceInfo));
  finally
    Value.Free;
  end;
end;

end.
