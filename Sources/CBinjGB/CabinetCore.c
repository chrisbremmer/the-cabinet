#include "CabinetCore.h"
#include "binjgb/emulator.h"

struct CabinetCore {
  Emulator *gb;
  Ticks until;
  size_t ram_size;
  size_t audio_offset;
  size_t audio_bytes;
  uint8_t audio[2048];
};

// Keep the C boundary independently defensive. Only accept the mapper
// families that the core implements for single handheld cartridges.
CabinetCore *cab_new(const uint8_t *bytes, size_t length) {
  if (!bytes || length < MINIMUM_ROM_SIZE || length > MAXIMUM_ROM_SIZE ||
      bytes[0x148] > 8 || length != MINIMUM_ROM_SIZE << bytes[0x148] ||
      bytes[0x149] > 5) return NULL;
  uint8_t checksum = 0;
  for (int i = 0x134; i <= 0x14c; ++i)
    checksum = checksum - bytes[i] - 1;
  if (checksum != bytes[0x14d]) return NULL;

  bool battery = false;
  switch (bytes[0x147]) {
    case 0x03: case 0x06: case 0x09: case 0x10: case 0x13: case 0x1b: case 0x1e:
      battery = true;
      break;
    case 0x00: case 0x01: case 0x02: case 0x05: case 0x08: case 0x0f: case 0x11:
    case 0x12: case 0x19: case 0x1a: case 0x1c: case 0x1d:
      break;
    default:
      return NULL;
  }
  CabinetCore *c = calloc(1, sizeof *c);
  if (!c) return NULL;
  EmulatorInit init = {
    .rom = {malloc(length), length}, .audio_frequency = 48000, .audio_frames = 512,
    .cgb_color_curve = CGB_COLOR_CURVE_NONE
  };
  if (!init.rom.data) {
    free(c);
    return NULL;
  }
  memcpy(init.rom.data, bytes, length);
  // emulator_new takes ownership even when initialization fails.
  if (!(c->gb = emulator_new(&init))) {
    free(c);
    return NULL;
  }
  if (battery) {
    FileData ram;
    emulator_init_ext_ram_file_data(c->gb, &ram);
    c->ram_size = ram.size;
    file_data_delete(&ram);
  }
  return c;
}

void cab_free(CabinetCore *c) {
  if (!c) return;
  emulator_delete(c->gb);
  free(c);
}

bool cab_frame(CabinetCore *c, uint8_t k) {
  JoypadButtons keys = {
    .A = k & 1, .B = (k >> 1) & 1, .select = (k >> 2) & 1, .start = (k >> 3) & 1,
    .right = (k >> 4) & 1, .left = (k >> 5) & 1, .up = (k >> 6) & 1, .down = k >> 7
  };
  emulator_set_joypad_buttons(c->gb, &keys);
  c->until += PPU_FRAME_TICKS;
  c->audio_bytes = 0;
  // Use cycles, since software may turn the LCD off indefinitely.
  for (int i = 0; i < 32; ++i) {
    EmulatorEvent ev = emulator_run_until(c->gb, c->until);
    if (ev & (EMULATOR_EVENT_INVALID_OPCODE | EMULATOR_EVENT_BREAKPOINT)) return false;
    AudioBuffer *buffer = emulator_get_audio_buffer(c->gb);
    size_t total = buffer->position - buffer->data;
    if (total < c->audio_offset || total - c->audio_offset > sizeof(c->audio) - c->audio_bytes)
      return false;
    size_t count = total - c->audio_offset;
    memcpy(c->audio + c->audio_bytes, buffer->data + c->audio_offset, count);
    c->audio_bytes += count;
    c->audio_offset = ev & EMULATOR_EVENT_AUDIO_BUFFER_FULL ? 0 : total;
    if (ev & EMULATOR_EVENT_UNTIL_TICKS) return true;
  }
  return false;
}

const uint8_t *cab_rgba(CabinetCore *c) {
  return (const uint8_t *)emulator_get_frame_buffer(c->gb);
}

const uint8_t *cab_audio(CabinetCore *c, size_t *frames) {
  *frames = c->audio_bytes / 2;
  return c->audio;
}

size_t cab_battery_size(CabinetCore *c) { return c->ram_size; }

bool cab_restore(CabinetCore *c, const uint8_t *bytes, size_t count) {
  FileData ram = {(uint8_t *)bytes, count};
  return bytes && count && c->ram_size == count && emulator_read_ext_ram(c->gb, &ram) == OK;
}

bool cab_snapshot(CabinetCore *c, uint8_t *bytes, size_t count) {
  FileData ram = {bytes, count};
  return bytes && count && c->ram_size == count && emulator_write_ext_ram(c->gb, &ram) == OK;
}
