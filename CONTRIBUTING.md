# Contributing to faBolusGarmin

faBolusGarmin is the Garmin watch app for faBolus, a remote that speaks the phone↔remote contract in
`contract/`. Contributions are welcome by pull request into `main`.

faBolusGarmin is experimental, in-development software. It is not a medical device and not FDA-cleared,
and is for experimental and demonstration use.

## Branches and releases

`main` is the development branch, and the watch app on it goes with the phone app on faBolus's `main`.
Build the two from the same branch or the same release tag. `v0.4.0` is the first release.

## Safety rules

- **The phone is the authority.** The watch requests; it never doses on its own. Don't add a direct link to
  a pump or a CGM, or a Bluetooth permission to a manifest.
- **The confirm is a deliberate gesture**, tap 1 → 2 → 3 or the two-button hold. Don't weaken it. It is the
  one human confirmation of a dose: the phone's checks are not a second one.
- **A stale value is never shown as current**, and a missing one is never made up.
- [`docs/SECURITY.md`](docs/SECURITY.md) lists the controls around a remote bolus.

## Device floor

- **The Garmin Venu 3S is the one build target and the one device tested on hardware.** The
  `<iq:products>` list in the manifests contains only `venu3s`.
- **Fail gracefully on unsupported hardware.** Where a device can't provide a capability, show an
  explicit, honest state, never a made-up value. This is separate from the `--` shown for a stale or
  missing reading, which is a safety signal and stays. The complications are the standing example: a
  face can't show a value's age, so a stale value is published as no number and the label `--`
  (`source/app/BgComplication.mc`). The glucose complication's color bands are in mg/dL and can't follow
  the user's unit, so with mmol/L it publishes only its label. Its trend arrows are ASCII (`^`, `/`, `->`),
  because a face draws the label in its own font and a symbol that font lacks shows as `?` or nothing.

## Code conventions

The README's [How it fits together](README.md#how-it-fits-together) lists the modules in `source/app/`.

- Each state module is the only writer of its `Storage` keys, which `Store.mc` names.
- The app, the glance and the background service run as separate processes that share
  `Application.Storage`, so a key that two of them write can be overwritten. Glance and background code
  also have much smaller memory limits.
- Views and delegates extend `FaView` and `FaDelegate`, so that `Banner` draws over every screen and takes
  a press first. `Nav` holds the screen order and the bolus flow's pushes.
- Every jungle type-checks at strict (level 3). A
  `(:typecheck([disableBackgroundCheck, disableGlanceCheck]))` annotation declares which process a module
  runs in; it turns off no type check.
- Check Connect IQ behavior against the SDK 9.2.0 docs and samples, at the manifests' `minSdkVersion`.
- Match the phone's semantics. The phone↔watch link is where most bugs have been: test a change to it
  against drops, retries, and lost, repeated or reordered messages.
- Comments explain why (the confirm, staleness, a platform limit), not what changed.

## Keep it host-agnostic

- The watch is a thin remote. Everything it sends and receives is the shared contract in `contract/`
  (protocol version 2). Don't bake assumptions about a specific pump or host into the phone link.
- `Link` is the one seam for transports: add transports there and leave the UI and the state modules
  untouched.

## Add support for another Garmin device

The app adapts to the device **at runtime**: `Nav.isTouch()` (`source/app/Nav.mc`) reads
`System.getDeviceSettings()`, and every screen chooses its input model from it. Layout is already
relative to the screen's resolution. So adding a device is mostly a manifest entry, not a rewrite:

1. **Declare the product (usually all you need).** Add `<iq:product id="<deviceId>"/>` to
   `manifest.xml` and `manifest-test.xml` (ids come from the Connect IQ SDK device manager). Build
   with `-d <deviceId>`. Both input models are already implemented, so there is nothing per-device to
   write.
2. **Cycling computers / devices with no watch face** (Edge, etc.) have no complication surface, so
   the complication *resource* must be dropped or the build fails. Add one line to `monkey.jungle`:
   `<deviceId>.resourcePath = resources`. The complication code is already runtime-guarded, and these
   devices run the same `watchApp` type.
3. **Launcher icon (optional polish).** If the default icon is upscaled for the device, add a
   correctly-sized `launcher_icon` via a resource-qualifier folder (`resources-<device>/drawables/…`).
4. **Verify.** Run the device in the CIQ simulator, exercising bolus entry and the confirm with the
   device's actual input (buttons if it's button-only), then on hardware; keep the unit suite green.
   Add the device to the README's "Supported device" line and say whether it was tested in the
   simulator only or on hardware.

Only the Venu 3S is tested on hardware. Any other device needs testing on the device itself before it's called
supported.

### The two input models

`Nav.isTouch()` picks between them; the views/delegates branch on it, so both live in the same files:

- **Touch** (e.g. Venu 3S, edge 1040): tap the drawn controls; confirm by tapping **1 → 2 → 3** in
  order.
- **Buttons** (e.g. fenix, Forerunner, edge 540): button-native, with no on-screen cursor.
  **UP/DOWN** adjust the bolus amount, **MENU** switches Units/Carbs, **START** delivers. The
  confirm is a deliberate **two-different-button hold**: hold **UP** ~1.5 s to arm, then hold
  **START** ~1.5 s to deliver (releasing early cancels). Never make the confirm a single repeatable
  press.

When adapting to a new input layout, keep the confirm at least this deliberate (two distinct,
sustained actions), and keep the touch and button flows in sync in `source/app/BolusViews.mc`.

## Add a watch face or another Connect IQ app type

Each Connect IQ app type is a separate app with its own manifest and jungle, so the repository would keep
them side by side, as it does `monkey.jungle` and `test.jungle`:

- **Watch face:** not built. The app has a clock screen (`ClockView`, with `ClockPlaces`, `ClockFace`
  and `ClockBolus`), but it is a screen of the watch app, not a Connect IQ watch face. Other faces can
  show the app's complications. Edge computers have no watch face.
- **Glance:** built into the app itself, through `FaBolusApp.getGlanceView()` and
  `source/app/FaBolusGlanceView.mc`, both annotated `(:glance)`. Because it's the same app, it reads
  the stored status directly.
- **Widget:** not built. It would be added the same way, with its own `manifest-*.xml`, `*.jungle` and
  source folder.

## The contract (don't let it drift)

The source of truth is faBolus's `Packages/RemoteProtocol`: its Swift types write the golden fixtures in
`contract/`, which this repo vendors at the faBolus commit in `contract/PIN`. To change the contract:

1. Change it in faBolus, rewrite the fixtures there
   (`UPDATE_CONTRACT=1 swift test --package-path Packages/RemoteProtocol`), commit and push.
2. Run `./scripts/sync-contract.sh <that faBolus commit>` here, update the Monkey C to match, and run
   the gates; the unit suite reads every fixture and runs the calculator on every oracle row.
3. A change older watches can't read is a new protocol version: each side shows a message of another
   version as "update", never reads it.

CI's contract gate checks `contract/` against faBolus at `contract/PIN`, and that
`AppVersion.NAME` (`source/app/AppVersion.mc`) equals faBolus's `MARKETING_VERSION` there, so the pinned
commit must be pushed. A release bumps both and syncs the pin to the faBolus release commit.

## Before a pull request

- Run `./scripts/check.sh`. Its `build` gate (`./scripts/build-and-test.sh`) needs the Connect IQ SDK
  and the simulator, so it runs locally, not in CI; `./scripts/setup.sh` makes the pre-push hook run it.
  The contract checks and `beta-build.sh` expect a faBolus checkout at `../faBolus`.
- Keep the confirm deliberate: at least two distinct, sustained actions, in sync between the touch and
  button flows in `source/app/BolusViews.mc`.
- A dosing change (the calculator, the bolus request, its fields) gets extra review. The phone
  recomputes the dose and refuses one that differs from the watch's estimate; keep the watch's preview
  and request in step with that.
- Say what was tested on a watch and what only in the simulator.
