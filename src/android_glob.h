/* Force-included into Pd's x_file.c on Android. glob() arrives in API 28 and
 * older NDK headers hide it below that: declare it weak, so the library loads
 * on API 24-27, where only Pd's [file glob] is unavailable (null call). */
#include <glob.h>
#if __ANDROID_API__ < 28
int glob(const char*, int, int (*)(const char*, int), glob_t*) __attribute__((weak));
void globfree(glob_t*) __attribute__((weak));
#endif
