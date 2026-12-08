# Run from a trusted administrator PowerShell. Official WireGuard must already be installed.
param([Parameter(Mandatory=$true)][string]$HelperExe,[Parameter(Mandatory=$true)][string]$ClientUser,[Parameter(Mandatory=$true)][string]$ClientLocalAppData)
$ErrorActionPreference='Stop'
if(-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Administrator required'}
if(-not (Test-Path "$env:ProgramFiles\WireGuard\wireguard.exe")){throw 'Install official WireGuard first'}
$root=Join-Path $env:ProgramFiles 'VeilnestHelper'; if(Test-Path $root){throw 'Helper already exists. Recover/uninstall before reinstalling.'}
New-Item -ItemType Directory -Path $root | Out-Null
& icacls $root /inheritance:r /grant:r '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' | Out-Null; if($LASTEXITCODE -ne 0){throw 'ACL setup failed'}
Copy-Item -LiteralPath $HelperExe -Destination "$root\veilnest-helper.exe"
& "$root\veilnest-helper.exe" init $root; if($LASTEXITCODE -ne 0){throw 'Helper initialization failed'}
$client=Join-Path $ClientLocalAppData 'Veilnest'; New-Item -ItemType Directory -Force -Path $client | Out-Null
# Copy only the TLS public certificate and client credential; the private TLS key stays under Program Files.
Copy-Item "$root\token" "$client\helper-token"; Copy-Item "$root\cert.pem" "$client\helper-cert.pem"
$sid=([Security.Principal.NTAccount]$ClientUser).Translate([Security.Principal.SecurityIdentifier]).Value
foreach($file in @('helper-token','helper-cert.pem')){ & icacls "$client\$file" /inheritance:r /grant:r "*${sid}:R" '*S-1-5-18:F' '*S-1-5-32-544:F' | Out-Null; if($LASTEXITCODE -ne 0){throw 'Client ACL setup failed'} }
$action=New-ScheduledTaskAction -Execute "$root\veilnest-helper.exe" -Argument "serve `"$root`""
$trigger=New-ScheduledTaskTrigger -AtStartup
$settings=New-ScheduledTaskSettingsSet -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1) -ExecutionTimeLimit ([TimeSpan]::Zero) -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
Register-ScheduledTask -TaskName 'VeilnestHelper' -Action $action -Trigger $trigger -Settings $settings -User 'SYSTEM' -RunLevel Highest -Force | Out-Null
Start-ScheduledTask -TaskName 'VeilnestHelper'; Write-Host 'Helper installed. Open Veilnest Settings and check helper.'
