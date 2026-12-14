program kktserverindyProject;

uses
  Vcl.Forms,
  kktserverindy in 'kktserverindy.pas' {kktServerIndyForm},
  uFormSettings in 'uFormSettings.pas' {FormSettings},
  uHttpServerFmu in 'uHttpServerFmu.pas',
  uVariantPrint in 'uVariantPrint.pas',
  uAtolReceiptClient in 'uAtolReceiptClient.pas',
  uFiscalJournal in 'uFiscalJournal.pas',
  uKktLog in 'uKktLog.pas',
  uAppInstance in 'uAppInstance.pas';

{$R *.res}

begin
  Application.Initialize;
  // Второй экземпляр — только со своим каталогом/файлом настроек и портом
  if not TAppInstance.Acquire(TFormSettings.GetSettingsFileName,
    TFormSettings.GetHttpPort(nil)) then
    Exit;
  Application.MainFormOnTaskbar := True;
  Application.CreateForm(TkktServerIndyForm, kktServerIndyForm);
  Application.Run;
end.
