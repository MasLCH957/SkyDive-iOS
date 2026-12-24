# Development

Use Xcode 27.3 with its iOS SDK, XcodeGen, Rust 1.95.0, Python 3 and a signing team supporting Network Extensions for both identifiers. For a first build on macOS from the repository root, run

```sh
rustup toolchain install 1.95.0
rustup target add --toolchain 1.95.0 aarch64-apple-ios
FLIGHT_FETCH_LOCKED=1 bash Tools/prepare.sh
open build/TestFlight/src/MobileDive.xcodeproj
```

The script checks the WebRTC 159 binary download against SHA-256, stages the vendored Rust sources with the pinned lockfile and generates a physical iPhone project. Later builds use the local crate cache. Edit iOS sources, then rerun preparation. Generated files are disposable. Internal Flight type names and existing storage keys remain for compatibility.

For an independent fork change both identifiers in iOS/project.yml and the matching provider in iOS/App/RecoveryTunnel.swift. Adjust the archive assertions and tests. Use your own signing team. Do not share signing keys, tokens or pairing material.

## Adding a failure

Give it a new code in `FlightFault.swift`, a title of at most 38 characters, one or two sentences and the steps that fix it. Add the same code and title to `Docs/Troubleshooting.md`. Codes are never reused. `Tests/Flight/receipts.sh` checks both.

## Checks

- `make test` runs isolated input format, session continuity, control response, route and startup tests on macOS in about 20 seconds. Run it before every release. There is no hosted CI, because GitHub often had no free Mac and reported that as a failure.
- `make ui` creates a disposable iOS 27.2 simulator and exports screenshots under build/TestFlight. It uses local service doubles and never signs in.
- `make extended` after preparation runs the remaining asset, application name, native preparation and native connection checks. Offline host tests require a populated Cargo cache.
- `bash Tests/Flight/run.sh --preview fault-31 fault-42` captures any failure screen by its code.
- Debug builds can check a paired iPhone from the command line. `-selfcheck link` measures the port lookup, a silent port, a replaced connection and the full port search. `-selfcheck check` runs Check connection. `-selfcheck tap` runs the one-tap test. `-selfcheck speed` times taps, scrolls, typing, lookups on a heavy web page, and one trip to the Home Screen and back. Results are numbers in `Documents/selfcheck.json`. Release builds don’t contain this code.

  ```sh
  xcrun devicectl device process launch --terminate-existing --device <device> <bundle id> -- -selfcheck link
  ```
- `bash Website/verify.sh` checks the static site. See [hosting](../Website/README.md).

## Release

Increment CURRENT_PROJECT_VERSION in iOS/project.yml for both targets. Keep MARKETING_VERSION at 1.0 for this beta. Archive the MobileDive scheme with Release and a generic iOS destination. Run `python3 Tests/Flight/archive.py path/to/MobileDive.xcarchive`, export using App Store Connect signing with automatic build renumbering off, and verify the final app and extension signatures. Preserve the camera purpose string for the linked WebRTC SDK even though the app does not request camera access.

Upload only with authorization. Check processing and the account holder’s export declaration before requesting external review. Describe the independent login, device control, local tunnel and developer support flow accurately. An accepted upload does not establish on-device behavior.

## Free sideload build path (fork)

The `free-sideload` branch builds without a paid Apple Developer team: a free macOS CI runner produces an unsigned IPA, and sideloading signs it with a free Apple ID (7-day signature). No tunnel extension is included; the local control channel is LocalDevVPN, and the brain is the DeepSeek API called directly with the user's own key. Speech recognition is iOS native.

Verified path:

- Codemagic free tier (250 minutes/month at the time of writing; no card attached for this fork) built `free-sideload` successfully: build 2 on 2026-12-24 ~00:10 (Asia/Shanghai, commit `4c9b59c`) and build 5 through commit `c9b1d79`. Artifact `mobile-dive-unsigned.ipa`, version 1.0 (27), Bundle ID `io.github.pallavag.skydive.live`, minimum iOS 27.0, no PlugIns. Exact sizes and SHA256 values are recorded in [STATE.md](../STATE.md).
- GitHub Actions was tried first: the `xcode-27` runner pool never allocated a machine for this fork, and scheduled workflows do not fire in the fork. Treat GitHub Actions as unreliable for this branch until a successful run is recorded in STATE.md. The workflow files also cannot be pushed through every tool — check before assuming a workflow change landed.
- The Metal Toolchain must be installed on the runner before building (`VoiceGlowShaders.metal`, `Orb.metal`); missing it fails the build with exit 65. `codemagic.yaml` in the branch root handles this.
- WSL cannot build this iOS app. Xcode is macOS-only, so use a Mac or a macOS CI runner.
- Sideloading replaces the TestFlight build with the same Bundle ID and requires pairing again. Free Apple ID signatures expire after 7 days; re-signing is maintenance, not a regression.

After installing a new sideloaded build, record the result in [STATE.md](../STATE.md): build number, install method, pairing result, LocalDevVPN connection, Pair / Check result, permissions granted, and the exact voice task tested, including failures. A successful CI build alone does not verify on-device behavior, and one build's test does not generalize to later builds.
