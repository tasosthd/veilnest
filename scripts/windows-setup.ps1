# Called by the elevated, machine-wide Veilnest installer. No separate VPN app is installed.
param([Parameter(Mandatory=$true)][string]$InstallDir,[switch]$Uninstall)
$ErrorActionPreference='Stop'
$programFiles=if($env:ProgramW6432){$env:ProgramW6432}else{$env:ProgramFiles}
$root=Join-Path $programFiles 'VeilnestHelper'
$expected=Join-Path $programFiles 'Veilnest'
if(-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Administrator required'}
if([IO.Path]::GetFullPath($InstallDir).TrimEnd('\') -ne $expected.TrimEnd('\')){throw 'Unexpected installation directory'}
$taskName='VeilnestHelper'
$serviceName='WireGuardTunnel$veilnest'
function NoReparse([string]$path){
  if(Test-Path -LiteralPath $path){$item=Get-Item -LiteralPath $path -Force;if($item.Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'Unsafe installation directory or link'}}
}
function Acl([string[]]$arguments){
  & "$env:SystemRoot\System32\icacls.exe" @arguments | Out-Null
  if($LASTEXITCODE -ne 0){throw 'Unable to protect VPN files'}
}
function Protect([string]$path){
  NoReparse $path
  Acl @($path,'/inheritance:r','/grant:r','*S-1-5-18:(OI)(CI)F','*S-1-5-32-544:(OI)(CI)F')
  Acl @($path,'/setowner','*S-1-5-18')
}
function StopHelper {
  $task=Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
  if($task){
    if($task.State -eq 'Running'){Stop-ScheduledTask -TaskName $taskName}
    for($i=0;$i -lt 30;$i++){if((Get-ScheduledTask -TaskName $taskName).State -ne 'Running'){break};Start-Sleep -Milliseconds 300}
    if((Get-ScheduledTask -TaskName $taskName).State -eq 'Running'){throw 'VPN service still running'}
  }
  # Repair orphaned instances from a previous installation even if its task is missing.
  $expectedHelper=Join-Path $root 'veilnest-helper.exe'
  $orphans=@(Get-CimInstance Win32_Process -Filter "Name='veilnest-helper.exe'" | Where-Object {$_.ExecutablePath -and $_.ExecutablePath -eq $expectedHelper})
  foreach($orphan in $orphans){
    $process=Get-Process -Id $orphan.ProcessId -ErrorAction SilentlyContinue
    if($process -and $process.Path -eq $expectedHelper){Stop-Process -InputObject $process -Force; if(-not $process.WaitForExit(5000)){throw 'Previous VPN process did not stop'}}
  }
}
function StopTunnel([string]$engine){
  if(Get-Service -Name $serviceName -ErrorAction SilentlyContinue){
    if(-not (Test-Path -LiteralPath $engine)){throw 'VPN engine missing; cannot verify safe removal'}
    & $engine /uninstalltunnelservice veilnest
    for($i=0;$i -lt 40;$i++){if(-not (Get-Service -Name $serviceName -ErrorAction SilentlyContinue)){break};Start-Sleep -Milliseconds 500}
    if(Get-Service -Name $serviceName -ErrorAction SilentlyContinue){throw 'Veilnest tunnel could not be removed'}
  }
}
function RegisterHelper {
  $action=New-ScheduledTaskAction -Execute "$root\veilnest-helper.exe" -Argument "serve `"$root`""
  $trigger=New-ScheduledTaskTrigger -AtStartup
  $settings=New-ScheduledTaskSettingsSet -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1) -ExecutionTimeLimit ([TimeSpan]::Zero) -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
  Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Settings $settings -User 'SYSTEM' -RunLevel Highest -Force | Out-Null
  $registered=Get-ScheduledTask -TaskName $taskName -TaskPath '\' -ErrorAction Stop
  if($registered.Principal.UserId -notmatch '^(SYSTEM|S-1-5-18|NT AUTHORITY\\SYSTEM)
NoReparse $root
if($Uninstall){
  StopHelper
  $engine=Join-Path $root 'tools\wireguard.exe'
  if(-not (Test-Path -LiteralPath $engine)){$engine=Join-Path $programFiles 'WireGuard\wireguard.exe'}
  StopTunnel $engine
  if(Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue){Unregister-ScheduledTask -TaskName $taskName -Confirm:$false}
  if(Test-Path -LiteralPath $root){Remove-Item -LiteralPath $root -Recurse -Force}
  exit 0
}
NoReparse $InstallDir
NoReparse (Join-Path $InstallDir 'resources')
$arch=if(($env:PROCESSOR_ARCHITEW6432+' '+$env:PROCESSOR_ARCHITECTURE) -match 'ARM64'){'arm64'}else{'x64'}
$resources=Join-Path $InstallDir 'resources'
$binary=Join-Path $resources "native\$arch\veilnest-helper.exe"
$archive=Join-Path $resources "engine\$arch.zip"
if(-not (Test-Path -LiteralPath $binary) -or -not (Test-Path -LiteralPath $archive)){throw 'VPN components missing from installer'}
# Authorize only the interactive Windows user whose session launched setup.
$session=(Get-Process -Id $PID).SessionId
$sids=@(Get-CimInstance Win32_Process -Filter "Name='explorer.exe' AND SessionId=$session" | ForEach-Object {(Invoke-CimMethod -InputObject $_ -MethodName GetOwnerSid).Sid} | Where-Object {$_} | Sort-Object -Unique)
if($sids.Count -gt 1){throw 'Ambiguous interactive user'}
$sid=if($sids.Count -eq 1){$sids[0]}else{[Security.Principal.WindowsIdentity]::GetCurrent().User.Value}
if($sid -notmatch '^S-1-[0-9-]+$'){throw 'Invalid Windows user identity'}
$stage=Join-Path $programFiles ('VeilnestHelper-stage-'+[Guid]::NewGuid().ToString('N'))
$backup=$null
$installed=$false
$stopped=$false
try{
  New-Item -ItemType Directory -Path $stage | Out-Null
  Protect $stage
  New-Item -ItemType Directory -Path "$stage\tools","$stage\client" | Out-Null
  Expand-Archive -LiteralPath $archive -DestinationPath "$stage\tools"
  foreach($name in @('wireguard.exe','wg.exe')){
    $engine=Join-Path "$stage\tools" $name
    $signature=Get-AuthenticodeSignature -LiteralPath $engine
    if($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch '(?i)(^|,\s*)(CN|O)=WireGuard LLC(,|$)'){throw 'VPN engine signature verification failed'}
  }
  Copy-Item -LiteralPath $binary -Destination "$stage\veilnest-helper.exe"
  & "$stage\veilnest-helper.exe" init $stage
  if($LASTEXITCODE -ne 0){throw 'VPN service initialization failed'}
  Copy-Item -LiteralPath "$stage\token" -Destination "$stage\client\helper-token"
  Copy-Item -LiteralPath "$stage\cert.pem" -Destination "$stage\client\helper-cert.pem"
  Acl @($stage,'/setowner','*S-1-5-18','/T')
  Acl @($stage,'/grant',"*${sid}:(RX)")
  Acl @("$stage\client",'/grant',"*${sid}:(RX)")
  foreach($name in @('helper-token','helper-cert.pem')){Acl @("$stage\client\$name",'/grant',"*${sid}:(R)")}
  StopHelper
  $stopped=$true
  StopTunnel "$stage\tools\wireguard.exe"
  if(Test-Path -LiteralPath $root){
    $backup=Join-Path $programFiles ('VeilnestHelper-backup-'+[Guid]::NewGuid().ToString('N'))
    Move-Item -LiteralPath $root -Destination $backup
  }
  Move-Item -LiteralPath $stage -Destination $root
  $installed=$true
  RegisterHelper
  # Verify the authenticated HTTPS endpoint, without bypassing certificate validation.
  $curl=Join-Path $env:SystemRoot 'System32\curl.exe'
  $token=(Get-Content -LiteralPath "$root\token" -Raw).Trim()
  if($token -notmatch '^[a-f0-9]{64}$'){throw 'Invalid service credential'}
  $ready=$false
  for($i=0;$i -lt 20;$i++){
    $result=@("url = `"https://127.0.0.1:47683/status`"","request = `"POST`"","cacert = `"$($root.Replace('\','/'))/cert.pem`"","header = `"Authorization: Bearer $token`"","header = `"Content-Type: application/json`"","data = `"{}`"") -join "`n"
    $reply=$result | & $curl --config - --silent --fail --max-time 2 --noproxy '*' 2>$null
    if($LASTEXITCODE -eq 0){try{$status=$reply|ConvertFrom-Json;if($status.up -eq $false -and $status.handshake -eq $false){$ready=$true;break}}catch{}}
    Start-Sleep -Milliseconds 500
  }
  if(-not $ready){throw 'VPN service did not pass startup check'}
  if($backup){Remove-Item -LiteralPath $backup -Recurse -Force -ErrorAction SilentlyContinue}
  Write-Host 'Veilnest VPN engine and service installed.'
}catch{
  if($installed){
    try{StopHelper;Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction SilentlyContinue;StopTunnel "$root\tools\wireguard.exe";Remove-Item -LiteralPath $root -Recurse -Force}catch{Write-Warning 'Automatic cleanup failed; keep the installation for recovery.'}
  }
  if($backup -and (Test-Path -LiteralPath $backup) -and -not (Test-Path -LiteralPath $root)){Move-Item -LiteralPath $backup -Destination $root;RegisterHelper}
  elseif($stopped -and -not $installed -and (Test-Path -LiteralPath "$root\veilnest-helper.exe")){RegisterHelper}
  throw
}finally{
  if(Test-Path -LiteralPath $stage){Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue}
}
 -or -not @($registered.Triggers | Where-Object {$_.CimClass.CimClassName -eq 'MSFT_TaskBootTrigger' -and $_.Enabled}).Count){throw 'VPN startup task is not correctly registered'}
  Start-ScheduledTask -TaskName $taskName -TaskPath '\'
}
NoReparse $root
if($Uninstall){
  StopHelper
  $engine=Join-Path $root 'tools\wireguard.exe'
  if(-not (Test-Path -LiteralPath $engine)){$engine=Join-Path $programFiles 'WireGuard\wireguard.exe'}
  StopTunnel $engine
  if(Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue){Unregister-ScheduledTask -TaskName $taskName -Confirm:$false}
  if(Test-Path -LiteralPath $root){Remove-Item -LiteralPath $root -Recurse -Force}
  exit 0
}
NoReparse $InstallDir
NoReparse (Join-Path $InstallDir 'resources')
$arch=if(($env:PROCESSOR_ARCHITEW6432+' '+$env:PROCESSOR_ARCHITECTURE) -match 'ARM64'){'arm64'}else{'x64'}
$resources=Join-Path $InstallDir 'resources'
$binary=Join-Path $resources "native\$arch\veilnest-helper.exe"
$archive=Join-Path $resources "engine\$arch.zip"
if(-not (Test-Path -LiteralPath $binary) -or -not (Test-Path -LiteralPath $archive)){throw 'VPN components missing from installer'}
# Authorize only the interactive Windows user whose session launched setup.
$session=(Get-Process -Id $PID).SessionId
$sids=@(Get-CimInstance Win32_Process -Filter "Name='explorer.exe' AND SessionId=$session" | ForEach-Object {(Invoke-CimMethod -InputObject $_ -MethodName GetOwnerSid).Sid} | Where-Object {$_} | Sort-Object -Unique)
if($sids.Count -gt 1){throw 'Ambiguous interactive user'}
$sid=if($sids.Count -eq 1){$sids[0]}else{[Security.Principal.WindowsIdentity]::GetCurrent().User.Value}
if($sid -notmatch '^S-1-[0-9-]+$'){throw 'Invalid Windows user identity'}
$stage=Join-Path $programFiles ('VeilnestHelper-stage-'+[Guid]::NewGuid().ToString('N'))
$backup=$null
$installed=$false
$stopped=$false
try{
  New-Item -ItemType Directory -Path $stage | Out-Null
  Protect $stage
  New-Item -ItemType Directory -Path "$stage\tools","$stage\client" | Out-Null
  Expand-Archive -LiteralPath $archive -DestinationPath "$stage\tools"
  foreach($name in @('wireguard.exe','wg.exe')){
    $engine=Join-Path "$stage\tools" $name
    $signature=Get-AuthenticodeSignature -LiteralPath $engine
    if($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch '(?i)(^|,\s*)(CN|O)=WireGuard LLC(,|$)'){throw 'VPN engine signature verification failed'}
  }
  Copy-Item -LiteralPath $binary -Destination "$stage\veilnest-helper.exe"
  & "$stage\veilnest-helper.exe" init $stage
  if($LASTEXITCODE -ne 0){throw 'VPN service initialization failed'}
  Copy-Item -LiteralPath "$stage\token" -Destination "$stage\client\helper-token"
  Copy-Item -LiteralPath "$stage\cert.pem" -Destination "$stage\client\helper-cert.pem"
  Acl @($stage,'/setowner','*S-1-5-18','/T')
  Acl @($stage,'/grant',"*${sid}:(RX)")
  Acl @("$stage\client",'/grant',"*${sid}:(RX)")
  foreach($name in @('helper-token','helper-cert.pem')){Acl @("$stage\client\$name",'/grant',"*${sid}:(R)")}
  StopHelper
  $stopped=$true
  StopTunnel "$stage\tools\wireguard.exe"
  if(Test-Path -LiteralPath $root){
    $backup=Join-Path $programFiles ('VeilnestHelper-backup-'+[Guid]::NewGuid().ToString('N'))
    Move-Item -LiteralPath $root -Destination $backup
  }
  Move-Item -LiteralPath $stage -Destination $root
  $installed=$true
  RegisterHelper
  # Verify the authenticated HTTPS endpoint, without bypassing certificate validation.
  $curl=Join-Path $env:SystemRoot 'System32\curl.exe'
  $token=(Get-Content -LiteralPath "$root\token" -Raw).Trim()
  if($token -notmatch '^[a-f0-9]{64}$'){throw 'Invalid service credential'}
  $ready=$false
  for($i=0;$i -lt 20;$i++){
    $result=@("url = `"https://127.0.0.1:47683/status`"","request = `"POST`"","cacert = `"$($root.Replace('\','/'))/cert.pem`"","header = `"Authorization: Bearer $token`"","header = `"Content-Type: application/json`"","data = `"{}`"") -join "`n"
    $reply=$result | & $curl --config - --silent --fail --max-time 2 --noproxy '*' 2>$null
    if($LASTEXITCODE -eq 0){try{$status=$reply|ConvertFrom-Json;if($status.up -eq $false -and $status.handshake -eq $false){$ready=$true;break}}catch{}}
    Start-Sleep -Milliseconds 500
  }
  if(-not $ready){throw 'VPN service did not pass startup check'}
  if($backup){Remove-Item -LiteralPath $backup -Recurse -Force -ErrorAction SilentlyContinue}
  Write-Host 'Veilnest VPN engine and service installed.'
}catch{
  if($installed){
    try{StopHelper;Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction SilentlyContinue;StopTunnel "$root\tools\wireguard.exe";Remove-Item -LiteralPath $root -Recurse -Force}catch{Write-Warning 'Automatic cleanup failed; keep the installation for recovery.'}
  }
  if($backup -and (Test-Path -LiteralPath $backup) -and -not (Test-Path -LiteralPath $root)){Move-Item -LiteralPath $backup -Destination $root;RegisterHelper}
  elseif($stopped -and -not $installed -and (Test-Path -LiteralPath "$root\veilnest-helper.exe")){RegisterHelper}
  throw
}finally{
  if(Test-Path -LiteralPath $stage){Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue}
}
