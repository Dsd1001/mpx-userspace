Unicode true
!include "MUI2.nsh"
!include "LogicLib.nsh"

!ifndef VERSION
!define VERSION "dev"
!endif

!define PRODUCT_NAME "MPX Userspace"
!define PRODUCT_PUBLISHER "MPX Userspace contributors"
!define PRODUCT_EXE "MPX-Userspace.exe"
!define ENGINE_EXE "mpx-engine.exe"
!define UNINSTALL_KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\MPX Userspace"

Name "${PRODUCT_NAME} ${VERSION}"
OutFile "build\bin\MPX-Userspace-${VERSION}-Windows-Setup.exe"
InstallDir "$LOCALAPPDATA\Programs\MPX Userspace"
InstallDirRegKey HKCU "Software\MPX Userspace" "InstallDir"
RequestExecutionLevel user
ShowInstDetails nevershow
ShowUninstDetails nevershow
SetCompressor /SOLID lzma
; The app only runs with the engine it was built with. Never offer "Ignore",
; which would keep an old engine next to a new app.
AllowSkipFiles off

!define MUI_ABORTWARNING
!define MUI_ICON "${NSISDIR}\Contrib\Graphics\Icons\modern-install.ico"
!define MUI_UNICON "${NSISDIR}\Contrib\Graphics\Icons\modern-uninstall.ico"
!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "SimpChinese"
!insertmacro MUI_LANGUAGE "English"

LangString STILL_RUNNING ${LANG_SIMPCHINESE} "MPX Userspace 仍在运行，无法更新文件。$\r$\n请在托盘图标中退出 MPX Userspace，然后点击“重试”。"
LangString STILL_RUNNING ${LANG_ENGLISH} "MPX Userspace is still running and its files cannot be updated.$\r$\nQuit it from the tray icon, then choose Retry."

; Sets $3 to 1 when an existing file cannot be written.
!macro CHECK_WRITABLE FILE
  ${If} ${FileExists} "$INSTDIR\${FILE}"
    ClearErrors
    FileOpen $2 "$INSTDIR\${FILE}" a
    ${If} ${Errors}
      StrCpy $3 1
    ${Else}
      FileClose $2
    ${EndIf}
  ${EndIf}
!macroend

; Stop the app before the engine, or the app would start the engine again.
; Go on only when Windows has released both files.
!macro CLOSE_RUNNING_APP UN
Function ${UN}CloseRunningApp
  ${Do}
    StrCpy $4 0
    ${Do}
      nsExec::ExecToStack 'taskkill /IM "${PRODUCT_EXE}" /F'
      Pop $0
      Pop $1
      nsExec::ExecToStack 'taskkill /IM "${ENGINE_EXE}" /F'
      Pop $0
      Pop $1
      StrCpy $3 0
      !insertmacro CHECK_WRITABLE "${PRODUCT_EXE}"
      !insertmacro CHECK_WRITABLE "${ENGINE_EXE}"
      ${If} $3 = 0
        ClearErrors
        Return
      ${EndIf}
      Sleep 500
      IntOp $4 $4 + 1
    ${LoopUntil} $4 >= 20
    ${If} ${Cmd} `MessageBox MB_RETRYCANCEL|MB_ICONEXCLAMATION "$(STILL_RUNNING)" /SD IDCANCEL IDCANCEL`
      SetErrorLevel 2
      Abort
    ${EndIf}
  ${Loop}
FunctionEnd
!macroend
!insertmacro CLOSE_RUNNING_APP ""
!insertmacro CLOSE_RUNNING_APP "un."

Section "MPX Userspace" SEC_MAIN
  SetShellVarContext current
  SetOutPath "$INSTDIR"

  Call CloseRunningApp

  File "build\bin\${PRODUCT_EXE}"
  File "build\bin\${ENGINE_EXE}"
  File "build\bin\MPX-Userspace.BUILDINFO"
  WriteUninstaller "$INSTDIR\Uninstall.exe"

  WriteRegStr HKCU "Software\MPX Userspace" "InstallDir" "$INSTDIR"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "DisplayName" "${PRODUCT_NAME}"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "DisplayVersion" "${VERSION}"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "Publisher" "${PRODUCT_PUBLISHER}"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "DisplayIcon" "$INSTDIR\${PRODUCT_EXE}"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "UninstallString" '"$INSTDIR\Uninstall.exe"'
  WriteRegDWORD HKCU "${UNINSTALL_KEY}" "NoModify" 1
  WriteRegDWORD HKCU "${UNINSTALL_KEY}" "NoRepair" 1

  CreateDirectory "$SMPROGRAMS\MPX Userspace"
  CreateShortcut "$SMPROGRAMS\MPX Userspace\MPX Userspace.lnk" "$INSTDIR\${PRODUCT_EXE}"
  CreateShortcut "$SMPROGRAMS\MPX Userspace\Uninstall.lnk" "$INSTDIR\Uninstall.exe"
SectionEnd

Section "Uninstall"
  SetShellVarContext current
  Call un.CloseRunningApp

  Delete "$INSTDIR\${PRODUCT_EXE}"
  Delete "$INSTDIR\${ENGINE_EXE}"
  Delete "$INSTDIR\MPX-Userspace.BUILDINFO"
  Delete "$INSTDIR\Uninstall.exe"
  RMDir "$INSTDIR"
  Delete "$SMPROGRAMS\MPX Userspace\MPX Userspace.lnk"
  Delete "$SMPROGRAMS\MPX Userspace\Uninstall.lnk"
  RMDir "$SMPROGRAMS\MPX Userspace"

  ; Remove login-start registration but deliberately keep %APPDATA% settings,
  ; DPAPI ciphertext so reinstall/upgrade does not destroy user config.
  DeleteRegValue HKCU "Software\Microsoft\Windows\CurrentVersion\Run" "MPX Userspace"
  DeleteRegKey HKCU "Software\MPX Userspace"
  DeleteRegKey HKCU "${UNINSTALL_KEY}"
SectionEnd
