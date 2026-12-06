# libpd is compiled straight into the plugin's shared library (not a static
# lib linked in), so every libpd_* symbol stays exported for Dart FFI.
# libpd's own CMakeLists needs CMake 3.25; this one runs on the NDK's 3.22.
cmake_minimum_required(VERSION 3.12)
project(flutter_libpd_library LANGUAGES C)

set(LIBPD "${CMAKE_CURRENT_SOURCE_DIR}/../third_party/libpd")
set(PDSRC "${LIBPD}/pure-data/src")

# Pd core: the source list of libpd's CMakeLists.txt (0.16.1).
set(PD_FILES
  d_arithmetic d_array d_ctl d_dac d_delay d_fft d_fft_fftsg d_filter d_global
  d_math d_misc d_osc d_resample d_soundfile d_soundfile_aiff d_soundfile_caf
  d_soundfile_next d_soundfile_wave d_ugen g_all_guis g_array g_bang g_canvas
  g_clone g_editor g_editor_extras g_graph g_guiconnect g_io g_mycanvas g_numbox
  g_radio g_readwrite g_rtext g_scalar g_slider g_template g_text g_toggle
  g_traversal g_undo g_vumeter m_atom m_binbuf m_class m_conf m_glob m_memory
  m_obj m_pd m_sched s_audio s_audio_dummy s_inter s_inter_gui s_loader s_main
  s_net s_path s_print s_utf8 x_acoustics x_arithmetic x_array x_connective
  x_file x_gui x_interface x_list x_midi x_misc x_net x_scalar x_text x_time
  x_vexp x_vexp_fun x_vexp_if)
list(TRANSFORM PD_FILES PREPEND "${PDSRC}/")
list(TRANSFORM PD_FILES APPEND ".c")

set(EXTRA "${LIBPD}/pure-data/extra")
set(SOURCES
  ${PD_FILES}
  "${EXTRA}/bob~/bob~.c" "${EXTRA}/bonk~/bonk~.c" "${EXTRA}/choice/choice.c"
  "${EXTRA}/fiddle~/fiddle~.c" "${EXTRA}/loop~/loop~.c" "${EXTRA}/lrshift~/lrshift~.c"
  "${EXTRA}/pd~/pdsched.c" "${EXTRA}/pd~/pd~.c" "${EXTRA}/pique/pique.c"
  "${EXTRA}/sigmund~/sigmund~.c" "${EXTRA}/stdout/stdout.c"
  "${LIBPD}/libpd_wrapper/s_libpdmidi.c" "${LIBPD}/libpd_wrapper/x_libpdreceive.c"
  "${LIBPD}/libpd_wrapper/z_hooks.c" "${LIBPD}/libpd_wrapper/z_libpd.c"
  "${LIBPD}/libpd_wrapper/util/z_ringbuffer.c" "${LIBPD}/libpd_wrapper/util/z_print_util.c"
  "${LIBPD}/libpd_wrapper/util/z_queued.c"
  pd_engine.c
)

add_library(flutter_libpd SHARED ${SOURCES})
set_target_properties(flutter_libpd PROPERTIES OUTPUT_NAME "flutter_libpd" C_STANDARD 11)

target_include_directories(flutter_libpd PRIVATE "${LIBPD}/libpd_wrapper" "${PDSRC}")
target_compile_definitions(flutter_libpd PRIVATE
  PD=1 PD_INTERNAL=1 USEAPI_DUMMY=1 LIBPD_EXTRA=1 PDINSTANCE=1 PDTHREADS=1
  HAVE_UNISTD_H=1 HAVE_ALLOCA_H=1 HAVE_LIBDL=1 HAVE_ENDIAN_H=1)
target_compile_options(flutter_libpd PRIVATE -O3 -ffast-math -w)

if(ANDROID)
  set_source_files_properties("${PDSRC}/x_file.c" PROPERTIES
    COMPILE_FLAGS "-include ${CMAKE_CURRENT_SOURCE_DIR}/android_glob.h")
  if(ANDROID_ABI STREQUAL "armeabi-v7a")
    target_compile_options(flutter_libpd PRIVATE -mfpu=neon)
  endif()
  # Android 15+ devices with 16 KB pages refuse to load without this.
  target_link_options(flutter_libpd PRIVATE "-Wl,-z,max-page-size=16384")
  find_library(log-lib log)
  target_link_libraries(flutter_libpd PRIVATE ${log-lib})
endif()
target_link_libraries(flutter_libpd PRIVATE m dl)
