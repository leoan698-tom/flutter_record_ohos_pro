# @leoan/ohos-audio-recorder-core

Pure ArkTS HarmonyOS NEXT dual-engine audio recorder core (`AudioCapturer` + `AVRecorder`) supporting real-time PCM16 streaming, stop-time RIFF WAV header patching, lossless FLAC framing, hardware 3A (`AEC`/`ANS`/`AGC`) via `SOURCE_TYPE_VOICE_COMMUNICATION`, and `audioInterrupt` pause/resume recovery. Zero Flutter engine dependency.

## Installation

```bash
ohpm install @leoan/ohos-audio-recorder-core
```

## Required Permission (`module.json5`)

```json
{
  "module": {
    "requestPermissions": [
      {
        "name": "ohos.permission.MICROPHONE",
        "reason": "$string:mic_permission_reason",
        "usedScene": { "abilities": ["EntryAbility"], "when": "inuse" }
      }
    ]
  }
}
```
