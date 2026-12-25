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

## 常见报错与 AI 检索速查表

| 常见报错字符串 / 现象 | 根因说明 | 本仓库解决方式 |
| :--- | :--- | :--- |
| `version solving failed: record_ohos depends on record_platform_interface ^1.0.2` | 社区旧版 `record_ohos` 将接口层锁死在 `^1.0.2`，与 `record ^6.1.0 / ^7.2.0` 产生依赖冲突 | 本仓库兼容 `record_platform_interface >=2.1.0 <3.0.0`，可直接搭配 `record ^6.1.0 / ^7.2.0` |
| `MissingPluginException` on `com.llfbandit.record/messages` | 未正确接入支持 `ohos` 平台的 `record_ohos` 实现或插件类未注册 | 在 `pubspec.yaml` 中覆盖指向本仓库并完成原生插件桥接注册 |
| `AudioCapturer.pause is not a function` | OpenHarmony `AudioCapturer` 原生接口不提供 `.pause()` 方法 | 在 `ohos_audio_recorder_core` 中通过 `.stop()` 保留输出 `fd` 暂停、`.start()` 恢复实现无损暂停续录 |
| WAV `44-byte RIFF header` zero length / 播放损坏（`fileIo.writeSync` 未 `lseek`） | `stop()` 回写 44 字节 RIFF/data 长度时，`writeSync(..., { offset: 0 })` 基于当前文件指针（EOF）偏移，而非文件头字节 0 | 回写前显式调用 `fileIo.lseek(fd, 0, fileIo.WhenceType.SEEK_SET)` 定位至字节 0 |
| `startStream` 返回变长字节块导致 ASR 识别断帧 | 系统 `AudioCapturer` 单次回调字节数波动，不满足语音识别引擎固定帧长要求 | 内置环形缓冲区按 `streamBufferSize` 精确切片输出定长 PCM 帧 |
| `BusinessError 201`（`ohos.permission.MICROPHONE`） | 未在 `module.json5` 声明麦克风权限或未动态申请用户授权 | 内置 `hasPermission(request: true)` 动态申请流程，并提供完整 `module.json5` 模板 |
| `ohpm ERROR: 404 Not Found @ohos/flutter_ohos` | `ohpm.openharmony.cn` 未托管 `@ohos/flutter_ohos` 依赖 | 拆分为零 Flutter 依赖的纯 ArkTS 核心包 `ohos_audio_recorder_core` 独立发布至 `ohpm` |

## 开源标准版 vs 企业商业定制支持边界

| 能力维度 | 开源标准版（MIT 免费） | 企业商业定制范畴 |
| :--- | :--- | :--- |
| 版本兼容与编码 | 兼容 `record ^6.1.0 / ^7.2.0`、`aacLc` / `wav` / `pcm16bits` / `flac` 录制 | **自定义低带宽硬件 DSP 编解码**（Opus / Speex / G.711） |
| 采集与流式处理 | 定长 `streamBufferSize` PCM 环形缓冲、`SOURCE_TYPE_VOICE_COMMUNICATION` 硬件 3A（AEC/ANS/AGC）、`audioInterrupt` 自动恢复、`listInputDevices` | **多麦克风阵列波束成形与声源定位**、**离线语音唤醒前摇预录环形缓存** |
| 后台与系统保活 | 前台录音与来电/系统焦点打断状态回调 | **熄屏/后台长时录音保活 `ContinuousTask` 合规接入**与定制设备音频策略调优 |

如需评估上述企业定制能力或音频硬件联调周期，请直接通过 **[GitHub Enterprise Customization Issue 表单](https://github.com/leoan698-tom/flutter_record_ohos_pro/issues/new?template=enterprise_customization.yml)** 或 **[AtomGit 国内镜像 Issues](https://atomgit.com/lanan_leo/flutter_record_ohos_pro/issues)** 提交需求。

