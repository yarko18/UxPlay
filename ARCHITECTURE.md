# Архитектура UxPlay Home

Снимок реализации: `develop`, `d3ec807` (UX-010),
2026-11-29.
Это описание текущего кода и обязательных контрактов. Намерения по развитию
вынесены в [ROADMAP.md](ROADMAP.md), ограничения — в [ISSUES.md](ISSUES.md).

## Назначение и границы

Форк принимает screen mirroring, AirPlay audio и прямое удалённое видео
(YouTube HLS, проверявшиеся Safari-сценарии), выводя видео и звук на телевизор.
Основной сценарий — headless Linux, KMS-видео и HDMI ALSA-аудио.
Upstream поддерживает больше платформ и режимов, чем проверено в этом форке.
Поддержка любого Safari-сайта, DRM-видео, кодека или FPS не гарантирована.

## Компоненты

| Компонент | Ответственность | Основные файлы |
| --- | --- | --- |
| Launcher | Проверка runtime/HDMI/PCM, выбор профиля, запуск и остановка дочернего процесса, recovery | [uxplay-home](uxplay-home) |
| Координатор приложения | Настройки, GLib main loop, запросы смены режима, жизненный цикл renderer и аудиосессии | [uxplay.cpp](uxplay.cpp) |
| Протокол и соединения | HTTP/RTSP, pairing, dispatch, control-соединения, остановка media producers | [lib/raop.c](lib/raop.c), [lib/raop_handlers.h](lib/raop_handlers.h), [lib/httpd.c](lib/httpd.c) |
| Mirroring/audio transport | Приём и обработка потоков, буферы, синхронизация времени | [lib/raop_rtp_mirror.c](lib/raop_rtp_mirror.c), [lib/raop_rtp.c](lib/raop_rtp.c), [lib/raop_ntp.c](lib/raop_ntp.c) |
| Прямое видео | URL/playlist, выбор HLS-варианта и аудиодорожки, обслуживание видео для playbin | [lib/airplay_video.c](lib/airplay_video.c) |
| GStreamer renderers | Декодирование и вывод, события bus, состояние pipeline | [renderers/video_renderer.c](renderers/video_renderer.c), [renderers/audio_renderer.c](renderers/audio_renderer.c) |
| Сборка и упаковка | Native AMD64 / cross ARM64, зависимости, единый launcher в пакетах | [compile_linux.sh](compile_linux.sh), [scripts/linux-amd64/build.sh](scripts/linux-amd64/build.sh), [scripts/linux-arm64/build.sh](scripts/linux-arm64/build.sh) |

Путь mirroring: sender → protocol/transport worker → GStreamer `appsrc` →
parser → decoder → decoded-frame queue → converter/sink. Low-latency очередь
отбрасывает уже декодированные кадры, не опорные кадры H.264.

Путь прямого видео: sender/control → подготовка URL/playlist → `on_video_play`
→ главный цикл заменяет renderer → `playbin3` (или `playbin` по настройке)
→ настроенные video/audio sinks. «HLS» в именах кода обозначает этот путь;
его не следует отождествлять исключительно с одним форматом контейнера.

## Управление состояниями внутри процесса

Сейчас нет одного общего enum для всей системы. Есть lifecycle video renderer,
pending-запрос смены режима, признаки удалённой видеосессии, состояние аудио
и состояние protocol-соединений. Их согласованность — часть контракта.

`video_renderer_state_t` в `renderers/video_renderer.c`:

| Состояние | Значение и выход |
| --- | --- |
| `STOPPED` | Renderer отсутствует; инициализация RTP или HLS |
| `INITIALIZING_RTP` | Создаются pipelines; после установки bus watches главный цикл публикует готовность |
| `RTP_READY` | Можно принять codec/geometry и начать mirroring |
| `RTP_ACTIVE` | Выбран и запущен RTP renderer; при смене режима следует teardown |
| `INITIALIZING_HLS` | Создаётся playbin с URL и sinks |
| `HLS_READY` | HLS pipeline подготовлен; start переводит lifecycle в active |
| `HLS_ACTIVE` | Прямое видео; stop/EOS/error/возврат mirroring инициируют смену режима |
| `DESTROYING` | Освобождение renderer; затем `STOPPED` |

Это lifecycle приложения, а не копия `GstState`: `HLS_ACTIVE` не означает,
что первый кадр уже показан или pipeline обязательно находится в `PLAYING`.

Переход RTP → HLS:

1. Настоящее AirPlay control-соединение обозначает подготовку удалённого видео.
   Один capability probe `/server-info` не должен инициировать teardown.
2. Протокольный слой останавливает и присоединяет media producers.
   `RESET_TYPE_RTP_TO_HLS_TEARDOWN` оставляет последний RTP кадр и запускает
   deadline подготовки на 20 секунд; нового HLS URL ещё может не быть.
3. `on_video_play` публикует URL в pending-запросе, отменяет deadline и будит
   главный цикл. Только после этого lifecycle заменяет renderer.
4. Отдельный AirPlay audio renderer останавливается; прямое видео использует
   собственный звук через playbin и тот же настроенный sink.

Переход HLS → RTP:

1. `/stop`, EOS, shutdown, ошибка HLS или новый mirror codec packet инициируют
   возврат. `hls_to_rtp_requested` объединяет дублирующие запросы возврата.
2. Главный цикл снимает watches/таймеры старого loop и заменяет renderer.
   Для сохраняющего перехода control-соединения остаются доступны.
3. RTP producer ждёт readiness через condition variable (не более 10 секунд
   в `video_set_codec_and_size`); флага `hls_video == false` недостаточно.
4. После установки bus watches публикуется `RTP_READY` и возобновляется
   отложенная активная аудиосессия. Sender всё ещё должен прислать поток.

Восстановление: подготовка без URL имеет deadline; ошибка HLS возвращает в RTP,
если нет более нового pending-запроса. При полном сбросе HTTP/RAOP останавливается
с join до уничтожения consumer. Исправления не доказывают отсутствие всех гонок:
автоматической интеграционной проверки всей FSM пока нет (`UX-001`).

## Владение и синхронизация

- Главный GLib lifecycle владеет созданием/заменой/уничтожением video renderer.
  Protocol callbacks публикуют запросы; bus callback не должен уничтожать
  pipeline, из которого он вызван.
- Pending URL и `preserve_connections` защищены `video_request_mutex`.
  Это один заменяемый pending-запрос, не очередь всех команд.
- Lifecycle renderer защищён `renderer_state_mutex`/`renderer_state_cond`;
  режим HLS и отдельные запросы используют atomic-переменные.
- Аудиосессия (`active`, `deferred`, compression type) координируется через
  `audio_session_mutex`. Пока работает HLS, отдельный ALAC/AAC вывод откладывается.
- Worker должен прекратить обращения к consumer до его освобождения.
  Сохранение TCP control-соединения не разрешает обращаться к старому renderer.
- Если video pipeline не достигает `NULL`, текущая защита оставляет ссылки,
  предотвращая опасное освобождение. Это известный компромисс, а не полное
  восстановление ресурсов (`UX-003`).

## Launcher и эксклюзивный звук

Это отдельный уровень управления процессом, не протокольная FSM. Условные
состояния ниже описывают shell-цикл; соответствующего enum в Bash нет.

| Состояние/событие | Поведение |
| --- | --- |
| Runtime недоступен | Диагностика зависимости/прав доступа и выход |
| Нет HDMI/валидного ELD или PCM занят | Ожидание с периодическим опросом; `--no-wait` завершает попытку. При подключённом HDMI и невалидном ELD диагностика показывает `enabled`/DPMS; launcher не устанавливает режим KMS самостоятельно. |
| ELD невалиден, ALSA device указан явно | Launcher использует `--alsa-device` без автоматического выбора PCM по ELD; readiness не доказывает, что HDMI-звук физически появится. Для распознаваемых `hw`/`plughw` устройств проверяется proc-status PCM; custom endpoint без известного status остаётся непроверенным (`UX-008`). |
| Условия готовы | Расчёт профиля и запуск одного дочернего UxPlay |
| Дисплей/обязательный audio endpoint исчез | TERM только своему дочернему процессу, ожидание и новый поиск оборудования |
| Подтверждён чужой PCM owner | Остановить свой UxPlay, дождаться освобождения PCM |
| PCM освободился после конфликта | Подтвердить доступность на двух последовательных опросах перед запуском |
| Неожиданный exit UxPlay | Записать код и повторить через 5 секунд по умолчанию |
| Нормальный exit или сигнал launcher | Завершение; EXIT trap убирает дочерний процесс |

`--restart-on-failure 0` отключает повтор после аварии;
`--restart-delay-seconds` меняет задержку. Ожидание свободного PCM не
резервирует его: между проверкой и открытием другим приложением остаётся гонка.
ALSA owner может быть TID рабочего потока UxPlay, а не PID главного потока.
Launcher чужие процессы не останавливает и их профиль звука не меняет.
Для явных `--alsa-device` в формате `hw`/`plughw` launcher вычисляет PCM status
из `CARD`/`DEV` и проверяет занятость; custom endpoint без доступного proc-status
остаётся ограничением (`UX-008`). `auto` выбирает PulseAudio только при
доступном сервере и пригодном выходе, иначе использует ALSA; обнаруженный
`Dummy Output` не считается рабочим выходом. Наличие слова `auto_null` в
сохранённых настройках PipeWire не заменяет проверку активного sink. Если
системный PulseAudio не позволяет запросить sink через `pactl` или `wpctl`,
успешное соединение само по себе не подтверждает физический вывод. В список
известных socket также входит `/usr/share/hassio/audio/external/pulse.sock`.

## Профиль и упаковка

- Единая точка сборки — `compile_linux.sh --arch arm64|amd64`; алиасы архитектур
  поддерживаются. Образы основаны на Debian Bookworm, артефакты — в `dist/`.
- В оба пакета входит один `uxplay-home`. Старый `run_raspberry_home.sh` удалён.
  Установщики остаются платформенными; ARM64 установщик дополнительно меняет
  конфигурацию WirePlumber (`UX-007`).
- По умолчанию video sink — `kmssink`, audio backend — `auto` (PulseAudio при
  доступном реальном sink, иначе ELD-derived `plughw` через `alsasink`).
  Decoder выбирается V4L2 на aarch64, затем VA/VA-API или software
  в зависимости от доступных GStreamer elements.
- Launcher ограничивает профиль AVC уровнями 240/360/480/720/1080 и отдельно
  вычисляет пределы для 30 и 60 fps. HEVC/VP9/AV1 в его HLS-профиле выключены.
  Mirroring запрашивает 60 fps, только если выбранное разрешение проходит
  проверку KMS-режимов; иначе 30. Это не измерение реальной частоты кадров.
- На Debian AMD64 установщик ставит `libdrm-tests`; launcher снова читает
  progressive-режимы выбранного connector через `modetest -D <card> -c`,
  без modesetting. Если `modetest` отсутствует, используется `kmsprint`
  (Raspberry Pi OS), читающий всю карту (`UX-005`). При ошибке запроса или
  отсутствии обеих утилит выбирается 30 fps без 60 fps HLS.
- `kmssink` предъявляет требование DRM master при показе кадров; доступность
  `/dev/dri/card0` на чтение/запись не доказывает право `drmModeSetPlane`.
  Активный compositor может конкурировать за карту; конкретный конфликт с GDM
  на homeserver проверяется отдельно (`UX-011`). Остановку GUI не поручать
  launcher и не выполнять автоматически при установке пакета.
- Системный GStreamer остаётся runtime-зависимостью. Bookworm `libplist` включён
  в пакет приватно. Установка в `/usr/local` и изменение служб — отдельная
  операция, не следствие успешной сборки.

Описание эксплуатации: [AMD64](scripts/linux-amd64/README-HOMESERVER.md),
[Raspberry Pi](scripts/raspberry/README-RASPBERRY.md). Текущее состояние стендов
и границы подтверждённых проверок: [STATUS.md](STATUS.md).
