import test from 'node:test';
import assert from 'node:assert/strict';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { auditOhpmHarPackage, loadPureEtsModule } from '../../scripts/verify_all.mjs';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(__dirname, '..');

test('OHPM HAR audit gate passes with zero @ohos/flutter_ohos dependency', () => {
  const pkg = auditOhpmHarPackage(repoRoot, 'ohos_audio_recorder_core', 'RecordOhosPlugin');
  assert.equal(pkg.name, '@leoan/ohos-audio-recorder-core');
});

test('WavHeaderCodec generates valid 44-byte RIFF/WAVE header and patches stop-time length', () => {
  const wav = loadPureEtsModule(
    path.join(repoRoot, 'packages/ohos_audio_recorder_core/src/main/ets/codec/WavHeaderCodec.ets')
  );
  const pcmBytes = 32000;
  const header = wav.createWavHeader(16000, 1, 16, pcmBytes);
  assert.equal(header.length, 44);
  assert.equal(Buffer.from(header.slice(0, 4)).toString('ascii'), 'RIFF');
  assert.equal(Buffer.from(header.slice(8, 12)).toString('ascii'), 'WAVE');
  assert.equal(Buffer.from(header.slice(12, 16)).toString('ascii'), 'fmt ');
  assert.equal(Buffer.from(header.slice(36, 40)).toString('ascii'), 'data');

  const dv = new DataView(header.buffer, header.byteOffset, header.byteLength);
  assert.equal(dv.getUint32(4, true), 36 + pcmBytes);
  assert.equal(dv.getUint16(20, true), 1);
  assert.equal(dv.getUint16(22, true), 1);
  assert.equal(dv.getUint32(24, true), 16000);
  assert.equal(dv.getUint32(28, true), 32000);
  assert.equal(dv.getUint16(32, true), 2);
  assert.equal(dv.getUint16(34, true), 16);
  assert.equal(dv.getUint32(40, true), pcmBytes);
});

test('FlacVerbatimEncoder emits fLaC magic, 34-byte STREAMINFO, and valid CRC-8/CRC-16 frame', () => {
  const flacMod = loadPureEtsModule(
    path.join(repoRoot, 'packages/ohos_audio_recorder_core/src/main/ets/codec/FlacVerbatimEncoder.ets')
  );
  const sampleCount = 64;
  const pcm = new Uint8Array(sampleCount * 2);
  const pcmView = new DataView(pcm.buffer);
  for (let i = 0; i < sampleCount; i++) {
    pcmView.setInt16(i * 2, (i - 32) * 512, true);
  }

  const encoded = flacMod.encodePcm16ToFlac(pcm, 16000, 1);
  assert.equal(Buffer.from(encoded.slice(0, 4)).toString('ascii'), 'fLaC');
  assert.equal(encoded[4], 0x80); // Last metadata block + STREAMINFO(0)
  assert.equal((encoded[5] << 16) | (encoded[6] << 8) | encoded[7], 34);

  // Frame starts immediately after 4 + 4 + 34 = byte 42
  const frameStart = 42;
  assert.equal(encoded[frameStart], 0xff);
  assert.equal(encoded[frameStart + 1], 0xf9);

  // Verify CRC-8 over frame header (bytes 42..48, CRC-8 at byte 49)
  const headerForCrc = Array.from(encoded.slice(frameStart, frameStart + 7));
  assert.equal(encoded[frameStart + 7], flacMod.computeCrc8(headerForCrc));

  // Verify CRC-16 over entire frame body up to last 2 bytes
  const frameWithoutCrc16 = Array.from(encoded.slice(frameStart, encoded.length - 2));
  const expectedCrc16 = flacMod.computeCrc16(frameWithoutCrc16);
  const actualCrc16 = (encoded[encoded.length - 2] << 8) | encoded[encoded.length - 1];
  assert.equal(actualCrc16, expectedCrc16);
});

test('AmplitudeMeter computes dBFS and 3A / interrupt policy state transitions', () => {
  const dsp = loadPureEtsModule(
    path.join(repoRoot, 'packages/ohos_audio_recorder_core/src/main/ets/dsp/AmplitudeMeter.ets')
  );

  const silence = new Uint8Array(16);
  const silentAmp = dsp.computePcm16AmplitudeDb(silence, -160.0);
  assert.equal(silentAmp.current, -160.0);

  const fullScale = new Uint8Array([0xff, 0x7f, 0x00, 0x00]); // +32767
  const peakAmp = dsp.computePcm16AmplitudeDb(fullScale, -160.0);
  assert.ok(peakAmp.current > -0.01 && peakAmp.current <= 0.0);
  assert.equal(peakAmp.max, peakAmp.current);

  assert.equal(dsp.usesHardware3A({ echoCancel: true }), true);
  assert.equal(dsp.usesHardware3A({ echoCancel: false, noiseSuppress: false }), false);

  assert.equal(dsp.resolveInterruptAction('pauseResume', 0, 2), 'pause');
  assert.equal(dsp.resolveInterruptAction('pauseResume', 0, 1), 'resume');
  assert.equal(dsp.resolveInterruptAction('pause', 0, 1), 'ignore');
  assert.equal(dsp.resolveInterruptAction('none', 1, 2), 'ignore');
  assert.equal(dsp.resolveInterruptAction('none', 0, 3), 'stop');
});
