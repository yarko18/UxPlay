# Статус и передача следующей сессии

Обновлено: 2026-11-29 (Europe/Prague).

## Текущий снимок

- База: `develop`, `f47b1b1`; перед работой проверить фактический HEAD и
  рабочее дерево.
- Последние изменения реализации до задачи: `c6c5930` (проверка PulseAudio),
  `609e5d0` (CLI/backend). Протокольная C/C++ FSM этим diff не затронута.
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
  При mirroring TV получает сигнал, но остаётся чёрным, iPhone отключается;
  `kmssink` пишет `drmModeSetPlane failed: Permission denied (13)` (UX-011).

## Тестовые платформы

Данные из истории проекта и диагностики 2026-11-29; не считать адреса или
состояние оборудования вечными. Секреты подключения здесь не хранятся.

| Стенд | Известно | Последняя read-only диагностика |
| --- | --- | --- |
| Raspberry Pi 3B+, `yarko@192.168.0.241` | ARM64/aarch64, проект `/home/yarko/UxPlay`, V4L2 H.264; источник сведений о модели — пользователь | HDMI disconnected, `/dev/dri/card0` read-write, `v4l2h264dec` найден, launcher ожидает display/audio |
| PC `yarko@192.168.0.95` | AMD64/x86_64, Debian Bookworm по истории APT, Intel/VA decoder; точные CPU/RAM здесь не верифицированы | До mirroring: HDMI-A-1 `connected`, ELD=0; после попытки: `enabled`/DPMS On, ELD=1, PCM3 RUNNING. Активна графическая сессия GDM/Wayland; статус DRM master требует root-проверки. |

Ранее конфликт звука был связан с Home Assistant audio (PID 3620 по старой
диагностике). Сейчас PCM закрыт; отсутствие ELD не доказывает, что HDMI-звук
появится после запуска UxPlay или принудительного modeset.

Основной исторический путь PC-пакета:
`/home/yarko/UxPlay/uxplay-1.74.7-linux-amd64/`.
Логи: `uxplay.log`, переименованные `uxplay1.log`/`uxplay2.log` в каталоге
пакета; ранее также `/home/yarko/uxplay2.log`, `/home/yarko/uxplay3.log` и
`/home/yarko/UxPlay/uxplay.log`. Наличие, даты и соответствие commit проверять
заново; имя пакета `1.74.7` не идентифицирует Git-ревизию однозначно.

## Следующий шаг

Пользователь с sudo временно останавливает `display-manager.service` на
homeserver и повторяет mirroring с текущим `uxplay-home` (UX-011). Если отказ
KMS исчезнет, установить `multi-user.target` по умолчанию без GUI/autologin и
проверить после reboot. HA не менять: `hassio-supervisor`, Docker и containerd
принадлежат `multi-user.target`. Независимо восстановить `modetest` (UX-009)
перед матрицей FPS, затем проверить UX-010/UX-001.

## Журнал задач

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
