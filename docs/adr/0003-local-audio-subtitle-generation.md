# ADR 0003: Generate audio subtitles on the user's device

## Status

Retired. Audio subtitle generation and its post-generation translation were
removed from the product. Translation of existing subtitles remains supported.
This record describes the retired implementation. [ADR 0017](0017-japanese-audio-subtitles.md)
records the decision to restore generation with a different recognition model.
Linux ARM64 releases were also retired on 2026-11-12; see
[ADR 0010](0010-common-audio-effects-backend.md) for current platform support.

## Decision

Audio Subtitle Generation runs on the user's device. Audio is never uploaded to
a transcription service. Generated subtitle text is automatically translated by
the existing translation sources, using the selected source, fallback order and
global translation target. The existing first-use translation confirmation and
translation-saving preference apply. Original subtitles remain available when
translation fails. Recognition models are downloaded on demand and reused locally.

The first version uses the official sherpa_onnx Flutter binding with the Japanese
ReazonSpeech model and a shared miniaudio decoder bridge for MP3, WAV and FLAC.
The binding provides a Linux ARM64 library selection path. This combination
preserves the existing iOS 13 baseline and Linux ARM64 release target. The
trade-off is maintaining one shared decoder C ABI and its
build integration for the existing platform architectures.

The format expansion retains miniaudio and falls back to the libmpv already used
by media_kit when miniaudio cannot open an audio file. A separate libmpv instance
passes mono PCM through a bounded local pipe for AAC, M4A, Ogg, and Opus. On
Linux, the system libmpv must include PCM output and the corresponding decoders.

## Evidence

- [Sherpa Linux library selection](https://github.com/k2-fsa/sherpa-onnx/blob/master/flutter/sherpa_onnx_linux/linux/CMakeLists.txt)
- [ReazonSpeech models](https://k2-fsa.github.io/sherpa/onnx/pretrained_models/offline-transducer/zipformer-transducer-models.html)
- [miniaudio decoder support](https://github.com/mackron/miniaudio)
