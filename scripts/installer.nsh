; Machine-wide install keeps all elevated binaries under Program Files.
!macro customInit
  StrCpy $INSTDIR "$PROGRAMFILES64\Veilnest"
!macroend

!macro customInstall
  DetailPrint "Installing Veilnest VPN engine..."
  nsExec::Exec '"$SYSDIR\WindowsPowerShell\v1.0\powershell.exe" -WindowStyle Hidden -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$INSTDIR\resources\windows-setup.ps1" -InstallDir "$INSTDIR"'
  Pop $0
  ${If} $0 != 0
    MessageBox MB_ICONSTOP "Veilnest could not initialize its VPN service. Installation is incomplete. Please repair the installation." /SD IDOK
    SetErrorLevel 1
    Abort
  ${EndIf}
  ; Refresh only Veilnest's installer-created shortcuts with the new icon resource.
  ; The application identity and executable target stay the same.
  ${If} ${FileExists} "$newStartMenuLink"
    CreateShortCut "$newStartMenuLink" "$appExe" "" "$INSTDIR\resources\tray\Veilnest-brand-v2.ico" 0 "" "" "${APP_DESCRIPTION}"
    WinShell::SetLnkAUMI "$newStartMenuLink" "${APP_ID}"
    System::Call 'shell32::SHChangeNotify(i 0x2000, i 5, w "$newStartMenuLink", p 0)'
  ${EndIf}
  ${If} ${FileExists} "$newDesktopLink"
    CreateShortCut "$newDesktopLink" "$appExe" "" "$INSTDIR\resources\tray\Veilnest-brand-v2.ico" 0 "" "" "${APP_DESCRIPTION}"
    WinShell::SetLnkAUMI "$newDesktopLink" "${APP_ID}"
    System::Call 'shell32::SHChangeNotify(i 0x2000, i 5, w "$newDesktopLink", p 0)'
  ${EndIf}
!macroend

!macro customUnInstall
  ${IfNot} ${isUpdated}
    DetailPrint "Removing Veilnest VPN service..."
    nsExec::Exec '"$SYSDIR\WindowsPowerShell\v1.0\powershell.exe" -WindowStyle Hidden -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$INSTDIR\resources\windows-setup.ps1" -InstallDir "$INSTDIR" -Uninstall'
  Pop $0
    ${If} $0 != 0
      MessageBox MB_ICONSTOP "Veilnest could not safely remove the VPN tunnel. Restart Windows and retry uninstall." /SD IDOK
      SetErrorLevel 1
      Abort
    ${EndIf}
  ${EndIf}
!macroend
