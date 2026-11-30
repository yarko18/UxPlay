# Статус и передача следующей сессии

Обновлено: 2026-11-30 (Europe/Prague).

## Текущий снимок

- База: `master`, `6ba2275`; перед работой проверить фактический HEAD и
  рабочее дерево.
- Последние реализации до текущего diff: `ea699ae` (HLS preparation),
  `1df84da` (HLS sinks), `5a63d21` (modetest), `a4cdb84` (PulseAudio
  endpoint и явный ALSA guard), `02da3bc` (тесты и документы). В текущем
  diff добавлены `uxplay-home.service`, packaging и человеко-читаемая
  `ARCHITECTURE.md`; на homeserver эти изменения ещё не установлены.
- Созданы и сохранены в `783ddcf` пять документов передачи: [AGENTS.md](AGENTS.md),
  [ARCHITECTURE.md](ARCHITECTURE.md), [ROADMAP.md](ROADMAP.md),
  [ISSUES.md](ISSUES.md) и этот журнал.
- В `be18951` установщик AMD64 переведён на `libdrm-tests`, но последующая
  замена launcher в `609e5d0` потеряла read-only выбор 60 Hz через `modetest`
  (UX-009). На homeserver пакет установлен пользователем, однако ревизия
  native-бинарника по checksum не идентифицирована.
- Процесс работы: исполнитель готовит решение и результаты; системный
  архитектор проверяет перед финальным принятием/merge. Текущая сессия формирует
  архитектурную базу. Отдельного независимого review этих документов ещё не было.
- Пользователь установил чистый AMD64-пакет и запустил `uxplay-home` с явным
  ALSA device; SHA-256 установленного launcher совпадает с `d3ec807`.
  Ревизия установленного native-бинарника по checksum не идентифицирована.
  Ранее `kmssink` сообщал `drmModeSetPlane failed: Permission denied (13)`
  (UX-011). После остановки display manager пользователем в логе запуска
  16:19:52 видео достигает `PLAYING`, этой ошибки нет. При старте AAC-ELD
  ALSA сообщает занятый PCM, AirPlay отключается, ошибка массово повторяется
  (UX-008, UX-012). Завершение процесса с segfault по этому логу не установлено.
- PulseAudio Home Assistant доступен пользователю `yarko` через
  `unix:/usr/share/hassio/audio/external/pulse.sock`, default sink — HDMI.
  Подтверждён только read-only запрос server-info; воспроизведение через этот
  endpoint ещё не проверено. Путь теперь включён в автопоиск launcher (UX-013);
  его также можно указать существующим `--pulse-server`.
- Монтирования HA на homeserver (`samba_media`, `samba_backups`) переведены с
  петлевого CIFS на петлевое NFS: Supervisor 2026.05+ передаёт `retrans=0`,
  который ядро Debian 6.1 не поддерживает. Шум `cifs: Unknown parameter
  'retrans'` в dmesg/tty1 устранён; бэкапы HA снова пишутся на NTFS-диск
  `/home/yarko/ndrive`. Детали — в журнале 2026-11-30.

## Тестовые платформы

Данные из истории проекта и диагностики 2026-11-29; не считать адреса или
состояние оборудования вечными. Секреты подключения здесь не хранятся.

| Стенд | Известно | Последняя read-only диагностика |
| --- | --- | --- |
| Raspberry Pi 3B+, `yarko@192.168.0.241` | ARM64/aarch64, проект `/home/yarko/UxPlay`, V4L2 H.264; источник сведений о модели — пользователь | HDMI disconnected, `/dev/dri/card0` read-write, `v4l2h264dec` найден, launcher ожидает display/audio |
| PC `yarko@192.168.0.95` | AMD64/x86_64, Debian Bookworm по истории APT, Intel/VA decoder; точные CPU/RAM здесь не верифицированы | Display manager `inactive`, Supervisor/Docker `active`. UxPlay завершён; PCM3 `RUNNING`, owner PID 3504 — `pulseaudio` в Docker cgroup. HA PulseAudio socket доступен, default sink `alsa_output.pci-0000_00_1f.3.hdmi-stereo`; пользовательский PipeWire по-прежнему имеет Dummy Output. |

Прямой `plughw` и PulseAudio не могут одновременно владеть этим HDMI PCM.
Доступность socket не подтверждает физический звук; новый тест должен
проверить выбранный backend и видео/звук вместе.

Основной исторический путь PC-пакета:
`/home/yarko/UxPlay/uxplay-1.74.7-linux-amd64/`.
Логи: `uxplay.log`, переименованные `uxplay1.log`/`uxplay2.log` в каталоге
пакета; ранее также `/home/yarko/uxplay2.log`, `/home/yarko/uxplay3.log` и
`/home/yarko/UxPlay/uxplay.log`. Наличие, даты и соответствие commit проверять
заново; имя пакета `1.74.7` не идентифицирует Git-ревизию однозначно.

## Следующий шаг

Пользователь обновляет пакет на homeserver, останавливает ручной UxPlay и
включает `uxplay-home.service`. Затем проверяет загрузку без GUI/autologin,
cold start без HDMI, подключение/отключение кабеля, видео и звук через HA
PulseAudio и повторное подключение. Изменения service не устанавливались и
не запускались агентом. Открытыми остаются UX-011 (аппаратная проверка
headless), UX-012 (поток ошибок audio) и UX-001 (интеграционная регрессия).

## Журнал задач

### 2026-11-30 — HA Supervised: бэкапы и медиатека переведены на NFS

- **Реализовано (установлено на хост):** homeserver `192.168.0.95`, вне
  Git-репозитория. Найден источник `cifs: Unknown parameter 'retrans'`:
  Supervisor ≥ 2026.05.1 передаёт `retrans=0` в опциях CIFS
  (home-assistant/supervisor#6896, #7206), а ядро Debian 6.1.0-29-amd64 не
  поддерживает `retrans` для CIFS (нужно 6.6+). Петлевые CIFS-монтирования
  `samba_media` и `samba_backups` (Samba → локальный NTFS-диск `/dev/sda1`,
  `/home/yarko/ndrive`) не работали с ~27.06.2026; автоматические бэкапы HA
  молча падали в локальный `/usr/share/hassio/backup`. Установлен
  `nfs-kernel-server` (единственный новый пакет); в `/etc/exports` — два
  экспорта только на `127.0.0.1` (`data/media` ro; `data/backups/homeserver/
  homeassistant` rw, `no_root_squash`); исходный файл сохранён как
  `/etc/exports.bak-2026-11-30`. В HA оба CIFS-монтирования удалены и
  добавлены как NFS с теми же именами и путями; `default_backup_mount`
  восстановлен на `samba_backups` (подтверждено по `mounts.json`). Пароль
  Samba исчез из `mounts.json` и `.mounts_credentials/` (Supervisor очистил
  сам). `smb.conf` не менялся; телефон и Windows продолжают работать через
  SMB. `/tmp/nfs-test` удалён.
- **Проверки:** read-only SSH: `exportfs -v`, `findmnt` — обе NFSv4.2-морты
  `active mounted`, failed-юнитов нет; `dmesg` без новых `retrans`-сообщений.
  Тесты loopback-монтирования (ro и rw+touch) на ntfs-3g выполнены
  пользователем — PASS; ручной бэкап `after_smb_changes_2026-11-30_01.50_*.tar`
  создан пользователем и виден на ndrive через mount. Не проверены: первый
  автоматический бэкап и библиотека Music Assistant после переключения.
- **Осталось:** дождаться первого автоматического бэкапа на ndrive
  (еженедельно ~05:00), затем удалить `/etc/exports.bak-2026-11-30`;
  пользователь подтверждает библиотеку Music Assistant по `/share/samba_media`
  (имя монтирования сохранено ради этого пути). Upstream-баг Supervisor
  остаётся открытым; если ядро обновится до 6.6+, можно вернуть CIFS, NFS
  работает независимо.
- **Review:** самопроверка основным агентом; ожидает review архитектора.
- **Следующий шаг:** пользователь проверяет Music Assistant и первый
  автоматический бэкап; затем возврат к UX-011 headless-матрице.

### 2026-11-29 — Headless homeserver и человеко-читаемая архитектура

- **Реализовано:** `master`, база `6ba2275`, локальный diff. `ARCHITECTURE.md`
  переписан без глубоких FSM-таблиц: схема, роли launcher и классического
  `uxplay`, cold start и восстановление. Добавлен `uxplay-home.service`
  (`User=yarko`, `video/render/audio`, `multi-user.target`, restart on failure).
  AMD64 build.sh включает unit в пакет; install.sh копирует его в
  `/etc/systemd/system`, включает на boot, но не запускает немедленно.
  Документированы отключение GDM, HA в `multi-user.target`, запуск service,
  ожидание HDMI и логи. Добавлен `tests/test_linux_home_service.sh`.
- **Проверки:** `bash -n uxplay-home compile_linux.sh tests/test_linux_home*.sh`;
  семь launcher shell-тестов — PASS; `./compile_linux.sh --arch amd64` и
  `--arch arm64` — PASS; `tar -tzf` подтверждает `uxplay-home.service` в архиве;
  `git diff --check` — PASS. На устройстве unit не устанавливался и не
  запускался; холодный старт, GUI-off и физический звук не проверялись.
- **Осталось:** UX-011 требует проверки на homeserver; UX-012 (поток ошибок
  audio) и UX-001 (интеграционная FSM) открыты. Службы и HA не менялись.
- **Review:** самопроверка основным агентом; ожидает review архитектора.
- **Следующий шаг:** пользователь устанавливает новый пакет, останавливает
  ручной приёмник, запускает service и выполняет headless-матрицу.

### 2026-11-29 — Исправления HLS и launcher перед аппаратной проверкой

- **Реализовано:** `develop`, база `115e9f4`; `ea699ae` защищает preparation
  от позднего mirror TEARDOWN, `1df84da` сохраняет явные ссылки на HLS video/audio
  sinks, `5a63d21` восстанавливает `modetest`, `a4cdb84` заменяет рекурсивный
  поиск PulseAudio socket на конечные glob/известный HA endpoint и добавляет
  guard распознаваемого явного ALSA device. Тесты `test_hls_preparation` и
  `test_hls_sink_lifetime` добавлены в CMake.
- **Проверки:** `bash -n uxplay-home compile_linux.sh tests/test_linux_home*.sh`,
  шесть launcher shell-тестов — PASS. В изолированном Debian Bookworm
  контейнере `ctest` — 2/2 PASS (`hls_preparation`, `hls_sink_lifetime`).
  Сборки `./compile_linux.sh --arch amd64` и `--arch arm64` — PASS.
  Исправлен тест множественных PulseAudio servers: тестовые сокеты теперь
  попадают в шаблон `/tmp/pulse-*/native`; зависание воспроизведено и устранено.
  Проверки не доказывают физический звук, реальный AirPlay или FSM целиком.
- **Осталось:** UX-008/UX-010/UX-011/UX-013 требуют проверки на устройстве;
  UX-012 не исправлен; UX-001 требует интеграционной регрессии.
- **Review:** самопроверка основным агентом; независимое архитектурное и
  аппаратное review не выполнено.
- **Следующий шаг:** пользователь проверяет playback через явный и
  автоматический HA PulseAudio, звук и повторное подключение; архитектор
  проверяет новый diff и результаты.

### 2026-11-29 — Обрыв галереи после остановки GDM: занят HDMI audio

- **Установлено анализом:** `develop`, база `115e9f4`; пользователь сообщил
  об исправном `master` и обрыве видео из галереи в `develop` после остановки
  display manager. Сохранена локальная копия серверного `uxplay.log` запуска
  16:19:52. Видео достигает `PLAYING`; первая ошибка при старте AAC-ELD:
  `Could not open audio device for playback. Device is being used by another
  application.` Далее закрывается RAOP-соединение и повторяется более 52 тысяч
  сообщений об этой ошибке. Ошибок `drmModeSetPlane` и записи exit code в этом
  логе нет. PCM3 после завершения UxPlay держит `pulseaudio`, PID 3504 в Docker.
- **Backend:** пользовательский PipeWire сообщает Dummy Output. Read-only
  запрос через установленную `libpulse` к HA socket от `yarko` успешен;
  default sink — `alsa_output.pci-0000_00_1f.3.hdmi-stereo`. Launcher ищет
  sockets с именем `native` в других каталогах, поэтому этот endpoint не
  находит автоматически. Явный `--alsa-device` обходит PCM guard.
- **Проверки:** read-only SSH: `systemctl is-active`, `ps`, proc-status/cgroup,
  `wpctl status`, поиск sockets, `stat`/`sha256sum`, чтение лога и server-info
  без звукового потока. Launcher совпадает с локальным `115e9f4` (реализация
  `d3ec807`), native-бинарник — с локальным build-артефактом; исходный commit
  бинарника этим не доказан. `git diff master..develop -- uxplay.cpp lib
  renderers` пуст. Проверены код launcher, audio error callback и shell-тесты
  чтением; runtime-тесты/сборки не запускались, executable-код не менялся.
  Документы проверены `git diff --check` и проверкой локальных ссылок.
- **Осталось:** UX-008/UX-012/UX-013; UX-009, UX-010, UX-011, UX-001.
  Работоспособность прежнего `master` — сообщение пользователя; сравнения
  обоих запусков с одинаковым бинарником/backend в этой задаче не было.
- **Review:** архитектор, ревизия `115e9f4`: недостаточно данных для принятия
  восстановления воспроизведения; текущая ошибка аудио подтверждена логом.
- **Следующий шаг:** пользователь запускает через явный HA PulseAudio socket,
  исполнитель проверяет результат и готовит ограниченные исправления; затем
  review архитектора. На сервер ничего не устанавливалось и не менялось.

### 2026-11-29 — Подготовка headless-проверки KMS и регрессия 60 Hz

- **Установлено анализом:** `develop`, база `f47b1b1`; активный
  `display-manager.service` — static/alias `gdm.service`, графическая сессия
  GDM Wayland на `seat0`. Вывод `master` и текущего launcher одинаково использует
  `kmssink`; native video renderer не менялся. Владение DRM master GDM пока
  не доказано. HA Supervisor, Docker и containerd активны в `multi-user.target`;
  пользователь разрешил headless без GUI/autologin. Обнаружена отдельная
  регрессия UX-009: в `be18951` был `modetest`-путь, исчез в `609e5d0`;
  `modetest` на сервере видит 1080p60, текущий профиль UxPlay — `AVC:1080,0`.
- **Проверки:** read-only `systemctl get-default/show/cat`, `loginctl`, `ps`,
  `modetest -p`, checksum установленного launcher на homeserver и
  `git diff master..develop`/`git show` локально;
  runtime-тесты и сборки в этом анализе не запускались. Службы/HA не менялись.
- **Осталось:** UX-011 (контрольный тест без GDM и звук/видео), UX-009 (частота),
  UX-010 (cold-start) и UX-001. Одна только ошибка `EACCES` не идентифицирует
  DRM master и не доказывает регрессию native-кода.
- **Review:** ожидает review архитектора по результатам аппаратной проверки.
- **Следующий шаг:** пользователь с sudo останавливает только display manager,
  повторяет AirPlay и возвращает результат; при успехе фиксирует
  `multi-user.target`. Исполнитель затем правит UX-009 отдельно.

### 2026-11-29 — Явный ALSA device при ELD=0 (UX-010)

- **Реализовано:** `develop`, база `a678a1f`, commit `d3ec807`: исправлен сброс
  `--alsa-device` после разбора CLI, удалён оставшийся в конце shell-скрипта
  `EOF`/`echo written`, диагностика сообщает DRM enabled/DPMS. PulseAudio
  выбирает активный sink, а не отвергает весь сервер из-за сохранённого
  `auto_null`; проверка default PulseAudio без явного socket не использует
  старый кэш ошибки. Автоматического modeset и изменения HA audio нет.
- **Проверки:** `bash -n uxplay-home compile_linux.sh tests/test_linux_home*.sh`,
  `bash tests/test_linux_home_cold_start.sh`, четыре прежних launcher-теста,
  `bash tests/test_linux_home_args.sh`, `git diff --check` — PASS локально с fake
  UxPlay/оборудованием; полный набор проверен дважды после изменения кода.
  Read-only SSH: homeserver HDMI connected/disabled,
  DPMS Off, ELD=0, PCM3 closed, PipeWire Dummy Output. Тесты не проверяют
  физический звук, AirPlay и эффект KMS modeset.
- **Осталось:** UX-010 требует проверки на устройстве; UX-008 (занятость
  `--alsa-device` не определяется автоматически), UX-001 и UX-005 открыты.
- **Review:** ожидает review архитектора; независимой аппаратной проверки нет.
- **Следующий шаг:** пользователь после review обновляет launcher и проверяет
  звук/ELD при явном устройстве; архитектор оценивает новый diff и результат.

### 2026-11-29 — Диагностика cold start ELD на homeserver

- **Реализовано / анализ:** base `c6c5930`. Read-only диагностика homeserver:
  ELD невалиден (`monitor_present=0`, `eld_valid=0`), DRM connector `connected`,
  но `enabled=disabled`, `dpms=Off`; HA Audio после reboot имеет пустую карту и
  `Dummy Output`; PCM `closed`. Пользовательский PipeWire имеет `Dummy Output`.
  Launcher корректно ждёт валидный ELD. Принудительный ALSA-path с
  `--alsa-device plughw:CARD=PCH,DEV=3 --require-hdmi-audio 0` проходит
  диагностику как `ready`, но реальный звук и активация ELD после старта
  не проверены. Добавлен UX-010.
- **Проверки:** shell-тесты не перезапускались в этой диагностической задаче;
  код не менялся. Прочитаны `AGENTS.md`, `STATUS.md`, `ARCHITECTURE.md`,
  `ISSUES.md`, `ROADMAP.md`, код `uxplay-home` и тесты. `git status` чистый
  до этого обновления документов.
- **Осталось:** UX-010; UX-001, UX-006, UX-009. Доступ к HA PulseAudio
  не подтверждён; ELD=0 и DPMS Off наблюдались одновременно, причинная связь
  пока не установлена.
- **Review:** самопроверка основным агентом; независимое review не выполнено.
- **Следующий шаг:** пользователь проверяет пробуждение ТВ/выбор входа и
  запуск с принудительным ALSA device; результат передать архитектору.


### 2026-11-29 — CLI-флаги и backend PulseAudio для uxplay-home

- **Реализовано:** runtime-конфигурация переведена с `UXPLAY_*` на CLI-флаги
  (`--audio-backend`, `--pulse-server`, `--alsa-device`, `--video-sink`,
  `--decoder`, `--require-hdmi-audio`, `--display-poll-seconds`,
  `--restart-on-failure`, `--restart-delay-seconds`, `--drm-root`,
  `--asound-root`, `--dri-root`, `--log-file`, `--debug`, `--diagnose`,
  `--no-wait`, `--help`). Неизвестные аргументы теперь ошибка.
  Добавлен выбор backend `auto|pulse|alsa`; `pulse` не ждёт ALSA PCM,
  `auto` ищет доступные PulseAudio-серверы и при необходимости запрашивает
  выбор или откатывается на ALSA. Добавлены функции проверки PulseAudio
  через `gst-launch` и `pactl`/`wpctl`.
  Исправлен синтаксис `gst-launch` для `pulsesink server=...` (отдельный аргумент).
- **Проверки:** `bash -n uxplay-home` и все `tests/test_linux_home*.sh` — PASS,
  каждый тест запущен дважды. Новые тесты покрывают CLI-флаги, PulseAudio
  backend, fallback на ALSA и ошибку неизвестного аргумента.
- **Осталось:** UX-001…UX-009. Доступность HA system PulseAudio для обычного
  пользователя не подтверждена; на homeserver доступен только пользовательский
  PipeWire с `Dummy Output`. Требуется проверка socket/прав при включённом HA audio.
- **Review:** самопроверка основным агентом; независимое review не выполнено.
- **Следующий шаг:** пользователь обновляет пакет/launcher, проверяет
  `uxplay-home --diagnose`, затем при необходимости настраивает доступ к
  HA PulseAudio или использует `--audio-backend alsa`.


### 2026-11-29 — Исправление зависимости AMD64 installer (UX-009)

- **Реализовано:** на базе `783ddcf` обязательный `kms++-utils` заменён на
  Debian `libdrm-tests`; добавлен read-only `modetest -D <card> -c` с фильтрацией
  connector и interlace. `kmsprint` сохранён как fallback для Raspberry.
  Без сведений о частоте остаётся консервативный 30 fps профиль.
- **Проверки:** четыре shell-теста — PASS, включая новые modetest-сценарии:
  другой connector, 1080i60, 59.94 Hz и ошибка запроса; `bash -n` и diff-check —
  PASS. Все зависимости из installer разрешены через `apt-get -s install`
  в одноразовом Debian Bookworm build-контейнере. AMD64-пакет пересобран.
  Read-only `apt-cache policy` на homeserver подтвердил доступность
  `libdrm-tests` 2.4.114-1+b1; `modetest` там ещё не установлен.
- **Осталось:** UX-009 ожидает установки на хосте; UX-001…UX-008 сохраняются
  (UX-005 частично улучшен). Реальное чтение режимов через новый modetest-путь
  на телевизоре не выполнено; ARM64 архив в этой задаче не пересобирался.
- **Review:** самопроверка основным агентом; независимое review не выполнено.
- **Следующий шаг:** пользователь обновляет пакет на homeserver, выполняет
  `./install.sh`, затем `uxplay-home --diagnose` и проверяет воспроизведение.

### 2026-11-29 — Документы и правила работы агентов

- **Реализовано:** правила ролей/передачи, карта компонентов и FSM, контракты
  владения, реестр UX-001…UX-008, очередность задач и аппаратная матрица.
  Основание — код и история Git на `8f4b96f` плюс результаты предыдущей задачи.
- **Проверки:** сверка символов/переходов с кодом и истории исправлений
  с Git выполнена; локальные Markdown-ссылки, парность code fences и whitespace
  во всех пяти файлах — PASS. Runtime-тесты и сборки в этой документационной
  задаче не запускались, поскольку executable-код не менялся.
- **Осталось:** UX-001…UX-008. Документы не заявляют полного аудита всех гонок
  и не закрывают аппаратные проверки историческими отзывами пользователя.
- **Следующий шаг:** использовать этот комплект для передачи исполнителю;
  подготовить аппаратную регрессию, результаты передать системному архитектору.

### 2026-11-29 — Review plan, исправления и merge в develop

- **Реализовано:** busy PCM переведён из ошибки зависимостей в ожидание;
  добавлено распознавание owner TID/формата proc-status, подтверждение
  освобождения двумя опросами, cold-start HDMI, отдельные HLS 30/60 limits,
  recovery после аварии и актуализация документации. Merge: `8f4b96f`.
- **Проверки:** `bash -n` и `git diff --check` — PASS;
  `test_linux_home.sh`, `test_linux_home_audio.sh`,
  `test_linux_home_decoder.sh`, `test_linux_home_restart.sh` — 4/4 PASS.
  Fake exit 139 проверяет реакцию launcher, не воспроизводит native segfault.
  `./compile_linux.sh --arch amd64` и `--arch arm64` — PASS.
  Оба пакета содержат совпадающий с исходником единый launcher.
  На обоих стендах выполнен только новый launcher `--diagnose`, без запуска
  receiver и установки; результаты приведены в таблице выше.
- **Артефакты:** `dist/uxplay-1.74.7-linux-amd64.tar.gz` и
  `dist/uxplay-1.74.7-linux-arm64.tar.gz` (локальные, не хранятся в Git).
- **Осталось:** аппаратная регрессия/soak актуального merge; отсутствие
  зависаний и всех ошибок FSM не доказано четырьмя shell-тестами.
- **Следующий шаг:** аппаратные проверки и отдельная работа по UX-002/UX-003.

## Формат следующей записи

```text
### YYYY-MM-DD — Название задачи
- Реализовано / результат анализа: …; ветка и базовый commit: …
- Проверки: команды, ревизия, среда, PASS/FAIL/не запускалось и причина: …
- Осталось: ID проблем, ограничения, блокеры: …
- Review: кто и какую ревизию проверил; результат или «ожидает»: …
- Следующий шаг: конкретное действие и ответственный: …
```
