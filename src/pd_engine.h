/*
 * flutter_libpd audio engine: one miniaudio playback device mixing any number
 * of libpd instances, each with an equal-power gain ramp.
 *
 * Everything else (messages, arrays, bind, patch open) is plain libpd, called
 * from Dart after libpd_set_instance(): libpd locks each instance itself.
 * Outbound messages go through libpd's queued hooks (z_queued), drained from
 * Dart with libpd_queued_receive_pd_messages().
 */
#ifndef PD_ENGINE_H
#define PD_ENGINE_H

#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

/** Init libpd (once) and the audio device, stopped. False on failure. */
bool pde_open(int sampleRate, int outChannels);
bool pde_start(void);
void pde_stop(void);
/** Stop, uninit the device and free every instance. */
void pde_close(void);
int pde_sample_rate(void);

/**
 * New libpd instance with DSP on, queued hooks set up and gain 0, made
 * current on the calling thread. Its index, or -1 when full.
 */
int pde_instance_new(void);
/** Make instance `i` current on the calling thread. False if unknown. */
bool pde_instance_select(int i);
/** Remove from the mix, wait for the audio thread to let go, free. */
void pde_instance_free(int i);

/** Ramp instance `i` (or the master with i = -1) to `gain` over `ms`. */
void pde_gain(int i, float gain, float ms);

#ifdef __cplusplus
}
#endif

#endif
