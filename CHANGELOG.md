# Changelog

## 1.2.0

- Upgraded `record_platform_interface` compatibility to `>=2.1.0 <3.0.0` (supports `record ^6.1.0` and `^7.2.0`).
- Extracted pure ArkTS `@leoan/ohos-audio-recorder-core` HAR for OHPM central registry compatibility.
- Added `AudioCapturer` + `AVRecorder` dual-engine recording, `wav` 44-byte RIFF seek-back patching, lossless `flac` encoding, `streamBufferSize` slicing, hardware 3A `SOURCE_TYPE_VOICE_COMMUNICATION`, `listInputDevices`, and `audioInterrupt` recovery.
