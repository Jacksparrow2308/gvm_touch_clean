import 'package:audioplayers/audioplayers.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:path_provider/path_provider.dart';
import '../theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'dart:io';
import 'dart:math';

class RecordListView extends StatelessWidget {
  final List<Map<String, dynamic>> records;
  final Future<void> Function(String path) onDelete;
  final Function(String docId, bool isDone) onStatusToggle;

  const RecordListView({
    super.key,
    required this.records,
    required this.onDelete,
    required this.onStatusToggle,
  });

  List<double> _getWave(String path) {
    final rng = Random(path.hashCode);
    return List.generate(22, (_) => rng.nextDouble() * 14 + 4);
  }

  @override
  Widget build(BuildContext context) {
    if (records.isEmpty) {
      return const Center(child: Text('No recordings yet'));
    }

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: records.length,
      itemBuilder: (context, i) {
        final record = records[i];

        return _RecordingItem(
          key: ValueKey(record['path']),
          path: record['path'],
          docId: record['docId'],
          audioUrl: record['audioUrl'],
          label: 'Recording ${records.length - i}',
          senderName: record['senderName'] ?? '',
          waveHeights: _getWave(record['path']),
          onDelete: () => onDelete(record['path']),
          isDone: record['isDone'] ?? false,
          response: record['response'] ?? '',
        );
      },
    );
  }
}

// ─────────────────────────────────────────────

class _RecordingItem extends StatefulWidget {
  final String path;
  final String docId;
  final String? audioUrl;
  final String label;
  final String senderName;
  final List<double> waveHeights;
  final VoidCallback onDelete;
  final bool isDone;
  final String response;

  const _RecordingItem({
    super.key,
    required this.path,
    required this.docId,
    required this.audioUrl,
    required this.label,
    required this.senderName,
    required this.waveHeights,
    required this.onDelete,
    required this.isDone,
    required this.response,
  });

  @override
  State<_RecordingItem> createState() => _RecordingItemState();
}

class _RecordingItemState extends State<_RecordingItem> {
  AudioPlayer? _player;

  Duration _total = Duration.zero;
  Duration _position = Duration.zero;
  bool _isPlaying = false;
  bool _isCompleted = false;
  bool _isSeeking = false;
  double _dragValue = 0;

  // The original localPath may be gone after a reinstall/new device. Once
  // resolved (either the original file, or a redownloaded copy), the actual
  // playable path is cached here so we don't re-check/re-download every tap.
  String? _resolvedPath;
  bool _isResolving = false;

  Future<void> _initPlayerIfNeeded() async {
    if (_player != null) return;

    _player = AudioPlayer();

    _player!.onDurationChanged.listen((d) {
      if (mounted) setState(() => _total = d);
    });

    _player!.onPositionChanged.listen((p) {
      if (mounted) setState(() => _position = p);
    });

    _player!.onPlayerComplete.listen((_) {
      if (mounted) {
        setState(() {
          _isPlaying = false;
          _isCompleted = true;
          _position = Duration.zero;
        });
      }
    });
  }

  /// Returns a path that's actually playable on this device. If the
  /// recording's original local file is gone (fresh install, new device,
  /// cleared storage) it's redownloaded from Firebase Storage into a stable
  /// per-recording cache file first.
  Future<String?> _resolvePlayablePath() async {
    if (_resolvedPath != null) return _resolvedPath;

    if (await File(widget.path).exists()) {
      _resolvedPath = widget.path;
      return _resolvedPath;
    }

    final url = widget.audioUrl;
    if (url == null || url.isEmpty) return null;

    final dir = await getApplicationDocumentsDirectory();
    final cacheDir = Directory('${dir.path}/voice_cache');
    if (!await cacheDir.exists()) await cacheDir.create(recursive: true);
    final cacheFile = File('${cacheDir.path}/${widget.docId}.m4a');

    if (await cacheFile.exists()) {
      _resolvedPath = cacheFile.path;
      return _resolvedPath;
    }

    try {
      final task = FirebaseStorage.instance
          .refFromURL(url)
          .writeToFile(cacheFile);
      final snapshot = await task;
      if (snapshot.state != TaskState.success) return null;
    } catch (_) {
      return null;
    }

    _resolvedPath = cacheFile.path;
    return _resolvedPath;
  }

  Future<void> _toggle() async {
    if (_isResolving) return;
    await _initPlayerIfNeeded();

    if (_isPlaying) {
      await _player!.pause();
      if (mounted) setState(() => _isPlaying = false);
      return;
    }

    setState(() => _isResolving = true);
    final playablePath = await _resolvePlayablePath();
    if (mounted) setState(() => _isResolving = false);

    if (playablePath == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Couldn't load this recording.")),
        );
      }
      return;
    }

    if (_isCompleted) {
      await _player!.stop();
      await _player!.play(DeviceFileSource(playablePath));
      setState(() {
        _isPlaying = true;
        _isCompleted = false;
        _position = Duration.zero;
      });
    } else if (_position == Duration.zero) {
      await _player!.play(DeviceFileSource(playablePath));
      setState(() => _isPlaying = true);
    } else {
      await _player!.resume();
      setState(() => _isPlaying = true);
    }
  }

  Future<void> _seek(double value) async {
    final newPos = Duration(
      milliseconds: (_total.inMilliseconds * value).toInt(),
    );
    await _player?.seek(newPos);
  }

  @override
  void dispose() {
    _player?.dispose();
    super.dispose();
  }

  String _fmt(Duration d) {
    final m = d.inMinutes.toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  double get _progress {
    if (_isSeeking) return _dragValue;
    if (_total.inMilliseconds == 0) return 0;
    return (_position.inMilliseconds / _total.inMilliseconds).clamp(0.0, 1.0);
  }

  Future<void> _showDeleteDialog() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete recording?'),
        content: const Text('This cannot be undone'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed == true) widget.onDelete();
  }

  @override
  Widget build(BuildContext context) {
    final isDone = widget.isDone;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.recorderBg,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        children: [
          Row(
            children: [
              GestureDetector(
                onTap: _toggle,
                child: _isResolving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.inverseText,
                        ),
                      )
                    : Icon(
                        _isPlaying ? Icons.pause : Icons.play_arrow,
                        color: AppColors.inverseText,
                      ),
              ),
              const SizedBox(width: 12),

              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Label + sender name
                    Row(
                      children: [
                        Text(
                          widget.label,
                          style: const TextStyle(color: AppColors.inverseText),
                        ),
                        if (widget.senderName.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.recorderBorder.withOpacity(0.3),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              widget.senderName,
                              style: const TextStyle(
                                color: AppColors.info,
                                fontSize: 11,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 6),

                    Row(
                      children: List.generate(widget.waveHeights.length, (j) {
                        final played =
                            j < (widget.waveHeights.length * _progress).floor();
                        return Container(
                          width: 2.5,
                          height: widget.waveHeights[j],
                          margin: const EdgeInsets.only(right: 2),
                          color: played
                              ? AppColors.recorderWavePlayed
                              : AppColors.recorderWaveIdle,
                        );
                      }),
                    ),
                  ],
                ),
              ),

              Column(
                children: [
                  GestureDetector(
                    onTap: _showDeleteDialog,
                    child: const Icon(Icons.delete, color: AppColors.mutedText),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    isDone ? 'Done' : 'Pending',
                    style: TextStyle(
                      fontSize: 11,
                      color: isDone ? AppColors.success : AppColors.warning,
                    ),
                  ),
                ],
              ),
            ],
          ),

          Slider(
            value: _progress,
            onChangeStart: (v) => setState(() {
              _isSeeking = true;
              _dragValue = v;
            }),
            onChanged: (v) => setState(() => _dragValue = v),
            onChangeEnd: (v) async {
              await _seek(v);
              if (mounted) setState(() => _isSeeking = false);
            },
            activeColor: AppColors.recorderWavePlayed,
            inactiveColor: AppColors.recorderWaveIdle,
          ),

          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                _fmt(_position),
                style: const TextStyle(
                  color: AppColors.mutedText,
                  fontSize: 11,
                ),
              ),
              Text(
                _fmt(_total),
                style: const TextStyle(
                  color: AppColors.mutedText,
                  fontSize: 11,
                ),
              ),
            ],
          ),

          // Pastor's Response
          if (isDone && widget.response.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.darkSurface,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    "Pastor's Response",
                    style: TextStyle(fontSize: 11, color: AppColors.mutedText),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    widget.response,
                    style: const TextStyle(
                      color: AppColors.inverseText,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
