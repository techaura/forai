---
name: flutter-apple-vault-security-audit
description: Доповнення до flutter-vault-security-core для iOS та macOS. Аудит Keychain, LocalAuthentication, Data Protection, Apple entitlements, розширень, App Sandbox, Hardened Runtime і підписаних збірок Flutter.
---

# iOS і macOS · v4.0

Застосуй [flutter-vault-security-core v2](flutter-vault-security-core-SKILL.md) один раз. Нижче — додаткові перевірки ОС. Якщо ядро недоступне, вкажи неповне покриття. Результати додай до реєстру C11. Результати iOS та macOS веди окремо, навіть для спільного плагіна.

## APL1. Обидві ОС · збірка й дозволи (C8, C9)

- Встанови ціль Xcode, схему, конфігурацію, deployment target, SDK, підписанта і канал поширення. Порівняй вихідні та кінцеві Info.plist, профіль підготовки, якщо є, і підписані entitlements застосунку, розширень та помічників. Через `codesign` перевір підписи й окремо прочитай права. Перевір фактичний `get-task-allow` та його наслідки для доступу налагоджувача.
- Переглянь CocoaPods, SwiftPM, бінарні frameworks, Build Phases, fastlane, доступ до сертифікатів із приватними ключами й ключів App Store Connect. Звір `NSLog`, `os_log`, privacy-модифікатори, crash reports і sysdiagnose. Перевір копії Swift `String`, `Data`, Objective-C bridges та час життя буферів із copy-on-write.

## APL2. Обидві ОС · ключі та ідентичність (C4, C14)

- Перевір реальні запити `SecItem`, service, account, access group, `kSecAttrAccessible` і `kSecAttrSynchronizable`. Зістав [клас доступності](https://developer.apple.com/documentation/security/restricting-keychain-item-accessibility) з потребами роботи у фоні, блокуванням, наявністю коду доступу, міграцією й синхронізацією. Розрізняй перенесення на інший пристрій та доступність локальної копії.
- Зістав `keychain-access-groups`, `application-identifier` та App Groups з підписаними правами кожного учасника. Спільний Team ID сам по собі не надає доступу до кожного запису. Розрізняй спільний контейнер і дозволи [Keychain](https://support.apple.com/guide/security/keychain-data-protection-secb0694df1a/web).
- Для [LocalAuthentication](https://developer.apple.com/documentation/localauthentication) звір `LAContext`, обрану політику, час повторного використання дозволу та `SecAccessControl` потрібного запису чи ключа. Порівняй `biometryCurrentSet`, `biometryAny` і `userPresence` за зміни реєстрації та переходу на код доступу. Перевір, яка операція фактично використовує Secure Enclave, якщо це заявлено. Відрізняй системну перевірку від власного захоплення зображення чи зіставлення особи стороннім SDK.

## APL3. Обидві ОС · інтеграції (C5–C7, C13)

Перевір обробники `CFBundleURLTypes`, Universal Links, associated domains і фактичну відповідність apple-app-site-association. Перевір передачу через Share, Action, Widget, AutoFill та інші розширення, зокрема доступ після блокування основного процесу. Звір `NSUserActivity`, Handoff, Siri, Spotlight, push і прев'ю. Перевір межі ATS для `URLSession`, `WKWebView`, винятків `NSExceptionDomains` та власних делегатів довіри.

Для URL від системного вибору документів перевір, де потрібен security-scoped access, баланс `startAccessingSecurityScopedResource` і `stopAccessingSecurityScopedResource`, координацію читання й запису через File Provider. Звір iCloud Drive, локальне кешування, конфлікт версій і `isExcludedFromBackupKey` після заміни файла.

## APL4. iOS · дані й постачання (C4, C8, C12–C14)

- Зістав Data Protection кожного файла, журналу й копії з вимогами роботи при заблокованому екрані. Перевір читання до першого розблокування та з раніше відкритим дескриптором. Оглянь `UIFileSharingEnabled`, `LSSupportsOpeningDocumentsInPlace`, Files, iCloud і резервну копію Finder.
- **Переустановлення.** Запис Keychain може залишитися після видалення застосунку. [Apple DTS](https://developer.apple.com/forums/thread/36442) описує це як деталь реалізації. Перевір на тестовій інсталяції обидва стани — з доступним старим записом і без нього. Перевір політику повторного приєднання й безпечну обробку чужого профілю. Не пропонуй масового очищення спільної групи.
- Врахуй реальний канал розповсюдження, регіон і вимоги до підпису, включно з [альтернативним поширенням](https://developer.apple.com/support/web-distribution-eu/), якщо застосовно. Звір `UIBackgroundModes`, `aps-environment` для push та `NSFaceIDUsageDescription` для Face ID.

## APL5. iOS · сцени, введення і захоплення (C3, C5, C15)

Перевір кожну UIWindowScene, перехід у неактивний стан, [знімок перед згортанням](https://developer.apple.com/documentation/uikit/preparing-your-ui-to-run-in-the-background) та сповіщення про недоступність protected data. Розрізняй системний діалог, перехід у фон і блокування. Перевір запис та AirPlay за доступним для SDK `sceneCaptureState` або `isCaptured`. `userDidTakeScreenshotNotification` надходить після знімка. Прийоми з внутрішніми шарами secure text field оцінюй лише за C1.

Перевір `isSecureTextEntry`, використання keyboard extensions і правила `shouldAllowExtensionPointIdentifier`. Для `UIPasteboard` звір `localOnly`, `expirationDate`, `changeCount` та можливу передачу через Universal Clipboard.

## APL6. macOS · сесія, захоплення й дані (C2–C5, C15)

- Перевір `NSWorkspace` для сну, вимкнення дисплея та перемикання користувача, облік сну через `mach_continuous_time` або еквівалент. Для недокументованої `com.apple.screenIsLocked` перевір сценарій без цього сигналу.
- Перевір фактичну реалізацію Keychain, `kSecUseDataProtectionKeychain` чи ACL файлового сховища, доступ з підписаного помічника. Звір App Sandbox, security-scoped bookmarks після втрати чинності, POSIX-права й ACL, Time Machine, FileVault, swap та аварійні копії. Відокрем конфігурацію машини від поведінки програми.
- Перевір TCC для Accessibility, Input Monitoring і Screen Recording. Оціни [NSWindow.sharingType](https://developer.apple.com/documentation/appkit/nswindow/sharingtype-swift.enum/none) експериментально з доступними засобами захоплення, включно зі ScreenCaptureKit. Не обіцяй блокування запису. Для Secure Event Input перевір тривалість і симетричне вимкнення. Для `NSPasteboard` звір `changeCount`, Universal Clipboard та реакцію конкретних менеджерів на ConcealedType і TransientType.

## APL7. macOS · процеси й постачання (C6–C9)

Звір XPC за вимогою до підпису чи audit token, LaunchAgent, `SMAppService`, Apple Events і права helper. Для [Hardened Runtime](https://developer.apple.com/documentation/security/hardened-runtime) перевір library validation, DYLD, JIT, unsigned executable memory та причини винятків. Для [App Sandbox](https://developer.apple.com/documentation/security/app-sandbox) звір доступ до файлів, мережі та temporary exceptions з каналом розповсюдження.

Переглянь `LC_RPATH` і залежності через `otool`, підписи вкладених компонентів, Gatekeeper, `spctl` та нотаризацію для відповідного каналу. Для Sparkle звір `SUFeedURL`, ключ перевірки й обробку відмови оновлення.

## Пошук за C10

Маска `*.{swift,m,mm,h,plist,entitlements,pbxproj,xcconfig}`. Вирази для `-e` окремими проходами. Бінарний plist прочитай засобами SDK.

```text
SecItem|SecAccessControl|kSecAttr|LAContext|biometry|keychain-access-groups|application-groups
NSFileProtection|isExcludedFromBackup|SecurityScoped|UIFileSharingEnabled|protectedData|sceneCaptureState|willResignActive
UIPasteboard|NSPasteboard|sharingType|SecureEventInput|NSWorkspace|NSUserActivity|NSXPCConnection
get-task-allow|library-validation|app-sandbox|NSAppTransportSecurity|CFBundleURLTypes|SUFeedURL|os_log
```
