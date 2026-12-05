// The standard screen of the WinOp test targets (protocol 1: PROTOCOL.md) in Flutter.
// Command line: --state <path> --x <px> --y <px>. The window is found by its runner class name and placed with Win32 through FFI;
// the runner (patched by build.ps1) shows it without activating it. Semantics identifiers carry the standard names.
import 'dart:async';
import 'dart:convert';
import 'dart:ffi' hide Size;
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

final DynamicLibrary _user32 = DynamicLibrary.open('user32.dll');
final _findWindowEx = _user32.lookupFunction<IntPtr Function(IntPtr, IntPtr, Pointer<Utf16>, Pointer<Utf16>),
    int Function(int, int, Pointer<Utf16>, Pointer<Utf16>)>('FindWindowExW');
final _getWindowThreadProcessId =
    _user32.lookupFunction<Uint32 Function(IntPtr, Pointer<Uint32>), int Function(int, Pointer<Uint32>)>('GetWindowThreadProcessId');
final _setWindowPos = _user32.lookupFunction<Int32 Function(IntPtr, IntPtr, Int32, Int32, Int32, Int32, Uint32),
    int Function(int, int, int, int, int, int, int)>('SetWindowPos');
final _setWindowText =
    _user32.lookupFunction<Int32 Function(IntPtr, Pointer<Utf16>), int Function(int, Pointer<Utf16>)>('SetWindowTextW');
final _getDpiForWindow = _user32.lookupFunction<Uint32 Function(IntPtr), int Function(int)>('GetDpiForWindow');
final _getWindowLongPtr = _user32.lookupFunction<IntPtr Function(IntPtr, Int32), int Function(int, int)>('GetWindowLongPtrW');
final _adjustWindowRectExForDpi = _user32.lookupFunction<Int32 Function(Pointer<_Rect>, Uint32, Int32, Uint32, Uint32),
    int Function(Pointer<_Rect>, int, int, int, int)>('AdjustWindowRectExForDpi');
final _clientToScreen =
    _user32.lookupFunction<Int32 Function(IntPtr, Pointer<_Point>), int Function(int, Pointer<_Point>)>('ClientToScreen');
final _postMessage = _user32.lookupFunction<IntPtr Function(IntPtr, Uint32, IntPtr, IntPtr), int Function(int, int, int, int)>(
    'PostMessageW');
final _isWindowVisible = _user32.lookupFunction<Int32 Function(IntPtr), int Function(int)>('IsWindowVisible');
final _getForegroundWindow = _user32.lookupFunction<IntPtr Function(), int Function()>('GetForegroundWindow');
final _getWindowRect =
    _user32.lookupFunction<Int32 Function(IntPtr, Pointer<_Rect>), int Function(int, Pointer<_Rect>)>('GetWindowRect');
final _getClientRect =
    _user32.lookupFunction<Int32 Function(IntPtr, Pointer<_Rect>), int Function(int, Pointer<_Rect>)>('GetClientRect');

final class _Rect extends Struct {
  @Int32()
  external int left;
  @Int32()
  external int top;
  @Int32()
  external int right;
  @Int32()
  external int bottom;
}

final class _Point extends Struct {
  @Int32()
  external int x;
  @Int32()
  external int y;
}

const double _itemHeight = 17; // fixed row height, so listTop = offset / _itemHeight
const double _thumbRadius = 10, _overlayRadius = 12; // fixed slider geometry, so the thumb rect can be computed

// Every argument is a "--name value" pair. On a usage error: the usage line to stderr and exit code 2 at once. The
// runner created its window hidden (it shows it after the first frame) and keeps running after an exception in main,
// so ending the process here leaves no hidden window and no lingering process
Map<String, String> _parse(List<String> args) {
  final d = <String, String>{};
  for (var i = 0; i + 1 < args.length; i += 2) {
    d[args[i].replaceFirst(RegExp('^-+'), '')] = args[i + 1];
  }
  if (args.length.isOdd || !d.containsKey('state') || int.tryParse(d['x'] ?? '') == null ||
      int.tryParse(d['y'] ?? '') == null) {
    _fail(2, 'usage: --state <path> --x <px> --y <px> [--name value ...]');
  }
  return d;
}

Never _fail(int code, String message) {
  try {
    stderr.writeln(message);
  } catch (_) {} // no console
  exit(code);
}

// The top-level window of this process, created by the runner before Dart starts
int _ownWindow() {
  final cls = 'FLUTTER_RUNNER_WIN32_WINDOW'.toNativeUtf16();
  final owner = calloc<Uint32>();
  try {
    for (var h = _findWindowEx(0, 0, cls, nullptr); h != 0; h = _findWindowEx(0, h, cls, nullptr)) {
      _getWindowThreadProcessId(h, owner);
      if (owner.value == pid) return h;
    }
    return 0;
  } finally {
    malloc.free(cls);
    calloc.free(owner);
  }
}

// Whether the window is visible with its top-left corner at --x --y and its client area 420x560 at 96 DPI (where _place
// puts it); size gets the client size in physical px
bool _isPlaced(int hwnd, int x, int y, void Function(int w, int h) size) {
  if (_isWindowVisible(hwnd) == 0) return false;
  final dpi = _getDpiForWindow(hwnd);
  final w = calloc<_Rect>(), c = calloc<_Rect>();
  try {
    if (_getWindowRect(hwnd, w) == 0 || _getClientRect(hwnd, c) == 0) return false;
    size(c.ref.right, c.ref.bottom);
    return w.ref.left == x && w.ref.top == y && c.ref.right == (420 * dpi / 96).round() &&
        c.ref.bottom == (560 * dpi / 96).round();
  } finally {
    calloc.free(w);
    calloc.free(c);
  }
}

// --x --y are physical px for the window; the client area is 420x560 at 96 DPI. Never activates
void _place(int hwnd, int x, int y) {
  const noSize = 0x1, noMove = 0x2, noZOrder = 0x4, noActivate = 0x10;
  _setWindowPos(hwnd, 0, x, y, 0, 0, noSize | noZOrder | noActivate);
  final dpi = _getDpiForWindow(hwnd);
  final r = calloc<_Rect>();
  try {
    r.ref.right = (420 * dpi / 96).round();
    r.ref.bottom = (560 * dpi / 96).round();
    _adjustWindowRectExForDpi(r, _getWindowLongPtr(hwnd, -16) & 0xFFFFFFFF, 0, _getWindowLongPtr(hwnd, -20) & 0xFFFFFFFF, dpi);
    _setWindowPos(hwnd, 0, 0, 0, r.ref.right - r.ref.left, r.ref.bottom - r.ref.top, noMove | noZOrder | noActivate);
  } finally {
    calloc.free(r);
  }
  final title = 'WinOp Test Target - Flutter'.toNativeUtf16();
  _setWindowText(hwnd, title);
  malloc.free(title);
}

void main(List<String> args) {
  final a = _parse(args);
  WidgetsFlutterBinding.ensureInitialized();
  var hwnd = 0;
  for (var i = 0; i < 100 && hwnd == 0; i++) {
    hwnd = _ownWindow();
    if (hwnd == 0) sleep(const Duration(milliseconds: 20));
  }
  if (hwnd == 0) _fail(1, 'the runner window was not found');
  final x = int.parse(a['x']!), y = int.parse(a['y']!);
  _place(hwnd, x, y);
  // A plain light Windows-like look: Material 2 in blue, grey window background, Segoe UI 12 px (9 pt at 96 DPI)
  const text = TextStyle(fontFamily: 'Segoe UI', fontSize: 12, height: 1.33, color: Colors.black);
  runApp(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: false,
      primarySwatch: Colors.blue,
      scaffoldBackgroundColor: const Color(0xFFF0F0F0),
      fontFamily: 'Segoe UI',
      textTheme: const TextTheme(bodyLarge: text, bodyMedium: text, titleMedium: text, labelLarge: text),
      visualDensity: VisualDensity.compact,
    ),
    home: Scaffold(body: StandardScreen(statePath: a['state']!, hwnd: hwnd, x: x, y: y)),
  ));
}

class StandardScreen extends StatefulWidget {
  const StandardScreen({super.key, required this.statePath, required this.hwnd, required this.x, required this.y});
  final String statePath;
  final int hwnd, x, y;

  @override
  State<StandardScreen> createState() => _StandardScreenState();
}

class _StandardScreenState extends State<StandardScreen> {
  final single = TextEditingController();
  final multi = TextEditingController();
  final listScroll = ScrollController();
  final focus = {for (final n in ['singleLine', 'multiLine', 'incrementButton', 'itemList', 'slider']) n: FocusNode()};
  final keys = {
    for (final n in ['singleLine', 'multiLine', 'incrementButton', 'counterLabel', 'itemList', 'slider']) n: GlobalKey()
  };
  int count = 0;
  double value = 0;
  Timer? timer;
  String last = '';
  int seq = 0;
  bool ready = false;
  int settleTicks = 0, stableTicks = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _enableSemantics();
      _write();
      timer = Timer.periodic(const Duration(milliseconds: 100), (_) => _write());
    });
  }

  // The engine turns semantics on (and builds its UIA/MSAA tree) at the first WM_GETOBJECT for the view, so a client's
  // first query would find no parts. Posting one now turns it on up front. Not SemanticsBinding.ensureSemantics: the
  // framework would then send its tree before the engine has a bridge for it, and never send it again.
  void _enableSemantics() {
    final cls = 'FLUTTERVIEW'.toNativeUtf16();
    final view = _findWindowEx(widget.hwnd, 0, cls, nullptr);
    malloc.free(cls);
    if (view == 0) {
      Timer(const Duration(milliseconds: 50), _enableSemantics); // not yet the runner window's child
      return;
    }
    const wmGetObject = 0x3D, objIdClient = -4;
    _postMessage(view, wmGetObject, 0, objIdClient);
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  // Each tick until ready, once the runner has shown the window: ready when the window is at --x --y with its client area
  // 420x560 at 96 DPI and the view has been laid out at that size, two ticks in a row; or after 5 s whatever happened
  // (the tests then see where it is). A tick that finds the window elsewhere places it again
  bool _settle() {
    if (ready) return true;
    if (_isWindowVisible(widget.hwnd) == 0) return false;
    var cw = 0, ch = 0;
    if (_isPlaced(widget.hwnd, widget.x, widget.y, (w, h) {
      cw = w;
      ch = h;
    })) {
      final view = View.of(context).physicalSize;
      final laidOut = (view.width - cw).abs() <= 1 && (view.height - ch).abs() <= 1;
      stableTicks = laidOut ? stableTicks + 1 : 0;
    } else {
      stableTicks = 0;
      _place(widget.hwnd, widget.x, widget.y);
    }
    ready = stableTicks >= 2 || ++settleTicks >= 50;
    return ready;
  }

  // Writes when something changed: <path>.tmp, then rename over <path>, UTF-8 without BOM. Nothing until ready (_settle)
  void _write() {
    if (!mounted || !_settle()) return;
    final dpr = View.of(context).devicePixelRatio;
    final origin = calloc<_Point>();
    _clientToScreen(widget.hwnd, origin); // the Flutter view fills the client area
    final ox = origin.ref.x, oy = origin.ref.y;
    calloc.free(origin);
    // Rounded edge by edge (Dart's round() is half away from zero)
    List<int> rect(Rect r) {
      final left = ox + (r.left * dpr).round(), top = oy + (r.top * dpr).round();
      return [left, top, ox + (r.right * dpr).round() - left, oy + (r.bottom * dpr).round() - top];
    }
    Rect? box(String name) {
      final b = keys[name]!.currentContext?.findRenderObject() as RenderBox?;
      return b == null || !b.hasSize ? null : b.localToGlobal(Offset.zero) & b.size;
    }

    final rects = <String, List<int>>{};
    for (final n in keys.keys) {
      final r = box(n);
      if (r != null) rects[n] = rect(r);
    }
    // Material 2 geometry: the track starts max(overlay, thumb) radius in from each end of the slider
    final s = box('slider');
    if (s != null) {
      final pad = _overlayRadius > _thumbRadius ? _overlayRadius : _thumbRadius;
      final cx = s.left + pad + (s.width - 2 * pad) * value / 100;
      rects['sliderThumb'] =
          rect(Rect.fromCenter(center: Offset(cx, s.center.dy), width: 2 * _thumbRadius, height: 2 * _thumbRadius));
    }
    // "" unless the window is the active one: Flutter keeps its primary focus while the window is inactive
    final active = _getForegroundWindow() == widget.hwnd;
    final focused = active ? focus.entries.where((e) => e.value.hasFocus).map((e) => e.key).firstOrNull ?? '' : '';
    final body = jsonEncode({
      'ready': true,
      'state': {
        'singleLine': single.text,
        'multiLine': multi.text.replaceAll('\r\n', '\n').replaceAll('\r', '\n'),
        'counter': count,
        'listTop': listScroll.hasClients ? (listScroll.offset / _itemHeight + 0.01).floor() : 0,
        'slider': value.round(),
        'focused': focused,
      },
      'rects': rects,
    });
    if (body == last) return;
    final text = '{"protocol":1,"target":"flutter","pid":$pid,"hwnd":${widget.hwnd},"seq":${seq + 1},${body.substring(1)}';
    try {
      final tmp = File('${widget.statePath}.tmp');
      tmp.writeAsStringSync(text, flush: true);
      tmp.renameSync(widget.statePath); // MoveFileEx with MOVEFILE_REPLACE_EXISTING on Windows
    } on FileSystemException {
      return; // a reader holds it; retried on the next tick
    }
    last = body;
    seq++;
  }

  // The list's keys: arrows scroll by a row, Page Up / Page Down by a page, Home / End to either end
  KeyEventResult _listKey(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent || !listScroll.hasClients) return KeyEventResult.ignored;
    final p = listScroll.position;
    final page = (p.viewportDimension / _itemHeight).floor() * _itemHeight;
    final to = switch (e.logicalKey) {
      LogicalKeyboardKey.arrowUp => p.pixels - _itemHeight,
      LogicalKeyboardKey.arrowDown => p.pixels + _itemHeight,
      LogicalKeyboardKey.pageUp => p.pixels - page,
      LogicalKeyboardKey.pageDown => p.pixels + page,
      LogicalKeyboardKey.home => p.minScrollExtent,
      LogicalKeyboardKey.end => p.maxScrollExtent,
      _ => null,
    };
    if (to == null) return KeyEventResult.ignored;
    listScroll.jumpTo(to.clamp(p.minScrollExtent, p.maxScrollExtent));
    return KeyEventResult.handled;
  }

  // A part at its layout rectangle (PROTOCOL.md, 96-DPI px = Flutter logical px)
  Widget _at(double x, double y, double w, double? h, Widget child) =>
      Positioned(left: x, top: y, width: w, height: h, child: child);

  Widget _label(double y, String text) =>
      _at(10, y, 200, 20, Align(alignment: Alignment.centerLeft, child: Text(text)));

  // identifier is the standard name (the UIA AutomationId in IAccessibleEx mode); label is the UIA Name where the protocol
  // gives one. container keeps the part its own semantics node with the part's bounds
  Widget _part(String id, double x, double y, double w, double? h, Widget child, {String? label}) => _at(x, y, w, h,
      Semantics(container: true, identifier: id, label: label, child: KeyedSubtree(key: keys[id], child: child)));

  @override
  Widget build(BuildContext context) {
    final field = InputDecoration(
      isDense: true,
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      enabledBorder: const OutlineInputBorder(borderRadius: BorderRadius.zero, borderSide: BorderSide(color: Color(0xFF7A7A7A))),
      focusedBorder: const OutlineInputBorder(borderRadius: BorderRadius.zero, borderSide: BorderSide(color: Color(0xFF0078D7))),
    );
    return Stack(
      children: [
        _label(10, 'Single line'),
        _part(
            'singleLine',
            10, 30, 400, null, // its natural height, about 24
            TextField(
                controller: single,
                focusNode: focus['singleLine'],
                decoration: field.copyWith(contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6))),
            label: 'Single line'),
        _label(64, 'Multi line'),
        _part(
            'multiLine',
            10, 84, 400, 72,
            TextField(
                controller: multi,
                focusNode: focus['multiLine'],
                decoration: field,
                textAlignVertical: TextAlignVertical.top,
                expands: true,
                maxLines: null,
                keyboardType: TextInputType.multiline),
            label: 'Multi line'),
        _part(
            'incrementButton',
            10, 166, 120, 30,
            OutlinedButton(
                focusNode: focus['incrementButton'],
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.black,
                  backgroundColor: const Color(0xFFFDFDFD),
                  side: const BorderSide(color: Color(0xFFADADAD)),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(3)),
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(120, 30),
                  textStyle: const TextStyle(fontFamily: 'Segoe UI', fontSize: 12),
                ),
                onPressed: () => setState(() => count++),
                child: const Text('Increment'))),
        _part('counterLabel', 10, 206, 200, 20, Align(alignment: Alignment.centerLeft, child: Text('Count: $count'))),
        _label(236, 'Items'),
        _part(
            'itemList',
            10, 256, 400, 140,
            // A tab stop of its own (a ListView takes no focus): a click focuses it, the keys scroll it
            Focus(
              focusNode: focus['itemList'],
              onFocusChange: (_) => setState(() {}),
              onKeyEvent: _listKey,
              child: Listener(
                onPointerDown: (_) => focus['itemList']!.requestFocus(),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                      color: Colors.white,
                      border: Border.all(
                          color: focus['itemList']!.hasFocus ? const Color(0xFF0078D7) : const Color(0xFF828790))),
                  child: Padding(
                    padding: const EdgeInsets.all(1),
                    child: Scrollbar(
                      controller: listScroll,
                      thumbVisibility: true,
                      child: ListView.builder(
                        controller: listScroll,
                        itemExtent: _itemHeight,
                        itemCount: 200,
                        itemBuilder: (_, i) => Padding(
                            padding: const EdgeInsets.only(left: 3),
                            child: Align(
                                alignment: Alignment.centerLeft,
                                child: Text('Item ${(i + 1).toString().padLeft(3, '0')}'))),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            label: 'Items'),
        _label(406, 'Value'),
        _part(
            'slider',
            10, 426, 400, 45,
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 4,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: _thumbRadius),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: _overlayRadius),
                trackShape: const RectangularSliderTrackShape(),
                tickMarkShape: SliderTickMarkShape.noTickMark,
              ),
              child: Slider(
                  focusNode: focus['slider'],
                  min: 0,
                  max: 100,
                  divisions: 100,
                  value: value,
                  onChanged: (v) => setState(() => value = v)),
            ),
            label: 'Value'),
      ],
    );
  }
}
