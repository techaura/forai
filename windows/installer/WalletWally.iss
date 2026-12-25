[Setup]
#ifdef SmokeTest
#define WalletId "Steppefort.WalletWally.SetupSmoke.x64"
#define WalletLink "WalletWally Setup Smoke"
#else
#define WalletId "Steppefort.WalletWally.Free.x64"
#define WalletLink "WalletWally"
#endif
AppId={#WalletId}
AppName=WalletWally
AppVersion={#AppVersion}
AppVerName=WalletWally Free {#AppVersion}
AppPublisher=Steppefort
VersionInfoVersion={#FileVersion}
VersionInfoProductVersion={#FileVersion}
VersionInfoDescription=WalletWally Free Setup
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\WalletWally.exe
DefaultDirName={localappdata}\Programs\{#WalletLink}
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
WizardStyle=modern
ShowLanguageDialog=yes
UsePreviousLanguage=no
UsePreviousAppDir=no
DisableWelcomePage=yes
DisableDirPage=no
DisableProgramGroupPage=yes
AllowRootDirectory=yes
DirExistsWarning=no
Uninstallable=not IsPortable
CreateUninstallRegKey=not IsPortable
CloseApplications=no
RestartApplications=no
SignTool=wallet
SignedUninstaller=yes
Compression=lzma2/fast
SolidCompression=yes

[Languages]
Name: "en"; MessagesFile: "compiler:Default.isl"
Name: "ua"; MessagesFile: "compiler:Languages\Ukrainian.isl"
Name: "de"; MessagesFile: "compiler:Languages\German.isl"
Name: "es"; MessagesFile: "compiler:Languages\Spanish.isl"
Name: "fr"; MessagesFile: "compiler:Languages\French.isl"
Name: "it"; MessagesFile: "compiler:Languages\Italian.isl"

[Files]
Source: "{#InstalledExe}"; DestDir: "{app}"; DestName: "WalletWally.exe"; Check: not IsPortable; Flags: ignoreversion
Source: "{#PortableExe}"; DestDir: "{app}"; DestName: "WalletWally.exe"; Check: IsPortable; Flags: ignoreversion

[Icons]
Name: "{userprograms}\{#WalletLink}"; Filename: "{app}\WalletWally.exe"; Check: not IsPortable

[CustomMessages]
en.KeepVault=Removing the program keeps the local vault by default. Other WalletWally builds may use these files.%n%nOpen the removal dialog to review and optionally delete them? Choose No to keep the files.
en.CannotReview=Could not start the verified removal dialog. Check the listed locations manually.
ua.KeepVault=За замовчуванням після видалення програми локальне сховище залишається. Ці файли можуть використовувати інші збірки WalletWally.%n%nВідкрити вікно перегляду та видалення сховища? Виберіть «Ні», щоб зберегти файли.
ua.CannotReview=Не вдалося запустити перевірене вікно видалення. Перевірте вказані розташування вручну.
de.KeepVault=Beim Deinstallieren bleibt der lokale Tresor standardmäßig erhalten. Andere WalletWally-Versionen können diese Dateien verwenden.%n%nMöchten Sie die Dateien prüfen und gegebenenfalls löschen? Mit „Nein“ behalten Sie die Dateien.
de.CannotReview=Der geprüfte Löschdialog konnte nicht gestartet werden. Prüfen Sie die angegebenen Speicherorte.
es.KeepVault=Al desinstalar se conserva el almacén local por defecto. Otras versiones de WalletWally pueden usar estos archivos.%n%n¿Desea revisar y, si lo prefiere, eliminar estos archivos? Elija «No» para conservarlos.
es.CannotReview=No se pudo abrir el diálogo de eliminación verificado. Compruebe las ubicaciones indicadas.
fr.KeepVault=La désinstallation conserve le coffre local par défaut. D’autres versions de WalletWally peuvent utiliser ces fichiers.%n%nVoulez-vous consulter ces fichiers et éventuellement les supprimer ? Choisissez « Non » pour les conserver.
fr.CannotReview=Impossible d’ouvrir la fenêtre de suppression vérifiée. Vérifiez les emplacements indiqués.
it.KeepVault=La disinstallazione conserva la cassaforte locale per impostazione predefinita. Altre versioni di WalletWally possono usare questi file.%n%nVuoi esaminarli ed eventualmente eliminarli? Scegli «No» per conservarli.
it.CannotReview=Impossibile aprire la finestra di eliminazione verificata. Controlla i percorsi indicati.

en.ModeTitle=Installation mode
en.ModePrompt=Where should WalletWally keep your vault?
en.ModeInfo=The standard installation stores the vault in your Windows profile and tracks revisions in Credential Manager. Portable keeps the vault and settings beside the program on the selected drive.
en.Standard=Install for this Windows user
en.Portable=Portable copy on a drive or in a folder
en.RiskTitle=Protect your portable vault
en.RiskText=Portable does not use Windows Credential Manager. Protection of your stored secrets depends on the master password and the security of your drive.%n%nRolling back the whole folder also rolls back the revision history. WalletWally cannot detect that change. Use a strong password and keep a separate backup.%n%nSelect Next to accept this risk.
en.Conflict=This folder contains a different installation. Select a separate folder or update the existing installation in its original location.

ua.ModeTitle=Спосіб встановлення
ua.ModePrompt=Де зберігати сховище WalletWally?
ua.ModeInfo=Звичайна версія зберігає сховище у профілі Windows, а дані про ревізії — у Диспетчері облікових даних. Портативна версія зберігає сховище та налаштування поряд із програмою на вибраному носії.
ua.Standard=Встановити для поточного користувача Windows
ua.Portable=Портативна копія на носії або в папці
ua.RiskTitle=Захист портативного сховища
ua.RiskText=Портативна версія не використовує Диспетчер облікових даних Windows. Захист збережених секретів залежить від надійності головного пароля та безпеки носія.%n%nЯкщо відновити стару копію всієї папки, разом із нею відновиться історія ревізій. WalletWally не виявить такої зміни. Виберіть надійний пароль і зберігайте окрему резервну копію.%n%nЩоб прийняти цей ризик, натисніть «Далі».
ua.Conflict=У цій папці є інша інсталяція. Виберіть окрему папку або оновіть наявну версію в її початковій папці.

de.ModeTitle=Installationsart
de.ModePrompt=Wo soll WalletWally Ihren Tresor speichern?
de.ModeInfo=Die Standardinstallation speichert den Tresor im Windows-Profil und die Versionsdaten in der Anmeldeinformationsverwaltung. Die portable Version speichert Tresor und Einstellungen neben dem Programm auf dem gewählten Laufwerk.
de.Standard=Für diesen Windows-Benutzer installieren
de.Portable=Portable Kopie auf einem Laufwerk oder in einem Ordner
de.RiskTitle=Schutz des portablen Tresors
de.RiskText=Die portable Version nutzt die Windows-Anmeldeinformationsverwaltung nicht. Der Schutz der gespeicherten Geheimnisse hängt vom Master-Passwort und der Sicherheit des Datenträgers ab.%n%nBeim Zurücksetzen des gesamten Ordners wird auch der Versionsverlauf zurückgesetzt. WalletWally kann dies nicht erkennen. Verwenden Sie ein starkes Passwort und eine separate Sicherung.%n%nMit „Weiter“ akzeptieren Sie dieses Risiko.
de.Conflict=Dieser Ordner enthält eine andere Installation. Wählen Sie einen separaten Ordner oder aktualisieren Sie die vorhandene Installation am ursprünglichen Speicherort.

es.ModeTitle=Tipo de instalación
es.ModePrompt=¿Dónde debe guardar WalletWally su almacén?
es.ModeInfo=La instalación estándar guarda el almacén en su perfil de Windows y las revisiones en el Administrador de credenciales. La versión portátil guarda el almacén y los ajustes junto al programa en la unidad elegida.
es.Standard=Instalar para este usuario de Windows
es.Portable=Copia portátil en una unidad o carpeta
es.RiskTitle=Proteja su almacén portátil
es.RiskText=La versión portátil no usa el Administrador de credenciales de Windows. La protección de sus secretos depende de la contraseña maestra y la seguridad del dispositivo de almacenamiento.%n%nRestaurar una versión anterior de toda la carpeta también restaura el historial de revisiones. WalletWally no puede detectarlo. Use una contraseña segura y guarde una copia de seguridad por separado.%n%nPulse «Siguiente» para aceptar el riesgo.
es.Conflict=Esta carpeta contiene otra instalación. Elija otra carpeta o actualice la instalación existente en su ubicación original.

fr.ModeTitle=Mode d’installation
fr.ModePrompt=Où WalletWally doit-il conserver votre coffre ?
fr.ModeInfo=L’installation standard place le coffre dans votre profil Windows et suit les révisions dans le Gestionnaire d’identification. La version portable conserve le coffre et les réglages à côté du programme sur le support choisi.
fr.Standard=Installer pour cet utilisateur Windows
fr.Portable=Copie portable sur un support ou dans un dossier
fr.RiskTitle=Protégez votre coffre portable
fr.RiskText=La version portable n’utilise pas le Gestionnaire d’identification Windows. La protection des secrets enregistrés dépend du mot de passe maître et de la sécurité du support.%n%nRestaurer une ancienne copie du dossier entier rétablit aussi l’historique des révisions. WalletWally ne peut pas le détecter. Utilisez un mot de passe fort et conservez une sauvegarde séparée.%n%nCliquez sur « Suivant » pour accepter ce risque.
fr.Conflict=Ce dossier contient une autre installation. Choisissez un dossier distinct ou mettez à jour l’installation existante à son emplacement d’origine.

it.ModeTitle=Tipo di installazione
it.ModePrompt=Dove deve conservare la cassaforte WalletWally?
it.ModeInfo=La versione standard salva la cassaforte nel profilo Windows e tiene traccia delle revisioni in Gestione credenziali. La versione portatile conserva la cassaforte e le impostazioni accanto al programma sull’unità scelta.
it.Standard=Installa per questo utente di Windows
it.Portable=Copia portatile su un’unità o in una cartella
it.RiskTitle=Protezione della cassaforte portatile
it.RiskText=La versione portatile non usa Gestione credenziali di Windows. La protezione dei segreti salvati dipende dalla password principale e dalla sicurezza del supporto.%n%nRipristinare una copia precedente di tutta la cartella ripristina anche la cronologia delle revisioni. WalletWally non può rilevarlo. Usa una password robusta e conserva una copia di sicurezza separata.%n%nSeleziona «Avanti» per accettare il rischio.
it.Conflict=Questa cartella contiene un’altra installazione. Scegli una cartella separata o aggiorna l’installazione esistente nella posizione originale.

[Code]
var
  Mode: TInputOptionWizardPage;
  Risk: TOutputMsgWizardPage;
  PreviousPortable: Boolean;

function IsPortable: Boolean;
begin
  if Assigned(Mode) then Result := Mode.SelectedValueIndex = 1
  else Result := CompareText(ExpandConstant('{param:MODE|installed}'), 'portable') = 0;
end;

function InstalledDirectory: String;
begin
  if not RegQueryStringValue(HKCU,
    'Software\Microsoft\Windows\CurrentVersion\Uninstall\{#WalletId}_is1',
    'InstallLocation', Result) or (Result = '') then
    Result := ExpandConstant('{localappdata}\Programs\{#WalletLink}');
  Result := RemoveBackslashUnlessRoot(Result);
end;

procedure InitializeWizard;
var
  PortableRequested: Boolean;
begin
  PortableRequested := IsPortable;
  Mode := CreateInputOptionPage(wpWelcome, CustomMessage('ModeTitle'),
    CustomMessage('ModePrompt'), CustomMessage('ModeInfo'), True, False);
  Mode.Add(CustomMessage('Standard'));
  Mode.Add(CustomMessage('Portable'));
  Mode.SelectedValueIndex := 0;
  if PortableRequested then Mode.SelectedValueIndex := 1;
  Risk := CreateOutputMsgPage(Mode.ID, CustomMessage('RiskTitle'),
    CustomMessage('Portable'), CustomMessage('RiskText'));
  PreviousPortable := IsPortable;
  if ExpandConstant('{param:DIR|}') = '' then begin
    if IsPortable then WizardForm.DirEdit.Text := ExpandConstant('{userdesktop}\WalletWally Portable')
    else WizardForm.DirEdit.Text := InstalledDirectory;
  end;
end;

function ShouldSkipPage(PageID: Integer): Boolean;
begin
  Result := (PageID = Risk.ID) and not IsPortable;
end;

function NextButtonClick(CurPageID: Integer): Boolean;
begin
  Result := True;
  if (CurPageID = Mode.ID) and (PreviousPortable <> IsPortable) then begin
    if IsPortable then WizardForm.DirEdit.Text := ExpandConstant('{userdesktop}\WalletWally Portable')
    else WizardForm.DirEdit.Text := InstalledDirectory;
    PreviousPortable := IsPortable;
  end;
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  Folder, Exe, Requested: String;
begin
  Result := '';
  Requested := ExpandConstant('{param:MODE|installed}');
  if (CompareText(Requested, 'installed') <> 0) and (CompareText(Requested, 'portable') <> 0) then begin
    Result := CustomMessage('ModePrompt');
    Exit;
  end;
  if IsPortable and WizardSilent and ((ExpandConstant('{param:ACCEPTRISK|0}') <> '1') or
     (ExpandConstant('{param:DIR|}') = '')) then begin
    Result := CustomMessage('RiskText');
    Exit;
  end;
  Folder := AddBackslash(ExpandConstant('{app}'));
  Exe := Folder + 'WalletWally.exe';
  if IsPortable then begin
    if (CompareText(Folder, AddBackslash(InstalledDirectory)) = 0) or
       FileExists(Folder + 'unins000.dat') or FileExists(Folder + 'portable.flag') or
       (FileExists(Exe) and not DirExists(Folder + 'userdata') and
        (GetSHA256OfFile(Exe) <> '{#GetSHA256OfFile(PortableExe)}')) then
      Result := CustomMessage('Conflict');
  end else begin
    if DirExists(Folder + 'userdata') or FileExists(Folder + 'portable.flag') or
       (FileExists(Exe) and not FileExists(Folder + 'unins000.dat')) or
       (FileExists(AddBackslash(InstalledDirectory) + 'unins000.dat') and
        (CompareText(Folder, AddBackslash(InstalledDirectory)) <> 0)) then
      Result := CustomMessage('Conflict');
  end;
end;

function VaultLocations(Base: String): String;
var
  Target: String;
begin
#ifdef SmokeTest
  Target := ExpandConstant('{app}\fixtures\') + Base + '\vault.kwvault';
#else
  Target := ExpandConstant('{userappdata}\com.steppefort\') + Base + '\vault.kwvault';
#endif
  Result := '';
  if FileExists(Target) then Result := Result + #13#10 + Target;
  if FileExists(Target + '.tmp') then Result := Result + #13#10 + Target + '.tmp';
  if FileExists(Target + '.bak') then Result := Result + #13#10 + Target + '.bak';
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  Paths, Launcher: String;
  ExitCode: Integer;
  Started: Boolean;
begin
  if (CurUninstallStep <> usUninstall) or UninstallSilent then Exit;
  Paths := VaultLocations('WalletWally') + VaultLocations('ProductName');
  if Paths = '' then Exit;
  if MsgBox(CustomMessage('KeepVault') + #13#10 + Paths, mbConfirmation,
      MB_YESNO or MB_DEFBUTTON2) <> IDYES then Exit;
  Launcher := ExpandConstant('{app}\WalletWally.exe');
  Started := False;
  try
    if FileExists(Launcher) and
       (CompareText(GetSHA256OfFile(Launcher), '{#GetSHA256OfFile(InstalledExe)}') = 0) then
      Started := Exec(Launcher, '--review-vault-removal', ExpandConstant('{app}'),
        SW_SHOWNORMAL, ewWaitUntilTerminated, ExitCode) and (ExitCode = 0);
  except
    Started := False;
  end;
  if not Started then
    MsgBox(CustomMessage('CannotReview') + #13#10 + Paths, mbError, MB_OK);
end;
