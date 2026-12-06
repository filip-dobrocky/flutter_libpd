# flutter_libpd

Run [Pure Data](https://puredata.info) patches in a Flutter app. This package
wraps [libpd](https://github.com/libpd/libpd) through Dart FFI and includes
audio output, so you write no native code.

- Vanilla Pd 0.56 runs as-is: `vline~`, `expr`, `clone` and abstractions all
  work, and so do the "extra" objects (`bob~`, `bonk~`, `sigmund~`, …).
- **Multiple instances.** Each instance has its own patches, receivers, arrays
  and clock, and its own gain with an equal-power ramp. You can crossfade
  between two instances, and a muted instance uses no CPU.
- Messages go both ways: you send floats, symbols, lists and messages, and you
  receive what patches send to `[s name]` as a Dart `Stream`. Pd's console
  output, including `[print]`, is also a stream.
- You can read and write arrays and tables; a write resizes the array to fit.

Platforms: **Android** (API 24+). The C core is portable, and iOS support is
planned.

## Usage

```yaml
flutter:
  assets:
    - assets/pd/          # the patch and everything it opens
```

```dart
import 'package:flutter_libpd/flutter_libpd.dart';

final pd = Pd.open(sampleRate: 48000);   // output device, stopped
pd.print.listen(print);

final synth = pd.newInstance();          // starts silent
final patch = await synth.openAsset('assets/pd/synth.pd');
synth.receive('pong').listen((msg) => print('pong $msg'));
synth.setGain(1, const Duration(milliseconds: 200));
pd.start();

synth.send('freq', 440);                 // [r freq]
synth.send('trigger');                   // bang
synth.send('note', [60, 100]);           // list
synth.message('seq', 'set', ['a', 1]);   // [; seq set a 1(
synth.writeArray('wave', Float32List(515));
```

To crossfade between two instances over 5 seconds:

```dart
a.setGain(0, const Duration(seconds: 5));
b.setGain(1, const Duration(seconds: 5));
```

`pd.setGain` sets the master gain the same way. `pd.close()` frees everything.

## How it works

- **Output.** One miniaudio playback device (AAudio, or OpenSL ES as a
  fallback) renders every instance at gain > 0 in 64-sample Pd blocks and mixes
  them.
- **Calls from Dart.** They run synchronously on the calling isolate. libpd
  locks each instance against the audio thread, so a call is safe at any time
  and takes effect at the next block.
- **Messages from Pd.** They are queued in libpd's lock-free ring buffers
  (`z_queued`) and drained by a 10 ms timer on the isolate that opened `Pd`.
- **Patches from assets.** `openAsset` first copies the patch's asset folder to
  the temp directory, because Pd opens files from disk. To open a patch that is
  already on disk, use `openFile`.
- **Gain and clocks.** An instance at gain 0 is not processed at all, so its
  clock pauses. Keep the gain above 0 if a patch must keep time while inaudible.
- **Android API 24–27.** Pd's `[file glob]` is unavailable below API 28,
  because `glob()` is missing from those Android versions.

## Building

libpd is a git submodule. To clone it:

```
git clone --recursive https://github.com/filip-dobrocky/flutter_libpd
```

The plugin compiles libpd from source with the NDK's CMake (3.22 or later)
when the app builds.

## License

BSD-3-Clause. libpd and Pure Data are licensed under BSD, and miniaudio under
MIT-0 or public domain; see [NOTICE](NOTICE).
