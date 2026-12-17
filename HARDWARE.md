# Chromatic USB and saves

The Cabinet works offline for local play. USB requires a separately installed **ModRetro Chromatic Plugin** and Node.js. A Codex conversation and open Codex app are unnecessary. The Cabinet starts the plugin's local MCP server over private pipes with only the library ROM directory as its workspace. It exposes no hardware HTTP endpoint.

## Setup on macOS

1. Install the official ModRetro Chromatic Plugin through Codex. This build targets the curated plugin cache and has been checked against plugin 1.0.35, vendor backend 1.2.1, and Homebrew Node. The client looks for Node in the standard Apple Silicon or Intel Homebrew location or in the Codex primary runtime. If necessary, install Node.js 24 or newer. The macOS backend supports arm64 and x86_64 without a separate vendor driver.
2. Use the [official Developer Mode instructions](https://support.modretro.com/en_us/chromatic-codex-edition-quickstart-guide-By1iOlcMg) and [ModRetro Updater](https://support.modretro.com/en_us/chromatic-firmware-updater-ryhoYnzCx) for activation on a new computer. Enter codes only in the updater. The Cabinet does not collect codes or determine activation status by detecting a USB device.
3. Use a data-capable USB cable, a powered-on Chromatic and a compatible writable ModRetro cartridge. Close competing applications after saving any work. For multiple consoles, assign distinct player numbers 1–8 on the devices before reconnecting.
4. Review the selected build in **Flash to Chromatic**. Choose the player and USB location yourself, even with one device. **Detect cartridge** is optional, requires its own confirmation and can reconfigure the FPGA or interrupt play. Refresh and reselect afterward. An identified flash chip does not establish current game contents or save compatibility.
5. Confirm authorship of the exact homebrew ROM. Never use a third-party commercial game, retail dump or patch of one. For unfamiliar ROMs, check the exact build in the emulator and establish provenance from source or the creator before considering deployment. Header validation and boot success cannot prove provenance.
6. **Writing erases the existing game. Saves may be lost. No automatic backup is made.** Review the path, size, SHA-256 and target, acknowledge the risk and explicitly authorize the write. Keep the console powered and connected until the original request finishes.

## Save preservation

The installed plugin provides no cartridge save read or restore tool. ModRetro documents manual backup and restore for supported ModRetro cartridges through [Cart Clinic](https://support.modretro.com/en_us/chromatic-firmware-updater-ryhoYnzCx). Availability on an individual homebrew cartridge and compatibility across versions require separate verification.

- Before changing games, open the build currently on the cartridge and choose **Save archive**. In Updater, use **Cart Clinic → Backup** and keep the original file. Import its local `.sav` into the corresponding Cabinet build only if you know its origin.
- Each import adds a private version tied to the exact ROM SHA-256. The archive checks nonempty regular files up to 1 MiB, declared RAM size when available and positive, and SHA-256 integrity on load and export. Length and digest checks cannot establish game identity or semantic compatibility. Keep nonstandard formats outside the archive.
- Export to a fresh filename. If restoring, first back up the currently installed save. Use **Cart Clinic → Restore** only with the intended cartridge, game and compatible game version. Restoration can overwrite progress. The Cabinet never performs this step.
- Emulator saves remain separate. For future projects, keep a versioned save format with a game ID, checksum, backwards-compatible migration tests and a documented recovery path. An in-game progress code is an option when cartridge backup is unavailable.

## Evidence and recovery

| State | What it establishes |
| --- | --- |
| ROM validated | The plugin inspected this library copy and matched its path, header, reported size and digest. |
| Operation accepted | The plugin reserved the request. USB identity and ROM checks can still fail before any write. |
| Writing | The original operation reports the vendor write stage. No invented percent or ETA is shown. |
| Vendor reported success | The matching operation completed successfully for the approved device and ROM. The last write is a historical record. |
| Read-back | No independent cartridge contents verification is exposed by this plugin workflow. |
| Physical boot and play | Only observation on the console can establish title, controls, route and audio behavior. |

The app monitors registry attachment changes without opening USB devices. Discovery calls the public `device.list_devices` command at startup, on relevant changes, expiry, and manual refresh. An incomplete USB association means the plugin could not pair all device functions. Check the cable, power, direct USB connection and access. Follow the specific diagnostic. A connection problem alone does not prove a driver or activation issue.

The app stores a caller-generated ID atomically before requesting any operation. A directory lock serializes Cabinet instances and the official plugin independently arbitrates device operations. Discovery tokens expire after five minutes. A consumed token, disconnect, or fresh enumeration requires explicit selection again. The app calls `rom_inspect` and passes the exact path, SHA-256 and size to `flash`. The plugin performs its own fresh discovery and rechecks the ROM before dispatch.

Only the original `device.operation_status` is polled by operation ID, or by the original request ID after a missing first reply. A closed failure may still have altered the cartridge. Acknowledge it and review its guidance before any new request. Unknown or contradictory results block further device operations. Use **Check original status**. If the outcome remains unresolved, retain the reference and contact support. Never remove reservations or journals to force a new operation. The app never retries a write, resets hardware or installs drivers. Its private journal lives under the library's `Chromatic` folder. The plugin manages its own journal independently. Keep both private.

The 1.0 completion screen appears only for a newly matched write result. **Done** closes it. Subsequent reviews show **Last vendor-reported write** as history. Expand **Write details** to copy the exact ROM digest and private operation reference for new results. Older entries retain their original short digest. A new connection or a fresh device list invalidates the previous selection. Conflicting success and failure evidence leaves the request unresolved.

### If the tool could not determine the current user ID

For `user.identity_unavailable`, keep the failure reference and the original result. The message concerns identity on the Mac. It does not establish a bad ROM, a Developer Mode issue or the current contents of the cartridge. Version 0.1.0 omitted macOS system utility directories from the plugin's search path. Quit and reopen the updated app to start a fresh plugin process. If the error persists on current versions, contact ModRetro support with the error code. Keep raw logs private.

**Acknowledge failure** dismisses a closed failure without retrying it. The reference remains in the local journal until another result replaces it. Review the risk to any existing save before considering a separate, newly authorized write. **Refresh** checks for devices. Choose the target again and stop at review if you only want to check the connection.

## Implementation and verification boundaries

The local interface follows [MCP stdio](https://modelcontextprotocol.io/specification/2025-06-18/basic/transports) and the installed plugin's `docs/chromatic-device-testing.md`, `skills/chromatic-deployment/SKILL.md`, and `.mcp.json`. The installed plugin's `THIRD_PARTY_NOTICES.md` and `third-party/chromatic-cli/NOTICE.md` describe redistribution restrictions on its proprietary vendor executables. This project ships none of those files and does not invoke private USB protocols. Plugin updates can change the cache layout or tool contract. An unavailable backend must leave local play usable.

Run `swift test --filter HardwareTests` for simulated devices, consent, recovery, archive and watched-project integration tests. The integration test exercises the actual filesystem watcher, immutable library copy, emulator frame and deployment state machine with an in-process plugin double. No test performs an actual write. Read-only plugin interoperability and mocked outcomes do not qualify physical writing, restoration, boot or gameplay.
