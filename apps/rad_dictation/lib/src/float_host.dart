import 'dart:async';
import 'dart:ffi' hide Size;
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/widgets.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:window_manager/window_manager.dart';

/// How the floating window is arranged.
enum FloatLayout {
  pill('Small pill'),
  bar('Bar'),
  side('Side panel'),
  strip('Bottom strip');

  const FloatLayout(this.label);
  final String label;
}

/// What the floating mode needs from the operating system: a small window
/// that stays on top, and a way to type into whichever program the user is
/// working in.
abstract interface class FloatHost {
  /// Shrinks the app's window to the floating [layout]. [expanded] adds room
  /// for the list of words to check, [listHeight] tall.
  Future<void> enter(
    FloatLayout layout, {
    required bool expanded,
    double listHeight = 160,
  });

  /// Restores the normal window.
  Future<void> leave();

  /// Types [text] into the other program. Returns false if that was not
  /// possible; the caller then keeps the text for the user to copy.
  Future<bool> type(String text);

  /// The title of the program text will be typed into, if known.
  String? get targetTitle;

  /// Wraps [child] so that dragging it moves the floating window.
  Widget dragArea({required Widget child});
}

/// The smallest the main window may be made; every screen is tested down to it.
const mainMinimumSize = Size(1000, 620);

/// Where the user wants the floating window. Remembered between runs.
class FloatPlacement {
  const FloatPlacement({
    this.positions = const {},
    this.sideOnLeft = false,
    this.stripOnTop = false,
  });

  /// Top-left corner the user dragged the pill or the bar to, per layout.
  final Map<FloatLayout, Offset> positions;

  /// Which screen edge the side panel and the strip are fixed to.
  final bool sideOnLeft, stripOnTop;

  FloatPlacement moved(FloatLayout layout, Offset to) => FloatPlacement(
    positions: {...positions, layout: to},
    sideOnLeft: sideOnLeft,
    stripOnTop: stripOnTop,
  );
  FloatPlacement withEdges({bool? sideOnLeft, bool? stripOnTop}) =>
      FloatPlacement(
        positions: positions,
        sideOnLeft: sideOnLeft ?? this.sideOnLeft,
        stripOnTop: stripOnTop ?? this.stripOnTop,
      );

  Map<String, Object?> toJson() => {
    'sideOnLeft': sideOnLeft,
    'stripOnTop': stripOnTop,
    'positions': {
      for (final e in positions.entries) e.key.name: [e.value.dx, e.value.dy],
    },
  };

  static FloatPlacement fromJson(Object? json) {
    if (json is! Map) return const FloatPlacement();
    final positions = <FloatLayout, Offset>{};
    final raw = json['positions'];
    if (raw is Map) {
      for (final layout in FloatLayout.values) {
        final p = raw[layout.name];
        if (p is List && p.length == 2 && p[0] is num && p[1] is num) {
          positions[layout] = Offset(
            (p[0] as num).toDouble(),
            (p[1] as num).toDouble(),
          );
        }
      }
    }
    return FloatPlacement(
      positions: positions,
      sideOnLeft: json['sideOnLeft'] == true,
      stripOnTop: json['stripOnTop'] == true,
    );
  }
}

/// Window position and size for each layout, on a screen whose usable area
/// is [screen] (in logical pixels, so Windows display scaling is already
/// taken into account). [listHeight] is the room the list of words to check
/// needs; the window never takes more than half the screen's height for it,
/// and never grows wider than the screen. A position the user dragged the
/// window to is kept, moved back onto the screen if it no longer fits.
Rect floatBounds(
  FloatLayout layout, {
  required bool expanded,
  required Rect screen,
  double listHeight = 160,
  FloatPlacement placement = const FloatPlacement(),
}) {
  const margin = 24.0, barHeight = 76.0;
  final list = expanded ? listHeight.clamp(70.0, screen.height / 2) + 16 : 0.0;
  double width(double wanted) =>
      wanted > screen.width - 2 * margin ? screen.width - 2 * margin : wanted;
  // The user's spot, kept on the screen.
  Rect placed(Rect normal) {
    final at = placement.positions[layout];
    if (at == null) return normal;
    final x = at.dx.clamp(screen.left, screen.right - normal.width),
        y = at.dy.clamp(screen.top, screen.bottom - normal.height);
    return Rect.fromLTWH(
      x.toDouble(),
      y.toDouble(),
      normal.width,
      normal.height,
    );
  }

  switch (layout) {
    case FloatLayout.pill:
      final w = width(expanded ? 620 : 380), h = barHeight + list;
      return placed(
        Rect.fromLTWH(screen.right - w - margin, screen.top + margin, w, h),
      );
    case FloatLayout.bar:
      final w = width(620), h = barHeight + list;
      return placed(
        Rect.fromLTWH(
          screen.left + (screen.width - w) / 2,
          screen.bottom - h - margin,
          w,
          h,
        ),
      );
    case FloatLayout.side:
      final w = screen.width < 1100 ? 260.0 : 300.0;
      return Rect.fromLTWH(
        placement.sideOnLeft ? screen.left : screen.right - w,
        screen.top,
        w,
        screen.height,
      );
    case FloatLayout.strip:
      final h = 72 + list;
      return Rect.fromLTWH(
        screen.left,
        placement.stripOnTop ? screen.top : screen.bottom - h,
        screen.width,
        h,
      );
  }
}

/// Used where floating mode is not supported. The window is left alone and
/// nothing can be typed into other programs.
class NoFloatHost implements FloatHost {
  @override
  Future<void> enter(
    FloatLayout layout, {
    required bool expanded,
    double listHeight = 160,
  }) async {}
  @override
  Future<void> leave() async {}
  @override
  Future<bool> type(String text) async => false;
  @override
  String? get targetTitle => null;
  @override
  Widget dragArea({required Widget child}) => child;
}

/// The floating mode host for this computer.
/// [placement] reads where the user wants the window; [onMoved] is told when
/// they drag it somewhere else.
FloatHost platformFloatHost({
  required FloatPlacement Function() placement,
  required void Function(FloatLayout, Offset) onMoved,
}) => Platform.isWindows
    ? WindowsFloatHost(placement: placement, onMoved: onMoved)
    : NoFloatHost();

// One keyboard INPUT record as Windows lays it out on 64-bit machines (40 bytes).
final class _Input extends Struct {
  @Uint32()
  external int type;
  @Uint32()
  external int pad0;
  @Uint16()
  external int wVk;
  @Uint16()
  external int wScan;
  @Uint32()
  external int dwFlags;
  @Uint32()
  external int time;
  @Uint32()
  external int pad1;
  @IntPtr()
  external int dwExtraInfo;
  @Uint64()
  external int tail;
}

const _inputKeyboard = 1;
const _keyUp = 0x0002;
const _keyUnicode = 0x0004;
const _vkReturn = 0x0D;
const _gwlExStyle = -20;
const _wsExNoActivate = 0x08000000;

/// Floating mode on Windows. The window is kept on top and marked so that
/// clicking it does not take the keyboard away from the other program. Text
/// is sent as keystrokes, so it works in any program that accepts typing and
/// leaves the clipboard alone.
class WindowsFloatHost with WindowListener implements FloatHost {
  WindowsFloatHost({required this.placement, required this.onMoved}) {
    final user32 = DynamicLibrary.open('user32.dll');
    final kernel32 = DynamicLibrary.open('kernel32.dll');
    _getForeground = user32.lookupFunction<IntPtr Function(), int Function()>(
      'GetForegroundWindow',
    );
    _setForeground = user32
        .lookupFunction<Int32 Function(IntPtr), int Function(int)>(
          'SetForegroundWindow',
        );
    _sendInput = user32
        .lookupFunction<
          Uint32 Function(Uint32, Pointer<_Input>, Int32),
          int Function(int, Pointer<_Input>, int)
        >('SendInput');
    _getText = user32
        .lookupFunction<
          Int32 Function(IntPtr, Pointer<Utf16>, Int32),
          int Function(int, Pointer<Utf16>, int)
        >('GetWindowTextW');
    _getLong = user32
        .lookupFunction<IntPtr Function(IntPtr, Int32), int Function(int, int)>(
          'GetWindowLongPtrW',
        );
    _setLong = user32
        .lookupFunction<
          IntPtr Function(IntPtr, Int32, IntPtr),
          int Function(int, int, int)
        >('SetWindowLongPtrW');
    _getProcess = user32
        .lookupFunction<
          Uint32 Function(IntPtr, Pointer<Uint32>),
          int Function(int, Pointer<Uint32>)
        >('GetWindowThreadProcessId');
    _isWindow = user32
        .lookupFunction<Int32 Function(IntPtr), int Function(int)>('IsWindow');
    _ownProcess = kernel32.lookupFunction<Uint32 Function(), int Function()>(
      'GetCurrentProcessId',
    )();
  }

  final FloatPlacement Function() placement;
  final void Function(FloatLayout, Offset) onMoved;
  FloatLayout? _layout;
  var _placing = false;

  @override
  Widget dragArea({required Widget child}) => DragToMoveArea(child: child);

  // The user let go after dragging the window: remember the spot.
  @override
  void onWindowMoved() {
    final layout = _layout;
    if (layout == null ||
        _placing ||
        (layout != FloatLayout.pill && layout != FloatLayout.bar)) {
      return;
    }
    unawaited(
      windowManager.getBounds().then((b) => onMoved(layout, b.topLeft)),
    );
  }

  late final int Function() _getForeground;
  late final int Function(int) _setForeground;
  late final int Function(int, Pointer<_Input>, int) _sendInput;
  late final int Function(int, Pointer<Utf16>, int) _getText;
  late final int Function(int, int) _getLong;
  late final int Function(int, int, int) _setLong;
  late final int Function(int, Pointer<Uint32>) _getProcess;
  late final int Function(int) _isWindow;
  late final int _ownProcess;

  Rect? _normalBounds;
  Rect? _screen;

  /// The usable area (without the taskbar) of the monitor holding [point].
  static Future<Rect> _screenOf(Offset point) async {
    final displays = await screenRetriever.getAllDisplays();
    Rect area(Display d) =>
        (d.visiblePosition ?? Offset.zero) & (d.visibleSize ?? d.size);
    for (final d in displays) {
      if (area(d).contains(point)) return area(d);
    }
    return area(await screenRetriever.getPrimaryDisplay());
  }

  int _ownWindow = 0;
  int _target = 0;
  String? _targetTitle;
  Timer? _watch;

  @override
  String? get targetTitle => _targetTitle;

  bool _isOurs(int window) {
    final pid = calloc<Uint32>();
    try {
      _getProcess(window, pid);
      return pid.value == _ownProcess;
    } finally {
      calloc.free(pid);
    }
  }

  // Remember the last window in front that is not ours: that is where text goes.
  void _noteForeground() {
    final front = _getForeground();
    if (front == 0 || _isOurs(front)) return;
    if (front != _target) {
      _target = front;
      final buffer = calloc<Uint16>(256).cast<Utf16>();
      try {
        final n = _getText(front, buffer, 256);
        _targetTitle = n > 0 ? buffer.toDartString(length: n) : null;
      } finally {
        calloc.free(buffer);
      }
    }
  }

  void _setNoActivate(bool on) {
    if (_ownWindow == 0 || !_isOurs(_ownWindow)) return;
    final style = _getLong(_ownWindow, _gwlExStyle);
    _setLong(
      _ownWindow,
      _gwlExStyle,
      on ? style | _wsExNoActivate : style & ~_wsExNoActivate,
    );
  }

  @override
  Future<void> enter(
    FloatLayout layout, {
    required bool expanded,
    double listHeight = 160,
  }) async {
    _normalBounds ??= await windowManager.getBounds();
    if (_ownWindow == 0) {
      // The app is in front while the user presses the button that starts floating mode.
      final front = _getForeground();
      if (front != 0 && _isOurs(front)) _ownWindow = front;
    }
    // The monitor the app is on, not always the main one.
    final screen = _screen ??= await _screenOf(_normalBounds!.center);
    final origin = screen.topLeft, size = screen.size;
    await windowManager.setTitleBarStyle(
      TitleBarStyle.hidden,
      windowButtonVisibility: false,
    );
    await windowManager.setMinimumSize(const Size(200, 60));
    await windowManager.setResizable(false);
    if (_layout == null) windowManager.addListener(this);
    _layout = layout;
    _placing = true;
    await windowManager.setBounds(
      floatBounds(
        layout,
        expanded: expanded,
        screen: origin & size,
        listHeight: listHeight,
        placement: placement(),
      ),
    );
    await windowManager.setAlwaysOnTop(true);
    // Moves caused by this call are not the user's.
    unawaited(
      Future<void>.delayed(
        const Duration(milliseconds: 400),
        () => _placing = false,
      ),
    );
    _setNoActivate(true);
    _watch ??= Timer.periodic(
      const Duration(milliseconds: 300),
      (_) => _noteForeground(),
    );
  }

  @override
  Future<void> leave() async {
    _watch?.cancel();
    _watch = null;
    if (_layout != null) windowManager.removeListener(this);
    _layout = null;
    _setNoActivate(false);
    await windowManager.setAlwaysOnTop(false);
    await windowManager.setTitleBarStyle(TitleBarStyle.normal);
    await windowManager.setResizable(true);
    await windowManager.setMinimumSize(mainMinimumSize);
    final bounds = _normalBounds;
    _normalBounds = null;
    _screen = null;
    if (bounds != null) await windowManager.setBounds(bounds);
    await windowManager.focus();
  }

  @override
  Future<bool> type(String text) async {
    _noteForeground();
    if (_target == 0 || _isWindow(_target) == 0) return false;
    if (_getForeground() != _target) {
      _setForeground(_target);
      await Future<void>.delayed(const Duration(milliseconds: 120));
      if (_getForeground() != _target) return false;
    }
    final units = text.replaceAll('\r\n', '\n').codeUnits;
    const batch = 64; // characters per call
    for (var i = 0; i < units.length; i += batch) {
      final part = units.sublist(
        i,
        i + batch < units.length ? i + batch : units.length,
      );
      final inputs = calloc<_Input>(part.length * 2);
      try {
        for (var k = 0; k < part.length; k++) {
          final newline = part[k] == 0x0A;
          for (final up in [false, true]) {
            final input = inputs[k * 2 + (up ? 1 : 0)];
            input.type = _inputKeyboard;
            input.wVk = newline ? _vkReturn : 0;
            input.wScan = newline ? 0 : part[k];
            input.dwFlags = (newline ? 0 : _keyUnicode) | (up ? _keyUp : 0);
          }
        }
        final sent = _sendInput(part.length * 2, inputs, sizeOf<_Input>());
        if (sent != part.length * 2) return false;
      } finally {
        calloc.free(inputs);
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    return true;
  }
}
