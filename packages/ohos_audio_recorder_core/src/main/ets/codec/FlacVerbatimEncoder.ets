const DEFAULT_FLAC_BLOCK_SIZE = 4096;

export function computeCrc8(data: number[]): number {
  let crc = 0;
  for (let i = 0; i < data.length; i++) {
    crc ^= data[i] & 0xff;
    for (let b = 0; b < 8; b++) {
      if ((crc & 0x80) !== 0) {
        crc = ((crc << 1) ^ 0x07) & 0xff;
      } else {
        crc = (crc << 1) & 0xff;
      }
    }
  }
  return crc & 0xff;
}

export function computeCrc16(data: number[]): number {
  let crc = 0;
  for (let i = 0; i < data.length; i++) {
    crc ^= (data[i] & 0xff) << 8;
    for (let b = 0; b < 8; b++) {
      if ((crc & 0x8000) !== 0) {
        crc = ((crc << 1) ^ 0x8005) & 0xffff;
      } else {
        crc = (crc << 1) & 0xffff;
      }
    }
  }
  return crc & 0xffff;
}

function encodeUtf8Number(value: number): number[] {
  if (value < 0x80) {
    return [value & 0x7f];
  }
  const bytes: number[] = [];
  let v = Math.floor(value);
  let byteCount = 0;
  if (v <= 0x7ff) byteCount = 2;
  else if (v <= 0xffff) byteCount = 3;
  else if (v <= 0x1fffff) byteCount = 4;
  else if (v <= 0x3ffffff) byteCount = 5;
  else byteCount = 6;

  for (let i = byteCount - 1; i >= 1; i--) {
    bytes[i] = 0x80 | (v & 0x3f);
    v = Math.floor(v / 64);
  }
  const prefixMask = (0xff << (8 - byteCount)) & 0xff;
  bytes[0] = prefixMask | v;
  return bytes;
}

export function encodePcm16ToFlac(
  pcmBytes: Uint8Array,
  sampleRate: number,
  numChannels: number
): Uint8Array {
  const safeChannels = Math.max(1, Math.min(2, Math.floor(numChannels)));
  const safeRate = Math.max(8000, Math.floor(sampleRate));
  const bytesPerFrameSample = safeChannels * 2;
  const totalSamples = Math.floor(pcmBytes.length / bytesPerFrameSample);
  const minBlockSize = totalSamples > 0 ? Math.min(DEFAULT_FLAC_BLOCK_SIZE, totalSamples) : 16;
  const maxBlockSize = totalSamples > 0 ? Math.min(DEFAULT_FLAC_BLOCK_SIZE, totalSamples) : 16;

  const out: number[] = [];

  // 1. "fLaC" magic
  out.push(0x66, 0x4c, 0x61, 0x43);

  // 2. METADATA_BLOCK_HEADER: isLast=1 (0x80), blockType=0 (STREAMINFO), length=34
  out.push(0x80, 0x00, 0x00, 0x22);

  // 3. STREAMINFO (34 bytes)
  out.push((minBlockSize >>> 8) & 0xff, minBlockSize & 0xff);
  out.push((maxBlockSize >>> 8) & 0xff, maxBlockSize & 0xff);
  out.push(0x00, 0x00, 0x00); // min frame size unknown
  out.push(0x00, 0x00, 0x00); // max frame size unknown

  // 20-bit sampleRate | 3-bit (channels - 1) | 5-bit (bps - 1) | 36-bit totalSamples
  const rateHi = (safeRate >>> 12) & 0xff;
  const rateMid = (safeRate >>> 4) & 0xff;
  const rateLoAndChBps = ((safeRate & 0x0f) << 4) | (((safeChannels - 1) & 0x07) << 1) | 0x00; // bps-1=15 => MSB=0
  const bpsLoAndSamplesHi = (0x0f << 4) | (Math.floor(totalSamples / 4294967296) & 0x0f);
  const samples32 = totalSamples >>> 0;

  out.push(rateHi, rateMid, rateLoAndChBps, bpsLoAndSamplesHi);
  out.push(
    (samples32 >>> 24) & 0xff,
    (samples32 >>> 16) & 0xff,
    (samples32 >>> 8) & 0xff,
    samples32 & 0xff
  );

  // 16-byte MD5 signature (all zero = unset)
  for (let i = 0; i < 16; i++) {
    out.push(0x00);
  }

  // 4. Encode PCM samples into FLAC frames using SUBFRAME_VERBATIM
  let sampleOffset = 0;
  while (sampleOffset < totalSamples) {
    const blockSize = Math.min(DEFAULT_FLAC_BLOCK_SIZE, totalSamples - sampleOffset);
    const frameStart = out.length;
    const headerBytes: number[] = [];

    // Sync code 0x3FFE + reserved(0) + blockingStrategy=1 (variable blocksize)
    headerBytes.push(0xff, 0xf9);
    // blockSizeCode = 0x7 (16-bit explicit blocksize-1), sampleRateCode = 0x0 (from STREAMINFO)
    headerBytes.push(0x70);
    // channelAssignment = safeChannels - 1, sampleSizeCode = 0x4 (16-bit), reserved = 0
    headerBytes.push((((safeChannels - 1) & 0x0f) << 4) | (0x04 << 1));

    const codedSampleNum = encodeUtf8Number(sampleOffset);
    for (let i = 0; i < codedSampleNum.length; i++) {
      headerBytes.push(codedSampleNum[i]);
    }

    const bsMinus1 = (blockSize - 1) & 0xffff;
    headerBytes.push((bsMinus1 >>> 8) & 0xff, bsMinus1 & 0xff);
    headerBytes.push(computeCrc8(headerBytes));

    for (let i = 0; i < headerBytes.length; i++) {
      out.push(headerBytes[i]);
    }

    // Channel subframes (little-endian PCM16 input -> big-endian FLAC verbatim samples)
    for (let ch = 0; ch < safeChannels; ch++) {
      // Subframe header: 0 (pad) | 000001 (VERBATIM) | 0 (no wasted bits) => 0x02
      out.push(0x02);
      for (let s = 0; s < blockSize; s++) {
        const byteIdx = (sampleOffset + s) * bytesPerFrameSample + ch * 2;
        const lo = pcmBytes[byteIdx] & 0xff;
        const hi = pcmBytes[byteIdx + 1] & 0xff;
        out.push(hi, lo);
      }
    }

    const frameSlice = out.slice(frameStart);
    const crc16 = computeCrc16(frameSlice);
    out.push((crc16 >>> 8) & 0xff, crc16 & 0xff);

    sampleOffset += blockSize;
  }

  return new Uint8Array(out);
}
