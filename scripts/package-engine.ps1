# Download the pinned, officially signed binaries at build time only.
$ErrorActionPreference='Stop'
Set-Location (Join-Path $PSScriptRoot '..')
$version='1.1.1'
$dest=Join-Path (Get-Location).Path 'engine-dist'
New-Item -ItemType Directory -Force $dest | Out-Null
function Assert-WireGuardSignature([string]$path){
  $signature=Get-AuthenticodeSignature -LiteralPath $path
  if($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch '(?i)(^|,\s*)(CN|O)=WireGuard LLC(,|$)'){
    throw "Invalid WireGuard publisher signature: $([IO.Path]::GetFileName($path))"
  }
}
foreach($entry in @(@{upstream='amd64';local='x64'},@{upstream='arm64';local='arm64'})){
  $scratch=Join-Path ([IO.Path]::GetTempPath()) ('veilnest-engine-'+[Guid]::NewGuid().ToString('N'))
  New-Item -ItemType Directory $scratch | Out-Null
  try{
    $msi=Join-Path $scratch 'engine.msi'
    Invoke-WebRequest -UseBasicParsing -Uri "https://download.wireguard.com/windows-client/wireguard-$($entry.upstream)-$version.msi" -OutFile $msi
    Assert-WireGuardSignature $msi
    $extracted=Join-Path $scratch 'extract'
    $p=Start-Process -FilePath "$env:SystemRoot\System32\msiexec.exe" -ArgumentList "/a `"$msi`" /qn TARGETDIR=`"$extracted`"" -Wait -PassThru
    if($p.ExitCode -notin @(0,3010)){throw "WireGuard extraction failed: $($p.ExitCode)"}
    $files=@()
    foreach($name in @('wireguard.exe','wg.exe')){
      $matches=@(Get-ChildItem -LiteralPath $extracted -Recurse -File -Filter $name)
      if($matches.Count -ne 1){throw "Missing or ambiguous $name"}
      Assert-WireGuardSignature $matches[0].FullName
      $files+=$matches[0].FullName
    }
    Compress-Archive -LiteralPath $files -DestinationPath (Join-Path $dest ($entry.local+'.zip')) -Force
  }finally{Remove-Item -LiteralPath $scratch -Recurse -Force}
}
