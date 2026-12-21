---
name: flutter-windows-vault-security-audit
description: Доповнення до flutter-vault-security-core для Windows. Аудит Win32, захисту даних і введення, Windows Hello, DLL, прав доступу, Authenticode, переносних пакетів, інсталяторів та оновлень.
---

# Windows · v5.0

Застосуй [flutter-vault-security-core v2](flutter-vault-security-core-SKILL.md) один раз. Нижче — додаткові перевірки ОС. Якщо ядро недоступне, вкажи неповне покриття. Результати додай до реєстру C11.

## WIN1. Поставка і виконувані компоненти (C7, C8)

- Визнач підтримувані збірки Windows, архітектуру, тип пакета й контекст запуску. Зістав PE-файли, маніфести, ресурси, реєстрацію плагінів, CMake/MSBuild, vcpkg/NuGet і фактичні версії runtime. Перевір імпорти, Load Config, ASLR, DEP, CFG і CET за застосовністю через `dumpbin` або еквівалент.
- Побудуй окремий список залежностей для кожного EXE, помічника й DLL. Розрізняй статичні імпорти до точки входу, delay-load і явні виклики `LoadLibraryEx`. Перевір `/DEPENDENTLOADFLAG`, `SetDefaultDllDirectories`, `AddDllDirectory` і [порядок пошуку](https://learn.microsoft.com/en-us/windows/win32/dlls/dynamic-link-library-search-order). Повний шлях до першої бібліотеки не визначає пошук усіх залежностей. Звір фактичні шляхи завантажених модулів.
- Для Authenticode звір результат політики, ланцюжок довіри, очікуваного видавця, часову позначку, відкликання і ротацію згідно з каналом. Для [WinVerifyTrust](https://learn.microsoft.com/en-us/windows/win32/api/wintrust/nf-wintrust-winverifytrust) лише нуль означає успіх. Відділи довіру ОС до підпису від дозволу конкретному видавцю.
- Перевір `requestedExecutionLevel`, `uiAccess`, MSIX capabilities, MSI custom actions, служби, задачі планувальника й інші інсталятори за наявності. Для підвищених процесів звір ACL виконуваних файлів, командних рядків, робочих і тимчасових каталогів, джерел конфігурації та оновлення.

## WIN2. Переносний або саморозпаковуваний пакет (C8, C12)

Якщо є окремий завантажувач, звір його підпис і довіру до нього поза самим пакетом. Простеж, що саме охоплено перевіркою цілісності, від ресурсів і таблиці компонентів до кожного EXE, DLL, AOT-коду та конфігурації. Зафіксуй межу між підписаними й змінними даними, якщо вони поєднані. Перевір призначення перевірки видавця або закріплених хешів.

Звір ефективні права каталогу розпакування, унікальність імен, reparse points, повторне використання кешу й можливість зміни файла між перевіркою і запуском. Перевір штатну відмову при помилці верифікації на тестовому пакеті, переривання, паралельні запуски, вилучення носія та залишки після виходу. Перевір заявлену переносність на чистій підтримуваній системі за відсутності середовища розробки.

## WIN3. Сеанс, пам'ять і діагностика (C2, C3, C9)

- Для [WM_WTSSESSION_CHANGE](https://learn.microsoft.com/en-us/windows/win32/termserv/wm-wtssession-change) перевір успішну реєстрацію та потрібну сесію. Зістав WTS lock, зміну користувача, RDP disconnect, `WM_POWERBROADCAST` і завершення сеансу. Окремо перевір Modern Standby та відновлення без очікуваного сигналу suspend. Вимкнення дисплея саме по собі не доводить блокування.
- Для `SecureZeroMemory`, `CryptProtectMemory` та [VirtualLock](https://learn.microsoft.com/en-us/windows/win32/api/memoryapi/nf-memoryapi-virtuallock) перевір охоплені ділянки, результат, обмеження working set і час доступності відкритих даних. Окремо оціни pagefile, гібернацію, BitLocker та права процесу з урахуванням власника DACL, OWNER RIGHTS і привілеїв.
- Перевір WER, LocalDumps, `WerRegisterExcludedMemoryBlock`, типи MiniDump, `OutputDebugString`, ETW і консоль. Перевір, чи поширюються виключення WER на фактичний засіб збору аварійної інформації.

## WIN4. DPAPI, Credential Manager і Windows Hello (C4)

- Встанови backend за версією й параметрами плагіна. Простеж окремо прямий `CredWrite`, локальні зашифровані файли та ключі в системному сховищі. Для [CREDENTIAL](https://learn.microsoft.com/en-us/windows/win32/api/wincred/ns-wincred-credentialw) перевір тип, TargetName, Persist і розмір саме CredentialBlob.
- Для [DPAPI](https://learn.microsoft.com/en-us/windows/win32/api/dpapi/nf-dpapi-cryptprotectdata) звір контекст користувача чи машини, профіль, додаткову ентропію та можливості іншого процесу в цьому контексті. Перевір зміни профілю, перенесення та відновлення.
- Для [Windows Hello](https://learn.microsoft.com/en-us/windows/security/identity-protection/hello-for-business/faq) відрізняй PIN від біометрії. Зістав `UserConsentVerifier` з реальною операцією `KeyCredentialManager` або `NCrypt`, політикою використання ключа та підтвердженим провайдером TPM, якщо він заявлений. Перевір, чи не використовує застосунок окремий SDK з власною реєстрацією обличчя або відбитка.

## WIN5. Файли й міжпроцесний доступ (C6, C12–C14)

- Звір результати Known Folders і плагіна з перенаправленням профілю, Roaming, OneDrive, VSS та File History. Перевір фактичні DACL, успадкування, власника й права заміни для всього шляху, включно з Program Files. Врахуй тип файлової системи та відсутність NTFS ACL на частині носіїв.
- Перевір junctions, reparse points, кінцевий шлях відкритого дескриптора, альтернативні потоки й UNC перед мережевим доступом. Для `ReplaceFileW`, `MoveFileExW` і `FlushFileBuffers` звір межі тому, доступ спільного використання, помилки індексатора або антивірусу та збереження дозволів.
- Для [Named Pipes](https://learn.microsoft.com/en-us/windows/win32/ipc/named-pipe-security-and-access-rights) звір DACL, клієнтський токен, межі сесії, перший екземпляр і дозвіл віддалених клієнтів. PID сам по собі недостатній. Перевір `WM_COPYDATA`, single-instance mutex, URI через HKCU і передачу команд між різними рівнями цілісності.

## WIN6. Інтерфейс і системна вставка (C5, C15)

- Перевір [SetWindowDisplayAffinity](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-setwindowdisplayaffinity) для кожного потрібного верхньорівневого HWND, результат виклику, DWM і версію ОС. Перевір доступні засоби захоплення та RDP. Не обіцяй повного блокування. Оглянь UI Automation, toast, Jump Lists, ескізи й Windows Search.
- Перевір [формати буфера](https://learn.microsoft.com/en-us/windows/win32/dataxchg/clipboard-formats) `ExcludeClipboardContentFromMonitorProcessing`, `CanIncludeInClipboardHistory` і `CanUploadToCloudClipboard` за призначенням. Перевір Win+V, синхронізацію й сторонній менеджер. Зістав власника та `GetClipboardSequenceNumber` до очищення. Перевір ситуацію, коли буфер зайнятий або запис службового формату не вдався.
- Якщо використано `RegisterHotKey` або [SendInput](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-sendinput), перевір результат реєстрації, foreground HWND, фокус між полями, стан модифікаторів, UIPI, кількість переданих подій і припинення після помилки. Врахуй, що вікно браузера саме по собі не ідентифікує сайт чи поле.

## Пошук за C10

Маска `*.{cpp,cc,c,h,hpp,rc,manifest,appxmanifest,vcxproj,cmake,ps1,iss,wxs,cs,rs,dart}`. Вирази для `-e` окремими проходами. Для цілей CMake додай маску `CMakeLists.txt`.

```text
DEPENDENTLOADFLAG|SetDefaultDllDirectories|LoadLibrary|WinVerifyTrust|signtool|requestedExecutionLevel
VirtualLock|SecureZeroMemory|WerRegisterExcludedMemoryBlock|WTSRegisterSessionNotification|WM_WTSSESSION_CHANGE|WM_POWERBROADCAST
CredWrite|CryptProtectData|UserConsentVerifier|KeyCredentialManager|NCrypt|CreateNamedPipe|REPARSE_POINT|ReplaceFile
SetWindowDisplayAffinity|SetClipboardData|GetClipboardSequenceNumber|SendInput|RegisterHotKey|GetForegroundWindow
```
