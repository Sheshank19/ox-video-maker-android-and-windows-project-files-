import 'dart:async';
import 'package:flutter/material.dart';
import '../models/processing_progress.dart';
import '../models/video_job.dart';
import '../services/storage_service.dart';
import '../services/video_engine.dart';
import '../utils/duration_utils.dart';

class ProcessingScreen extends StatefulWidget {
  const ProcessingScreen({super.key, required this.job});
  final VideoJob job;

  @override
  State<ProcessingScreen> createState() => _ProcessingScreenState();
}

class _ProcessingScreenState extends State<ProcessingScreen> {
  late final StorageService _storage;
  late final VideoEngine _engine;
  StreamSubscription<ProcessingProgress>? _sub;
  ProcessingProgress? _progress;
  String? _output;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _storage = StorageService();
    _engine = VideoEngine(_storage);
    _sub = _engine.progress.listen((p) {
      if (mounted) setState(() => _progress = p);
    });
    _start();
  }

  Future<void> _start() async {
    try {
      final result = await _engine.create(widget.job);
      if (mounted) setState(() => _output = result);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    final output = _output;
    if (output != null) {
      unawaited(_storage.cleanupCompletedOutput(output));
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_output == null || _saving) return;
    setState(() => _saving = true);
    try {
      final saved = await _storage.saveVideoWithPicker(_output!, suggestedName: widget.job.outputFileName);
      if (!mounted) return;
      if (saved) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Video saved successfully.')));
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _progress;
    final complete = _output != null;
    return PopScope(
      canPop: complete || _error != null,
      child: Scaffold(
        appBar: AppBar(title: const Text('Creating Video')),
        body: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_error != null) ...[
                const Icon(Icons.error_outline, size: 64),
                const SizedBox(height: 16),
                Text(_error!, textAlign: TextAlign.center),
                const SizedBox(height: 20),
                FilledButton(onPressed: () => Navigator.pop(context), child: const Text('BACK')),
              ] else if (complete) ...[
                const Icon(Icons.check_circle_outline, size: 72),
                const SizedBox(height: 12),
                const Text('VIDEO COMPLETED', textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Text('Final duration: ${formatDuration(widget.job.finalDuration)}', textAlign: TextAlign.center),
                const SizedBox(height: 24),
                FilledButton.icon(onPressed: _saving ? null : _save, icon: const Icon(Icons.save_alt), label: Text(_saving ? 'SAVING...' : 'SAVE VIDEO')),
                const SizedBox(height: 12),
                OutlinedButton(onPressed: () => Navigator.pop(context, true), child: const Text('MAKE ANOTHER VIDEO')),
              ] else ...[
                Text(p?.stage ?? 'Starting...', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 20),
                LinearProgressIndicator(value: p == null ? null : p.percent / 100),
                const SizedBox(height: 10),
                Text('${(p?.percent ?? 0).toStringAsFixed(1)}%'),
                const SizedBox(height: 20),
                _row('Elapsed', formatDuration(p?.elapsed ?? Duration.zero)),
                _row('Approx. remaining', p?.eta == null ? 'Calculating...' : formatDuration(p!.eta!)),
                _row('Final duration', formatDuration(widget.job.finalDuration)),
                _row('Promo', widget.job.hasPromo ? 'Included' : 'Off'),
                _row('Output name', widget.job.outputFileName),
                _row('Output quality', widget.job.qualityLabel),
                _row('Audio mode', widget.job.fastAudioPath ? 'Fast AAC copy' : 'Compatibility mode'),
                const Spacer(),
                OutlinedButton.icon(
                  onPressed: () async {
                    await _engine.cancel();
                    if (mounted) Navigator.pop(context);
                  },
                  icon: const Icon(Icons.close),
                  label: const Text('CANCEL'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text(label), Flexible(child: Text(value, textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w600)))]),
      );
}
