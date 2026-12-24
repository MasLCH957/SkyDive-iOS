# SkyDive Controls (source-only, not embedded)

Control Center button + Live Activity, ported from upstream
PallavAg/mobile-dive `main` (761c0b7) `iOS/Controls/CallButton.swift` and
`iOS/App/CallControl.swift`, renamed Mobile Dive -> SkyDive. The extension
bundle identifier, when enabled, is
`io.github.pallavag.skydive.live.Controls`; the main bundle identifier does
not change.

**Current state: deliberately not in `iOS/project.yml`, not copied by
`Tools/prepare.sh`, and not wired into `FlightLive`.** The free-sideload
build is unchanged except that `App/CallControl.swift` now compiles into
the main app as inert code (no `DiveControlGroup` Info.plist value, no
keychain entitlement, no caller, `DiveControlIntent.perform()` is a no-op
unless `DIVE_CONTROLS_ENABLED` is defined). Nothing here is verified on
device in this fork.

## Why not embed it now

1. **It cannot start a call in this fork yet.** Upstream's intent runs in
   the main app via `ControlHost.press(_:)`, which owns setup + live call
   across entry points and can begin in the background (sharing panel,
   then its own embedded route extension). This fork has no `ControlHost`,
   `FlightLive.start()` requires `applicationState == .active`, and
   `RecoveryTunnel` has no embedded tunnel extension: an external local
   VPN (LocalDevVPN) must already return 10.7.0.1 or start throws
   `external tunnel missing`. Embedding the button today would ship a
   button that does nothing (or, if wired naively, fails in the
   background). Stop-from-Live-Activity has the same dependency:
   `ControlActivity` is never created and `NSSupportsLiveActivities` is
   not set, so no Live Activity ever appears.
2. **Build plumbing would break.** `Tools/prepare.sh` rsyncs only
   `iOS/App`, `iOS/Route`, `iOS/Voice` and copies `project.yml` +
   `Flight.entitlements` into `build/TestFlight/src`. A `SkyDiveControls`
   target referencing `Controls/` (and an entitlements file) would fail
   XcodeGen/the build until prepare.sh is taught to copy them. XcodeGen
   has no conditional embed: `embed: false` on a target dependency still
   builds the extension and still needs its sources present; the only
   "default off" that cannot break the existing build is leaving the
   target out entirely, which is what was chosen.
3. **Free-account signing risk (the extension itself is probably
   signable; the shared state is the fragile part).**
   - No App Group is used upstream. Sharing is one Keychain item in the
     group `$(AppIdentifierPrefix)io.github.pallavag.skydive.live.Controls`:
     the extension gets that group implicitly from its own bundle ID, and
     the main app declares it as a second `keychain-access-groups`
     entitlement. Apple's capability table lists App Groups and Keychain
     Sharing as available to free (Personal Team) accounts, and widget
     extensions are routinely sideloaded with free IDs.
   - Cost: the extension consumes a second App ID (free limit: 10 App IDs
     per rolling 7 days, 3 active sideloaded apps per device; extensions
     appear to count against App IDs, not the 3-app slot). Every 7-day
     re-sign must re-sign both bundles.
   - The real risk is this fork's unsigned-IPA + re-sign flow:
     `DiveControlGroup` is baked into both Info.plists at build time as
     `$(AppIdentifierPrefix)...`, and an unsigned Codemagic build has no
     team prefix to expand, so the baked string will not match the
     keychain group the re-signing tool actually provisions. Re-signers
     that rewrite bundle IDs (AltStore/SideStore append a team suffix;
     Sideloadly may strip extensions/entitlements) make the mismatch
     worse. Symptom would be a button stuck on "Start a Call" and phase
     saves silently failing (`CallControl.read()` -> `.idle`,
     `save()` -> `false`), not a crash. Upstream avoids all of this by
     shipping a properly signed TestFlight build.
   - Live Activity itself needs no entitlement, only
     `NSSupportsLiveActivities` in the main Info.plist plus the same
     widget extension; it inherits every risk above.

## To enable later (in order)

1. `FlightLive`: add `ControlHost` (single setup/live owner shared with
   `App.swift`), background start path (picker approval order upstream:
   sharing panel -> samples -> local route -> controls -> service),
   `CallControlSync` updates on phase change, `ControlActivity`
   begin/connected/end, and a Settings toggle for `ControlVPN`
   (`flight.controlSwitchVPN`, currently default-off here vs on upstream).
   Define `DIVE_CONTROLS_ENABLED` for the main target only after
   `ControlHost.press(_:)` exists.
2. `Tools/prepare.sh`: rsync `iOS/Controls/` into the build tree and copy
   the main entitlements file alongside `Flight.entitlements`.
3. `iOS/project.yml`: add the target and embed it, e.g.

   ```yaml
   # in MobileDive dependencies:
   - target: SkyDiveControls
     embed: true
   # in MobileDive info properties:
   DiveControlGroup: $(AppIdentifierPrefix)$(PRODUCT_BUNDLE_IDENTIFIER).Controls
   NSSupportsLiveActivities: true
   # in MobileDive (new entitlements file; keep networkextension only if
   # the route extension returns — free sideload currently has none):
   entitlements:
     path: MobileDive.entitlements
     properties:
       keychain-access-groups:
         - "$(AppIdentifierPrefix)$(PRODUCT_BUNDLE_IDENTIFIER)"
         - "$(AppIdentifierPrefix)$(PRODUCT_BUNDLE_IDENTIFIER).Controls"
   # new target:
   SkyDiveControls:
     type: app-extension
     platform: iOS
     sources: [Controls, App/CallControl.swift]
     info:
       path: ControlsInfo.plist
       properties:
         CFBundleDisplayName: SkyDive
         CFBundleVersion: $(CURRENT_PROJECT_VERSION)
         CFBundleShortVersionString: $(MARKETING_VERSION)
         DiveControlGroup: $(AppIdentifierPrefix)$(PRODUCT_BUNDLE_IDENTIFIER)
         NSExtension:
           NSExtensionPointIdentifier: com.apple.widgetkit-extension
     settings:
       base:
         TARGETED_DEVICE_FAMILY: "1"
         PRODUCT_BUNDLE_IDENTIFIER: io.github.pallavag.skydive.live.Controls
         SWIFT_ACTIVE_COMPILATION_CONDITIONS: "$(inherited) DIVE_CONTROL_EXTENSION"
         APPLICATION_EXTENSION_API_ONLY: YES
         SKIP_INSTALL: YES
     dependencies:
       - sdk: Security.framework
       - sdk: WidgetKit.framework
   ```

4. Sign with a real team (paid, or free Personal Team via Xcode) so
   `$(AppIdentifierPrefix)` expands correctly, or make the re-signing
   flow rewrite `DiveControlGroup` in both Info.plists to the provisioned
   group. Verify on device: add the control in Control Center, start and
   stop a call from another app, check the Live Activity timer and its
   Stop button, and confirm the button returns to "Start a Call" after
   the call ends (the awaiting-idle handshake).
