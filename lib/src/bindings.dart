part of '../flutter_libpd.dart';

// Hand-written bindings for src/pd_engine.h and the libpd C API
// (third_party/libpd/libpd_wrapper/z_libpd.h, util/z_queued.h,
// util/z_print_util.h). t_atom is opaque: read via libpd_get_*.

typedef _PrintHook = Void Function(Pointer<Utf8>);
typedef _BangHook = Void Function(Pointer<Utf8>);
typedef _FloatHook = Void Function(Pointer<Utf8>, Float);
typedef _SymbolHook = Void Function(Pointer<Utf8>, Pointer<Utf8>);
typedef _ListHook = Void Function(Pointer<Utf8>, Int32, Pointer<Void>);
typedef _MessageHook = Void Function(Pointer<Utf8>, Pointer<Utf8>, Int32, Pointer<Void>);

typedef _Str = Pointer<Utf8>;

final _b = _Bindings(Platform.isIOS || Platform.isMacOS
    ? DynamicLibrary.process()
    : DynamicLibrary.open('libflutter_libpd.so'));

class _Bindings {
  _Bindings(DynamicLibrary l)
      : open = l.lookupFunction<Bool Function(Int32, Int32), bool Function(int, int)>('pde_open'),
        start = l.lookupFunction<Bool Function(), bool Function()>('pde_start'),
        stop = l.lookupFunction<Void Function(), void Function()>('pde_stop'),
        close = l.lookupFunction<Void Function(), void Function()>('pde_close'),
        instanceNew = l.lookupFunction<Int32 Function(), int Function()>('pde_instance_new'),
        select = l.lookupFunction<Bool Function(Int32), bool Function(int)>('pde_instance_select'),
        instanceFree = l.lookupFunction<Void Function(Int32), void Function(int)>('pde_instance_free'),
        gain = l.lookupFunction<Void Function(Int32, Float, Float), void Function(int, double, double)>(
            'pde_gain'),
        openfile = l.lookupFunction<Pointer<Void> Function(_Str, _Str), Pointer<Void> Function(_Str, _Str)>(
            'libpd_openfile'),
        closefile = l.lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>(
            'libpd_closefile'),
        dollarZero = l.lookupFunction<Int32 Function(Pointer<Void>), int Function(Pointer<Void>)>(
            'libpd_getdollarzero'),
        bang = l.lookupFunction<Int32 Function(_Str), int Function(_Str)>('libpd_bang'),
        float = l.lookupFunction<Int32 Function(_Str, Float), int Function(_Str, double)>('libpd_float'),
        symbol = l.lookupFunction<Int32 Function(_Str, _Str), int Function(_Str, _Str)>('libpd_symbol'),
        startMessage = l.lookupFunction<Int32 Function(Int32), int Function(int)>('libpd_start_message'),
        addFloat = l.lookupFunction<Void Function(Float), void Function(double)>('libpd_add_float'),
        addSymbol = l.lookupFunction<Void Function(_Str), void Function(_Str)>('libpd_add_symbol'),
        finishList = l.lookupFunction<Int32 Function(_Str), int Function(_Str)>('libpd_finish_list'),
        finishMessage =
            l.lookupFunction<Int32 Function(_Str, _Str), int Function(_Str, _Str)>('libpd_finish_message'),
        exists = l.lookupFunction<Int32 Function(_Str), int Function(_Str)>('libpd_exists'),
        bind = l.lookupFunction<Pointer<Void> Function(_Str), Pointer<Void> Function(_Str)>('libpd_bind'),
        arraysize = l.lookupFunction<Int32 Function(_Str), int Function(_Str)>('libpd_arraysize'),
        resizeArray = l.lookupFunction<Int32 Function(_Str, Long), int Function(_Str, int)>(
            'libpd_resize_array'),
        writeArray = l.lookupFunction<Int32 Function(_Str, Int32, Pointer<Float>, Int32),
            int Function(_Str, int, Pointer<Float>, int)>('libpd_write_array'),
        readArray = l.lookupFunction<Int32 Function(Pointer<Float>, _Str, Int32, Int32),
            int Function(Pointer<Float>, _Str, int, int)>('libpd_read_array'),
        receive = l.lookupFunction<Void Function(), void Function()>('libpd_queued_receive_pd_messages'),
        setPrintHook = _hookSetter(l, 'libpd_set_concatenated_printhook'),
        setBangHook = _hookSetter(l, 'libpd_set_queued_banghook'),
        setFloatHook = _hookSetter(l, 'libpd_set_queued_floathook'),
        setSymbolHook = _hookSetter(l, 'libpd_set_queued_symbolhook'),
        setListHook = _hookSetter(l, 'libpd_set_queued_listhook'),
        setMessageHook = _hookSetter(l, 'libpd_set_queued_messagehook'),
        isFloat = l.lookupFunction<Int32 Function(Pointer<Void>), int Function(Pointer<Void>)>(
            'libpd_is_float'),
        isSymbol = l.lookupFunction<Int32 Function(Pointer<Void>), int Function(Pointer<Void>)>(
            'libpd_is_symbol'),
        getFloat = l.lookupFunction<Float Function(Pointer<Void>), double Function(Pointer<Void>)>(
            'libpd_get_float'),
        getSymbol = l.lookupFunction<_Str Function(Pointer<Void>), _Str Function(Pointer<Void>)>(
            'libpd_get_symbol'),
        nextAtom = l.lookupFunction<Pointer<Void> Function(Pointer<Void>), Pointer<Void> Function(Pointer<Void>)>(
            'libpd_next_atom');

  final bool Function(int, int) open;
  final bool Function() start;
  final void Function() stop, close;
  final int Function() instanceNew;
  final bool Function(int) select;
  final void Function(int) instanceFree;
  final void Function(int, double, double) gain;

  final Pointer<Void> Function(_Str, _Str) openfile;
  final void Function(Pointer<Void>) closefile;
  final int Function(Pointer<Void>) dollarZero;

  final int Function(_Str) bang, finishList, exists, arraysize;
  final int Function(_Str, double) float;
  final int Function(_Str, _Str) symbol, finishMessage;
  final int Function(int) startMessage;
  final void Function(double) addFloat;
  final void Function(_Str) addSymbol;
  final Pointer<Void> Function(_Str) bind;
  final int Function(_Str, int) resizeArray;
  final int Function(_Str, int, Pointer<Float>, int) writeArray;
  final int Function(Pointer<Float>, _Str, int, int) readArray;

  final void Function() receive;
  final void Function(Pointer<NativeFunction<_PrintHook>>) setPrintHook;
  final void Function(Pointer<NativeFunction<_BangHook>>) setBangHook;
  final void Function(Pointer<NativeFunction<_FloatHook>>) setFloatHook;
  final void Function(Pointer<NativeFunction<_SymbolHook>>) setSymbolHook;
  final void Function(Pointer<NativeFunction<_ListHook>>) setListHook;
  final void Function(Pointer<NativeFunction<_MessageHook>>) setMessageHook;

  final int Function(Pointer<Void>) isFloat, isSymbol;
  final double Function(Pointer<Void>) getFloat;
  final _Str Function(Pointer<Void>) getSymbol;
  final Pointer<Void> Function(Pointer<Void>) nextAtom;
}

void Function(Pointer<NativeFunction<T>>) _hookSetter<T extends Function>(DynamicLibrary l, String name) {
  final f = l.lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>(name);
  return (p) => f(p.cast());
}
