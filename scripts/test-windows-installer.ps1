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
  $task=Get-ScheduledTask -TaskName VeilnestHelper -TaskPath '\' -ErrorAction Stop
  if(-not @($task.Triggers | Where-Object {$_.CimClass.CimClassName -eq 'MSFT_TaskBootTrigger' -and $_.Enabled}).Count){throw 'Missing enabled startup trigger'}
  # Simulate the service lifecycle without rebooting the hosted CI runner.
  Stop-ScheduledTask -TaskName VeilnestHelper -TaskPath '\'
  for($i=0;$i -lt 30;$i++){if(-not (Get-NetTCPConnection -LocalPort 47683 -State Listen -ErrorAction SilentlyContinue)){break};Start-Sleep -Milliseconds 500}
  if(Get-NetTCPConnection -LocalPort 47683 -State Listen -ErrorAction SilentlyContinue){throw 'VPN service failed to stop'}
  Start-ScheduledTask -TaskName VeilnestHelper -TaskPath '\'
  $token=(Get-Content -LiteralPath "$root\client\helper-token" -Raw).Trim()
  if($token -notmatch '^[a-f0-9]{64}
}finally{
  Get-Process -Name Veilnest -ErrorAction SilentlyContinue | Stop-Process -Force
  $uninstaller=Join-Path $app 'Uninstall Veilnest.exe'
  if(-not (Test-Path -LiteralPath $uninstaller)){throw 'Uninstaller missing'}
  $p=Start-Process -FilePath $uninstaller -ArgumentList '/S' -Wait -PassThru
  if($p.ExitCode -ne 0){throw "Uninstaller failed: $($p.ExitCode)"}
  if((Get-ScheduledTask -TaskName VeilnestHelper -ErrorAction SilentlyContinue) -or (Test-Path -LiteralPath $root)){throw 'Uninstall did not remove the connection service'}
}
){throw 'Invalid service credential'}
  $curl=Join-Path $env:SystemRoot 'System32\curl.exe'
  $request=@('url = "https://127.0.0.1:47683/status"','request = "POST"',('cacert = "'+$root.Replace('\','/')+'/client/helper-cert.pem"'),('header = "Authorization: Bearer '+$token+'"'),'header = "Content-Type: application/json"','data = "{}"') -join "`n"
  $ready=$false
  for($i=0;$i -lt 20;$i++){
    $reply=$request | & $curl --config - --silent --fail --max-time 2 --noproxy '*' 2>$null
    if($LASTEXITCODE -eq 0){try{$status=$reply|ConvertFrom-Json;if($status.up -eq $false -and $status.handshake -eq $false){$ready=$true;break}}catch{}}
    Start-Sleep -Milliseconds 500
  }
  if(-not $ready){throw 'VPN service failed authenticated restart check'}
  Write-Host 'Clean-install and service restart checks passed.'
}finally{
  Get-Process -Name Veilnest -ErrorAction SilentlyContinue | Stop-Process -Force
  $uninstaller=Join-Path $app 'Uninstall Veilnest.exe'
  if(-not (Test-Path -LiteralPath $uninstaller)){throw 'Uninstaller missing'}
  $p=Start-Process -FilePath $uninstaller -ArgumentList '/S' -Wait -PassThru
  if($p.ExitCode -ne 0){throw "Uninstaller failed: $($p.ExitCode)"}
  if((Get-ScheduledTask -TaskName VeilnestHelper -ErrorAction SilentlyContinue) -or (Test-Path -LiteralPath $root)){throw 'Uninstall did not remove the connection service'}
}
