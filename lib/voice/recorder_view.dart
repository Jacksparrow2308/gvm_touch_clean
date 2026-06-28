import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import '../theme/app_theme.dart';
import 'package:audioplayers/audioplayers.dart';

enum RecorderPhase { idle, recording, paused, preview, previewing }

class RecorderView extends StatefulWidget {
  final Function(String path, Duration duration) onSaved;

  const RecorderView({super.key, required this.onSaved});

  @override
  State<RecorderView> createState() => _RecorderViewState();
}

class _RecorderViewState extends State<RecorderView>
    with SingleTickerProviderStateMixin {
  final AudioRecorder _recorder = AudioRecorder();

  RecorderPhase _phase = RecorderPhase.idle;
  String? _filePath;
  Duration _elapsed = Duration.zero;
  Timer? _recordTimer;

  final AudioPlayer _previewPlayer = AudioPlayer();
  Duration _previewTotal = Duration.zero;
  Duration _previewPosition = Duration.zero;

  late AnimationController _pulseCtrl;
  late Animation<double> _pulseAnim;

  bool _permissionGranted = false;

  @override
  void initState() {
    super.initState();

    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);

    _pulseAnim = Tween<double>(
      begin: 1.0,
      end: 1.16,
    ).animate(CurvedAnimation(parent: _pulseCtrl, curve: Curves.easeInOut));

    _checkPermission();

    _previewPlayer.onDurationChanged.listen((d) {
      if (mounted) setState(() => _previewTotal = d);
    });

    _previewPlayer.onPositionChanged.listen((p) {
      if (mounted) setState(() => _previewPosition = p);
    });

    _previewPlayer.onPlayerComplete.listen((_) {
      if (mounted) {
        setState(() {
          _phase = RecorderPhase.preview;
          _previewPosition = _previewTotal;
        });
      }
    });
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    _recordTimer?.cancel();
    _recorder.dispose();
    _previewPlayer.dispose();
    super.dispose();
  }

  Future<void> _checkPermission() async {
    final ok = await _recorder.hasPermission();
    if (mounted) setState(() => _permissionGranted = ok);
  }

  String _fmt(Duration d) {
    final m = d.inMinutes.toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  double get _previewProgress {
    if (_previewTotal.inMilliseconds == 0) return 0;
    return (_previewPosition.inMilliseconds / _previewTotal.inMilliseconds)
        .clamp(0.0, 1.0);
  }

  Future<void> _startRecording() async {
    if (!_permissionGranted) {
      await _checkPermission();
      if (!_permissionGranted) return;
    }

    final dir = await getApplicationDocumentsDirectory();
    _filePath = '${dir.path}/${DateTime.now().millisecondsSinceEpoch}.m4a';

    await _recorder.start(const RecordConfig(), path: _filePath!);

    _elapsed = Duration.zero;
    _recordTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _elapsed += const Duration(seconds: 1));
    });

    setState(() => _phase = RecorderPhase.recording);
  }

  Future<void> _pauseRecording() async {
    await _recorder.pause();
    _recordTimer?.cancel();
    setState(() => _phase = RecorderPhase.paused);
  }

  Future<void> _resumeRecording() async {
    await _recorder.resume();
    _recordTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _elapsed += const Duration(seconds: 1));
    });
    setState(() => _phase = RecorderPhase.recording);
  }

  Future<void> _stopToPreview() async {
    _recordTimer?.cancel();
    await _recorder.stop();

    if (_filePath != null) {
      await _previewPlayer.stop();
      await _previewPlayer.setSource(DeviceFileSource(_filePath!));
      _previewPosition = Duration.zero;
    }

    setState(() => _phase = RecorderPhase.preview);
  }

  Future<void> _togglePreviewPlayback() async {
    if (_phase == RecorderPhase.previewing) {
      await _previewPlayer.pause();
      setState(() => _phase = RecorderPhase.preview);
      return;
    }

    if (_previewPosition >= _previewTotal && _previewTotal > Duration.zero) {
      await _previewPlayer.stop();
      await _previewPlayer.setSource(DeviceFileSource(_filePath!));
      await _previewPlayer.resume();
    } else {
      await _previewPlayer.resume();
    }

    setState(() => _phase = RecorderPhase.previewing);
  }

  Future<void> _discardRecording() async {
    await _previewPlayer.stop();

    if (_filePath != null) {
      final f = File(_filePath!);
      if (await f.exists()) await f.delete();
      _filePath = null;
    }

    setState(() {
      _phase = RecorderPhase.idle;
      _elapsed = Duration.zero;
      _previewTotal = Duration.zero;
      _previewPosition = Duration.zero;
    });
  }

  Future<void> _saveRecording() async {
    await _previewPlayer.stop();
    if (_filePath != null) {
      widget.onSaved(_filePath!, _elapsed);
    }

    setState(() {
      _phase = RecorderPhase.idle;
      _elapsed = Duration.zero;
      _filePath = null;
      _previewTotal = Duration.zero;
      _previewPosition = Duration.zero;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 28),
      decoration: BoxDecoration(
        color: AppColors.recorderBg,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: AppColors.recorderBorder.withOpacity(0.07)),
      ),
      child:
          _phase == RecorderPhase.preview || _phase == RecorderPhase.previewing
          ? _buildPreviewUI()
          : _buildRecorderUI(),
    );
  }

  // ✅ ONLY CHANGE IS HERE

  Widget _buildRecorderUI() {
    final isRecording = _phase == RecorderPhase.recording;
    final isPaused = _phase == RecorderPhase.paused;
    final isActive = isRecording || isPaused;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          _fmt(_elapsed),
          style: const TextStyle(
            fontFamily: 'monospace',
            fontSize: 44,
            letterSpacing: 2,
            color: AppColors.lightText,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          isRecording
              ? 'RECORDING'
              : isPaused
              ? 'PAUSED'
              : 'TAP TO RECORD',
          style: const TextStyle(
            fontSize: 11,
            letterSpacing: 2,
            color: AppColors.recorderBorder,
          ),
        ),
        const SizedBox(height: 28),

        GestureDetector(
          onTap: isActive ? _stopToPreview : _startRecording,
          child: ScaleTransition(
            scale: _pulseAnim,
            child: CircleAvatar(
              radius: 36,
              backgroundColor: AppColors.recorderRed,
              child: Icon(
                isRecording ? Icons.stop : Icons.mic, // 🔥 FIX
                color: AppColors.inverseText,
              ),
            ),
          ),
        ),

        const SizedBox(height: 20),

        if (isRecording)
          IconButton(
            icon: const Icon(Icons.pause, color: AppColors.recorderOrange),
            onPressed: _pauseRecording,
          ),
        if (isPaused)
          IconButton(
            icon: const Icon(Icons.mic, color: AppColors.recorderGreen),
            onPressed: _resumeRecording,
          ),
      ],
    );
  }

  Widget _buildPreviewUI() {
    final isPlaying = _phase == RecorderPhase.previewing;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          _fmt(_elapsed),
          style: const TextStyle(color: AppColors.recorderBorder),
        ),
        const SizedBox(height: 6),
        const Text(
          'PREVIEW — SAVE OR DISCARD',
          style: TextStyle(
            fontSize: 11,
            letterSpacing: 2,
            color: AppColors.recorderBorder,
          ),
        ),
        const SizedBox(height: 20),

        Slider(
          value: _previewProgress,
          onChanged: (v) async {
            final pos = Duration(
              milliseconds: (_previewTotal.inMilliseconds * v).toInt(),
            );
            await _previewPlayer.seek(pos);
          },
        ),

        const SizedBox(height: 20),

        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _btn(Icons.delete_outline, 'Discard', _discardRecording),
            _btn(
              isPlaying ? Icons.pause : Icons.play_arrow,
              'Play',
              _togglePreviewPlayback,
            ),
            _btn(Icons.check, 'Save', _saveRecording),
          ],
        ),
      ],
    );
  }

  Widget _btn(IconData icon, String label, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          Icon(icon, color: AppColors.inverseText),
          const SizedBox(height: 4),
          Text(
            label,
            style: const TextStyle(color: AppColors.inverseText, fontSize: 11),
          ),
        ],
      ),
    );
  }
}
