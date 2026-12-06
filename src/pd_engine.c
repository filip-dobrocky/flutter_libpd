#include "pd_engine.h"

#include <math.h>
#include <stdatomic.h>
#include <string.h>

#include "z_libpd.h"
#include "util/z_queued.h"
#include "util/z_print_util.h"

#define MA_NO_DECODING
#define MA_NO_ENCODING
#define MA_NO_GENERATION
#define MA_NO_RESOURCE_MANAGER
#define MA_NO_NODE_GRAPH
#define MA_NO_ENGINE
#define MINIAUDIO_IMPLEMENTATION
#include "miniaudio.h"

#ifdef __ANDROID__
#  include <android/log.h>
#  define PDE_LOG(...) __android_log_print(ANDROID_LOG_INFO, "flutter_libpd", __VA_ARGS__)
#else
#  include <stdio.h>
#  define PDE_LOG(...) (fprintf(stderr, "[flutter_libpd] " __VA_ARGS__), fputc('\n', stderr))
#endif

#define MAX_INST 16
#define MAX_CH 8
#define BLOCK 64 /* libpd_blocksize(), fixed by Pd */
#define HALF_PI 1.57079632679f

/* An equal-power ramp: `pos` moves linearly toward `target`, the amplitude is
 * sin(pos * pi/2), so two opposite ramps keep the summed power constant.
 * target/step are written by any thread, pos only by the audio thread. */
typedef struct {
    _Atomic float target;
    _Atomic float step; /* pos change per frame */
    float pos;
} ramp_t;

static float ramp_next(ramp_t* r) {
    const float t = atomic_load_explicit(&r->target, memory_order_relaxed);
    const float s = atomic_load_explicit(&r->step, memory_order_relaxed);
    if (r->pos < t) r->pos = fminf(t, r->pos + s);
    else if (r->pos > t) r->pos = fmaxf(t, r->pos - s);
    return sinf(r->pos * HALF_PI);
}

static bool ramp_silent(ramp_t* r) {
    return r->pos == 0.0f && atomic_load_explicit(&r->target, memory_order_relaxed) == 0.0f;
}

static void ramp_set(ramp_t* r, float gain, float ms, int sr) {
    gain = fmaxf(0.0f, fminf(1.0f, gain));
    const float frames = ms * sr / 1000.0f;
    atomic_store(&r->step, frames < 1.0f ? 1.0f : 1.0f / frames);
    atomic_store(&r->target, asinf(gain) / HALF_PI);
}

typedef struct {
    t_pdinstance* pd;
    atomic_int active;
    ramp_t ramp;
} slot_t;

static slot_t g_slot[MAX_INST];
static ramp_t g_master;
static atomic_int g_busy = -1; /* slot the audio thread is processing */
static atomic_bool g_running;
static ma_device g_device;
static bool g_deviceInit;
static int g_sr, g_ch;
static bool g_pdInit;

/* Audio-thread state: one rendered 64-frame block, consumed across callbacks. */
static float g_mix[BLOCK * MAX_CH];
static float g_tmp[BLOCK * MAX_CH];
static float g_in[BLOCK * MAX_CH];
static int g_pos = BLOCK;

static void render_block(void) {
    memset(g_mix, 0, sizeof(float) * BLOCK * g_ch);
    for (int i = 0; i < MAX_INST; i++) {
        slot_t* s = &g_slot[i];
        atomic_store(&g_busy, i);
        // ponytail: a silent instance is not processed, so its clock stops
        // (delays, metros, lines pause). Fine for mode switching; add an
        // "always run" flag if a patch must keep time while muted.
        if (atomic_load(&s->active) && !ramp_silent(&s->ramp)) {
            libpd_set_instance(s->pd);
            libpd_process_float(1, g_in, g_tmp);
            for (int f = 0; f < BLOCK; f++) {
                const float a = ramp_next(&s->ramp);
                for (int c = 0; c < g_ch; c++) g_mix[f * g_ch + c] += g_tmp[f * g_ch + c] * a;
            }
        }
    }
    atomic_store(&g_busy, -1);
    for (int f = 0; f < BLOCK; f++) {
        const float a = ramp_next(&g_master);
        for (int c = 0; c < g_ch; c++) g_mix[f * g_ch + c] *= a;
    }
}

static void data_callback(ma_device* dev, void* out, const void* in, ma_uint32 frames) {
    (void)dev; (void)in;
    float* o = (float*)out;
    for (ma_uint32 done = 0; done < frames;) {
        if (g_pos == BLOCK) { render_block(); g_pos = 0; }
        ma_uint32 n = (ma_uint32)(BLOCK - g_pos);
        if (n > frames - done) n = frames - done;
        memcpy(o + done * g_ch, g_mix + g_pos * g_ch, sizeof(float) * n * g_ch);
        g_pos += (int)n;
        done += n;
    }
}

bool pde_open(int sampleRate, int outChannels) {
    pde_close();
    if (outChannels < 1 || outChannels > MAX_CH) return false;
    if (!g_pdInit) { libpd_init(); g_pdInit = true; }
    g_sr = sampleRate;
    g_ch = outChannels;

    ma_device_config cfg = ma_device_config_init(ma_device_type_playback);
    cfg.playback.format = ma_format_f32;
    cfg.playback.channels = (ma_uint32)outChannels;
    cfg.sampleRate = (ma_uint32)sampleRate;
    cfg.performanceProfile = ma_performance_profile_low_latency;
    cfg.dataCallback = data_callback;
    if (ma_device_init(NULL, &cfg, &g_device) != MA_SUCCESS) {
        PDE_LOG("pde_open: ma_device_init failed");
        return false;
    }
    g_deviceInit = true;
    // First line to read when someone reports crackling.
    PDE_LOG("pde_open: backend=%s rate=%u period=%u frames x %u",
            ma_get_backend_name(g_device.pContext->backend), g_device.sampleRate,
            g_device.playback.internalPeriodSizeInFrames, g_device.playback.internalPeriods);
    g_master.pos = 1.0f;
    ramp_set(&g_master, 1.0f, 0.0f, g_sr);
    g_pos = BLOCK;
    return true;
}

bool pde_start(void) {
    if (!g_deviceInit) return false;
    atomic_store(&g_running, ma_device_start(&g_device) == MA_SUCCESS);
    return atomic_load(&g_running);
}

void pde_stop(void) {
    if (g_deviceInit) ma_device_stop(&g_device);
    atomic_store(&g_running, false);
}

void pde_close(void) {
    if (g_deviceInit) { ma_device_uninit(&g_device); g_deviceInit = false; }
    atomic_store(&g_running, false);
    for (int i = 0; i < MAX_INST; i++) pde_instance_free(i);
}

int pde_sample_rate(void) { return g_sr; }

int pde_instance_new(void) {
    if (!g_pdInit) return -1;
    for (int i = 0; i < MAX_INST; i++) {
        slot_t* s = &g_slot[i];
        if (s->pd) continue;
        s->pd = libpd_new_instance();
        libpd_set_instance(s->pd);
        libpd_queued_init(); /* libpd_init inside is a no-op by now; sets this instance's hooks */
        libpd_set_queued_printhook(libpd_print_concatenator);
        libpd_init_audio(0, g_ch, g_sr);
        libpd_start_message(1);
        libpd_add_float(1.0f);
        libpd_finish_message("pd", "dsp");
        s->ramp.pos = 0.0f;
        ramp_set(&s->ramp, 0.0f, 0.0f, g_sr);
        atomic_store(&s->active, 1);
        return i;
    }
    return -1;
}

bool pde_instance_select(int i) {
    if (i < 0 || i >= MAX_INST || !g_slot[i].pd) return false;
    libpd_set_instance(g_slot[i].pd);
    return true;
}

void pde_instance_free(int i) {
    if (i < 0 || i >= MAX_INST || !g_slot[i].pd) return;
    slot_t* s = &g_slot[i];
    atomic_store(&s->active, 0);
    while (atomic_load(&g_busy) == i) { /* one block at most */ }
    libpd_set_instance(s->pd);
    libpd_queued_release();
    libpd_free_instance(s->pd);
    libpd_set_instance(libpd_main_instance());
    s->pd = NULL;
}

void pde_gain(int i, float gain, float ms) {
    if (i == -1) { ramp_set(&g_master, gain, ms, g_sr); return; }
    if (i < 0 || i >= MAX_INST || !g_slot[i].pd) return;
    ramp_set(&g_slot[i].ramp, gain, ms, g_sr);
}
