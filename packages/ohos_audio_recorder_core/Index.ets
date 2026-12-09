export {
  createWavHeader
} from './src/main/ets/codec/WavHeaderCodec';
export {
  computeCrc8,
  computeCrc16,
  encodePcm16ToFlac
} from './src/main/ets/codec/FlacVerbatimEncoder';
export {
  AmplitudeReading,
  Audio3AConfig,
  InterruptPolicy,
  InterruptAction,
  computePcm16AmplitudeDb,
  usesHardware3A,
  resolveInterruptAction
} from './src/main/ets/dsp/AmplitudeMeter';
export {
  RecorderStartConfig,
  RecorderStateCode,
  InputDeviceDescriptor,
  RecorderCoreCallbacks,
  RecorderCoreSession
} from './src/main/ets/RecorderCoreSession';
