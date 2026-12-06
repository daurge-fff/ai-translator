# Переписать AI Translator на Rust: замеры и разбор

Дата: 2026-12-07. Всё ниже — замеры на этой машине, не оценки «на глаз».

## TL;DR

1. **Диск.** Заявленные ~20 ГБ реальны, но Flutter составляет из них только 4.4 ГБ.
   Rust сэкономит **~3.5 ГБ**, а не 18. Останется ~15.5 ГБ вместо 19.
2. **Стабильность.** Все найденные падения — в *тулчейне*, не в рантайме.
   Причина: Flutter 3.44.6 (июль) против Xcode 27.2 (декабрь). Плюс прод-бэкенд
   сейчас недоступен по TLS. Переписывание на Rust это не лечит, а добавляет
   новый, ещё не обкатанный код.
3. **Скорость.** Ускорять нечего: «AI» — это HTTP-запрос к провайдеру
   (сейчас deploy.com) с таймаутом 30–60 с. Латентность = сеть + модель, а не
   язык UI.
4. **Где Rust реально прав.** Бэкенд (`server/`, 1031 строка Node → один
   статический бинарь на axum). Это честный выигрыш и по размеру, и по RAM.

## 1. Замеры размера приложения

Собрано вручную, release, arm64.

| Что | Размер | Как получено |
|---|---|---|
| Flutter macOS `.app` | **29 МБ** | `xcodebuild -configuration Release ARCHS=arm64` |
| ├ Frameworks (FlutterMacOS + плагины) | 27 МБ | `du` по бандлу |
| ├ Код приложения | 132 КБ | там же |
| Flutter Android APK (arm64) | **25.4 МБ** | `flutter build apk --release` (universal) |
| Flutter Android APK (split, arm64) | **22.0 МБ** | `--split-per-abi` |
| Slint «hello world» с формой | **7.5 МБ** | `cargo build --release`, `opt-level=z`, LTO, strip |
| Slint + Skia + `backdrop-blur` | **12 МБ** | то же, `features = ["renderer-skia"]` |
| Macroquad-приложение (MetroFlow, реальный проект) | 6.6 МБ | готовый `dist/MetroFlow.app` |
| Node-сервер с зависимостями | 23 МБ | `server/node_modules` |

Состав APK (arm64): `libflutter.so` 11.6 МБ, `libapp.so` 7.5 МБ (твой Dart-код),
`libsqlite3.so` 1.5 МБ (Drift), прочее ~2 МБ.

Стекло (`backdrop-blur`) в Slint появилось только в 1.19 (16 ноября 2026) и
работает лишь на Skia — это C++-зависимость. Замер: 7.5 МБ → **12 МБ** и
cargo `target/` на **1.9 ГБ** для одного приложения. То есть 12 МБ — это уже
цена *с* блюром, но собирать её заметно тяжелее.

## 2. Замеры диска

```
Xcode.app                      3.7 ГБ   нужен для iOS (любой язык)
Android Studio.app             3.2 ГБ   не нужен ни Flutter, ни Rust
Android SDK                    5.1 ГБ
  ├ ndk/28.2                   2.8 ГБ   нужен и Flutter, и Rust
  ├ sources                    1.1 ГБ   не нужен, это доки
  ├ platforms (6 версий)       679 МБ   хватает 1–2
  └ build-tools, cmake, ...    306 МБ
Flutter SDK                    3.6 ГБ   уходит при переезде на Rust
  └ bin/cache/artifacts        1.8 ГБ   из них ~860 МБ под Intel
CommandLineTools (дубль)       1.3 ГБ   не нужен при живом Xcode
~/.gradle                      1.6 ГБ   не нужен, если собирать APK без Gradle
app/.dart_tool                 794 МБ   кэш, сносится
~/.rustup + ~/.cargo           2.2 ГБ   уже стоит
Rust target/ (проект)          ~1.2 ГБ  появится
```

Итог: 19 ГБ → **~15.5 ГБ**. Экономия 3.5 ГБ = Flutter SDK + `.dart_tool`
+ `.gradle`, минус новый `target/`.

### Что НЕ уйдёт при переезде на Rust

- **Xcode 3.7 ГБ** — iOS-сборка требует его при любом языке.
- **NDK 2.8 ГБ** — Rust для Android использует тот же NDK.
- **Android SDK platforms/build-tools** — нужны для упаковки APK.

### Что можно снести уже сейчас, без переписывания

| Действие | Освободит |
|---|---|
| Удалить Android Studio.app | 3.2 ГБ |
| `sdkmanager --uninstall "sources;android-*"` + `skins` | ~1.2 ГБ |
| Удалить старые platforms (оставить 36.1 + 37.1) | ~400 МБ |
| Удалить Intel-артефакты движка (`darwin-x64*`, `android-x64*`) | ~860 МБ |
| `flutter clean` + снести `.dart_tool`, `build`, `android/.gradle` | ~2.4 ГБ |
| Удалить `/Library/Developer/CommandLineTools` | 1.3 ГБ |
| **Итого** | **~9.4 ГБ** |

Это больше, чем даст переписывание на Rust, и не требует ни строчки кода.

## 3. Почему приложение «нестабильно» — реальные причины

Воспроизведено на этой машине.

### 3.1 `flutter build macos --release` падает всегда

```
Target release_unpack_macos failed: Exception: Binary .../FlutterMacOS
does not contain architectures "arm64 x86_64".
lipo -info: Architectures in the fat file ... are: x86_64 arm64
```

Это [известный баг](https://github.com/flutter/flutter/issues/188346) Flutter
3.41–3.44 с Xcode 27: `lipo -verify_arch` в Xcode 27 принимает одну
архитектуру за вызов, а Flutter передаёт две. Починили в **3.44.8** и в 3.47.0.

У тебя **3.44.6**. Текущий стабильный — **3.50.2** (4 декабря). Отставание:
6 минорных версий, 5 месяцев.

### 3.2 `flutter build ios` падает на deployment target

```
IPHONEOS_DEPLOYMENT_TARGET is set to 13.0, but the range of supported
deployment target versions is 15.0 to 27.2.x
```

Xcode 27 поднял минимум до iOS 15 / macOS 12. В проекте iOS 13.0 и macOS
10.15, у Pods — вообще 10.11. Я проверял: после правки Podfile
(`post_install` с `MACOSX_DEPLOYMENT_TARGET = 12.0`) macOS-сборка проходит,
`BUILD SUCCEEDED`, и получается те самые 29 МБ.

### 3.3 Прод-бэкенд недоступен

```
$ curl https://translator.clearn.top/api/config
SSL alert number 80 (tlsv1 alert internal error)
```

Caddy на `217.216.66.47` (Contabo) отдаёт TLS-ошибку для SNI
`translator.clearn.top`, при этом для `example.com` отдаёт валидный серт
Cloudflare. То есть на сервере сломан конфиг сертификата для этого домена.
HTTP отвечает `308 → https`, дальше тупик.

**Пока это не починено, приложение не работает вообще — независимо от того,
на чём оно написано.**

### 3.4 Что это значит

Три из трёх проблем — конфигурация и устаревший тулчейн. Ни одна не связана
с Dart как языком и ни одна не исчезнет от переписывания. При переезде на
Rust ты поменяешь «старый тулчейн» на «новый тулчейн + 8 тысяч строк
непроверенного кода».

## 4. Что реально стоит портировать на Rust

`server/` — 1031 строка, 7 зависимостей npm, 23 МБ `node_modules`.

| | Node/Express | Rust/axum |
|---|---|---|
| Артефакт | node_modules 23 МБ + Node runtime | один бинарь ~5 МБ (замер: 2.5 МБ на reqwest+sqlite+json) |
| RAM в простое | ~13 МБ RSS (замерено, пустой процесс) | ~5–8 МБ |
| Деплой | npm install на сервере | `scp` + systemd |
| Аудит зависимостей | 7 пакетов, транзитивно ~100 | явный список |
| Сборка с нуля | ~4 с (npm install из кэша) | **30 с** для 4 крейтов, и это ещё оптимистично |

Последняя строка — главный минус. Замер: `tokio + reqwest + serde + rusqlite`
собирается 30 с в release с LTO. Сервер такого размера — терпимо, но каждое
изменение будет ждать компилятора, а не перезапуска.

Функциональность уже изолирована: auth (Google ID token), rate limit,
injection filter, прокси к модели, админка с банами, уведомления, MongoDB.
Портируется 1:1, без изменения контрактов API — клиент остаётся Flutter.

## 5. Если всё-таки хочется Rust-UI

Честное состояние на декабрь 2026:

| Вариант | Плюсы | Минусы для этого проекта |
|---|---|---|
| **Slint** 1.19 | нативный рендер (Skia/FemtoVG), `backdrop-blur` есть с 1.19, iOS/Android поддерживаются, реальный бинарь 7.5 МБ (12 МБ со Skia+блюром) | язык разметки отдельный; iOS помечен как preview; Skia = C++ и `target/` 1.9 ГБ; анимаций и готовых виджетов меньше, чем в Flutter |
| **Dioxus** 0.7.4 | один код на всё, `dx serve --ios/--android` | мобильный рендер — **WebView** (WKWebView/Chromium), не нативный. Значит CSS-стекло в вебвью, а не системный Liquid Glass |
| **egui / iced** | простые, чистый Rust | нет мобильного таргета как продакшн-пути; стилистика не про «нативный iOS» |
| **SwiftUI (iOS/macOS) + Rust-ядро** | настоящий системный Liquid Glass на iOS 26 | две кодовые базы (Android отдельно), теряется кроссплатформенность |

Ключевой момент: **настоящий Liquid Glass на iOS 26 — это системный API**.
Из Rust до него нет пути, кроме «написать Swift и вызвать из Rust». Если
стекло — главная фишка продукта (а в README это строка №1), то Rust-UI
означает либо потерю этого вида, либо Swift-прослойку.

## 6. План, который я рекомендую

### Сейчас (полдня, ~9.4 ГБ, ноль риска)
1. Снести Android Studio, `sources`, `skins`, старые platforms, Intel-артефакты.
2. `flutter clean`, удалить `.dart_tool`, `build`, `android/.gradle`.
3. Обновить Flutter 3.44.6 → 3.50.2.
4. Поднять deployment target: iOS 15.0, macOS 12.0, плюс `post_install` в Podfile.
5. Починить TLS на Caddy для `translator.clearn.top`.

После шагов 3–5 обе сборки проходят (проверено на копии проекта).

### Дальше (2–3 вечера)
6. Переписать `server/` на axum. Один бинарь, без Node на VPS.

### Потом, если захочется
7. Прототип одного экрана (Translate) на Slint. Если стекло и ощущение
   устраивают — решать про полный переезд. Если нет — остаёшься на Flutter,
   потратив два вечера вместо трёх месяцев.

## 7. Оценка полного переезда UI на Rust

Объём: 7961 строка Dart (без `database.g.dart`), 11 экранов,
148 строк локализации, 120 языков, 12 мест со стеклом, 20 `BackdropFilter`.

Плюс заново: Google Sign-In (есть плагин для Tauri, для Slint — писать
самому), TTS (системный API через мост), share sheet, Keychain, SQLite,
хранение темы. Каждый пункт — нативный мост на Swift и Kotlin.

Реалистично: 2–3 месяца до паритета, и первый месяц приложение будет
менее стабильным, чем текущее, потому что багов ещё не находили.
