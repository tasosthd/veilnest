; Machine-wide install keeps all elevated binaries under Program Files.
!macro customInit
  StrCpy $INSTDIR "$PROGRAMFILES64\Veilnest"
!macroend

!macro customInstall
  DetailPrint "Installing Veilnest VPN engine..."
  ExecWait '"$SYSDIR\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$INSTDIR\resources\windows-setup.ps1" -InstallDir "$INSTDIR"' $0
  ${If} $0 != 0
    MessageBox MB_ICONSTOP "Veilnest could not initialize its VPN service. Installation is incomplete. Please repair the installation." /SD IDOK
    SetErrorLevel 1
    Abort
  ${EndIf}
!macroend

!macro customUnInstall
  ${IfNot} ${isUpdated}
    DetailPrint "Removing Veilnest VPN service..."
    ExecWait '"$SYSDIR\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$INSTDIR\resources\windows-setup.ps1" -InstallDir "$INSTDIR" -Uninstall' $0
    ${If} $0 != 0
      MessageBox MB_ICONSTOP "Veilnest could not safely remove the VPN tunnel. Restart Windows and retry uninstall." /SD IDOK
      SetErrorLevel 1
      Abort
    ${EndIf}
  ${EndIf}
!macroend
