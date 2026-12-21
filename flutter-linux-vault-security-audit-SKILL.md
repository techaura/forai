---
name: flutter-linux-vault-security-audit
description: Доповнення до flutter-vault-security-core для Linux. Аудит Flutter-застосунків із GTK, ELF, X11 або Wayland, системними сховищами, локальним IPC та різними форматами пакетів.
---

# Linux · v3.0

Застосуй [flutter-vault-security-core v2](flutter-vault-security-core-SKILL.md) один раз. Нижче — додаткові перевірки ОС. Якщо ядро недоступне, вкажи неповне покриття. Результати додай до реєстру C11.

## LNX1. Середовище та сеанс (C0, C3)

Визнач дистрибутив, ядро, архітектуру, libc, графічну сесію, compositor, середовище робочого столу, sandbox і спосіб запуску. Перевір версії як на хості, так і всередині пакета. Зістав UID, групи, capabilities, namespaces та політики SELinux або AppArmor з реальним доступом.

Для [logind](https://www.freedesktop.org/software/systemd/man/latest/org.freedesktop.login1.html) перевір `PrepareForSleep`, `Lock`, `LockedHint` і затримку перед сном, якщо застосунок використовує delay inhibitor. Уточни, хто оновлює стан блокування. Перевір відсутність logind, зміну власника D-Bus-сервісу, сигнали заставки конкретного середовища і повернення після сну. Для відліку із suspend звір [CLOCK_BOOTTIME](https://man7.org/linux/man-pages/man2/clock_gettime.2.html) або еквівалент.

## LNX2. Пам'ять і діагностика (C2, C9)

- Зістав `mlock`/`mlockall`, `RLIMIT_MEMLOCK` і результат виклику з реальними ділянками пам'яті. Окремо перевір `MADV_DONTDUMP`, `MADV_WIPEONFORK`, `explicit_bzero`, стан swap та гібернації. [memfd_secret](https://man7.org/linux/man-pages/man2/memfd_secret.2.html) залежить від ядра і може блокувати гібернацію, доки ресурс використовується. Врахуй вплив на користувача.
- Перевір `PR_SET_DUMPABLE` після ініціалізації, [Yama](https://docs.kernel.org/admin-guide/LSM/Yama.html), права налагодження, [налаштування procfs](https://man7.org/linux/man-pages/man5/proc.5.html) і `hidepid`. Не припускай однакового доступу до cmdline, environ та mem. Перевір аргументи GTK і середовище запуску.
- Перевір [core dumps](https://man7.org/linux/man-pages/man5/core.5.html), `core_pattern`, systemd-coredump і власний обробник аварій. `RLIMIT_CORE=0` не доводить відсутності дампа при передаванні обробнику через канал. Звір stderr, GLib logging, journald, права й строк зберігання діагностики.

## LNX3. ELF, GTK та пакування (C7, C8)

- За допомогою `readelf -lW -d` перевір готовий ELF, інтерпретатор, потрібні бібліотеки, PIE, GNU_STACK, RELRO та негайне зв'язування, де застосовно. Зістав [DT_RPATH і DT_RUNPATH](https://man7.org/linux/man-pages/man8/ld.so.8.html), `$ORIGIN` і `dlopen` з прямими й транзитивними залежностями. Перевір власників каталогів та ефективні права на заміну.
- Простеж запуск із `.desktop`, Exec, GApplication, wrapper-скриптів, systemd units і polkit. Зістав `LD_PRELOAD`, `LD_LIBRARY_PATH`, `GTK_MODULES`, `GTK_IM_MODULE` та `GIO_EXTRA_MODULES` з реальним джерелом оточення. Відділи звичайний запуск під тим самим UID від переходу до підвищених прав.
- Для Flatpak перевір ефективні overrides, доступ до host/home, пристроїв, мережі, X11, D-Bus та порталів. Для Snap перевір confinement й interfaces. Для AppImage — монтування, розпакування, походження бібліотек і оновлення. Для пакетів дистрибутива — довіру до репозиторію та привілейовані сценарії встановлення.

## LNX4. Екран, клавіатура та буфер (C5, C15)

Встанови фактичний backend GTK для кожного вікна. Розрізняй X11, XWayland і нативний Wayland. Перевір дозволи compositor, ScreenCast/RemoteDesktop portal, засоби віддаленого доступу й доступ інших клієнтів до вводу та знімків. Не роби висновку про захист лише за назвою сеансу.

Перевір GTK input purpose, IBus/Fcitx, AT-SPI, сповіщення й історію нещодавніх документів. Зістав `PRIMARY` та `CLIPBOARD` при виділенні, копіюванні та закритті вікна. Перевір зміну власника selection і збереження даних менеджером буфера. `x-kde-passwordManagerHint` зі значенням `secret` оцінюй як підказку, підтримку якої потрібно підтвердити в конкретному менеджері.

## LNX5. Файли, носії та IPC (C6, C12–C14)

- Перевір XDG-каталоги, власника, `umask`, ACL за замовчуванням, ефективні права проходу [всього шляху](https://man7.org/linux/man-pages/man7/path_resolution.7.html), тип і параметри монтування. `0600` і `0700` — орієнтири для приватного файла й каталогу. Одного режиму `0644` замало для висновку про читання іншими. Звір обмеження знімних файлових систем і Document portal.
- Перевір створення через захищений дескриптор, `O_EXCL`, `O_NOFOLLOW`, `O_CLOEXEC` або еквіваленти, зокрема обробку проміжних посилань. Для локальної ФС простеж блокування, унікальний тимчасовий файл, `fsync` даних, `rename` у межах ФС і синхронізацію каталогу. Перевір помилки від'єднання, FUSE та мережевих монтувань за наявності.
- Для [UNIX-сокетів](https://man7.org/linux/man-pages/man7/unix.7.html) звір `XDG_RUNTIME_DIR`, права каталогу й сокета, `SO_PEERCRED` та межі довіри всередині UID. Абстрактні адреси не мають файлових прав. Перевір D-Bus, GApplication actions, обробники open і обмеження native messaging.

## LNX6. Системні сховища й автентифікація (C4)

Визнач фактичний backend плагіна. Для libsecret/Secret Service перевір колекцію, видимі атрибути, розблокування, межі доступу інших процесів сеансу, заблокований або недоступний сервіс. Для Flatpak перевір прямий доступ до D-Bus окремо від [Secret portal](https://flatpak.github.io/xdg-desktop-portal/docs/doc-org.freedesktop.portal.Secret.html). Потреба в `--talk-name=org.freedesktop.secrets` залежить від реалізації.

Якщо використано PAM або fprintd, перевір обраний service, порядок і умови модулів, дозволені альтернативи та зв'язок із доступом до ключа. Простеж власника й межі доступу до даних реєстрації відбитків у конкретній реалізації.

## Пошук за C10

Маска `*.{cc,cpp,c,h,hpp,rs,cmake,desktop,service,sh,yaml,yml,json}`. Вирази для `-e` окремими проходами. Додаткові маски `CMakeLists.txt` і файлів пакування застосовуй до відповідних каталогів.

```text
PR_SET_DUMPABLE|RLIMIT_CORE|mlock|MADV_|memfd_secret|explicit_bzero|PrepareForSleep|LockedHint|CLOCK_BOOTTIME
PRIMARY|CLIPBOARD|passwordManagerHint|ScreenCast|RemoteDesktop|fprintd|pam_start|libsecret|freedesktop.secrets
SO_PEERCRED|AF_UNIX|GApplication|O_NOFOLLOW|O_CLOEXEC|flock|umask|XDG_RUNTIME_DIR|fsync
dlopen|RPATH|RUNPATH|LD_PRELOAD|GTK_MODULES|Exec=|filesystem=|socket=x11|confinement
```
