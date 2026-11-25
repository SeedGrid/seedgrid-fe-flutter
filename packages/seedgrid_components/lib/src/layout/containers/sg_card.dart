// Porte de SgCard (React: src/layout/SgCard.tsx). Mesmos nomes de prop, valores e defaults.
// Props herdadas do HTML no React (`id`, `draggable`, `children`) entram como lista fechada (ADR 50):
// `id`, `draggable` e `child`. `className`/`style` nao existem; `bodyClassName`, `headerClassName` e
// `footerClassName` existem so para cumprir o contrato gerado e sao ignoradas.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../generated/enums.g.dart';
import '../../generated/sg_card.g.dart';
import '../../i18n/i18n.dart';
import '../../props/sg_node.dart';
import '../../providers/sg_environment_provider.dart';
import '../../theme_access.dart';
import 'containers_support.dart';

/// `{ x, y }` do React (`SgCardPosition`), em pixels.
@immutable
class SgCardPosition {
  const SgCardPosition(this.x, this.y);

  final double x;
  final double y;

  @override
  bool operator ==(Object other) =>
      other is SgCardPosition && other.x == x && other.y == y;

  @override
  int get hashCode => Object.hash(x, y);

  /// `{ x, y }` -> posicao. Aceita o mapa ou o JSON em texto; `null` se faltar numero finito.
  static SgCardPosition? fromStored(Object? raw) {
    var v = raw;
    if (v is String) {
      try {
        v = jsonDecode(v);
      } catch (_) {
        return null;
      }
    }
    if (v is! Map) return null;
    final x = v['x'];
    final y = v['y'];
    if (x is! num || y is! num || !x.isFinite || !y.isFinite) return null;
    return SgCardPosition(x.toDouble(), y.toDouble());
  }

  Map<String, double> toJson() => {'x': x, 'y': y};

  @override
  String toString() => 'SgCardPosition($x, $y)';
}

/// Largura (px) a partir da qual o arraste automatico fica ligado. Igual ao React (`SG_AUTO_DRAG_MIN_WIDTH`).
const double kSgAutoDragMinWidth = 640;

/// Resolve `draggable` de componentes que arrastam por padrao (SgClock, SgCalendar): `true` = sempre arrasta;
/// `false` = nunca; `null` = automatico (arrasta em largura >= 640px, desligado abaixo).
bool sgAutoDraggable(BuildContext context, bool? draggable) =>
    draggable ?? MediaQuery.sizeOf(context).width >= kSgAutoDragMinWidth;

/// Posicoes salvas por chave (`dragPersistKey`, ou `sg-card-pos:<id>`). Memoria do processo: leitura
/// imediata ao remontar o widget. O disco (SgEnvironmentProvider ou shared_preferences, como o React com
/// localStorage) e lido logo depois da montagem e gravado ao soltar o card. Limpe com [clear] em testes.
abstract final class SgCardPositionStore {
  static final Map<String, SgCardPosition> _map = {};

  static SgCardPosition? read(String key) => _map[key];
  static void write(String key, SgCardPosition p) => _map[key] = p;
  static void clear() => _map.clear();
}

class SgCard extends StatefulWidget implements SgCardProps {
  const SgCard({
    super.key,
    this.id,
    this.actions,
    this.bgColor,
    this.bgColorFooter,
    this.bgColorTitle,
    this.bodyClassName,
    this.cardStyle = SgCardCardStyle.defaultValue,
    this.clickable = false,
    this.collapseIcon,
    this.collapseIconSize = 18,
    this.collapseToggleAlign = SgCardCollapseToggleAlign.left,
    this.collapsible = false,
    this.defaultOpen = true,
    this.defaultPosition,
    this.description,
    this.enabled = true,
    this.dragPersistKey,
    this.draggable = false,
    this.footer,
    this.footerClassName,
    this.header,
    this.headerClassName,
    this.leading,
    this.onClick,
    this.onOpenChange,
    this.onPositionChange,
    this.open,
    this.size = SgCardSize.md,
    this.title,
    this.toggleOnHeaderClick = true,
    this.trailer,
    this.trailing,
    this.child,
  });

  /// `id` do elemento HTML; tambem compoe a chave de persistencia da posicao.
  final String? id;
  @override
  final Widget? actions;
  @override
  final String? bgColor;
  @override
  final String? bgColorFooter;
  @override
  final String? bgColorTitle;

  /// Sem efeito: `className` nao existe no Flutter (ADR 50).
  @override
  final String? bodyClassName;
  @override
  final SgCardCardStyle cardStyle;
  @override
  final bool clickable;
  @override
  final Widget? collapseIcon;
  @override
  final num collapseIconSize;
  @override
  final SgCardCollapseToggleAlign collapseToggleAlign;
  @override
  final bool collapsible;
  @override
  final bool defaultOpen;
  @override
  final SgCardPosition? defaultPosition;

  /// `String` ou `Widget` (React: `ReactNode`).
  @override
  final Object? description;
  @override
  final bool enabled;
  @override
  final String? dragPersistKey;

  /// `draggable` do React: o cabecalho arrasta o cartao.
  @override
  final bool draggable;
  @override
  final Widget? footer;

  /// Sem efeito: `className` nao existe no Flutter (ADR 50).
  @override
  final String? footerClassName;
  @override
  final Widget? header;

  /// Sem efeito: `className` nao existe no Flutter (ADR 50).
  @override
  final String? headerClassName;
  @override
  final Widget? leading;
  @override
  final VoidCallback? onClick;
  @override
  final ValueChanged<bool>? onOpenChange;
  @override
  final ValueChanged<SgCardPosition>? onPositionChange;

  /// Controlado: se nao for nulo, vale no lugar do estado interno.
  @override
  final bool? open;
  @override
  final SgCardSize size;

  /// `String` ou `Widget` (React: `ReactNode`).
  @override
  final Object? title;
  @override
  final bool toggleOnHeaderClick;
  @override
  final Widget? trailer;
  @override
  final Widget? trailing;

  /// `children` no React: o corpo do cartao.
  @override
  final Widget? child;

  @override
  State<SgCard> createState() => _SgCardState();
}

class _Metrics {
  const _Metrics(
    this.radius,
    this.hx,
    this.hy,
    this.bx,
    this.by,
    this.title,
    this.desc,
  );
  final double radius, hx, hy, bx, by, title, desc;
}

// rounded-xl/2xl; px-3 py-2 / px-4 py-3 / px-6 py-4 (cabecalho e rodape); px-3 py-3 / px-4 py-4 / px-6 py-6 (corpo)
const _metrics = {
  SgCardSize.sm: _Metrics(12, 12, 8, 12, 12, 14, 12),
  SgCardSize.md: _Metrics(16, 16, 12, 16, 16, 14, 12),
  SgCardSize.lg: _Metrics(16, 24, 16, 24, 24, 16, 14),
};

class _SgCardState extends State<SgCard> {
  late bool _open = widget.defaultOpen;
  bool _focused = false;
  bool _hover = false;
  bool _pressed = false;
  bool _dragging = false;
  late SgCardPosition _pos = _initialPosition();

  // Card arrastavel flutua no Overlay: um Transform ficaria fora da area dos pais (SizedBox, Align...), que so
  // aceitam toque dentro do proprio tamanho, e o card deixaria de ser agarravel depois de arrastado.
  final LayerLink _link = LayerLink();
  final OverlayPortalController _portal = OverlayPortalController();
  final GlobalKey _inlineKey = GlobalKey();
  final GlobalKey _floatKey = GlobalKey();
  bool _floating = false;
  bool _measureScheduled = false;
  Size _slot = Size.zero;

  String? get _storageKey {
    final k = widget.dragPersistKey?.trim();
    if (k != null && k.isNotEmpty) return k;
    final id = widget.id?.trim();
    if (id != null && id.isNotEmpty) return 'sg-card-pos:$id';
    return null;
  }

  SgCardPosition _initialPosition() {
    if (widget.draggable) {
      final key = _storageKey;
      final saved = key == null ? null : SgCardPositionStore.read(key);
      if (saved != null) return saved;
    }
    return SgCardPosition(
      widget.defaultPosition?.x ?? 0,
      widget.defaultPosition?.y ?? 0,
    );
  }

  @override
  void initState() {
    super.initState();
    // O React avisa a posicao logo apos montar (efeito sobre `dragPosition`), arrastavel ou nao.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onPositionChange?.call(_pos);
    });
    if (widget.draggable && _displaced) _scheduleOffscreenCheck();
  }

  /// Posicao salva de outra tela pode deixar o card todo fora da area visivel: nesse caso volta para a posicao
  /// padrao (mesma regra do React). Mede depois que o card flutuou (alguns quadros).
  void _scheduleOffscreenCheck([int frames = 3]) {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.draggable || _movedByUser) return;
      final box = (_floating ? _floatKey : _inlineKey).currentContext
          ?.findRenderObject();
      if (box is! RenderBox || !box.hasSize || box.size.isEmpty) {
        if (frames > 1) _scheduleOffscreenCheck(frames - 1);
        return;
      }
      final screen = MediaQuery.sizeOf(context);
      final rect = box.localToGlobal(Offset.zero) & box.size;
      // Horizontal: contra a largura da tela. Vertical: so "acima do inicio do conteudo" (a rolagem pode
      // esconder legitimamente um card abaixo da dobra; abaixo nunca e "fora"). Igual ao React.
      final scrollable = Scrollable.maybeOf(context);
      final scrolled =
          scrollable != null && scrollable.axisDirection == AxisDirection.down
          ? scrollable.position.pixels
          : 0.0;
      final off =
          rect.right <= 0 ||
          rect.left >= screen.width ||
          rect.bottom + scrolled <= 0;
      if (!off) {
        if (frames > 1 && !_floating) _scheduleOffscreenCheck(frames - 1);
        return;
      }
      final def = SgCardPosition(
        widget.defaultPosition?.x ?? 0,
        widget.defaultPosition?.y ?? 0,
      );
      if (_pos == def) return;
      setState(() {
        _pos = def;
        if (_floating && !_displaced) _floating = false;
      });
      final key = _storageKey;
      if (key != null) {
        SgCardPositionStore.write(key, def);
        unawaited(_writeStored(key, def));
      }
      widget.onPositionChange?.call(def);
    });
  }

  bool get _isOpen => widget.collapsible ? (widget.open ?? _open) : true;

  void _setOpen(bool next) {
    if (!widget.collapsible) return;
    if (widget.open == null) setState(() => _open = next);
    widget.onOpenChange?.call(next);
  }

  void _toggle() => _setOpen(!_isOpen);

  void _onHeaderTap() {
    if (!widget.collapsible || !widget.toggleOnHeaderClick || !widget.enabled) {
      return;
    }
    _toggle();
  }

  bool get _isInteractive =>
      (widget.clickable || widget.onClick != null) &&
      !widget.collapsible &&
      !widget.draggable;

  void _dragStart(DragStartDetails d) {
    if (!widget.draggable || !widget.enabled) return;
    _movedByUser = true;
    setState(() => _dragging = true);
  }

  void _dragUpdate(DragUpdateDetails d) {
    if (!_dragging) return;
    setState(
      () => _pos = SgCardPosition(_pos.x + d.delta.dx, _pos.y + d.delta.dy),
    );
    widget.onPositionChange?.call(_pos);
  }

  bool get _displaced => _pos.x.round() != 0 || _pos.y.round() != 0;

  // ---------------------------------------------------------------- persistencia em disco

  SgPersistence? _persistence;
  bool _hasProvider = false;
  String? _loadedSignature;
  int _loadGen = 0;
  bool _movedByUser = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _persistence = useSgPersistence(context);
    _hasProvider = useHasSgEnvironmentProvider(context);
    _maybeLoad();
  }

  @override
  void dispose() {
    _loadGen++;
    super.dispose();
  }

  void _maybeLoad() {
    final key = widget.draggable ? _storageKey : null;
    if (key == null) {
      _loadedSignature = null;
      return;
    }
    final signature = '$key|$_hasProvider|${_persistence?.namespace}';
    if (signature == _loadedSignature) return;
    _loadedSignature = signature;
    unawaited(_loadStored(key));
  }

  Future<SgCardPosition?> _readStored(String key) async {
    try {
      if (_hasProvider) {
        final loaded = await _persistence!.load(key);
        final parsed = SgCardPosition.fromStored(loaded);
        if (parsed == null && loaded != null) await _persistence!.clear(key);
        return parsed;
      }
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(key);
      final parsed = SgCardPosition.fromStored(raw);
      if (parsed == null && raw != null) await prefs.remove(key);
      return parsed;
    } catch (_) {
      return null;
    }
  }

  Future<void> _loadStored(String key) async {
    final gen = ++_loadGen;
    final stored = await _readStored(key);
    if (!mounted || gen != _loadGen || stored == null || _movedByUser) return;
    if (stored == _pos) return;
    setState(() => _pos = stored);
    SgCardPositionStore.write(key, stored);
    widget.onPositionChange?.call(stored);
    _scheduleOffscreenCheck();
  }

  Future<void> _writeStored(String key, SgCardPosition pos) async {
    try {
      if (_hasProvider) {
        await _persistence!.save(key, pos.toJson());
        return;
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, jsonEncode(pos.toJson()));
    } catch (_) {
      // sem armazenamento: a posicao continua so em memoria
    }
  }

  void _dragEnd([DragEndDetails? _]) {
    if (!_dragging) return;
    setState(() {
      _dragging = false;
      // voltou ao lugar de origem: sai do Overlay e volta para o fluxo
      if (_floating && !_displaced) _floating = false;
    });
    final key = _storageKey;
    if (key != null) {
      SgCardPositionStore.write(key, _pos);
      unawaited(_writeStored(key, _pos));
    }
  }

  KeyEventResult _headerKey(FocusNode n, KeyEvent e) {
    if (!widget.collapsible || !widget.toggleOnHeaderClick || !widget.enabled) {
      return KeyEventResult.ignored;
    }
    if (e is KeyDownEvent &&
        (e.logicalKey == LogicalKeyboardKey.enter ||
            e.logicalKey == LogicalKeyboardKey.space)) {
      _toggle();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final theme = sgThemeOf(context);
    final p = ContainerPalette(theme);
    final i18n = useComponentsI18n(context);
    final m = _metrics[w.size]!;
    final open = _isOpen;
    final trailingNode = w.trailing ?? w.trailer;
    final borderColor = w.cardStyle == SgCardCardStyle.flat
        ? p.border.withValues(alpha: 0.6)
        : p.border;
    final divider = p.border.withValues(alpha: 0.6);
    final bg = parseCssColor(w.bgColor) ?? p.background;

    final shadows = switch (w.cardStyle) {
      SgCardCardStyle.flat || SgCardCardStyle.outlined => const <BoxShadow>[],
      SgCardCardStyle.elevated => const [
        BoxShadow(
          color: Color(0x1A000000),
          blurRadius: 6,
          spreadRadius: -1,
          offset: Offset(0, 4),
        ),
        BoxShadow(
          color: Color(0x1A000000),
          blurRadius: 4,
          spreadRadius: -2,
          offset: Offset(0, 2),
        ),
      ],
      SgCardCardStyle.defaultValue => const [
        BoxShadow(
          color: Color(0x0D000000),
          blurRadius: 2,
          offset: Offset(0, 1),
        ),
      ],
    };
    final hoverShadows = _isInteractive && _hover && w.enabled
        ? const [
            BoxShadow(
              color: Color(0x1A000000),
              blurRadius: 6,
              spreadRadius: -1,
              offset: Offset(0, 4),
            ),
            BoxShadow(
              color: Color(0x1A000000),
              blurRadius: 4,
              spreadRadius: -2,
              offset: Offset(0, 2),
            ),
          ]
        : shadows;

    Widget toggleButton() => Semantics(
      button: true,
      expanded: open,
      label: open
          ? t(i18n, 'components.actions.collapse')
          : t(i18n, 'components.actions.expand'),
      child: InkResponse(
        key: const ValueKey('sg-card-toggle'),
        onTap: !w.enabled ? null : _toggle,
        radius: 20,
        child: SizedBox(
          width: 36,
          height: 36,
          child: Center(
            child:
                w.collapseIcon ??
                AnimatedRotation(
                  turns: open ? 0.25 : 0,
                  duration: const Duration(milliseconds: 200),
                  child: Icon(
                    Icons.chevron_right,
                    size: w.collapseIconSize.toDouble(),
                    color: p.mutedForeground,
                  ),
                ),
          ),
        ),
      ),
    );

    final headerHasContent =
        w.header != null ||
        w.leading != null ||
        w.title != null ||
        w.description != null ||
        trailingNode != null ||
        w.actions != null ||
        w.collapsible;

    Widget? headerNode;
    if (headerHasContent) {
      final padding = EdgeInsets.symmetric(horizontal: m.hx, vertical: m.hy);
      final Widget inner = w.header != null
          ? w.header!
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (w.collapseToggleAlign == SgCardCollapseToggleAlign.left &&
                    w.collapsible) ...[
                  toggleButton(),
                  const SizedBox(width: 12),
                ],
                if (w.leading != null) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: w.leading,
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (w.title != null)
                        DefaultTextStyle.merge(
                          style: TextStyle(
                            fontSize: m.title,
                            fontWeight: FontWeight.w500,
                            color: p.foreground,
                          ),
                          child: sgNode(w.title)!,
                        ),
                      if (w.description != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: DefaultTextStyle.merge(
                            style: TextStyle(
                              fontSize: m.desc,
                              color: p.mutedForeground,
                            ),
                            child: sgNode(w.description)!,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                if (trailingNode != null) ...[
                  trailingNode,
                  const SizedBox(width: 8),
                ],
                if (w.actions != null) ...[
                  w.actions!,
                  const SizedBox(width: 8),
                ],
                if (w.collapseToggleAlign == SgCardCollapseToggleAlign.right &&
                    w.collapsible)
                  toggleButton(),
              ],
            );
      final canToggle = w.collapsible && w.toggleOnHeaderClick && w.enabled;
      Widget head = Container(
        key: const ValueKey('sg-card-header'),
        width: double.infinity,
        padding: padding,
        decoration: BoxDecoration(
          color: parseCssColor(w.bgColorTitle),
          border: Border(bottom: BorderSide(color: divider)),
        ),
        child: inner,
      );
      final canDrag = w.draggable && w.enabled;
      head = RawGestureDetector(
        behavior: HitTestBehavior.opaque,
        gestures: <Type, GestureRecognizerFactory>{
          TapGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                TapGestureRecognizer.new,
                (r) => r.onTap = _onHeaderTap,
              ),
          if (canDrag)
            _SgHeaderPanRecognizer:
                GestureRecognizerFactoryWithHandlers<_SgHeaderPanRecognizer>(
                  _SgHeaderPanRecognizer.new,
                  (r) => r
                    // down: o movimento conta desde o toque (o React nao tem a folga do pan do Flutter).
                    ..dragStartBehavior = DragStartBehavior.down
                    ..onStart = _dragStart
                    ..onUpdate = _dragUpdate
                    ..onEnd = _dragEnd
                    ..onCancel = _dragEnd,
                ),
        },
        child: head,
      );
      if (canToggle) {
        head = Focus(
          onKeyEvent: _headerKey,
          child: Semantics(button: true, expanded: open, child: head),
        );
      }
      headerNode = MouseRegion(
        cursor: !w.enabled
            ? MouseCursor.defer
            : w.draggable
            ? (_dragging
                  ? SystemMouseCursors.grabbing
                  : SystemMouseCursors.grab)
            : (w.collapsible && w.toggleOnHeaderClick
                  ? SystemMouseCursors.click
                  : MouseCursor.defer),
        child: head,
      );
    }

    final body = Padding(
      padding: EdgeInsets.symmetric(horizontal: m.bx, vertical: m.by),
      child: SizedBox(width: double.infinity, child: w.child),
    );
    final footerNode = w.footer == null
        ? null
        : Container(
            key: const ValueKey('sg-card-footer'),
            width: double.infinity,
            padding: EdgeInsets.symmetric(horizontal: m.hx, vertical: m.hy),
            decoration: BoxDecoration(
              color: parseCssColor(w.bgColorFooter),
              border: Border(top: BorderSide(color: divider)),
            ),
            child: w.footer,
          );

    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ?headerNode,
        if (w.collapsible)
          ClipRect(
            child: AnimatedAlign(
              key: const ValueKey('sg-card-collapse'),
              alignment: Alignment.topCenter,
              heightFactor: open ? 1.0 : 0.0,
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOut,
              child: AnimatedOpacity(
                opacity: open ? 1 : 0,
                duration: const Duration(milliseconds: 200),
                child: ExcludeFocus(
                  excluding: !open,
                  child: IgnorePointer(
                    ignoring: !open,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [body, ?footerNode],
                    ),
                  ),
                ),
              ),
            ),
          )
        else ...[
          body,
          ?footerNode,
        ],
      ],
    );

    Widget card = AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      clipBehavior: Clip.antiAlias,
      transform: _isInteractive && _pressed && w.enabled
          ? Matrix4.translationValues(0, 0.5, 0)
          : Matrix4.identity(),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(m.radius),
        border: Border.all(color: borderColor),
        boxShadow: [
          ...hoverShadows,
          if (_isInteractive && _focused && w.enabled)
            BoxShadow(
              color: p.primary.withValues(alpha: 0.35),
              spreadRadius: 4,
            ),
        ],
      ),
      child: content,
    );

    if (_isInteractive) {
      card = Semantics(
        button: true,
        enabled: w.enabled,
        child: MouseRegion(
          cursor: !w.enabled ? MouseCursor.defer : SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: Focus(
            canRequestFocus: w.enabled,
            onFocusChange: (f) => setState(() => _focused = f),
            onKeyEvent: (_, e) {
              if (w.enabled &&
                  e is KeyDownEvent &&
                  (e.logicalKey == LogicalKeyboardKey.enter ||
                      e.logicalKey == LogicalKeyboardKey.space)) {
                w.onClick?.call();
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: !w.enabled
                  ? null
                  : (_) => setState(() => _pressed = true),
              onTapCancel: () => setState(() => _pressed = false),
              onTapUp: (_) => setState(() => _pressed = false),
              onTap: !w.enabled ? null : w.onClick,
              child: card,
            ),
          ),
        ),
      );
    } else if (w.onClick != null) {
      card = GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: !w.enabled ? null : w.onClick,
        child: card,
      );
    }

    if (!w.enabled) {
      card = Opacity(opacity: 0.6, child: IgnorePointer(child: card));
    }
    if (w.draggable && Overlay.maybeOf(context) != null) {
      return _buildFloating(card);
    }
    _floating = false;
    if (w.draggable &&
        (_dragging || _pos.x.round() != 0 || _pos.y.round() != 0)) {
      card = Transform.translate(
        offset: Offset(_pos.x.roundToDouble(), _pos.y.roundToDouble()),
        child: card,
      );
    }
    return SizedBox(width: double.infinity, child: card);
  }

  void _measureInline() {
    if (_measureScheduled) return;
    _measureScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _measureScheduled = false;
      if (!mounted || _floating) return;
      final box = _inlineKey.currentContext?.findRenderObject();
      if (box is! RenderBox || !box.hasSize) return;
      setState(() {
        _slot = box.size;
        _floating = true;
      });
      _portal.show();
    });
  }

  void _measureFloating() {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_floating) return;
      final box = _floatKey.currentContext?.findRenderObject();
      if (box is! RenderBox || !box.hasSize) return;
      if (box.size.height != _slot.height) {
        setState(() => _slot = Size(_slot.width, box.size.height));
      }
    });
  }

  Widget _buildFloating(Widget card) {
    if (!_floating) {
      // So flutua depois de arrastado (sem soltar o gesto em curso): parado no lugar, fica em linha.
      if (!_dragging && _displaced) _measureInline();
      // 1o frame (ainda sem medida): igual ao modo antigo, so com o Transform.
      return SizedBox(
        width: double.infinity,
        child: Transform.translate(
          offset: Offset(_pos.x.roundToDouble(), _pos.y.roundToDouble()),
          child: KeyedSubtree(key: _inlineKey, child: card),
        ),
      );
    }
    return OverlayPortal(
      controller: _portal,
      overlayChildBuilder: (_) => CompositedTransformFollower(
        link: _link,
        showWhenUnlinked: false,
        offset: Offset(_pos.x.roundToDouble(), _pos.y.roundToDouble()),
        child: Align(
          alignment: Alignment.topLeft,
          child: NotificationListener<SizeChangedLayoutNotification>(
            onNotification: (_) {
              _measureFloating();
              return false;
            },
            child: SizeChangedLayoutNotifier(
              child: SizedBox(key: _floatKey, width: _slot.width, child: card),
            ),
          ),
        ),
      ),
      child: CompositedTransformTarget(
        link: _link,
        child: _SlotBox(
          slot: _slot,
          onWidth: (w) {
            if (w != _slot.width) setState(() => _slot = Size(w, _slot.height));
          },
        ),
      ),
    );
  }
}

/// Reserva no fluxo o lugar do card que flutua no Overlay (largura e altura medidas do card).
class _SlotBox extends LeafRenderObjectWidget {
  const _SlotBox({required this.slot, required this.onWidth});

  final Size slot;
  final ValueChanged<double> onWidth;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSlotBox(slot, onWidth);

  @override
  void updateRenderObject(BuildContext context, _RenderSlotBox renderObject) {
    renderObject
      ..slot = slot
      ..onWidth = onWidth;
  }
}

class _RenderSlotBox extends RenderBox {
  _RenderSlotBox(this._slot, this.onWidth);

  Size _slot;
  ValueChanged<double> onWidth;

  set slot(Size value) {
    if (value == _slot) return;
    _slot = value;
    markNeedsLayout();
  }

  @override
  double computeMinIntrinsicWidth(double height) => _slot.width;

  @override
  double computeMaxIntrinsicWidth(double height) => _slot.width;

  @override
  double computeMinIntrinsicHeight(double width) => _slot.height;

  @override
  double computeMaxIntrinsicHeight(double width) => _slot.height;

  Size _sizeFor(BoxConstraints c) => c.constrain(
    Size(c.hasBoundedWidth ? c.maxWidth : _slot.width, _slot.height),
  );

  @override
  Size computeDryLayout(BoxConstraints constraints) => _sizeFor(constraints);

  @override
  void performLayout() {
    size = _sizeFor(constraints);
    final width = size.width;
    if (width != _slot.width) {
      SchedulerBinding.instance.addPostFrameCallback((_) => onWidth(width));
    }
  }
}

/// Pan do cabecalho: aceita com folga bem menor que a da rolagem da pagina (~8-18 px), para ganhar dela
/// tambem quando o primeiro movimento e para cima ou para baixo, e sem atrapalhar o toque (< 4 px).
class _SgHeaderPanRecognizer extends PanGestureRecognizer {
  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) => globalDistanceMoved.abs() > 4;
}
