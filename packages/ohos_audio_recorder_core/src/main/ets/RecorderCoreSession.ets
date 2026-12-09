import { audio } from '@kit.AudioKit';
import { media } from '@kit.MediaKit';
import { fileIo } from '@kit.CoreFileKit';
import { createWavHeader } from './codec/WavHeaderCodec';
import { encodePcm16ToFlac } from './codec/FlacVerbatimEncoder';
import {
  AmplitudeReading,
  Audio3AConfig,
  InterruptPolicy,
  computePcm16AmplitudeDb,
  resolveInterruptAction,
  usesHardware3A
} from './dsp/AmplitudeMeter';

export type RecorderStateCode = 0 | 1 | 2; // 0=pause, 1=record, 2=stop

export interface InputDeviceDescriptor {
  id: string;
  label: string;
}

export interface RecorderStartConfig extends Audio3AConfig {
  encoder: string;
  bitRate: number;
  sampleRate: number;
  numChannels: number;
  deviceId?: string;
  audioInterruption?: InterruptPolicy;
  streamBufferSize?: number;
  path?: string;
}

export interface RecorderCoreCallbacks {
  onStateChanged?: (state: RecorderStateCode) => void;
  onStreamData?: (chunk: Uint8Array) => void;
}

export class RecorderCoreSession {
  private capturer: audio.AudioCapturer | null = null;
  private avRecorder: media.AVRecorder | null = null;
  private outputFd: number = -1;
  private outputPath: string | null = null;
  private activeConfig: RecorderStartConfig | null = null;
  private isStreamMode: boolean = false;
  private isRecordingActive: boolean = false;
  private isPausedState: boolean = false;
  private totalPcmBytes: number = 0;
  private pcmChunksForFlac: Uint8Array[] = [];
  private streamRemainder: number[] = [];
  private currentDb: number = -160.0;
  private maxDb: number = -160.0;
  private callbacks: RecorderCoreCallbacks;

  constructor(callbacks: RecorderCoreCallbacks = {}) {
    this.callbacks = callbacks;
  }

  public isEncoderSupported(encoder: string): boolean {
    switch (encoder) {
      case 'aacLc':
      case 'aacEld':
      case 'aacHe':
      case 'amrNb':
      case 'amrWb':
      case 'wav':
      case 'pcm16bits':
      case 'flac':
        return true;
      case 'opus':
      default:
        return false;
    }
  }

  public listInputDevices(): InputDeviceDescriptor[] {
    try {
      const routingManager = audio.getAudioManager().getRoutingManager();
      const devices = routingManager.getDevicesSync(audio.DeviceFlag.INPUT_DEVICES_FLAG);
      return devices.map((d): InputDeviceDescriptor => ({
        id: String(d.id),
        label: d.name && d.name.length > 0 ? d.name : `Input Device ${d.id}`
      }));
    } catch (_err) {
      return [];
    }
  }

  public isRecording(): boolean {
    return this.isRecordingActive;
  }

  public isPaused(): boolean {
    return this.isPausedState;
  }

  public getAmplitude(): AmplitudeReading {
    return {
      current: this.currentDb,
      max: this.maxDb
    };
  }

  public async startFile(config: RecorderStartConfig, path: string): Promise<void> {
    await this.cleanupEngines();
    this.activeConfig = config;
    this.outputPath = path;
    this.isStreamMode = false;
    this.resetMetrics();

    if (config.encoder === 'pcm16bits' || config.encoder === 'wav' || config.encoder === 'flac') {
      await this.startAudioCapturer(config, path);
    } else {
      await this.startAvRecorder(config, path);
    }
  }

  public async startStream(config: RecorderStartConfig): Promise<void> {
    await this.cleanupEngines();
    this.activeConfig = config;
    this.outputPath = null;
    this.isStreamMode = true;
    this.resetMetrics();
    await this.startAudioCapturer(config, null);
  }

  public async pause(): Promise<void> {
    if (!this.isRecordingActive || this.isPausedState) {
      return;
    }
    if (this.capturer !== null) {
      await this.capturer.stop();
    } else if (this.avRecorder !== null) {
      await this.avRecorder.pause();
    }
    this.isPausedState = true;
    this.callbacks.onStateChanged?.(0);
  }

  public async resume(): Promise<void> {
    if (!this.isRecordingActive || !this.isPausedState) {
      return;
    }
    if (this.capturer !== null) {
      await this.capturer.start();
    } else if (this.avRecorder !== null) {
      await this.avRecorder.resume();
    }
    this.isPausedState = false;
    this.callbacks.onStateChanged?.(1);
  }

  public async stop(): Promise<string | null> {
    const savedPath = this.outputPath;
    if (!this.isRecordingActive) {
      return savedPath;
    }

    if (this.capturer !== null) {
      try {
        await this.capturer.stop();
      } catch (_e) {
        // ignore if already stopped
      }
      await this.finalizeCapturerFile();
    } else if (this.avRecorder !== null) {
      try {
        await this.avRecorder.stop();
      } catch (_e) {
        // ignore
      }
    }

    await this.cleanupEngines();
    this.isRecordingActive = false;
    this.isPausedState = false;
    this.callbacks.onStateChanged?.(2);
    return this.isStreamMode ? null : savedPath;
  }

  public async cancel(): Promise<void> {
    const pathToDelete = this.outputPath;
    await this.stop();
    if (pathToDelete !== null) {
      try {
        fileIo.unlinkSync(pathToDelete);
      } catch (_e) {
        // ignore
      }
    }
  }

  public async dispose(): Promise<void> {
    await this.stop();
  }

  private resetMetrics(): void {
    this.totalPcmBytes = 0;
    this.pcmChunksForFlac = [];
    this.streamRemainder = [];
    this.currentDb = -160.0;
    this.maxDb = -160.0;
  }

  private async startAudioCapturer(config: RecorderStartConfig, filePath: string | null): Promise<void> {
    if (filePath !== null) {
      const file = fileIo.openSync(
        filePath,
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC
      );
      this.outputFd = file.fd;
      if (config.encoder === 'wav') {
        const placeholder = createWavHeader(config.sampleRate, config.numChannels, 16, 0);
        fileIo.writeSync(this.outputFd, placeholder.buffer);
      }
    }

    const use3A = usesHardware3A(config);
    const streamInfo: audio.AudioStreamInfo = {
      samplingRate: this.mapSamplingRate(config.sampleRate),
      channels: config.numChannels >= 2 ? audio.AudioChannel.CHANNEL_2 : audio.AudioChannel.CHANNEL_1,
      sampleFormat: audio.AudioSampleFormat.SAMPLE_FORMAT_S16LE,
      encodingType: audio.AudioEncodingType.ENCODING_TYPE_RAW
    };
    const capturerInfo: audio.AudioCapturerInfo = {
      source: use3A
        ? audio.SourceType.SOURCE_TYPE_VOICE_COMMUNICATION
        : audio.SourceType.SOURCE_TYPE_MIC,
      capturerFlags: 0
    };

    const capturer = await audio.createAudioCapturer({
      streamInfo,
      capturerInfo
    });
    this.capturer = capturer;

    capturer.on('audioInterrupt', (event: audio.InterruptEvent) => {
      const policy: InterruptPolicy = config.audioInterruption ?? 'pauseResume';
      const action = resolveInterruptAction(policy, event.forceType, event.hintType);
      if (action === 'pause') {
        void this.pause();
      } else if (action === 'resume') {
        void this.resume();
      } else if (action === 'stop') {
        void this.stop();
      }
    });

    capturer.on('readData', (buffer: ArrayBuffer) => {
      if (!this.isRecordingActive || this.isPausedState) {
        return;
      }
      const chunk = new Uint8Array(buffer);
      const amp = computePcm16AmplitudeDb(chunk, this.maxDb);
      this.currentDb = amp.current;
      this.maxDb = amp.max;
      this.totalPcmBytes += chunk.length;

      if (this.isStreamMode) {
        this.emitStreamChunk(chunk, config.streamBufferSize);
      } else if (config.encoder === 'flac') {
        this.pcmChunksForFlac.push(new Uint8Array(chunk));
      } else if (this.outputFd >= 0) {
        fileIo.writeSync(this.outputFd, buffer);
      }
    });

    await capturer.start();
    this.isRecordingActive = true;
    this.isPausedState = false;
    this.callbacks.onStateChanged?.(1);
  }

  private emitStreamChunk(chunk: Uint8Array, targetSize?: number): void {
    if (!targetSize || targetSize <= 0) {
      this.callbacks.onStreamData?.(chunk);
      return;
    }
    for (let i = 0; i < chunk.length; i++) {
      this.streamRemainder.push(chunk[i]);
    }
    while (this.streamRemainder.length >= targetSize) {
      const slice = this.streamRemainder.splice(0, targetSize);
      this.callbacks.onStreamData?.(new Uint8Array(slice));
    }
  }

  private async finalizeCapturerFile(): Promise<void> {
    if (this.isStreamMode && this.streamRemainder.length > 0) {
      this.callbacks.onStreamData?.(new Uint8Array(this.streamRemainder));
      this.streamRemainder = [];
    }
    if (this.outputFd < 0 || this.activeConfig === null) {
      return;
    }
    if (this.activeConfig.encoder === 'wav') {
      const finalHeader = createWavHeader(
        this.activeConfig.sampleRate,
        this.activeConfig.numChannels,
        16,
        this.totalPcmBytes
      );
      fileIo.lseek(this.outputFd, 0, fileIo.WhenceType.SEEK_SET);
      fileIo.writeSync(this.outputFd, finalHeader.buffer);
    } else if (this.activeConfig.encoder === 'flac') {
      const merged = new Uint8Array(this.totalPcmBytes);
      let cursor = 0;
      for (let i = 0; i < this.pcmChunksForFlac.length; i++) {
        merged.set(this.pcmChunksForFlac[i], cursor);
        cursor += this.pcmChunksForFlac[i].length;
      }
      const flacBytes = encodePcm16ToFlac(
        merged,
        this.activeConfig.sampleRate,
        this.activeConfig.numChannels
      );
      fileIo.writeSync(this.outputFd, flacBytes.buffer);
      this.pcmChunksForFlac = [];
    }
  }

  private async startAvRecorder(config: RecorderStartConfig, filePath: string): Promise<void> {
    const file = fileIo.openSync(
      filePath,
      fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC
    );
    this.outputFd = file.fd;

    const avRecorder = await media.createAVRecorder();
    this.avRecorder = avRecorder;

    const avConfig: media.AVRecorderConfig = {
      audioSourceType: usesHardware3A(config)
        ? media.AudioSourceType.AUDIO_SOURCE_TYPE_VOICE_COMMUNICATION
        : media.AudioSourceType.AUDIO_SOURCE_TYPE_MIC,
      profile: {
        audioBitrate: config.bitRate,
        audioChannels: config.numChannels,
        audioCodec: this.mapAvCodec(config.encoder),
        audioSampleRate: config.sampleRate,
        fileFormat: this.mapContainerFormat(config.encoder)
      },
      url: `fd://${this.outputFd}`
    };

    await avRecorder.prepare(avConfig);
    await avRecorder.start();
    this.isRecordingActive = true;
    this.isPausedState = false;
    this.callbacks.onStateChanged?.(1);
  }

  private async cleanupEngines(): Promise<void> {
    if (this.capturer !== null) {
      try {
        await this.capturer.release();
      } catch (_e) {
        // ignore
      }
      this.capturer = null;
    }
    if (this.avRecorder !== null) {
      try {
        await this.avRecorder.release();
      } catch (_e) {
        // ignore
      }
      this.avRecorder = null;
    }
    if (this.outputFd >= 0) {
      try {
        fileIo.closeSync(this.outputFd);
      } catch (_e) {
        // ignore
      }
      this.outputFd = -1;
    }
  }

  private mapSamplingRate(rate: number): audio.AudioSamplingRate {
    switch (rate) {
      case 8000: return audio.AudioSamplingRate.SAMPLE_RATE_8000;
      case 11025: return audio.AudioSamplingRate.SAMPLE_RATE_11025;
      case 12000: return audio.AudioSamplingRate.SAMPLE_RATE_12000;
      case 16000: return audio.AudioSamplingRate.SAMPLE_RATE_16000;
      case 22050: return audio.AudioSamplingRate.SAMPLE_RATE_22050;
      case 24000: return audio.AudioSamplingRate.SAMPLE_RATE_24000;
      case 32000: return audio.AudioSamplingRate.SAMPLE_RATE_32000;
      case 44100: return audio.AudioSamplingRate.SAMPLE_RATE_44100;
      case 48000: return audio.AudioSamplingRate.SAMPLE_RATE_48000;
      default: return audio.AudioSamplingRate.SAMPLE_RATE_44100;
    }
  }

  private mapAvCodec(encoder: string): media.CodecMimeType {
    switch (encoder) {
      case 'amrNb': return media.CodecMimeType.AUDIO_AMR_NB;
      case 'amrWb': return media.CodecMimeType.AUDIO_AMR_WB;
      case 'aacLc':
      case 'aacEld':
      case 'aacHe':
      default:
        return media.CodecMimeType.AUDIO_AAC;
    }
  }

  private mapContainerFormat(encoder: string): media.ContainerFormatType {
    switch (encoder) {
      case 'amrNb':
      case 'amrWb':
        return media.ContainerFormatType.CFT_AMR;
      default:
        return media.ContainerFormatType.CFT_MPEG_4A;
    }
  }
}
