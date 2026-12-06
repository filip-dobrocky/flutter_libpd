/// Pure Data (libpd) for Flutter: run vanilla Pd patches with audio output.
///
/// ```dart
/// final pd = Pd.open();
/// final synth = pd.newInstance();
/// await synth.openAsset('assets/pd/synth.pd');
/// synth.setGain(1);
/// pd.start();
/// synth.send('freq', 440);
/// ```
library;

import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';

part 'src/bindings.dart';

/// The audio engine: one output device mixing every [PdInstance].
/// Only one may be open at a time.
class Pd {
  Pd._(this.sampleRate, this.channels);

  static Pd? _current;

  final int sampleRate;
  final int channels;
  final _instances = <int, PdInstance>{};
  final _print = StreamController<String>.broadcast();
  Timer? _poll;

  /// Init libpd and the output device (stopped). Throws [StateError] if the
  /// device cannot be opened or another [Pd] is open.
  static Pd open({int sampleRate = 48000, int channels = 2}) {
    if (_current != null) throw StateError('Pd is already open');
    if (!_b.open(sampleRate, channels)) {
      throw StateError('audio device failed to open');
    }
    _Hooks.init();
    final pd = _current = Pd._(sampleRate, channels);
    // Pd's outbound messages are queued in native ring buffers; draining them
    // here runs the hooks on this isolate.
    pd._poll = Timer.periodic(const Duration(milliseconds: 10), (_) => pd._drain());
    return pd;
  }

  /// Everything Pd prints (`[print]`, errors), one line per event.
  Stream<String> get print => _print.stream;

  /// A new Pd instance: its own patches, receivers, arrays and clock.
  /// It starts silent; raise it with [PdInstance.setGain].
  PdInstance newInstance() {
    final i = _b.instanceNew();
    if (i < 0) throw StateError('no free Pd instance slot');
    _Hooks.attach();
    return _instances[i] = PdInstance._(this, i);
  }

  bool start() => _b.start();
  void stop() => _b.stop();

  /// Master gain 0–1, reached along an equal-power ramp.
  void setGain(double gain, [Duration ramp = Duration.zero]) =>
      _b.gain(-1, gain, ramp.inMicroseconds / 1000);

  /// Stop and free everything. [Pd.open] may be called again afterwards.
  void close() {
    _poll?.cancel();
    _b.close();
    for (final i in _instances.values) {
      i._closeStreams();
    }
    _instances.clear();
    _print.close();
    _current = null;
  }

  void _drain() {
    for (final inst in _instances.values) {
      _b.select(inst.index);
      _Hooks.target = inst;
      _b.receive();
    }
    _Hooks.target = null;
  }
}

/// One libpd instance. Every message to it is thread-safe and takes effect
/// at the next 64-sample block.
class PdInstance {
  PdInstance._(this._pd, this.index);

  final Pd _pd;
  final int index;
  final _receivers = <String, StreamController<List<Object>>>{};
  bool _disposed = false;

  void _sel() {
    if (_disposed || !_b.select(index)) throw StateError('PdInstance $index is disposed');
  }

  /// Open a patch from the app's assets. Its whole asset folder is copied to
  /// a temp dir first, so abstractions and files beside it resolve.
  Future<PdPatch> openAsset(String asset) async {
    final slash = asset.lastIndexOf('/');
    final dir = await _extract(asset.substring(0, slash));
    return openFile('$dir/${asset.substring(slash + 1)}');
  }

  /// Open a patch from the file system.
  PdPatch openFile(String path) {
    final f = File(path);
    if (!f.existsSync()) throw ArgumentError.value(path, 'path', 'no such file');
    _sel();
    final h = using((a) => _b.openfile(
        f.uri.pathSegments.last.toNativeUtf8(allocator: a),
        f.parent.path.toNativeUtf8(allocator: a)));
    if (h == nullptr) throw ArgumentError.value(path, 'path', 'Pd could not open it');
    return PdPatch._(this, h, _b.dollarZero(h));
  }

  /// Send to `[r recv]`: null is a bang, a num a float, a String a symbol,
  /// a List a list. False if nothing receives [recv].
  bool send(String recv, [Object? value]) {
    _sel();
    return using((a) {
      final r = recv.toNativeUtf8(allocator: a);
      return switch (value) {
            null => _b.bang(r),
            num v => _b.float(r, v.toDouble()),
            String s => _b.symbol(r, s.toNativeUtf8(allocator: a)),
            List l => _list(l, a) ?? _b.finishList(r),
            _ => throw ArgumentError.value(value, 'value', 'not null/num/String/List'),
          } ==
          0;
    });
  }

  /// Send a message with a selector, like `[; recv msg args…(`.
  bool message(String recv, String msg, [List<Object> args = const []]) {
    _sel();
    return using((a) =>
        (_list(args, a) ??
            _b.finishMessage(recv.toNativeUtf8(allocator: a), msg.toNativeUtf8(allocator: a))) ==
        0);
  }

  // Adds the atoms to libpd's message buffer; non-null only on failure.
  int? _list(List<Object?> args, Arena a) {
    if (_b.startMessage(args.length) != 0) return -1;
    for (final x in args) {
      switch (x) {
        case num v:
          _b.addFloat(v.toDouble());
        case String s:
          _b.addSymbol(s.toNativeUtf8(allocator: a));
        default:
          throw ArgumentError.value(x, 'args', 'only num and String atoms');
      }
    }
    return null;
  }

  /// Whether anything in this instance receives [recv].
  bool exists(String recv) {
    _sel();
    return using((a) => _b.exists(recv.toNativeUtf8(allocator: a))) != 0;
  }

  /// What reaches `[s recv]`: `[]` for a bang, `[x]` for a float or symbol,
  /// the atoms of a list, or `[selector, …args]` for any other message.
  Stream<List<Object>> receive(String recv) {
    final existing = _receivers[recv];
    if (existing != null) return existing.stream;
    _sel();
    using((a) => _b.bind(recv.toNativeUtf8(allocator: a))); // freed with the instance
    return (_receivers[recv] = StreamController<List<Object>>.broadcast()).stream;
  }

  /// Resize array/table [name] to [data]'s length and fill it.
  bool writeArray(String name, Float32List data) {
    _sel();
    return using((a) {
      final n = name.toNativeUtf8(allocator: a);
      if (_b.arraysize(n) < 0) return false;
      if (_b.arraysize(n) != data.length) _b.resizeArray(n, data.length);
      final buf = a<Float>(data.length);
      buf.asTypedList(data.length).setAll(0, data);
      return _b.writeArray(n, 0, buf, data.length) == 0;
    });
  }

  /// Contents of array/table [name], or null if there is none.
  Float32List? readArray(String name) {
    _sel();
    return using((a) {
      final n = name.toNativeUtf8(allocator: a);
      final len = _b.arraysize(n);
      if (len < 0) return null;
      final buf = a<Float>(len);
      _b.readArray(buf, n, 0, len);
      return Float32List.fromList(buf.asTypedList(len));
    });
  }

  /// This instance's gain 0–1, reached along an equal-power ramp ([ramp] is
  /// the time for a full 0↔1 swing), so opposite ramps on two instances
  /// crossfade at constant power. At 0 the instance is not processed at all:
  /// it costs no CPU and its clock pauses.
  void setGain(double gain, [Duration ramp = Duration.zero]) {
    if (!_disposed) _b.gain(index, gain, ramp.inMicroseconds / 1000);
  }

  /// Free the instance and every patch in it.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _b.instanceFree(index);
    _pd._instances.remove(index);
    _closeStreams();
  }

  void _closeStreams() {
    _disposed = true;
    for (final c in _receivers.values) {
      c.close();
    }
    _receivers.clear();
  }

  void _deliver(String recv, List<Object> msg) => _receivers[recv]?.add(msg);
}

/// An open patch.
class PdPatch {
  PdPatch._(this.instance, this._handle, this.dollarZero);

  final PdInstance instance;
  final Pointer<Void> _handle;

  /// The patch's `$0`, for addressing its local receivers (`$0-foo`).
  final int dollarZero;

  void close() {
    instance._sel();
    _b.closefile(_handle);
  }
}

final _extracted = <String, Future<String>>{};

/// Copy every asset under [dir] to the temp dir once; the copy's path.
Future<String> _extract(String dir) => _extracted[dir] ??= () async {
      final root = '${Directory.systemTemp.path}/flutter_libpd';
      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      for (final asset in manifest.listAssets().where((a) => a.startsWith('$dir/'))) {
        final f = File('$root/$asset');
        await f.parent.create(recursive: true);
        final data = await rootBundle.load(asset);
        await f.writeAsBytes(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
      }
      return '$root/$dir';
    }();

/// libpd's outbound hooks. They run synchronously inside [Pd._drain], so
/// [target] says which instance is being drained.
class _Hooks {
  static PdInstance? target;
  static bool _init = false;
  static late final NativeCallable<_PrintHook> _print;
  static late final NativeCallable<_BangHook> _bang;
  static late final NativeCallable<_FloatHook> _float;
  static late final NativeCallable<_SymbolHook> _symbol;
  static late final NativeCallable<_ListHook> _list;
  static late final NativeCallable<_MessageHook> _message;

  static void init() {
    if (_init) return;
    _init = true;
    _print = NativeCallable<_PrintHook>.isolateLocal(_onPrint);
    _bang = NativeCallable<_BangHook>.isolateLocal(_onBang);
    _float = NativeCallable<_FloatHook>.isolateLocal(_onFloat);
    _symbol = NativeCallable<_SymbolHook>.isolateLocal(_onSymbol);
    _list = NativeCallable<_ListHook>.isolateLocal(_onList);
    _message = NativeCallable<_MessageHook>.isolateLocal(_onMessage);
  }

  /// Set the hooks on the current instance (they are per instance).
  static void attach() {
    _b.setPrintHook(_print.nativeFunction);
    _b.setBangHook(_bang.nativeFunction);
    _b.setFloatHook(_float.nativeFunction);
    _b.setSymbolHook(_symbol.nativeFunction);
    _b.setListHook(_list.nativeFunction);
    _b.setMessageHook(_message.nativeFunction);
  }

  static void _onPrint(Pointer<Utf8> s) {
    final line = s.toDartString();
    Pd._current?._print.add(line.endsWith('\n') ? line.substring(0, line.length - 1) : line);
  }

  static void _onBang(Pointer<Utf8> r) => target?._deliver(r.toDartString(), const []);
  static void _onFloat(Pointer<Utf8> r, double x) => target?._deliver(r.toDartString(), [x]);
  static void _onSymbol(Pointer<Utf8> r, Pointer<Utf8> s) =>
      target?._deliver(r.toDartString(), [s.toDartString()]);
  static void _onList(Pointer<Utf8> r, int argc, Pointer<Void> argv) =>
      target?._deliver(r.toDartString(), _atoms(argc, argv));
  static void _onMessage(Pointer<Utf8> r, Pointer<Utf8> msg, int argc, Pointer<Void> argv) =>
      target?._deliver(r.toDartString(), [msg.toDartString(), ..._atoms(argc, argv)]);

  static List<Object> _atoms(int argc, Pointer<Void> a) {
    final out = <Object>[];
    for (var i = 0; i < argc; i++, a = _b.nextAtom(a)) {
      if (_b.isFloat(a) != 0) {
        out.add(_b.getFloat(a));
      } else if (_b.isSymbol(a) != 0) {
        out.add(_b.getSymbol(a).toDartString());
      }
    }
    return out;
  }
}
