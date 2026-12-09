export interface AmplitudeReading {
  current: number;
  max: number;
}

export interface Audio3AConfig {
  echoCancel?: boolean;
  noiseSuppress?: boolean;
  autoGain?: boolean;
}

export type InterruptPolicy = 'none' | 'pause' | 'pauseResume';
export type InterruptAction = 'ignore' | 'pause' | 'resume' | 'stop';

export function computePcm16AmplitudeDb(
  chunk: Uint8Array,
  peakSoFarDb: number = -160.0
): AmplitudeReading {
  let maxAbs = 0;
  for (let i = 0; i + 1 < chunk.length; i += 2) {
    const lo = chunk[i] & 0xff;
    const hi = chunk[i + 1] & 0xff;
    let sample = (hi << 8) | lo;
    if ((sample & 0x8000) !== 0) {
      sample = sample - 0x10000;
    }
    const abs = sample < 0 ? -sample : sample;
    if (abs > maxAbs) {
      maxAbs = abs;
    }
  }

  let currentDb = -160.0;
  if (maxAbs > 0) {
    const db = 20.0 * Math.log10(maxAbs / 32768.0);
    currentDb = Math.max(-160.0, Math.min(0.0, db));
  }

  const maxDb = Math.max(peakSoFarDb, currentDb);
  return {
    current: currentDb,
    max: maxDb
  };
}

export function usesHardware3A(config: Audio3AConfig): boolean {
  return Boolean(config.echoCancel || config.noiseSuppress || config.autoGain);
}

export function resolveInterruptAction(
  policy: InterruptPolicy,
  forceType: number,
  hintType: number
): InterruptAction {
  // OpenHarmony InterruptForceType: INTERRUPT_FORCE = 0, INTERRUPT_SHARE = 1
  // OpenHarmony InterruptHint: NONE=0, RESUME=1, PAUSE=2, STOP=3, DUCK=4, UNDUCK=5
  if (policy === 'none') {
    if (forceType === 0 && hintType === 3) {
      return 'stop';
    }
    return 'ignore';
  }
  if (hintType === 3) {
    return 'stop';
  }
  if (hintType === 2) {
    return 'pause';
  }
  if (hintType === 1) {
    return policy === 'pauseResume' ? 'resume' : 'ignore';
  }
  return 'ignore';
}
