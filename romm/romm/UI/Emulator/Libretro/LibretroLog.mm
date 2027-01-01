#import "LibretroLog.h"

// Wie in LibretroHWRender.mm: die echte libretro.h wird nur hier gecastet, nie
// in Swift nachgebaut.
#import "libretro.h"

#import <stdarg.h>
#import <stdio.h>

static LibretroLogSink gSink = NULL;

/// Der Funktionspointer, den der Core aufruft. Muss C-variadisch sein.
static void libretroLogPrintf(enum retro_log_level level, const char *fmt, ...)
{
    // RETRO_LOG_DEBUG ist bei PPSSPP sehr gespraechig (u.a. pro Audio-Puffer).
    // Im Release-Build kostet das nur Zeit, im Debug-Build wollen wir es sehen.
#ifndef DEBUG
    if (level == RETRO_LOG_DEBUG) { return; }
#endif

    if (fmt == NULL) { return; }

    char message[1024];
    va_list args;
    va_start(args, fmt);
    vsnprintf(message, sizeof(message), fmt, args);
    va_end(args);

    LibretroLogSink sink = gSink;
    if (sink != NULL) { sink((int)level, message); }
}

bool libretroInstallLogInterface(void *data, LibretroLogSink sink)
{
    if (data == NULL) { return false; }
    gSink = sink;
    ((struct retro_log_callback *)data)->log = libretroLogPrintf;
    return true;
}
