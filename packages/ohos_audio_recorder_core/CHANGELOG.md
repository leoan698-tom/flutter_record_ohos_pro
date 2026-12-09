# Changelog

## 1.0.0

- Initial release of `@leoan/ohos-audio-recorder-core` for HarmonyOS NEXT (API 12+).
- Dual-engine recording (`AudioCapturer` for `pcm16bits` / `wav` / `flac` / streaming + `AVRecorder` for AAC/AMR/OPUS).
- Added 44-byte WAV RIFF header patching, verbatim FLAC encoder (`fLaC` + CRC-8/CRC-16), hardware 3A `SourceType` mapping, `listInputDevices`, and `audioInterrupt` handling.
