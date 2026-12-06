import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_libpd/flutter_libpd.dart';

void main() => runApp(const MaterialApp(home: Demo()));

class Demo extends StatefulWidget {
  const Demo({super.key});

  @override
  State<Demo> createState() => _DemoState();
}

class _DemoState extends State<Demo> {
  final _log = <String>[];
  Pd? _pd;
  PdInstance? _synth;
  double _freq = 440;
  bool _saw = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    final pd = Pd.open();
    pd.print.listen(_add);
    final synth = pd.newInstance();
    await synth.openAsset('assets/pd/test.pd');
    synth.receive('pong').listen((m) => _add('pong $m'));
    _writeWave(synth);
    synth.setGain(1, const Duration(milliseconds: 500));
    pd.start();
    setState(() {
      _pd = pd;
      _synth = synth;
    });
  }

  /// A 512-point wavetable plus tabosc4~'s 3 guard points.
  void _writeWave(PdInstance synth) {
    final w = Float32List(515);
    for (var i = 0; i < w.length; i++) {
      final ph = ((i - 1) % 512) / 512;
      w[i] = _saw ? 2 * ph - 1 : sin(2 * pi * ph);
    }
    synth.writeArray('wave', w);
  }

  void _add(String line) => setState(() => _log.insert(0, line));

  @override
  void dispose() {
    _pd?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final synth = _synth;
    return Scaffold(
      appBar: AppBar(title: const Text('flutter_libpd')),
      body: synth == null
          ? const Center(child: CircularProgressIndicator())
          : Column(children: [
              Slider(
                min: 100,
                max: 1000,
                value: _freq,
                label: '${_freq.round()} Hz',
                onChanged: (v) {
                  setState(() => _freq = v);
                  synth.send('freq', v);
                },
              ),
              Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                FilledButton(onPressed: () => synth.send('ping'), child: const Text('Ping')),
                FilledButton(
                  onPressed: () {
                    _saw = !_saw;
                    _writeWave(synth);
                  },
                  child: const Text('Sine / saw'),
                ),
              ]),
              const Divider(),
              Expanded(
                child: ListView(children: [for (final l in _log) Text(l)]),
              ),
            ]),
    );
  }
}
