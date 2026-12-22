Unicode true
RequestExecutionLevel user

!include "MUI2.nsh"
!define MUI_ICON "..\game\icon.ico"
!define MUI_UNICON "..\game\icon.ico"
!define PRODUCT_NAME "Skybreak"
!define PRODUCT_VERSION "1.2.0"
!define PRODUCT_KEY "Software\Skybreak"
!define UNINSTALL_KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\Skybreak"

Name "${PRODUCT_NAME} ${PRODUCT_VERSION}"
OutFile "..\build\Skybreak-Setup.exe"
VIProductVersion "1.2.0.0"
VIAddVersionKey "ProductName" "${PRODUCT_NAME}"
VIAddVersionKey "ProductVersion" "${PRODUCT_VERSION}"
VIAddVersionKey "FileVersion" "1.2.0.0"
VIAddVersionKey "FileDescription" "Skybreak Windows Installer"
VIAddVersionKey "LegalCopyright" "Project originals all rights reserved. See LICENSE.txt."
InstallDir "$LOCALAPPDATA\Programs\Skybreak"
InstallDirRegKey HKCU "${PRODUCT_KEY}" "InstallDir"
ShowInstDetails show
ShowUnInstDetails show
SetCompressor /SOLID lzma
SetDatablockOptimize on

!define MUI_ABORTWARNING
!define MUI_FINISHPAGE_RUN "$INSTDIR\Skybreak.exe"
!define MUI_FINISHPAGE_RUN_TEXT "Launch Skybreak"

!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES

!insertmacro MUI_LANGUAGE "English"

Section "Skybreak" SEC_GAME
  SectionIn RO
  SetOutPath "$INSTDIR"
  File "..\build\Skybreak.exe"
  File "..\docs\Installed-Guide.txt"
  File "..\LICENSE.txt"

  CreateDirectory "$INSTDIR\docs"
  SetOutPath "$INSTDIR\docs"
  File "..\docs\Third-Party-Notices.txt"
  File "..\docs\Godot-LICENSE.txt"
  File "..\docs\Godot-COPYRIGHT.txt"
  File "..\game\fonts\Barlow-OFL.txt"
  File "..\game\fonts\Body-OFL.txt"
  File "..\game\fonts\Mono-OFL.txt"

  CreateDirectory "$SMPROGRAMS\Skybreak"
  CreateShortcut "$SMPROGRAMS\Skybreak\Skybreak.lnk" "$INSTDIR\Skybreak.exe" "" "$INSTDIR\Skybreak.exe" 0
  CreateShortcut "$SMPROGRAMS\Skybreak\Getting started.lnk" "$INSTDIR\Installed-Guide.txt"
  CreateShortcut "$SMPROGRAMS\Skybreak\Uninstall Skybreak.lnk" "$INSTDIR\Uninstall.exe"

  WriteUninstaller "$INSTDIR\Uninstall.exe"
  WriteRegStr HKCU "${PRODUCT_KEY}" "InstallDir" "$INSTDIR"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "DisplayName" "Skybreak"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "DisplayVersion" "${PRODUCT_VERSION}"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "Publisher" "Skybreak project"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "UninstallString" '"$INSTDIR\Uninstall.exe"'
  WriteRegDWORD HKCU "${UNINSTALL_KEY}" "NoModify" 1
  WriteRegDWORD HKCU "${UNINSTALL_KEY}" "NoRepair" 1
SectionEnd

Section "Uninstall"
  DeleteRegKey HKCU "${UNINSTALL_KEY}"
  DeleteRegKey HKCU "${PRODUCT_KEY}"
  Delete "$SMPROGRAMS\Skybreak\Skybreak.lnk"
  Delete "$SMPROGRAMS\Skybreak\Getting started.lnk"
  Delete "$SMPROGRAMS\Skybreak\Uninstall Skybreak.lnk"
  RMDir "$SMPROGRAMS\Skybreak"
  Delete "$INSTDIR\docs\Third-Party-Notices.txt"
  Delete "$INSTDIR\docs\Godot-LICENSE.txt"
  Delete "$INSTDIR\docs\Godot-COPYRIGHT.txt"
  Delete "$INSTDIR\docs\Barlow-OFL.txt"
  Delete "$INSTDIR\docs\Body-OFL.txt"
  Delete "$INSTDIR\docs\Mono-OFL.txt"
  RMDir "$INSTDIR\docs"
  Delete "$INSTDIR\Installed-Guide.txt"
  Delete "$INSTDIR\LICENSE.txt"
  Delete "$INSTDIR\Skybreak.exe"
  Delete "$INSTDIR\Uninstall.exe"
  RMDir "$INSTDIR"
SectionEnd
