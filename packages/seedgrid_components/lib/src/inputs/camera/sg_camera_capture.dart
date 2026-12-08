// Porte de SgCameraCapture (React: src/inputs/SgCameraCapture.tsx, getUserMedia). Pre-visualizacao da camera com
// guia de enquadramento (oval/retangulo), alternancia frontal/traseira e captura que devolve a imagem (bytes JPEG)
// ao pai. Nao envia nada. Usa o pacote oficial `camera` (decisao do dono, P134.F0.D2); o acesso a camera passa por
// um [SgCameraBackend] injetavel (testes, ou outra origem). Diferencas assumidas: o valor entregue e `Uint8List`
// (no React, `Blob`); a camera e pausada quando o app vai para segundo plano e reaberta ao voltar.
import 'dart:async';
import 'dart:typed_data';

import 'package:camera/camera.dart' as cam;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart' show DeviceOrientation;
import 'package:flutter/material.dart';

import '../../buttons/sg_button.dart';
import '../../generated/enums.g.dart';
import '../../generated/sg_camera_capture.g.dart';
import '../../i18n/i18n.dart';
import '../choice/sg_slider.dart';
import '../number/number_locale.dart';
import 'sg_camera_logic.dart';
import 'sg_camera_web_stub.dart'
    if (dart.library.js_interop) 'sg_camera_web.dart';

/// Camera disponivel no dispositivo.
class SgCameraInfo {
  const SgCameraInfo({required this.id, required this.facing, this.native});
  final String id;
  final SgCameraCaptureFacing facing;

  /// Descritor da implementacao (para o backend padrao, o `CameraDescription`).
  final Object? native;
}

/// Camera aberta: pre-visualizacao e captura.
abstract class SgCameraSession {
  Widget buildPreview();
  Future<Uint8List> capture();
  Future<void> dispose();
}

/// Sessao que sabe quando o sistema tomou a camera (ex.: no celular, outro aplicativo abriu e a faixa de video
/// terminou): o campo reabre a camera sozinho ao ser avisado.
abstract class SgInterruptibleSession implements SgCameraSession {
  VoidCallback? onInterrupted;
}

/// Sessao com zoom (`zoomable`). O [setZoom] vale para a pre-visualizacao e para a foto do [capture].
abstract class SgZoomableSession implements SgCameraSession {
  /// Maior zoom possivel (1 = sem zoom: o controle fica oculto).
  double get maxZoom;
  Future<void> setZoom(double zoom);
}

/// Acesso a camera. Erros devem sair como [SgCameraException] (ou qualquer excecao: vira `failed`).
abstract class SgCameraBackend {
  Future<List<SgCameraInfo>> list();
  Future<SgCameraSession> open(
    SgCameraInfo camera,
    SgCameraCaptureResolution resolution,
  );
}

/// Erro de camera com o nome/codigo da plataforma (ver [sgClassifyCameraError]).
class SgCameraException implements Exception {
  const SgCameraException(this.code, [this.message]);
  final String code;
  final String? message;
  @override
  String toString() => 'SgCameraException($code)';
}

/// Backend padrao: `getUserMedia` no navegador; pacote `camera` nas demais plataformas.
class SgSystemCameraBackend implements SgCameraBackend {
  const SgSystemCameraBackend();

  static final SgCameraBackend? _web = kIsWeb ? createWebCameraBackend() : null;

  @override
  Future<List<SgCameraInfo>> list() async {
    final web = _web;
    if (web != null) return web.list();
    try {
      final all = await cam.availableCameras();
      return [
        for (final c in all)
          SgCameraInfo(
            id: c.name,
            facing: c.lensDirection == cam.CameraLensDirection.front
                ? SgCameraCaptureFacing.user
                : SgCameraCaptureFacing.environment,
            native: c,
          ),
      ];
    } on cam.CameraException catch (e) {
      throw SgCameraException(e.code, e.description);
    }
  }

  @override
  Future<SgCameraSession> open(
    SgCameraInfo camera,
    SgCameraCaptureResolution resolution,
  ) async {
    final web = _web;
    if (web != null) return web.open(camera, resolution);
    final controller = cam.CameraController(
      camera.native as cam.CameraDescription,
      switch (resolution) {
        SgCameraCaptureResolution.low => cam.ResolutionPreset.low,
        SgCameraCaptureResolution.high => cam.ResolutionPreset.high,
        _ => cam.ResolutionPreset.medium,
      },
      enableAudio: false,
    );
    try {
      await controller.initialize();
    } on cam.CameraException catch (e) {
      await controller.dispose();
      throw SgCameraException(e.code, e.description);
    }
    var maxZoom = sgCameraMinZoom;
    try {
      maxZoom = await controller.getMaxZoomLevel();
    } catch (_) {
      // Aparelho que nao informa o zoom: fica sem o controle.
    }
    return _SystemSession(controller, maxZoom);
  }
}

class _SystemSession implements SgZoomableSession {
  _SystemSession(this.controller, double deviceMaxZoom)
    : maxZoom = sgClampZoom(deviceMaxZoom);
  final cam.CameraController controller;

  /// Zoom da propria camera, limitado a faixa comum (1x a 4x).
  @override
  final double maxZoom;

  @override
  Future<void> setZoom(double zoom) =>
      controller.setZoomLevel(sgClampZoom(zoom, maxZoom));

  @override
  Widget buildPreview() {
    // O CameraPreview tem proporcao propria; dentro de uma caixa de tamanho fixo ele era esticado (imagem
    // deformada). Preenche a caixa mantendo a proporcao (corta o excesso), como o object-fit: cover do web.
    // `aspectRatio` do controller e sempre paisagem (largura/altura do sensor); o CameraPreview a inverte quando
    // o aparelho esta em pe. Repetimos a mesma regra para a caixa ter a proporcao que ele vai usar.
    final orientation =
        controller.value.lockedCaptureOrientation ??
        controller.value.deviceOrientation;
    final landscape =
        orientation == DeviceOrientation.landscapeLeft ||
        orientation == DeviceOrientation.landscapeRight;
    final aspect = landscape
        ? controller.value.aspectRatio
        : 1 / controller.value.aspectRatio;
    return ClipRect(
      child: FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(
          width: 1000 * aspect,
          height: 1000,
          child: cam.CameraPreview(controller),
        ),
      ),
    );
  }

  @override
  Future<Uint8List> capture() async {
    final file = await controller.takePicture();
    return file.readAsBytes();
  }

  @override
  Future<void> dispose() => controller.dispose();
}

/// Camera com guia de enquadramento e captura.
class SgCameraCapture extends StatefulWidget implements SgCameraCaptureProps {
  const SgCameraCapture({
    super.key,
    required this.id,
    this.allowSwitch,
    this.enabled,
    this.facing,
    this.guide,
    this.hintText,
    this.label,
    this.labelText,
    this.onCapture,
    this.onError,
    this.previewHeight,
    this.resolution,
    this.zoomable,
    this.backend = const SgSystemCameraBackend(),
  });

  @override
  final String id;

  /// Mostra o botao de alternar entre frontal e traseira (padrao `true`).
  @override
  final bool? allowSwitch;

  /// Nao abre a camera nem permite capturar.
  @override
  final bool? enabled;

  /// Camera inicial (padrao `user`, a frontal).
  @override
  final SgCameraCaptureFacing? facing;

  /// Guia de enquadramento (padrao `none`).
  @override
  final SgCameraCaptureGuide? guide;

  @override
  final String? hintText;

  @override
  final String? label;

  @override
  final String? labelText;

  /// Imagem JPEG capturada. O envio ao servidor e do host.
  @override
  final ValueChanged<Uint8List>? onCapture;

  /// Camera indisponivel: codigo e mensagem ja traduzida.
  @override
  final void Function(SgCameraError code, String message)? onError;

  /// Altura da pre-visualizacao (padrao 320).
  @override
  final num? previewHeight;

  /// Resolucao pedida (padrao `medium`; `high` com [zoomable]).
  @override
  final SgCameraCaptureResolution? resolution;

  /// Zoom de 1x a 4x antes de capturar (controle deslizante e pinca no toque); a foto sai com o zoom aplicado.
  @override
  final bool? zoomable;

  /// Extra do Flutter: origem da camera (padrao: pacote `camera`).
  final SgCameraBackend backend;

  @override
  State<SgCameraCapture> createState() => _SgCameraCaptureState();
}

enum _Status { starting, ready, permission, noCamera, failed }

class _SgCameraCaptureState extends State<SgCameraCapture>
    with WidgetsBindingObserver {
  late SgCameraCaptureFacing _facing =
      widget.facing ?? SgCameraCaptureFacing.user;
  _Status _status = _Status.starting;
  SgCameraSession? _session;
  int _generation = 0;
  bool _pausedByLifecycle = false;
  double _zoom = sgCameraMinZoom;
  double _pinchStart = sgCameraMinZoom;

  // So uma camera fica ligada por vez: celulares so entregam imagem para uma, e com varias abertas as outras
  // ficam pretas ou congeladas. Quem chega primeiro liga; as demais esperam e podem tomar a vez.
  static final List<_SgCameraCaptureState> _queue = [];
  static _SgCameraCaptureState? _holder;
  // Fechamento em andamento: a proxima camera so abre depois (o plugin nativo nao sobrepoe).
  static Future<void>? _closing;
  bool? _visible;

  bool get _waiting => (widget.enabled ?? true) && _holder != this;

  /// Entra na fila quando habilitada e visivel (rota coberta ou aba escondida tem o TickerMode desligado).
  void _syncSlot() {
    if ((widget.enabled ?? true) && (_visible ?? false)) {
      if (!_queue.contains(this)) _queue.add(this);
      _holder ??= this;
    } else {
      _leaveSlot();
    }
  }

  void _leaveSlot() {
    if (!_queue.remove(this) || _holder != this) return;
    final next = _queue.isEmpty ? null : _queue.first;
    _holder = next;
    // Fora do ciclo de montagem/desmontagem, onde a proxima nao pode chamar setState.
    if (next != null) {
      scheduleMicrotask(() {
        if (next.mounted && _holder == next) next._open();
      });
    }
  }

  /// Passa a camera para esta instancia, desligando a que estava ligada.
  void _take() {
    final previous = _holder;
    if (previous == this) return;
    _holder = this;
    previous?._open();
    _open();
  }

  bool get _zoomable => widget.zoomable ?? false;

  static SgCameraCaptureResolution _resolutionOf(SgCameraCapture w) =>
      w.resolution ??
      ((w.zoomable ?? false)
          ? SgCameraCaptureResolution.high
          : SgCameraCaptureResolution.medium);

  /// Teto do zoom da camera aberta; 1 quando ela nao tem zoom.
  double get _maxZoom {
    final s = _session;
    return s is SgZoomableSession ? sgClampZoom(s.maxZoom) : sgCameraMinZoom;
  }

  void _setZoom(num value) {
    final s = _session;
    if (s is! SgZoomableSession) return;
    final next = sgClampZoom(value, s.maxZoom);
    if (next == _zoom) return;
    setState(() => _zoom = next);
    unawaited(s.setZoom(next).catchError((Object _) {}));
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = TickerMode.of(context);
    if (visible == _visible) return;
    _visible = visible;
    _syncSlot();
    _open();
  }

  @override
  void didUpdateWidget(SgCameraCapture old) {
    super.didUpdateWidget(old);
    if ((old.enabled ?? true) != (widget.enabled ?? true)) _syncSlot();
    if (old.facing != widget.facing && widget.facing != null) {
      _facing = widget.facing!;
      _open();
    } else if (_resolutionOf(old) != _resolutionOf(widget) ||
        (old.enabled ?? true) != (widget.enabled ?? true) ||
        old.backend != widget.backend) {
      _open();
    } else if ((old.zoomable ?? false) && !_zoomable) {
      _setZoom(sgCameraMinZoom);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // No navegador o foco muda o tempo todo (aviso de permissao, o proprio video): fechar e reabrir a
    // camera nesses eventos cria um ciclo. O navegador ja pausa a camera quando a aba some.
    if (kIsWeb) return;
    if (state == AppLifecycleState.resumed) {
      if (_pausedByLifecycle) {
        _pausedByLifecycle = false;
        _open();
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      // `inactive` fica de fora: tambem ocorre com o aviso de permissao do sistema.
      if (_pausedByLifecycle) return;
      _pausedByLifecycle = true;
      _release();
      if (mounted) setState(() => _status = _Status.starting);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _release();
    _leaveSlot();
    super.dispose();
  }

  void _release() {
    _generation++;
    final s = _session;
    _session = null;
    if (s == null) return;
    late final Future<void> closing;
    closing = s.dispose().catchError((Object _) {}).whenComplete(() {
      if (identical(_closing, closing)) _closing = null;
    });
    _closing = closing;
  }

  Future<void> _open() async {
    _release();
    _zoom = sgCameraMinZoom;
    if (!(widget.enabled ?? true) || _holder != this) {
      if (mounted) setState(() => _status = _Status.starting);
      return;
    }
    final generation = _generation;
    if (mounted) setState(() => _status = _Status.starting);
    try {
      final closing = _closing;
      if (closing != null) await closing;
      if (generation != _generation) return;
      final cameras = await widget.backend.list();
      if (generation != _generation) return;
      if (cameras.isEmpty) return _fail(SgCameraError.noCamera);
      final chosen = cameras.firstWhere(
        (c) => c.facing == _facing,
        orElse: () => cameras.first,
      );
      final session = await widget.backend.open(chosen, _resolutionOf(widget));
      if (generation != _generation) {
        unawaited(session.dispose());
        return;
      }
      _session = session;
      // Avisa a sessao de que ha zoom: a foto passa a sair como a previa (ver SgZoomableSession).
      if (_zoomable && session is SgZoomableSession) {
        unawaited(session.setZoom(_zoom).catchError((Object _) {}));
      }
      if (session is SgInterruptibleSession) {
        session.onInterrupted = () {
          if (generation == _generation && mounted) _open();
        };
      }
      if (mounted) setState(() => _status = _Status.ready);
    } catch (e) {
      if (generation != _generation) return;
      _fail(
        sgClassifyCameraError(
          e is SgCameraException ? e.code : '${e.runtimeType}',
        ),
      );
    }
  }

  void _fail(SgCameraError code) {
    if (!mounted) return;
    setState(() {
      _status = switch (code) {
        SgCameraError.permission => _Status.permission,
        SgCameraError.noCamera => _Status.noCamera,
        SgCameraError.failed => _Status.failed,
      };
    });
    widget.onError?.call(code, _messageOf(code));
  }

  String _messageOf(SgCameraError code) =>
      t(useComponentsI18n(context), 'components.inputs.camera.${code.name}');

  Future<void> _capture() async {
    final s = _session;
    if (s == null || _status != _Status.ready) return;
    try {
      widget.onCapture?.call(await s.capture());
    } catch (_) {
      _fail(SgCameraError.failed);
    }
  }

  void _switch() {
    setState(() => _facing = sgNextFacing(_facing));
    _open();
  }

  /// Pinca (atalho no toque). O controle acessivel e o slider.
  Widget _pinchable({required bool enabled, required Widget child}) {
    if (!enabled) return child;
    return RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      gestures: {
        _PinchRecognizer:
            GestureRecognizerFactoryWithHandlers<_PinchRecognizer>(
              _PinchRecognizer.new,
              (r) => r
                ..onStart = (_) {
                  _pinchStart = _zoom;
                }
                ..onUpdate = (d) {
                  if (d.pointerCount > 1) _setZoom(_pinchStart * d.scale);
                },
            ),
      },
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final i18n = useComponentsI18n(context);
    final text = widget.label ?? widget.labelText ?? '';
    final height = (widget.previewHeight ?? 320).toDouble();
    final guide = widget.guide ?? SgCameraCaptureGuide.none;
    final failed =
        _status == _Status.permission ||
        _status == _Status.noCamera ||
        _status == _Status.failed;
    final disabled = !(widget.enabled ?? true);
    // Antes de a camera abrir o controle aparece desabilitado; some so se ela, aberta, nao tiver zoom.
    final ready = _status == _Status.ready && _session != null;
    final maxZoom = ready ? _maxZoom : sgCameraMaxZoom;
    final showZoom = _zoomable && maxZoom > sgCameraMinZoom;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (text.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(text, style: Theme.of(context).textTheme.labelMedium),
          ),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: Container(
            key: ValueKey('sg-camera-frame-${widget.id}'),
            height: height,
            width: double.infinity,
            color: Colors.black,
            child: _pinchable(
              enabled: showZoom && ready && !disabled,
              child: LayoutBuilder(
                builder: (context, c) {
                  final box = sgGuideBox(guide, c.maxWidth, c.maxHeight);
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      if (_status == _Status.ready && _session != null)
                        FittedBox(
                          fit: BoxFit.cover,
                          clipBehavior: Clip.hardEdge,
                          child: SizedBox(
                            width: c.maxWidth,
                            height: c.maxHeight,
                            child: _session!.buildPreview(),
                          ),
                        ),
                      if (_status == _Status.ready && box != null)
                        CustomPaint(
                          key: ValueKey('sg-camera-guide-${widget.id}'),
                          painter: _GuidePainter(
                            box,
                            oval: guide == SgCameraCaptureGuide.oval,
                          ),
                        ),
                      if (_waiting)
                        Center(
                          child: SgButton(
                            key: ValueKey('sg-camera-activate-${widget.id}'),
                            label: Text(
                              t(i18n, 'components.inputs.camera.activate'),
                            ),
                            onClick: _take,
                          ),
                        ),
                      if (_status == _Status.starting && !disabled && !_waiting)
                        Center(
                          child: Text(
                            t(i18n, 'components.inputs.camera.starting'),
                            style: const TextStyle(color: Colors.white70),
                          ),
                        ),
                      if (failed)
                        Center(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  t(
                                    i18n,
                                    'components.inputs.camera.${_status.name}',
                                  ),
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(color: Colors.white),
                                ),
                                const SizedBox(height: 8),
                                TextButton(
                                  key: ValueKey('sg-camera-retry-${widget.id}'),
                                  onPressed: _open,
                                  child: Text(
                                    t(i18n, 'components.inputs.camera.retry'),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
        if (showZoom)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              children: [
                const ExcludeSemantics(child: Icon(Icons.zoom_in, size: 18)),
                Expanded(
                  child: SgSlider(
                    id: '${widget.id}-zoom',
                    minValue: sgCameraMinZoom,
                    maxValue: maxZoom,
                    step: sgCameraZoomStep,
                    value: _zoom,
                    enabled: ready && !disabled,
                    ariaLabel: t(i18n, 'components.inputs.camera.zoom'),
                    onChange: _setZoom,
                  ),
                ),
                ExcludeSemantics(
                  child: Text(
                    '${_zoom.toStringAsFixed(1).replaceFirst('.', numberSeparators(i18n.locale).decimal)}x',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            SgButton(
              key: ValueKey('sg-camera-capture-${widget.id}'),
              label: Text(t(i18n, 'components.inputs.camera.capture')),
              enabled: !(disabled || _status != _Status.ready),
              onClick: _capture,
            ),
            if (widget.allowSwitch ?? true)
              SgButton(
                key: ValueKey('sg-camera-switch-${widget.id}'),
                label: Text(t(i18n, 'components.inputs.camera.switch')),
                appearance: SgAppearance.outline,
                enabled: !disabled && !_waiting,
                onClick: _switch,
              ),
          ],
        ),
        if (widget.hintText != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              widget.hintText!,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
      ],
    );
  }
}

/// Escala que assume o gesto assim que o segundo dedo toca, para a rolagem da pagina nao levar a pinca.
class _PinchRecognizer extends ScaleGestureRecognizer {
  int _fingers = 0;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    if (++_fingers > 1) resolve(GestureDisposition.accepted);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _fingers = 0;
    super.didStopTrackingLastPointer(pointer);
  }
}

class _GuidePainter extends CustomPainter {
  _GuidePainter(this.box, {required this.oval});
  final SgGuideBox box;
  final bool oval;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(
      box.x.toDouble(),
      box.y.toDouble(),
      box.width.toDouble(),
      box.height.toDouble(),
    );
    final hole = oval
        ? (Path()..addOval(rect))
        : (Path()..addRRect(
            RRect.fromRectAndRadius(rect, const Radius.circular(8)),
          ));
    final dim = Path.combine(
      PathOperation.difference,
      Path()..addRect(Offset.zero & size),
      hole,
    );
    canvas.drawPath(dim, Paint()..color = const Color(0x73000000));
    canvas.drawPath(
      hole,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = const Color(0xD9FFFFFF),
    );
  }

  @override
  bool shouldRepaint(_GuidePainter old) => old.box != box || old.oval != oval;
}
