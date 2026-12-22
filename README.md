# НЕВА 4.0 для iPhone (Native Swift + SwiftUI)

Нативное iOS-приложение (голосовой менеджер для работы с заявками на охрану), полностью переписанное на языках, официально поддерживаемых Apple iOS: **Swift 5 + SwiftUI** и компактный **C++17** мост для ONNX Runtime (+ C API Vosk). Без Go, WebView, JavaScript, HTML/CSS и Python.

## Что внутри

- **Интерфейс (SwiftUI, iOS 16.4+)**: 5 вкладок (`Сценарий`, `Заявки`, `Тренажёр`, `Связь`, `Ещё` → `Мой менеджер`, `Ветки`, `Заинтересованы`, `Отчёты`).
- **Телефония (чистый Swift)**: собственный клиент SIP/UDP (RFC 3261, Digest Auth MD5 401/407, 423 Min-Expires, переиспользование регистрации 45 сек, Q.850 диагностика, CANCEL/BYE/OPTIONS) и RTP G.711 A-law / µ-law (RFC 3550).
- **Локальный ИИ на iPhone**:
  - **Vosk** (`Vosk.framework` + русская модель `vosk-model-small-ru-0.22`) — офлайн распознавание речи.
  - **RuBERT Tiny2** (`onnxruntime.framework` + `model.onnx`) — локальный смысловой поиск ответов.
  - **OpenVoice V2** (`ref_encoder.onnx`, `converter.onnx`) — перенос тембра голоса по образцу 5–30 сек (из файла или с микрофона iPhone).
- **Аудио и речь (AVFoundation)**: нативная запись микрофона (`AVAudioRecorder`), импорт WAV/MP3/M4A (`AVAudioFile` + `AVAudioConverter`), воспроизведение с регулировкой темпа (`AVAudioPlayer`), русская системная озвучка изменённых реплик (`AVSpeechSynthesizer`).
- **Excel (.xlsx) на чистом Swift**: импорт заявок (дедупликация по телефону и компании, стоп-лист, до 5 000 контактов) и экспорт шаблона, списка заинтересованных и 4-листового отчёта через стандартное меню «Поделиться» iOS.

## Установка IPA на iPhone

Потребуется iPhone с **iOS 16.4 или новее** и средство подписи IPA (**Sideloadly** или **AltStore**).

1. Скачайте **`NEVA-Swift-iPhone.ipa`** из раздела [Releases](https://github.com/ceciliamanningwnz364-hue/perezvon-ios/releases).
2. Подключите iPhone к ПК, откройте Sideloadly (или AltStore), перетащите `.ipa` и подпишите своим Apple ID.
3. На iPhone откройте **Настройки → Основные → VPN и управление устройством** и подтвердите доверие разработчику (а также включите **Режим разработчика** в разделе **Конфиденциальность и безопасность**, если потребуется).

## Самостоятельная сборка на Mac

С Xcode 16+ выполните:

```bash
bash scripts/build.sh
```

Скрипт запустит юнит-тесты ядра и SIP/RTP, загрузит и проверит по SHA-256 фреймворки Vosk и ONNX Runtime + модели, соберёт ARM64-приложение для iOS 16.4 и упакует `build/NEVA-Swift-iPhone.ipa`.
