import {
  AbilityAware,
  AbilityPluginBinding,
  BinaryMessenger,
  EventChannel,
  EventSink,
  FlutterPlugin,
  FlutterPluginBinding,
  MethodCall,
  MethodCallHandler,
  MethodChannel,
  MethodResult,
  StreamHandler
} from '@ohos/flutter_ohos';
import { abilityAccessCtrl, bundleManager, common, Permissions } from '@kit.AbilityKit';
import {
  InterruptPolicy,
  RecorderCoreSession,
  RecorderStartConfig,
  RecorderStateCode
} from '@leoan/ohos-audio-recorder-core';

const MESSAGES_CHANNEL = 'com.llfbandit.record/messages';
const EVENTS_CHANNEL_PREFIX = 'com.llfbandit.record/events/';
const STREAM_CHANNEL_PREFIX = 'com.llfbandit.record/eventsRecord/';

class RecorderStreamHandler implements StreamHandler {
  private sink: EventSink | null = null;

  onListen(_args: Object, events: EventSink): void {
    this.sink = events;
  }

  onCancel(_args: Object): void {
    this.sink = null;
  }

  emit(payload: Object): void {
    this.sink?.success(payload);
  }
}

class RecorderInstance {
  readonly recorderId: string;
  readonly session: RecorderCoreSession;
  readonly stateChannel: EventChannel;
  readonly streamChannel: EventChannel;
  readonly stateHandler: RecorderStreamHandler = new RecorderStreamHandler();
  readonly streamHandler: RecorderStreamHandler = new RecorderStreamHandler();

  constructor(recorderId: string, messenger: BinaryMessenger) {
    this.recorderId = recorderId;
    this.stateChannel = new EventChannel(messenger, `${EVENTS_CHANNEL_PREFIX}${recorderId}`);
    this.streamChannel = new EventChannel(messenger, `${STREAM_CHANNEL_PREFIX}${recorderId}`);
    this.stateChannel.setStreamHandler(this.stateHandler);
    this.streamChannel.setStreamHandler(this.streamHandler);

    this.session = new RecorderCoreSession({
      onStateChanged: (state: RecorderStateCode) => {
        if (state === 2) {
          this.stateHandler.emit({ state: 2, reason: 0 });
        } else {
          this.stateHandler.emit(state);
        }
      },
      onStreamData: (chunk: Uint8Array) => {
        this.streamHandler.emit(chunk);
      }
    });
  }

  async dispose(): Promise<void> {
    await this.session.dispose();
    this.stateChannel.setStreamHandler(null);
    this.streamChannel.setStreamHandler(null);
  }
}

export default class RecordOhosPlugin implements FlutterPlugin, MethodCallHandler, AbilityAware {
  private channel: MethodChannel | null = null;
  private messenger: BinaryMessenger | null = null;
  private abilityBinding: AbilityPluginBinding | null = null;
  private recorders: Map<string, RecorderInstance> = new Map();

  getUniqueClassName(): string {
    return 'RecordOhosPlugin';
  }

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    this.messenger = binding.getBinaryMessenger();
    this.channel = new MethodChannel(this.messenger, MESSAGES_CHANNEL);
    this.channel.setMethodCallHandler(this);
  }

  onDetachedFromEngine(_binding: FlutterPluginBinding): void {
    this.recorders.forEach((inst) => {
      void inst.dispose();
    });
    this.recorders.clear();
    this.channel?.setMethodCallHandler(null);
    this.channel = null;
    this.messenger = null;
  }

  onAttachedToAbility(binding: AbilityPluginBinding): void {
    this.abilityBinding = binding;
  }

  onDetachedFromAbility(): void {
    this.abilityBinding = null;
  }

  private getOrCreateRecorder(recorderId: string): RecorderInstance {
    let inst = this.recorders.get(recorderId);
    if (!inst) {
      if (this.messenger === null) {
        throw new Error('BinaryMessenger unavailable');
      }
      inst = new RecorderInstance(recorderId, this.messenger);
      this.recorders.set(recorderId, inst);
    }
    return inst;
  }

  private async checkAndRequestMicPermission(request: boolean): Promise<boolean> {
    const permission: Permissions = 'ohos.permission.MICROPHONE';
    const atManager = abilityAccessCtrl.createAtManager();
    const bundleInfo = bundleManager.getBundleInfoForSelfSync(
      bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION
    );
    const tokenId = bundleInfo.appInfo.accessTokenId;
    const status = atManager.checkAccessTokenSync(tokenId, permission);
    if (status === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED) {
      return true;
    }
    if (!request) {
      return false;
    }
    const ctx: common.UIAbilityContext | null = this.abilityBinding?.getAbility()?.context ?? null;
    if (ctx === null) {
      return false;
    }
    const permRes = await atManager.requestPermissionsFromUser(ctx, [permission]);
    return permRes.authResults.length > 0 && permRes.authResults[0] === 0;
  }

  private parseConfig(call: MethodCall): RecorderStartConfig {
    const deviceRaw = call.argument('device') as Map<string, Object> | Record<string, Object> | undefined;
    const interruptionRaw = call.argument('audioInterruption') as string | undefined;
    let audioInterruption: InterruptPolicy = 'pauseResume';
    if (interruptionRaw === 'none' || interruptionRaw === 'pause' || interruptionRaw === 'pauseResume') {
      audioInterruption = interruptionRaw;
    }
    const deviceId = deviceRaw && typeof (deviceRaw as Record<string, Object>)['id'] === 'string'
      ? (deviceRaw as Record<string, Object>)['id'] as string
      : undefined;

    return {
      encoder: (call.argument('encoder') as string) ?? 'aacLc',
      bitRate: (call.argument('bitRate') as number) ?? 128000,
      sampleRate: (call.argument('sampleRate') as number) ?? 44100,
      numChannels: (call.argument('numChannels') as number) ?? 2,
      deviceId,
      autoGain: (call.argument('autoGain') as boolean) ?? false,
      echoCancel: (call.argument('echoCancel') as boolean) ?? false,
      noiseSuppress: (call.argument('noiseSuppress') as boolean) ?? false,
      audioInterruption,
      streamBufferSize: call.argument('streamBufferSize') as number | undefined,
      path: call.argument('path') as string | undefined
    };
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    const recorderId = (call.argument('recorderId') as string) ?? 'default';

    switch (call.method) {
      case 'create': {
        this.getOrCreateRecorder(recorderId);
        result.success(null);
        break;
      }
      case 'hasPermission': {
        const request = (call.argument('request') as boolean) ?? true;
        this.checkAndRequestMicPermission(request)
          .then((granted) => result.success(granted))
          .catch((err: Error) => result.error('PERMISSION_ERROR', err.message, null));
        break;
      }
      case 'start': {
        const inst = this.getOrCreateRecorder(recorderId);
        const cfg = this.parseConfig(call);
        const path = call.argument('path') as string;
        inst.session.startFile(cfg, path)
          .then(() => result.success(null))
          .catch((err: Error) => result.error('START_FAILED', err.message, null));
        break;
      }
      case 'startStream': {
        const inst = this.getOrCreateRecorder(recorderId);
        const cfg = this.parseConfig(call);
        inst.session.startStream(cfg)
          .then(() => result.success(null))
          .catch((err: Error) => result.error('START_STREAM_FAILED', err.message, null));
        break;
      }
      case 'pause': {
        const inst = this.getOrCreateRecorder(recorderId);
        inst.session.pause()
          .then(() => result.success(null))
          .catch((err: Error) => result.error('PAUSE_FAILED', err.message, null));
        break;
      }
      case 'resume': {
        const inst = this.getOrCreateRecorder(recorderId);
        inst.session.resume()
          .then(() => result.success(null))
          .catch((err: Error) => result.error('RESUME_FAILED', err.message, null));
        break;
      }
      case 'stop': {
        const inst = this.getOrCreateRecorder(recorderId);
        inst.session.stop()
          .then((outPath) => result.success(outPath))
          .catch((err: Error) => result.error('STOP_FAILED', err.message, null));
        break;
      }
      case 'cancel': {
        const inst = this.getOrCreateRecorder(recorderId);
        inst.session.cancel()
          .then(() => result.success(null))
          .catch((err: Error) => result.error('CANCEL_FAILED', err.message, null));
        break;
      }
      case 'isPaused': {
        const inst = this.getOrCreateRecorder(recorderId);
        result.success(inst.session.isPaused());
        break;
      }
      case 'isRecording': {
        const inst = this.getOrCreateRecorder(recorderId);
        result.success(inst.session.isRecording());
        break;
      }
      case 'getAmplitude': {
        const inst = this.getOrCreateRecorder(recorderId);
        result.success(inst.session.getAmplitude());
        break;
      }
      case 'isEncoderSupported': {
        const inst = this.getOrCreateRecorder(recorderId);
        const encoder = (call.argument('encoder') as string) ?? '';
        result.success(inst.session.isEncoderSupported(encoder));
        break;
      }
      case 'listInputDevices': {
        const inst = this.getOrCreateRecorder(recorderId);
        result.success(inst.session.listInputDevices());
        break;
      }
      case 'dispose': {
        const inst = this.recorders.get(recorderId);
        if (inst) {
          this.recorders.delete(recorderId);
          inst.dispose()
            .then(() => result.success(null))
            .catch((err: Error) => result.error('DISPOSE_FAILED', err.message, null));
        } else {
          result.success(null);
        }
        break;
      }
      default:
        result.notImplemented();
    }
  }
}
