# BestVIctory-Nvidia

An experimental Windows compatibility layer for an Xbox Series title, built on [VIctory-NVIDIA](https://github.com/trustno1-coder/VIctory-NVIDIA), [foxhound](https://github.com/readmet3xt-lab/foxhound), and [VIctory](https://github.com/Marvisak/VIctory).

This revision adds a driving test profile for an **Intel Core i7-7700K, RTX 3060 12 GB, 16 GB RAM and an SSD**, together with CPU-side texture-queue and readback improvements.

> **Status:** the Windows release builds, the budget/ordering tests run, and DLSS has executed on test textures on an RTX 3060. **15-20 rendered fps while driving is a target, not a measured result.** No game session has been tested for these changes. Streaming hitches, shader stalls, rendering faults and crashes remain possible.

You supply your own game files for Xbox Series build `v1.0.2.1`. Keep them outside this repository. Game files and NVIDIA binaries are not included; see the [asset policy](docs/asset-policy.md).

## What changed

- **Bounded texture-queue ordering:** select and sort the entries a pass can consume instead of sorting a whole backlog. Retry priority and the alternating newest/oldest policy are preserved, together with the corresponding texture metadata.
- **Fewer readback allocations:** sort each single-copy block in existing scratch storage rather than allocating another temporary vector per block. Overlapping pieces retain their merge rules.
- **Shared texture-staging allowance:** the optional `VICTORY_TEXTURE_FRAME_MS` setting shares CPU time between retryable passes in the same frame. Mandatory bake inputs remain exempt.
- **7700K driving profile:** Series S, a 20 fps cap, frame generation off, smaller worker pools and shader/pipeline prewarming with two jobs.
- **Repeatable launches:** saved F1 preferences cannot silently override this profile. An F1 restart returns through the profile wrapper and preserves its command-line settings.

The fork also includes NVIDIA DLSS/Reflex integration, an experimental optical-flow frame generator, an interior ambient-light floor and mouse/keyboard mappings. The previous README, including historical measurements and detailed upstream notes, is preserved in [the archive](docs/README-before-driving-profile.md). Those measurements used other configurations and do not establish results for this profile.

## Build

Requirements:

- Windows x64 with Direct3D 12 support.
- Rust/rustup; the repository selects **Rust 1.98.1** through `rust-toolchain.toml`.
- Visual Studio or Build Tools with **MSVC x64/x86 C++ tools** and a **Windows SDK**. The C++ workload is called *Desktop development with C++*.
- An SSD and enough free space for the build, caches and your own game files. A 16 GB system is the experimental tuning target, not a guarantee of sufficient memory in every scene.

Open an x64 Visual Studio developer terminal, then:

```powershell
git clone https://github.com/mazenelnahal11/betterVIctory-Nvidia.git
cd betterVIctory-Nvidia
cargo build --release --locked -p victory -j 2
```

The executable is `target\release\victory.exe`. The two-job build limit reduces simultaneous compiler work; it does not change runtime thread counts.

### Optional NVIDIA runtime

Run the bundled downloader once for DLSS/Reflex:

```powershell
.\Get-NVIDIA-DLSS.cmd
```

It fetches Streamline `v2.14.16` from NVIDIA into the ignored `nvidia-sdk\` directory and saves NVIDIA's licences beside the files. Without these files the base launcher reports the fallback to the title's own upscaler. NVIDIA DLSS Frame Generation is not supported on the RTX 3060; the driving profile leaves frame generation off.

You can test DLSS without game files:

```powershell
$env:VICTORY_STREAMLINE_DIR = Join-Path (Get-Location) 'nvidia-sdk\Streamline\bin\x64'
.\target\release\victory.exe upscaler-check --device
```

This uses stand-in textures. It validates initialization and a small GPU workload, not gameplay performance.

## Start the driving profile

Check the profile without starting a game:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\play-driving-7700k.ps1 -Check
```

When your own game files are available, supply the executable path:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\play-driving-7700k.ps1 -Exe 'D:\YourGame\game_scarlett_master.exe'
```

The launcher prewarms shaders and pipelines known from earlier runs before starting. The first prewarm may take time. On the first game run there may be no recorded pipeline list yet; newly discovered pipelines can still stall. Cache reuse cannot promise that a new area will be hitch-free.

### Profile settings

| Setting | Default | Purpose / tradeoff |
|---|---|---|
| Console profile | Series S | Lower workload; softer output |
| Upscaler | DLSS Quality when available | Uses the installed NVIDIA runtime |
| Frame generation | Off | Measure rendered fps directly |
| Frame cap | 20 fps | Target 50 ms between frame starts |
| Retryable texture staging | 6 ms shared allowance | May delay texture appearance |
| THIN / UNDER / LAND / VIEW workers | 4 / 2 / 2 / 2 | Candidate settings for four cores/eight threads |
| General pipeline workers | 2 | The existing dedicated screen-pass workers are additional |
| Prewarm jobs | 2 | Limit concurrent startup compilation |
| Frame-pacing log | On | Record mean/max intervals and timing bands |

The shared allowance is a **soft admission budget**. Queue preprocessing, one indivisible large upload, compulsory inputs and other rendering work can exceed it. Fewer workers can also slow some workloads. Normal launchers retain their existing staging behavior unless the new environment variable is set.

### Options and comparisons

Append options to the start command above:

| Option | Effect |
|---|---|
| `-Fps 15` | Test a 15 fps cap (about 66.7 ms) |
| `-TextureFrameMs 10` | Give texture staging more time if textures appear late |
| `-NoSharedTextureBudget` | Disable only the shared allowance; retain the same per-pass limit |
| `-StockWorkers` | Omit the profile's worker-count overrides |
| `-WarmOnly` | Prewarm, then return without launching |
| `-SkipWarm` | Skip prewarm for a controlled test |

F1 can still save settings, but this fixed profile ignores saved overrides at launch and restart. Change its documented command-line options for repeatable tests. To use the regular configurable launcher instead:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\play-nvidia.ps1 -Exe 'D:\YourGame\game_scarlett_master.exe'
```

The interactive `PLAY_FRAMEGEN.cmd` launcher is also available. Its frame-generation options describe other configurations; they are not the driving profile's defaults.

## Measure actual driving

Use the same save, camera, route, settings and five-minute duration for comparisons. Include a busy intersection and fast driving into a new area. Record the **first ride and a repeated ride**: a smoother repeat does not establish that unseen areas are smooth.

Record:

- Rendered fps and time spent below 15 fps, with frame generation off.
- P99 frame time, maximum frame time and the number of frames above 100 ms.
- CPU/GPU timings and RAM/VRAM use where available.
- Missing or late textures, visual faults and crashes.

Change one option at a time, alternate the order of A/B runs, and retain the logs. P99 below 66.7 ms does not mean every frame meets 15 fps. A frame cap cannot make a 200 ms streaming stall disappear.

Logs are under `%LOCALAPPDATA%\victory\logs`; saves are under `%LOCALAPPDATA%\victory\data`. F3 opens the live stats panel. F1 opens settings; F8 or Alt+Tab releases mouse capture. See the [archived controls](docs/README-before-driving-profile.md#what-bettervictory-nvidia-does-better) for the fork's full mappings.

## Validation and development

Run the tests relevant to these changes:

```powershell
cargo test --release --locked -p victory-gpu --lib queue_order -j 2
cargo test --release --locked -p victory-gpu --lib streaming_budget -j 2
cargo test --release --locked -p victory-gpu --lib bounded_texture_order_matches_full_sort -j 2
cargo test --release --locked -p victory-gpu --lib ordered_pieces_hold_the_same_bytes -j 2
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\test-driving-profile.ps1
cargo xtask policy
```

The launcher test uses temporary fixtures and needs no game, GPU or NVIDIA SDK. Queue tests compare the selected entries against a full-sort reference, including metadata, priority boundaries and small/large backlogs.

Synthetic CPU measurements on the i7-7700K showed approximately **2.5-3.2x faster texture ordering** for 40,000-entry backlogs and **1.4-1.5x faster readback ordering** in a 12,000-piece fixture. These are timings of isolated routines, **not whole-frame speedups or fps gains**. Method and limitations are in [the benchmark report](docs/optimization-benchmarks.md).

Before a GitHub contribution, include the source, tests and documentation. Keep `target/`, `nvidia-sdk/`, local configuration, caches and game files out of commits. Do not present the 15-20 fps target as a benchmark result.

## Troubleshooting

| Symptom | Check |
|---|---|
| `link.exe` is missing | Install MSVC C++ tools and a Windows SDK; use the x64 developer terminal |
| Release executable missing | Run the release build before using the driving profile |
| Game path rejected | Pass the full path to your own executable, outside the repository |
| DLSS not active | Run the NVIDIA downloader, check the log, then use `upscaler-check --device` |
| Prewarm fails | Read the reported error; the driving launcher stops rather than starting after that failure |
| Textures appear late | Compare `-TextureFrameMs 10` or `-NoSharedTextureBudget` |
| Long hitches remain | Capture the first-ride frametimes and logs; a lower cap alone is not a fix |

## Documentation and credits

- [Driving profile details](docs/driving-7700k.txt)
- [Architecture](docs/architecture.md), [findings](docs/findings.md), [DLSS](docs/dlss.md), [ray tracing](docs/fork-ray-tracing.md)
- [foxhound README](docs/README-foxhound.md) and [previous fork README](docs/README-before-driving-profile.md)

Thanks to trustno1-coder/VIctory-NVIDIA, readmet3xt-lab/foxhound, Marvisak/VIctory and their contributors; fxceless/victory-fork, avatarmanz/VIctory-7900XTX, codec-d/cool_fox, DexNom/VIctory, Belobug/VIctory-Belobug-AMD and the other projects credited in the archived READMEs. NVIDIA Streamline, DLSS and Reflex are NVIDIA's and are loaded separately. The earlier README notes that much of this fork's code was written with Claude Code; this revision also includes AI-assisted changes.

## License

GPL-3.0-or-later. See [LICENSE](LICENSE) and the exception described in [the asset policy](docs/asset-policy.md). NVIDIA components have their own licences and are not part of the repository.
