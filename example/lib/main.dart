import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:record/record.dart';

void main() => runApp(const MaterialApp(home: RecordProDemoPage()));

class RecordProDemoPage extends StatefulWidget {
  const RecordProDemoPage({super.key});

  @override
  State<RecordProDemoPage> createState() => _RecordProDemoPageState();
}

class _RecordProDemoPageState extends State<RecordProDemoPage> {
  final AudioRecorder _recorder = AudioRecorder();
  StreamSubscription<Uint8List>? _streamSub;
  String _status = 'Idle';
  int _receivedBytes = 0;

  Future<void> _toggleAsrStream() async {
    if (await _recorder.isRecording()) {
      await _recorder.stop();
      await _streamSub?.cancel();
      setState(() => _status = 'Stopped ($_receivedBytes bytes captured)');
      return;
    }

    if (!await _recorder.hasPermission()) {
      setState(() => _status = 'Microphone permission denied');
      return;
    }

    _receivedBytes = 0;
    final stream = await _recorder.startStream(
      const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: 16000,
        numChannels: 1,
        echoCancel: true,
        noiseSuppress: true,
        autoGain: true,
        streamBufferSize: 3200,
      ),
    );
    _streamSub = stream.listen((Uint8List chunk) {
      _receivedBytes += chunk.length;
      setState(() => _status = 'Streaming PCM16 3A: $_receivedBytes bytes');
    });
  }

  @override
  void dispose() {
    _streamSub?.cancel();
    _recorder.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('OHOS Record Pro Demo')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ElevatedButton(
              onPressed: _toggleAsrStream,
              child: const Text('Toggle 16kHz PCM16 3A Stream'),
            ),
            const SizedBox(height: 16),
            Text(_status),
          ],
        ),
      ),
    );
  }
}
