---
name: flutter-android-vault-security-audit
description: Доповнення до flutter-vault-security-core для Android. Аудит Flutter-сховищ через Android Keystore, компоненти, резервування, SAF, захист вікон, Bluetooth HID і кінцевий пакет.
---

# Android · v4.0

Застосуй [flutter-vault-security-core v2](flutter-vault-security-core-SKILL.md) один раз. Нижче — додаткові перевірки ОС. Якщо ядро недоступне, вкажи неповне покриття. Результати додай до реєстру C11.

## AND1. Варіант збірки та постачання (C8, C9)

- Зістав flavor, тип збірки, min/target SDK і версію пристрою. Знайди всі Activity, Service, Receiver, Provider, Kotlin/Java, JNI, плагіни й динамічні модулі. Звір результат об'єднання маніфестів і ресурси з реально встановленими APK та split APK. Перевір `debuggable`, `testOnly`, службові компоненти й дозволи, додані залежностями.
- Для Gradle перевір wrapper, репозиторії, фіксацію версій, verification metadata, доступ до signingConfig. Для APK звір очікуваного підписанта й ротацію через [apksigner](https://developer.android.com/tools/apksigner). Для Play App Signing відрізняй ключ завантаження від ключа встановленого пакета. Для прямого поширення перевір сумісність оновлення з попереднім підписом.
- Перевір NDK-бібліотеки за ABI, параметри ELF і нативні символи в поставці. Простеж `Log`, logcat, bugreport, tombstones, звіти про ANR та доступ читача. Для JNI врахуй копії масивів, `String` у JVM, звільнення посилань та буферів кодека.

## AND2. Keystore та системний запит (C4)

- Знайди фактичні псевдоніми ключів і параметри `KeyGenParameterSpec`. Звір `KeyInfo`, рівень захисту, заявлені TEE/StrongBox і поведінку при їх недоступності за версією API. Перевір стан після видалення облікових даних пристрою, зміни біометрії та відновлення даних без ключа.
- Для [BiometricPrompt](https://developer.android.com/identity/sign-in/biometric-auth) простеж `CryptoObject` до конкретної операції Keystore. Звір дозволені автентифікатори, системний PIN, вимогу автентифікації на операцію або часовий інтервал та інвалідацію після зміни реєстрації. Перевір сумісність комбінацій зі старішими API.
- Відділи [модель ізоляції біометрії Android](https://source.android.com/docs/security/features/biometric) від доступу SDK до камери, мікрофона чи власної бази шаблонів. Уточни гарантії конкретного виробника й моделі.

## AND3. Каталоги, копії та документи (C12–C14)

- Зістав шляхи з реальною реалізацією плагіна та доменами Android Backup. `filesDir`, `getDir(...)`, `noBackupFilesDir`, device-protected storage, бази та налаштування перевір окремо. Назви Support і Documents у Flutter не визначають один каталог.
- Звір `allowBackup`, `fullBackupContent` і `dataExtractionRules` для потрібних API та target SDK. Перевір cloud backup, device transfer й інші доступні способи перенесення. На частині пристроїв заборона хмарної копії не виключає перенос між пристроями. Див. [Auto Backup](https://developer.android.com/identity/data/autobackup). Перевір оновлення, очищення даних і перевстановлення на тестовому профілі.
- Для [Storage Access Framework](https://developer.android.com/guide/topics/providers/document-provider) звір `content://`, тип провайдера, межі URI-дозволу, потребу у `takePersistableUriPermission` і його звільнення. Перевір відкликання, невідому довжину, потік без довільного доступу, відсутність підтримки перейменування, частковий запис, офлайн-провайдер і вилучення носія. Не припускай атомарності операцій провайдера.
- Для `FileProvider` переглянь roots, широкі маски, права запису, строк дозволу й тимчасові копії share-плагінів. Розрізняй приватні дані пакета, спільний простір і документ користувача.

## AND4. Вікна, сон і введення (C3, C5, C15)

- Зістав події Activity, `ACTION_SCREEN_OFF`, Keyguard, Doze, `SystemClock.elapsedRealtime`, багатовіконність і повторне створення процесу. Перевір `savedInstanceState`, Bundle, відновлення task та сховані вікна.
- Перевір `FLAG_SECURE` на кожному чутливому Window до першого кадру. Окремо перевір Recents, `setRecentsScreenshotEnabled`, діалоги, запис і трансляцію на цільових пристроях. Звір видимість нотифікацій, дерево Accessibility, спеціальні служби та підтримку позначок чутливості.
- Для перекриттів перевір `filterTouchesWhenObscured` на фактичному View і підтримку `setHideOverlayWindows` з дозволом. Перевір IME, InputConnection, Autofill і навчання клавіатури. Тип `visiblePassword` сам по собі не забезпечує приватності.
- Для `ClipboardManager` звір `ClipDescription.EXTRA_IS_SENSITIVE` або сумісний ключ, прев'ю, системне очищення, обмеження читання у фоні та поведінку IME. Перевір `clearPrimaryClip` лише для актуального запису.

## AND5. Компоненти, WebView та мережа (C6, C7)

- У кінцевому маніфесті перевір `exported`, permissions, intent filters, task affinity, повторний запуск через `onNewIntent` та перевірені App Links. Для `PendingIntent` звір отримувача, змінність і делеговані права.
- Для [мостів WebView](https://developer.android.com/privacy-and-security/risks/insecure-webview-native-bridges) перевір усі фрейми, переходи, дозволені джерела повідомлень, file access, mixed content і кеш. `addJavascriptInterface` доступний вкладеним фреймам навіть за довіреної основної сторінки.
- Зістав `networkSecurityConfig`, `usesCleartextTraffic`, trust anchors та debug overrides з реальною конфігурацією WebView, OkHttp, власного TrustManager та інших транспортів у встановленому пакеті.

## AND6. Bluetooth HID за наявності (C15)

Для [BluetoothHidDevice](https://developer.android.com/reference/android/bluetooth/BluetoothHidDevice) перевір потрібні дозволи на підключення, видимість і пошук для цільової версії. Звір фактичний пристрій у callback з обраним host, стан реєстрації HID та можливість відрізнити однойменні пристрої. Сполучення саме по собі не виражає згоду на передачу.

На тестовому host перевір зміну активного пристрою, втрату профілю, перехід у фон, скидання натиснутих модифікаторів і черги. Врахуй розкладку, доступ сторонніх до HID-звітів і межі `sendReport`. Успіх виклику не доводить отримання тексту конкретним полем.

## Пошук за C10

Маска `*.{kt,kts,java,xml,gradle,aidl,pro,cpp,h}`. Вирази для `-e` окремими проходами.

```text
allowBackup|dataExtractionRules|fullBackupContent|exported|PendingIntent|FileProvider|ContentResolver|UriPermission
KeyGenParameterSpec|BiometricPrompt|CryptoObject|KeyInfo|KeyStore
FLAG_SECURE|ACTION_SCREEN_OFF|elapsedRealtime|EXTRA_IS_SENSITIVE|Accessibility|BluetoothHidDevice|sendReport
JavascriptInterface|networkSecurityConfig|TrustManager|debuggable|signingConfig|android\.util\.Log
```
