// Copyright © 2026 Hemal Modi. All rights reserved.

#import "SkydiveAudio.h"
#include <stdbool.h>
#include <stdint.h>
#include <stddef.h>

// Fixed app choices only, served by the current paired screenshot loop.
uint64_t skydive_launch_begin(uint32_t target);
// Installed apps the phone listed when it connected.
void skydive_apps_refresh(void);
uint64_t skydive_launch_installed(const char *bundle, const char *link);
size_t skydive_installed_apps(uint8_t *out, size_t capacity);
size_t skydive_apps_problem(uint8_t *out, size_t capacity);
// Which screens the phone reports, for diagnostics.
size_t skydive_display_note(uint8_t *out, size_t capacity);
int32_t skydive_launch_poll(uint64_t request, bool clear);
bool skydive_launch_available(void);
int32_t skydive_launch_ms(uint64_t request, bool service);
