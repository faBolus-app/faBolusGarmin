> [!CAUTION]
> faBolusGarmin is experimental, in-development software. It is not a medical device and not FDA-cleared.
> It is for experimental and demonstration use and is not medical advice: check every value against your
> pump and your clinician. If you build or use it, you assume all responsibility.

# faBolusGarmin

The Garmin Connect IQ watch app for [faBolus](https://github.com/faBolus-app/faBolus), an iPhone app for
Tandem insulin pumps (the t:slim X2 and the Tandem Mobi). The watch shows the glucose and pump status the
phone sends it, and asks the phone to bolus, cancel a bolus, or answer a pump alert. It never talks to the
pump: the phone is the only thing connected to it, and it checks every request.

**Supported device:** the Garmin **Venu 3S**, the one device in the manifest and the one tested on
hardware. The app picks touch or button input at runtime, so another watch is mostly a manifest entry;
see [CONTRIBUTING.md](CONTRIBUTING.md#add-support-for-another-garmin-device).

> [!NOTE]
> faBolusGarmin is an independent, open-source project. It is not affiliated with Tandem Diabetes Care,
> Dexcom or Garmin.

## What it does

The phone chooses which screens the watch shows, their order and the one it opens on. The user guide,
faBolus's [Garmin watch](https://fabolus.org/remotes/garmin/) page, describes each one.

- **Status.** Glucose with its trend and age, a glucose chart, active insulin, reservoir, battery, basal
  and the other rows the phone picks for the Details screen, and the app's glance. A value past the
  phone's freshness window is marked old or shown as `--`, never as current.
- **Bolus.** A units or carbs entry with a preview from the watch's own calculator, then a deliberate
  confirm: tap **1 → 2 → 3** on a touch watch, or hold UP then START on a button watch. Questions the
  phone asks before a dose (whether to add a correction, whether to use a stale reading, its bolus-limit
  and low-insulin checks) are answered on the watch. While a bolus runs, the bolus screen shows its
  progress and offers Cancel.
- **Clock screen.** The time, digital or analog, with glucose and up to eight values the user places
  around it. It can show a bolus as a drop that fills as it is delivered, and the watch can go there once
  a bolus is sent.
- **Alerts.** One card per pump alert. The watch can clear an alert the pump lets a remote clear, and
  acknowledge one the phone repeats until it is answered (a Mobi's alarms, or an unknown bolus outcome).
  The phone's missed-meal alert offers Bolus, which opens the watch's own entry, or a swipe to dismiss it.
  With the app closed, a background service posts a notification for a new alert.
- **Tandem Mobi.** A pump with no screen of its own. It doesn't report its CGM's state, so a calculated
  dose is carbs only, with no correction from the reading. The watch offers an extended bolus within the
  pump's rules. When a bolus's outcome is unknown, a review shows what faBolus sent beside the pump's last
  bolus and active insulin, read just then, and the user can clear the block while that reading is under
  two minutes old.
- **Tia mode.** A phone setting, off by default, under which the carb entry takes only odd amounts.
- **Complications.** Glucose and three pump values the phone assigns, for any watch face that shows
  complications. A stale value is published as `--` with no number.
- **Banner.** The app's own notes and warnings, drawn over the current screen in place of the system toast.

## How it fits together

The watch and the phone speak protocol version 2. It is defined in faBolus's
`Packages/RemoteProtocol/contract/` and vendored here in [`contract/`](contract/README.md) at the faBolus
commit in `contract/PIN`. The phone sends status, the watch's settings (config), glucose history and each
bolus request's outcome. The watch sends polls, bolus requests, cancels, alert clears and answers, and a
Mobi's unknown-outcome review. A message of another protocol version is shown as "update" and never read.

The phone decides every dose. A request must be recent and is acted on at most once. For carbs, the phone
works the dose out again from the pump's latest values and refuses it if it differs from the watch's
estimate, so the watch's calculator is only a preview, tested against the same rows as the phone's. The
pump's own limits govern. [`docs/SECURITY.md`](docs/SECURITY.md) lists the controls and the one open
hardening item.

The code is in `source/app/`. Each state module is the only writer of its stored keys: `Link` (the phone
link: polling, backoff, resends), `Wire` (messages), `Inbound` (dispatch), `Status`, `Prefs` (the
phone's config), `History`, `Alerts`, `BolusFlow` (a bolus request and its outcome), `Calculator`,
`Extended` and `OddCarbs` (the extended-bolus and Tia mode rules) and `Review` (a Mobi's unknown
outcome). The screens are in the `*Views.mc` files, with `ClockPlaces`, `ClockFace` and `ClockBolus` for
the clock screen and `Banner` over all of them. `BgService` and `BgComplication` run while the app is
closed, and `FaBolusGlanceView` is the glance. The entry point is `FaBolusApp`.

## Build and test

You need the [Connect IQ SDK](https://developer.garmin.com/connect-iq/sdk/) (9.2.0) and a Garmin
developer key. `./scripts/check.sh` runs every gate. Its `build` gate is `./scripts/build-and-test.sh`,
which compiles every jungle, fails on any compiler warning and runs the unit suite in the simulator. Run
`./scripts/setup.sh` once per clone so a pre-push hook runs the gates.

By hand, with the SDK's `bin/` on your PATH and your key in the repository as `developer_key.der`
(git-ignored; `build-and-test.sh` looks for it there, and `CIQ_KEY=<path>` points it elsewhere):

```sh
./scripts/stamp-revision.sh   # the commit the watch's Details screen shows; the build fails without it
monkeyc -f monkey.jungle -o bin/faBolus.prg -y developer_key.der -d venu3s
```

Unit tests, with the simulator running (`connectiq`):

```sh
./scripts/gen-test-resources.sh   # turns contract/ into the suite's resources
monkeyc -f test.jungle -o bin/faBolusGarmin-test.prg -y developer_key.der -d venu3s --unit-test
monkeydo bin/faBolusGarmin-test.prg venu3s -t
```

Copy `bin/faBolus.prg` to `GARMIN/APPS` on the watch, or publish it to your own account as a private beta
with `./scripts/beta-build.sh`. [`docs/BUILDING.md`](docs/BUILDING.md) covers both, and faBolus's
[Garmin watch build guide](https://fabolus.org/build/garmin-build/) walks through it step by step.

## Documentation

- [CONTRIBUTING.md](CONTRIBUTING.md): how to contribute, add a device, or change the contract.
- [CHANGELOG.md](CHANGELOG.md): what changed in each release.
- [docs/BUILDING.md](docs/BUILDING.md): sideload, private beta and release builds.
- [docs/SECURITY.md](docs/SECURITY.md): the remote-bolus threat notes.
- [contract/README.md](contract/README.md): the phone↔remote protocol (vendored from faBolus).
- [docs/SBOM.md](docs/SBOM.md) and [docs/THIRD_PARTY.md](docs/THIRD_PARTY.md): components and their licenses.

## Related

- [faBolus](https://github.com/faBolus-app/faBolus): the iPhone app, and the contract this watch app
  speaks. Its [How it works](https://fabolus.org/architecture/) page
  explains how the phone and its remotes fit together.
- [TandemKit](https://github.com/faBolus-app/TandemKit): the pump protocol library the phone uses.

## License and trademark

The code is MIT-licensed (see [LICENSE](LICENSE)). **faBolus™** is a trademark of Zev Granowitz; the
license covers the source code, not the name or branding. See [NOTICE.md](NOTICE.md) and
[docs/THIRD_PARTY.md](docs/THIRD_PARTY.md).
