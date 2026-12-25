# flutter_record_ohos_pro

> **企业级鸿蒙 NEXT 迁移与音频硬件定制支持**
>
> 遇到流式 ASR 语音识别断帧、硬件回声消除（AEC/ANS）失效、蓝牙麦克风路由切换或 `record` 高版本依赖冲突？欢迎通过 **[GitHub Enterprise Customization Issue 表单](https://github.com/leoan698-tom/flutter_record_ohos_pro/issues/new?template=enterprise_customization.yml)** 或 **[AtomGit 国内镜像 Issues](https://atomgit.com/lanan_leo/flutter_record_ohos_pro/issues)** 提交您的业务场景与联调需求。

## 官方已上架地址与双仓镜像

- **OpenHarmony 三方库中心仓（已过审上线）**：[`ohos_audio_recorder_core`](https://ohpm.openharmony.cn/#/cn/detail/ohos_audio_recorder_core)（支持直接 `ohpm install ohos_audio_recorder_core`）
- **AtomGit 国内镜像仓（企业内网直连）**：https://atomgit.com/lanan_leo/flutter_record_ohos_pro
- **GitHub 主仓**：https://github.com/leoan698-tom/flutter_record_ohos_pro

补齐社区版 `record_ohos` 长期缺失的核心生产能力：兼容 **`record ^6.1.0 / ^7.2.0`**（`record_platform_interface >=2.1.0 <3.0.0`），基于 OpenHarmony `@kit.AudioKit` (`AudioCapturer`) 与 `@kit.MediaKit` (`AVRecorder`) 双引擎架构，采用 **“纯原生 ArkTS 核心 HAR（零 Flutter 引擎依赖，可过审 ohpm 中心仓）+ Flutter 联邦插件桥接层”**。

## 相比社区旧版 `record_ohos` 补齐了什么？

| 能力项 | 社区旧版 `record_ohos` | `flutter_record_ohos_pro` |
| :--- | :--- | :--- |
| `record_platform_interface` 版本 | 锁死 `^1.0.2`（与新版本冲突） | 兼容 `>=2.1.0 <3.0.0`（支持 `record ^6.1.0 / ^7.2.0`） |
| `wav` / `pcm16bits` 文件录制 | 不支持 | 基于 `AudioCapturer` 实时落盘并在 `stop()` 时回填 44 字节 RIFF 长度头 |
| `flac` 无损编码 | 不支持 | 纯 ArkTS 无损 FLAC Verbatim 编码（含 `STREAMINFO` + CRC-8/CRC-16） |
| `startStream` + `streamBufferSize` | 缺少按帧定长切片 | 环形缓冲精确切片吐出固定字节长度 PCM 帧，直接喂给 ASR 引擎 |
| `echoCancel` / `noiseSuppress` / `autoGain` | 标记 `no`（未实现） | 自动切换 `SOURCE_TYPE_VOICE_COMMUNICATION` 激活硬件 3A |
| `audioInterruption` 打断恢复 | 来电打断后假死 | 监听 `audioInterrupt` 区分 `none` / `pause` / `pauseResume` |
| `listInputDevices` | 缺少真机麦克风枚举 | 基于 `AudioRoutingManager.getDevicesSync(INPUT_DEVICES_FLAG)` |

## 接入方式

### 1. Flutter 项目引入（无需等待上游合并）

```yaml
dependencies:
  record: ^7.2.0
  record_ohos:
    git:
      url: https://github.com/leoan698-tom/flutter_record_ohos_pro.git
      # 国内网络 / 企业内网推荐使用 AtomGit 镜像：
      # url: https://atomgit.com/lanan_leo/flutter_record_ohos_pro.git
      ref: main
```

### 2. 纯 ArkTS 项目直接引用核心 HAR

```bash
ohpm install ohos_audio_recorder_core
```

### 3. 必需权限（`ohos/entry/src/main/module.json5`）

见 [example/ohos/entry/src/main/module.json5](example/ohos/entry/src/main/module.json5)：声明 `ohos.permission.MICROPHONE`。
