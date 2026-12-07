; GM Inventory — Windows installer (Inno Setup 6)
;
; Build the Flutter release bundle first:
;   flutter build windows --release
;
; Then compile this script:
;   ISCC.exe windows\installer\gm-inventory.iss
;
; Output: dist\GM-Inventory-Setup.exe

#define MyAppName "GM Inventory"
#define MyAppVersion "1.1.2"
#define MyAppPublisher "GM Software"
#define MyAppExeName "inventory_manager.exe"
#define MyAppId "{{7C1B3E52-5A4F-4A9E-9F7B-2F0D6C3A8B41}"

[Setup]
AppId={#MyAppId}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppName} {#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL=https://gminventoryhq.com
AppSupportURL=https://gminventoryhq.com/contact
AppUpdatesURL=https://gminventoryhq.com/download
VersionInfoVersion={#MyAppVersion}
VersionInfoCompany={#MyAppPublisher}
VersionInfoDescription={#MyAppName} Setup
VersionInfoProductName={#MyAppName}
VersionInfoProductVersion={#MyAppVersion}
DefaultDirName={autopf}\{#MyAppName}
DefaultGroupName={#MyAppName}
DisableProgramGroupPage=yes
UninstallDisplayIcon={app}\{#MyAppExeName}
UninstallDisplayName={#MyAppName} {#MyAppVersion}
OutputDir=..\..\dist
OutputBaseFilename=GM-Inventory-Setup
SetupIconFile=..\runner\resources\app_icon.ico
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
; Administrators install for everybody; a normal user can still install
; per-user with: GM-Inventory-Setup.exe /CURRENTUSER
PrivilegesRequired=admin
PrivilegesRequiredOverridesAllowed=commandline dialog
MinVersion=10.0
CloseApplications=yes
RestartApplications=no
LicenseFile=..\..\assets\brand\installer_license.txt

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: checkedonce

[Files]
Source: "..\..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
; Microsoft Visual C++ runtime, installed only when the system lacks it.
Source: "..\..\tmp\vc_redist.x64.exe"; DestDir: "{tmp}"; Flags: deleteafterinstall

[Icons]
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; WorkingDir: "{app}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; WorkingDir: "{app}"; Tasks: desktopicon

[Run]
Filename: "{tmp}\vc_redist.x64.exe"; Parameters: "/install /quiet /norestart"; StatusMsg: "Installing Microsoft Visual C++ runtime..."; Check: NeedsVCRuntime; Flags: waituntilterminated
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#StringChange(MyAppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent unchecked

[UninstallDelete]
; Only build/runtime artefacts. Business data lives in the user's profile
; (app support folder) and is intentionally left in place so a reinstall or
; upgrade keeps every product, sale and customer record.
Type: filesandordirs; Name: "{app}\data"
Type: files; Name: "{app}\*.log"

[Code]
function NeedsVCRuntime(): Boolean;
begin
  Result := not (FileExists(ExpandConstant('{sys}\vcruntime140.dll')) and
                 FileExists(ExpandConstant('{sys}\msvcp140.dll')));
end;
