function writeUint32LE(buf: Uint8Array, offset: number, value: number): void {
  const v = value >>> 0;
  buf[offset] = v & 0xff;
  buf[offset + 1] = (v >>> 8) & 0xff;
  buf[offset + 2] = (v >>> 16) & 0xff;
  buf[offset + 3] = (v >>> 24) & 0xff;
}

function writeUint16LE(buf: Uint8Array, offset: number, value: number): void {
  const v = value & 0xffff;
  buf[offset] = v & 0xff;
  buf[offset + 1] = (v >>> 8) & 0xff;
}

export function createWavHeader(
  sampleRate: number,
  numChannels: number,
  bitsPerSample: number,
  pcmByteLength: number
): Uint8Array {
  const header = new Uint8Array(44);
  const safeRate = Math.max(1, Math.floor(sampleRate));
  const safeChannels = Math.max(1, Math.floor(numChannels));
  const safeBits = Math.max(8, Math.floor(bitsPerSample));
  const safeDataLen = Math.max(0, Math.floor(pcmByteLength));

  const byteRate = safeRate * safeChannels * (safeBits >> 3);
  const blockAlign = safeChannels * (safeBits >> 3);

  // "RIFF"
  header[0] = 0x52;
  header[1] = 0x49;
  header[2] = 0x46;
  header[3] = 0x46;
  writeUint32LE(header, 4, 36 + safeDataLen);

  // "WAVE"
  header[8] = 0x57;
  header[9] = 0x41;
  header[10] = 0x56;
  header[11] = 0x45;

  // "fmt "
  header[12] = 0x66;
  header[13] = 0x6d;
  header[14] = 0x74;
  header[15] = 0x20;
  writeUint32LE(header, 16, 16); // PCM fmt chunk size
  writeUint16LE(header, 20, 1); // AudioFormat = 1 (PCM)
  writeUint16LE(header, 22, safeChannels);
  writeUint32LE(header, 24, safeRate);
  writeUint32LE(header, 28, byteRate);
  writeUint16LE(header, 32, blockAlign);
  writeUint16LE(header, 34, safeBits);

  // "data"
  header[36] = 0x64;
  header[37] = 0x61;
  header[38] = 0x74;
  header[39] = 0x61;
  writeUint32LE(header, 40, safeDataLen);

  return header;
}
