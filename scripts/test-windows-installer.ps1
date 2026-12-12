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
  $brand=Join-Path $app 'resources\tray\Veilnest-brand-v2.ico'
  if(-not (Test-Path -LiteralPath $brand)){throw 'Canonical Windows icon missing'}
  if((Get-FileHash -LiteralPath $brand).Hash -ne (Get-FileHash -LiteralPath 'assets\icon.ico').Hash){throw 'Installed brand icon differs from build artwork'}
  $shell=New-Object -ComObject WScript.Shell
  $links=@()
  foreach($folder in @([Environment]::GetFolderPath('CommonPrograms'),[Environment]::GetFolderPath('CommonDesktopDirectory'))){
    if($folder -and (Test-Path -LiteralPath $folder)){$links+=@(Get-ChildItem -LiteralPath $folder -Filter 'Veilnest.lnk' -File -Recurse -ErrorAction SilentlyContinue)}
  }
  if(-not $links.Count){throw 'Veilnest shortcut missing'}
  foreach($link in $links){
    $shortcut=$shell.CreateShortcut($link.FullName)
    if($shortcut.TargetPath -ne "$app\Veilnest.exe"){throw 'Incorrect Veilnest shortcut target'}
    if(($shortcut.IconLocation -split ',')[0] -ne $brand){throw 'Veilnest shortcut does not use canonical artwork'}
  }
  Add-Type -AssemblyName System.Drawing
  $exeIcon=[System.Drawing.Icon]::ExtractAssociatedIcon("$app\Veilnest.exe")
  if(-not $exeIcon){throw 'Executable icon could not be extracted'}
  $exeIcon.Dispose()
  if((Get-ScheduledTask -TaskName VeilnestHelper).State -ne 'Running'){throw 'Connection service is not running'}
  if(Get-ScheduledTask -TaskName VeilnestHelper -ErrorAction Stop | Where-Object {$_.Principal.UserId -notmatch 'SYSTEM|S-1-5-18'}){throw 'Wrong service identity'}
  if(Get-Service -Name WireGuardManager -ErrorAction SilentlyContinue){throw 'Unexpected standalone WireGuard manager'}
  $task=Get-ScheduledTask -TaskName VeilnestHelper -TaskPath '\' -ErrorAction Stop
  if(-not @($task.Triggers | Where-Object {$_.CimClass.CimClassName -eq 'MSFT_TaskBootTrigger' -and $_.Enabled}).Count){throw 'Missing enabled startup trigger'}
  # Wait for Task Scheduler to finish stopping the process, not just for its socket to close.
  Stop-ScheduledTask -TaskName VeilnestHelper -TaskPath '\'
  $stopped=$false
  for($i=0;$i -lt 60;$i++){
    $state=(Get-ScheduledTask -TaskName VeilnestHelper -TaskPath '\').State
    $listener=Get-NetTCPConnection -LocalPort 47683 -State Listen -ErrorAction SilentlyContinue
    if($state -eq 'Ready' -and -not $listener){$stopped=$true;break}
    Start-Sleep -Milliseconds 500
  }
  if(-not $stopped){throw 'VPN service failed to stop and return to Ready state'}
  Start-ScheduledTask -TaskName VeilnestHelper -TaskPath '\'
  # Exercise the actual desktop HTTPS client with the installed certificate and token.
  # Node is already installed on the CI runner. Never disable TLS verification.
  $probe=@'
import {createHelper,waitForHelper} from './main/helper.mjs';
try {
  const helper=createHelper(false);
  const status=await waitForHelper(()=>helper.status(),{attempts:60});
  if(status.up!==false || status.handshake!==false) throw Error('Unexpected tunnel state after restart');
  console.log('Authenticated desktop helper status passed');
  const installed=await helper.shieldStatus();
  if(!installed.supported) throw Error('Shield unavailable in the installed service');
  const active=await helper.shieldSet(3);
  if(!active.running || active.domains<1000000) throw Error('Installed Shield did not start');
  if((await helper.shieldSet(0)).running) throw Error('Installed Shield did not stop');
  console.log('Checking Local Shield status');
  const before=await helper.localShieldStatus();
  if(!before.supported || before.enabled) throw Error('Expected Local Shield disabled on clean CI runner');
  const {lookup}=await import('node:dns/promises');
  const baseline=await lookup('ad.doubleclick.net',{family:4});
  if(baseline.address==='0.0.0.0'||baseline.address.startsWith('127.'))throw Error('Test domain was already blocked before Shield enabled');
  try {
    console.log('Enabling Local Shield');
    const on=await helper.localShieldSet(true);
    if(!on.enabled || on.domains<1) throw Error('Local Shield did not enable');
    console.log('Verifying blocked hostname via system resolver');
    // Windows may report no usable address for an unspecified-address mapping.
    const {readFile}=await import('node:fs/promises');
    const {join}=await import('node:path');
    const hosts=await readFile(join(process.env.SystemRoot,'System32','drivers','etc','hosts'),'utf8');
    if(!hosts.includes('0.0.0.0 ad.doubleclick.net'))throw Error('Managed mapping missing');
    try{
      const blocked=await lookup('ad.doubleclick.net',{family:4});
      if(blocked.address!=='0.0.0.0')throw Error('Windows system resolver returned a routable address');
    }catch(error){if(!['ENOENT','ENOTFOUND','EAI_NODATA'].includes(error.code))throw error;}
    const allowed=await lookup('localhost',{family:4});
    if(allowed.address!=='127.0.0.1')throw Error('Unrelated local name resolution failed');
    if((await helper.status()).up) throw Error('Shield unexpectedly connected a VPN tunnel');
    console.log('Real Windows Local Shield enabled without a VPN; OS resolver verified');
  } finally {
    const off=await helper.localShieldSet(false);
    if(off.enabled) throw Error('Local Shield did not disable');
  }
} catch(error) {
  console.error('Desktop helper / Local Shield probe failed: '+error.message+' ('+(error.code||'no code')+')');
  process.exitCode=1;
}
'@
  $hosts=Join-Path $env:SystemRoot 'System32\drivers\etc\hosts'
  $hostsBefore=(Get-FileHash -LiteralPath $hosts).Hash
  $OutputEncoding=New-Object System.Text.UTF8Encoding($false)
  try {
    $probe | & node --input-type=module
    if($LASTEXITCODE -ne 0){throw 'VPN service failed authenticated restart check'}
  } catch {
    $task=Get-ScheduledTask -TaskName VeilnestHelper -TaskPath '\'
    $info=Get-ScheduledTaskInfo -TaskName VeilnestHelper -TaskPath '\'
    $listening=[bool](Get-NetTCPConnection -LocalPort 47683 -State Listen -ErrorAction SilentlyContinue)
    Write-Host "Helper task state: $($task.State); last task result: $($info.LastTaskResult); listening: $listening"
    throw
  }
  if((Get-FileHash -LiteralPath $hosts).Hash -ne $hostsBefore){throw 'Local Shield did not restore original hosts bytes'}
  # Leave Shield on deliberately: the packaged uninstaller must restore the hosts file.
  $enableProbe=@'
import {createHelper} from './main/helper.mjs';
const state=await createHelper(false).localShieldSet(true);
if(!state.enabled)throw Error('Local Shield did not enable before uninstall');
'@
  $enableProbe | & node --input-type=module
  if($LASTEXITCODE -ne 0){throw 'Could not enable Shield for uninstall test'}
  Write-Host 'Clean-install, service restart and real Local Shield checks passed.'
}finally{
  Get-Process -Name Veilnest -ErrorAction SilentlyContinue | Stop-Process -Force
  $uninstaller=Join-Path $app 'Uninstall Veilnest.exe'
  if(-not (Test-Path -LiteralPath $uninstaller)){throw 'Uninstaller missing'}
  $p=Start-Process -FilePath $uninstaller -ArgumentList '/S' -Wait -PassThru
  if($p.ExitCode -ne 0){throw "Uninstaller failed: $($p.ExitCode)"}
  if((Get-ScheduledTask -TaskName VeilnestHelper -ErrorAction SilentlyContinue) -or (Test-Path -LiteralPath $root)){throw 'Uninstall did not remove the connection service'}
  if($hostsBefore -and (Get-FileHash -LiteralPath $hosts).Hash -ne $hostsBefore){throw 'Uninstall did not restore original hosts bytes'}
}
