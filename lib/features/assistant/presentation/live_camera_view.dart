import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'camera_frame_io.dart'
    if (dart.library.js_interop) 'camera_frame_web.dart';

class LiveCameraView extends StatefulWidget {
  const LiveCameraView({super.key, this.onFrame, required this.onFailure});
  final Future<void> Function(Uint8List jpeg)? onFrame;
  final VoidCallback onFailure;
  @override
  State<LiveCameraView> createState() => LiveCameraViewState();
}

class LiveCameraViewState extends State<LiveCameraView> {
  CameraController? _camera;
  Timer? _timer;
  List<CameraDescription> _cameras = const [];
  CameraLensDirection _lens = CameraLensDirection.back;
  late Future<void> _setup;
  Future<void>? _capture;
  bool _closed = false;
  bool _switching = false;
  int _failedFrames = 0;

  @override
  void initState() {
    super.initState();
    _setup = _open();
  }

  Future<void> _open() async {
    try {
      _cameras = await availableCameras();
      if (_closed) return;
      if (_cameras.isEmpty) {
        widget.onFailure();
        return;
      }
      await _initControllerFor(_lens);
      if (_closed) return;
      _startFrames();
    } catch (_) {
      if (!_closed) widget.onFailure();
    }
  }

  void _startFrames() {
    if (_closed || widget.onFrame == null) return;
    _timer?.cancel();
    _failedFrames = 0;
    unawaited(_sendFrame());
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _sendFrame());
  }

  Future<void> _initControllerFor(CameraLensDirection direction) async {
    final previous = _camera;
    _camera = null;
    if (previous != null) {
      await previous.dispose();
    }
    if (_closed || _cameras.isEmpty) return;
    final chosen = _cameras.firstWhere(
      (c) => c.lensDirection == direction,
      orElse: () => _cameras.first,
    );
    final controller = CameraController(
      chosen,
      ResolutionPreset.high,
      enableAudio: false,
    );
    _camera = controller;
    await controller.initialize();
    if (_closed) {
      if (identical(_camera, controller)) _camera = null;
      await controller.dispose();
      return;
    }
    if (mounted) setState(() {});
  }

  /// Flips between back and front cameras without tearing down the live call.
  Future<void> switchCamera() async {
    if (_closed || _switching || _cameras.length < 2) return;
    _switching = true;
    _timer?.cancel();
    _lens = _lens == CameraLensDirection.back
        ? CameraLensDirection.front
        : CameraLensDirection.back;
    try {
      await _setup;
      await _capture?.catchError((_) {});
      if (_closed) return;
      await (_setup = _initControllerFor(_lens));
    } catch (_) {
      if (!_closed) widget.onFailure();
      return;
    } finally {
      _switching = false;
    }
    _startFrames();
  }

  Future<void> _withPhoto(Future<void> Function(XFile file) use) async {
    final camera = _camera;
    if (_closed ||
        _switching ||
        camera == null ||
        !camera.value.isInitialized ||
        _capture != null) {
      return;
    }
    Future<void> capture() async {
      final file = await camera.takePicture();
      try {
        if (!_closed) await use(file);
      } finally {
        await releaseCameraFrame(file.path);
      }
    }

    try {
      await (_capture = capture());
    } finally {
      _capture = null;
    }
  }

  Future<void> _sendFrame() async {
    try {
      await _withPhoto((file) async {
        final bytes = await file.readAsBytes();
        if (_closed || _switching) return;
        await widget.onFrame?.call(bytes);
        _failedFrames = 0;
      });
    } catch (_) {
      // One dropped camera capture shouldn't end a live view.
      if (!_closed && !_switching && ++_failedFrames >= 2) {
        _timer?.cancel();
        widget.onFailure();
      }
    }
  }

  /// Live camera frames stream directly to Gemini Live online; on-device OCR
  /// (ML Kit) was removed to save 8–15 MB APK size and native RAM.
  Future<String> readPrintedText() async => '';

  @override
  void dispose() {
    _closed = true;
    _timer?.cancel();
    unawaited(_release());
    super.dispose();
  }

  Future<void> _release() async {
    try {
      await _setup;
      await _capture;
    } catch (_) {
      // A failed capture still owns native resources.
    } finally {
      await _camera?.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final camera = _camera;
    if (camera == null || !camera.value.isInitialized) {
      return const ColoredBox(
        color: Colors.black,
        child: Center(child: CircularProgressIndicator(color: Colors.white)),
      );
    }
    final previewSize = camera.value.previewSize;
    if (previewSize == null) {
      return Center(child: CameraPreview(camera));
    }
    return ClipRect(
      child: SizedBox.expand(
        child: FittedBox(
          fit: BoxFit.cover,
          child: SizedBox(
            width: previewSize.height,
            height: previewSize.width,
            child: CameraPreview(camera),
          ),
        ),
      ),
    );
  }
}
