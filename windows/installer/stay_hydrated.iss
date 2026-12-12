; 生活小助手 Windows 安装程序（Inno Setup 6）
; CI 里用：iscc /DAppVersion=x.y.z /DSourceDir=<Release 目录> stay_hydrated.iss

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif
#ifndef SourceDir
  #define SourceDir "..\..\build\windows\x64\runner\Release"
#endif

[Setup]
AppId={{8E5A3F4C-2B7D-4C1E-9A6F-5D3B2E1C0A97}
AppName=生活小助手
AppVersion={#AppVersion}
AppPublisher=James
DefaultDirName={localappdata}\Programs\StayHydrated
DefaultGroupName=生活小助手
DisableProgramGroupPage=yes
; 只装给当前用户，不需要管理员权限
PrivilegesRequired=lowest
OutputBaseFilename=stay-hydrated-setup
OutputDir=..\..\dist
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\stay_hydrated.exe
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
; 安装/卸载前先关掉正在运行的程序（和 runner 里的单实例互斥量同名）
AppMutex=StayHydrated.SingleInstance
CloseApplications=yes

[Languages]
Name: "chs"; MessagesFile: "ChineseSimplified.isl"

[Tasks]
; 默认不勾选：装完不会自己开机启动，想要的话勾上（之后也能在面板「系统」里改）
Name: "autostart"; Description: "开机时自动启动（只在托盘里，不弹窗口）"; Flags: unchecked
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\生活小助手"; Filename: "{app}\stay_hydrated.exe"
Name: "{autodesktop}\生活小助手"; Filename: "{app}\stay_hydrated.exe"; Tasks: desktopicon

[Registry]
; 和程序里 launch_at_startup 用的是同一个名字（StayHydrated），所以面板里的开关能识别、能关掉
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: string; ValueName: "StayHydrated"; ValueData: """{app}\stay_hydrated.exe"" --autostart"; Tasks: autostart; Flags: uninsdeletevalue
; 卸载时无论如何都清掉自启动项
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueName: "StayHydrated"; Flags: uninsdeletevalue dontcreatekey

[Run]
Filename: "{app}\stay_hydrated.exe"; Description: "{cm:LaunchProgram,生活小助手}"; Flags: nowait postinstall skipifsilent
