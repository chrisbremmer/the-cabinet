#pragma once

#include <stddef.h>
#include <stdbool.h>
#include <stdint.h>

// One owner, one serial caller. All pointers returned by the core expire
// at the next call. The input ROM and SRAM are copied during the call.
typedef struct CabinetCore CabinetCore;
CabinetCore *cab_new(const uint8_t *bytes, size_t length);
void cab_free(CabinetCore *core);
bool cab_frame(CabinetCore *core, uint8_t keys);
const uint8_t *cab_rgba(CabinetCore *core);
const uint8_t *cab_audio(CabinetCore *core, size_t *frames);
size_t cab_battery_size(CabinetCore *core);
bool cab_restore(CabinetCore *core, const uint8_t *bytes, size_t count);
bool cab_snapshot(CabinetCore *core, uint8_t *bytes, size_t count);
