import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../models/insertion_mode.dart';
import '../models/media_item.dart';
import '../models/video_job.dart';
import '../services/media_probe_service.dart';
import '../services/settings_service.dart';
import '../utils/duration_utils.dart';
import '../utils/natural_sort.dart';
import 'processing_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _probe = MediaProbeService();
  final _settings = SettingsService();
  final _customController = TextEditingController(text: '00:00:00');
  final _videoNameController = TextEditingController();

  MediaItem? _promo;
  String? _poster;
  final List<MediaItem> _audio = [];
  InsertionMode _mode = InsertionMode.afterFirstEpisode;
  int _afterEpisode = 0;
  bool _rememberPromo = true;
  bool _usePromo = true;
  int _outputHeight = 1080;
  bool _busy = false;
  String? _busyText;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    await _settings.migrateDefaultsIfNeeded();
    _mode = await _settings.loadMode();
    _customController.text = await _settings.loadCustomTime();
    _usePromo = await _settings.loadUsePromo();
    _outputHeight = await _settings.loadOutputHeight();
    final promoPath = await _settings.rememberedPromoPath();
    if (promoPath != null) {
      try {
        _promo = await _probe.probe(promoPath, p.basename(promoPath));
      } catch (_) {
        await _settings.clearRememberedPromo();
      }
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _customController.dispose();
    _videoNameController.dispose();
    super.dispose();
  }

  Future<void> _pickPromo() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['mp4', 'mov', 'mkv'],
    );
    if (file?.path == null) return;
    await _withBusy('Reading promo...', () async {
      var path = file!.path!;
      if (_rememberPromo) path = await _settings.storeRememberedPromo(path);
      _promo = await _probe.probe(path, file.name);
    });
  }

  Future<void> _pickPoster() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['jpg', 'jpeg', 'png', 'webp'],
    );
    final path = file?.path;
    if (path != null && mounted) {
      setState(() {
        _poster = path;
        if (_videoNameController.text.trim().isEmpty) {
          _videoNameController.text = p.basenameWithoutExtension(path);
        }
      });
    }
  }

  Future<void> _pickAudio() async {
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['m4a', 'mp3', 'aac', 'wav', 'flac', 'ogg', 'opus', 'm4b'],
    );
    final existing = _audio.map((e) => e.path).toSet();
    final files = picked.where((e) => e.path != null && !existing.contains(e.path)).toList()
      ..sort((a, b) => naturalCompare(a.name, b.name));
    if (files.isEmpty) return;

    await _withBusy('Reading audio 1/${files.length}...', () async {
      final loaded = <MediaItem>[];
      for (var i = 0; i < files.length; i++) {
        if (mounted) setState(() => _busyText = 'Reading audio ${i + 1}/${files.length}...');
        loaded.add(await _probe.probe(files[i].path!, files[i].name));
      }
      _audio.addAll(loaded);
      _afterEpisode = _safeEpisodeIndex();
    });
  }

  Future<void> _withBusy(String text, Future<void> Function() action) async {
    if (mounted) setState(() { _busy = true; _busyText = text; });
    try {
      await action();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() { _busy = false; _busyText = null; });
    }
  }

  int _safeEpisodeIndex() {
    if (_audio.isEmpty) return 0;
    return _afterEpisode.clamp(0, _audio.length - 1).toInt();
  }

  Duration get _storyDuration => _audio.fold<Duration>(Duration.zero, (sum, item) => sum + item.duration);
  Duration get _finalDuration => _storyDuration + (_usePromo ? (_promo?.duration ?? Duration.zero) : Duration.zero);

  Duration? get _insertAt {
    if (!_usePromo) return Duration.zero;
    if (_audio.isEmpty) return null;
    switch (_mode) {
      case InsertionMode.afterFirstEpisode:
        return _audio.first.duration;
      case InsertionMode.afterEpisode:
        return _audio.take(_safeEpisodeIndex() + 1).fold<Duration>(Duration.zero, (sum, item) => sum + item.duration);
      case InsertionMode.customTime:
        return parseUserDuration(_customController.text);
    }
  }

  String? _validate() {
    if (_poster == null) return 'Select a poster image.';
    if (_audio.isEmpty) return 'Add at least one story audio file.';
    if (!_usePromo) return null;
    if (_promo == null) return 'Select a promo video, or turn off Include promo video.';
    final insert = _insertAt;
    if (insert == null) return 'Enter a valid custom time, for example 00:00:00, 04:00 or 01:05:20.';
    if (insert < Duration.zero || insert > _storyDuration) {
      return 'The promo position must be between 00:00:00 and the story end.';
    }
    return null;
  }

  Future<void> _savePreferences() async {
    await _settings.saveMode(_mode);
    await _settings.saveCustomTime(_customController.text);
    await _settings.saveUsePromo(_usePromo);
    await _settings.saveOutputHeight(_outputHeight);
  }

  Future<void> _create() async {
    final error = _validate();
    if (error != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error)));
      return;
    }
    await _savePreferences();
    final job = VideoJob(
      promo: _usePromo ? _promo : null,
      posterPath: _poster!,
      audio: List<MediaItem>.unmodifiable(_audio),
      mode: _mode,
      afterEpisodeIndex: _safeEpisodeIndex(),
      customInsert: _insertAt ?? Duration.zero,
      outputHeight: _outputHeight,
      outputName: _videoNameController.text.trim().isEmpty
          ? p.basenameWithoutExtension(_poster!)
          : _videoNameController.text.trim(),
    );
    if (!mounted) return;
    final makeAnother = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => ProcessingScreen(job: job)));
    if (makeAnother == true && mounted) {
      setState(() {
        _poster = null;
        _audio.clear();
        _videoNameController.clear();
        _afterEpisode = 0;
      });
    }
  }

  void _move(int index, int delta) {
    final target = index + delta;
    if (target < 0 || target >= _audio.length) return;
    setState(() {
      final item = _audio.removeAt(index);
      _audio.insert(target, item);
      _afterEpisode = _safeEpisodeIndex();
    });
  }

  void _removeAudio(int index) {
    setState(() {
      _audio.removeAt(index);
      _afterEpisode = _safeEpisodeIndex();
    });
  }

  Future<void> _showAudioDetails(int index) async {
    final item = _audio[index];
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Full file name', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              const SizedBox(height: 10),
              SelectableText(item.name, style: const TextStyle(fontSize: 17)),
              const SizedBox(height: 8),
              Text('Duration: ${formatDuration(item.duration)}'),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(child: OutlinedButton.icon(onPressed: index == 0 ? null : () { Navigator.pop(context); _move(index, -1); }, icon: const Icon(Icons.arrow_upward), label: const Text('UP'))),
                  const SizedBox(width: 8),
                  Expanded(child: OutlinedButton.icon(onPressed: index == _audio.length - 1 ? null : () { Navigator.pop(context); _move(index, 1); }, icon: const Icon(Icons.arrow_downward), label: const Text('DOWN'))),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('OX Video Maker')),
      body: Stack(
        children: [
          ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _sectionTitle('Video Name'),
              const SizedBox(height: 8),
              TextField(
                controller: _videoNameController,
                textInputAction: TextInputAction.done,
                decoration: const InputDecoration(
                  labelText: 'Final video name',
                  hintText: 'Example: Heir in Hiding EP 2511-2517',
                  suffixText: '.mp4',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Include promo video', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(_usePromo ? 'Promo will be inserted into the story.' : 'No promo. Poster + story audio only.'),
                value: _usePromo,
                onChanged: (value) async {
                  setState(() => _usePromo = value);
                  await _settings.saveUsePromo(value);
                },
              ),
              if (_usePromo) ...[
                _sectionTitle('Promo Video'),
                _fileCard(
                  title: _promo?.name ?? 'No promo selected',
                  subtitle: _promo == null ? 'MP4 recommended' : formatDuration(_promo!.duration),
                  button: _promo == null ? 'SELECT PROMO' : 'CHANGE',
                  onTap: _pickPromo,
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Remember this promo'),
                  subtitle: const Text('Keep it ready when you make the next video.'),
                  value: _rememberPromo,
                  onChanged: (value) async {
                    setState(() => _rememberPromo = value);
                    if (!value) await _settings.clearRememberedPromo();
                  },
                ),
              ],
              const SizedBox(height: 12),
              _sectionTitle('Poster'),
              _fileCard(
                title: _poster == null ? 'No poster selected' : p.basename(_poster!),
                subtitle: 'JPG, PNG or WEBP',
                button: _poster == null ? 'SELECT POSTER' : 'CHANGE',
                onTap: _pickPoster,
              ),
              if (_poster != null) ...[
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.file(File(_poster!), height: 150, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox(height: 80, child: Center(child: Text('Poster preview unavailable')))),
                ),
              ],
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _sectionTitle('Story Audio'),
                  TextButton.icon(onPressed: _pickAudio, icon: const Icon(Icons.add), label: const Text('ADD FILES')),
                ],
              ),
              if (_audio.isEmpty)
                const Card(child: Padding(padding: EdgeInsets.all(18), child: Text('Add your episode audio files. They will be sorted naturally by episode number.')))
              else
                ...List.generate(_audio.length, (i) => _audioCard(i)),
              if (_audio.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('Story duration: ${formatDuration(_storyDuration)}', style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
              if (_usePromo) ...[
                const SizedBox(height: 22),
                _sectionTitle('Promo Position'),
                ...InsertionMode.values.map((mode) => RadioListTile<InsertionMode>(
                      contentPadding: EdgeInsets.zero,
                      value: mode,
                      groupValue: _mode,
                      title: Text(mode.label),
                      onChanged: (value) { if (value != null) setState(() => _mode = value); },
                    )),
                if (_mode == InsertionMode.afterEpisode && _audio.isNotEmpty)
                  DropdownButtonFormField<int>(
                    value: _safeEpisodeIndex(),
                    decoration: const InputDecoration(labelText: 'Insert after'),
                    items: List.generate(_audio.length, (i) => DropdownMenuItem(value: i, child: Text('${i + 1}. ${_audio[i].name}', overflow: TextOverflow.ellipsis))),
                    onChanged: (value) => setState(() => _afterEpisode = value ?? 0),
                  ),
                if (_mode == InsertionMode.customTime)
                  TextField(
                    controller: _customController,
                    keyboardType: TextInputType.datetime,
                    decoration: const InputDecoration(labelText: 'Custom time (HH:MM:SS)', hintText: '00:00:00'),
                    onChanged: (_) => setState(() {}),
                  ),
              ],
              const SizedBox(height: 20),
              _sectionTitle('Output Quality'),
              DropdownButtonFormField<int>(
                value: _outputHeight,
                decoration: const InputDecoration(labelText: 'Video resolution'),
                items: const [
                  DropdownMenuItem(value: 1080, child: Text('1080p High Quality (recommended)')),
                  DropdownMenuItem(value: 720, child: Text('720p Efficient (smaller/faster)')),
                ],
                onChanged: (value) async {
                  setState(() => _outputHeight = value ?? 1080);
                  await _settings.saveOutputHeight(_outputHeight);
                },
              ),
              const SizedBox(height: 18),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      _summaryRow('Promo', _usePromo ? (_promo == null ? 'Not selected' : 'Included') : 'Off'),
                      if (_usePromo) _summaryRow('Insert at', _insertAt == null ? '-' : formatDuration(_insertAt!)),
                      _summaryRow('Final duration', _audio.isEmpty ? '-' : formatDuration(_finalDuration)),
                      _summaryRow('Story video', '0.2 FPS'),
                      _summaryRow('Output', _outputHeight == 1080 ? '1920 x 1080' : '1280 x 720'),
                      if (_usePromo) const _StaticSummaryRow(label: 'Promo video', value: 'Normal motion / normal FPS'),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
                onPressed: _busy ? null : _create,
                icon: const Icon(Icons.movie_creation_outlined),
                label: const Text('CREATE VIDEO'),
              ),
              const SizedBox(height: 30),
            ],
          ),
          if (_busy)
            Positioned.fill(
              child: ColoredBox(
                color: Colors.black45,
                child: Center(child: Card(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [const CircularProgressIndicator(), const SizedBox(height: 16), Text(_busyText ?? 'Please wait...')])))),
              ),
            ),
        ],
      ),
    );
  }

  Widget _audioCard(int i) {
    final item = _audio[i];
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _showAudioDetails(i),
        onLongPress: () => _showAudioDetails(i),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 8, 10),
          child: Column(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(child: Text('${i + 1}')),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(item.name, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 3),
                        Text('${formatDuration(item.duration)}  -  Tap card for full name', style: Theme.of(context).textTheme.bodySmall),
                      ],
                    ),
                  ),
                  IconButton(onPressed: () => _showAudioDetails(i), icon: const Icon(Icons.info_outline), tooltip: 'Full file name'),
                  IconButton(onPressed: () => _removeAudio(i), icon: const Icon(Icons.delete_outline), tooltip: 'Remove'),
                ],
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton.icon(onPressed: i == 0 ? null : () => _move(i, -1), icon: const Icon(Icons.arrow_upward), label: const Text('UP')),
                  TextButton.icon(onPressed: i == _audio.length - 1 ? null : () => _move(i, 1), icon: const Icon(Icons.arrow_downward), label: const Text('DOWN')),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectionTitle(String value) => Text(value, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold));

  Widget _fileCard({required String title, required String subtitle, required String button, required VoidCallback onTap}) => Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)), const SizedBox(height: 3), Text(subtitle)])),
            TextButton(onPressed: onTap, child: Text(button)),
          ]),
        ),
      );

  Widget _summaryRow(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text(label), Flexible(child: Text(value, textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w600)))]),
      );
}

class _StaticSummaryRow extends StatelessWidget {
  const _StaticSummaryRow({required this.label, required this.value});
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text(label), Flexible(child: Text(value, textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w600)))]),
      );
}
