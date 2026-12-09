# Exercise the packaged x64 installer on a clean Windows CI runner.
$ErrorActionPreference='Stop'
$root=Join-Path $env:ProgramFiles 'VeilnestHelper'
$app=Join-Path $env:ProgramFiles 'Veilnest'
$installer=@(Get-ChildItem dist -File -Filter 'Veilnest-*-win-x64.exe')
if($installer.Count -ne 1){throw 'Expected exactly one x64 installer'}
$p=Start-Process -FilePath $installer[0].FullName -ArgumentList '/S' -Wait -PassThru
if($p.ExitCode -ne 0){throw "Installer failed: $($p.ExitCode)"}
try{
  foreach($file in @("$root\tools\wireguard.exe","$root\tools\wg.exe","$root\veilnest-helper.exe","$root\client\helper-token","$root\client\helper-cert.pem","$app\Veilnest.exe")){
    if(-not (Test-Path -LiteralPath $file)){throw "Missing installed component: $file"}
  }
  if((Get-ScheduledTask -TaskName VeilnestHelper).State -ne 'Running'){throw 'Connection service is not running'}
  if(Get-ScheduledTask -TaskName VeilnestHelper -ErrorAction Stop | Where-Object {$_.Principal.UserId -notmatch 'SYSTEM|S-1-5-18'}){throw 'Wrong service identity'}
  if(Get-Service -Name WireGuardManager -ErrorAction SilentlyContinue){throw 'Unexpected standalone WireGuard manager'}
  Write-Host 'Clean-install startup checks passed.'
}finally{
  Get-Process -Name Veilnest -ErrorAction SilentlyContinue | Stop-Process -Force
  $uninstaller=Join-Path $app 'Uninstall Veilnest.exe'
  if(-not (Test-Path -LiteralPath $uninstaller)){throw 'Uninstaller missing'}
  $p=Start-Process -FilePath $uninstaller -ArgumentList '/S' -Wait -PassThru
  if($p.ExitCode -ne 0){throw "Uninstaller failed: $($p.ExitCode)"}
  if((Get-ScheduledTask -TaskName VeilnestHelper -ErrorAction SilentlyContinue) -or (Test-Path -LiteralPath $root)){throw 'Uninstall did not remove the connection service'}
}
