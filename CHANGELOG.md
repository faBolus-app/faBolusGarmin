# Changelog

Notable changes to faBolusGarmin. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

faBolusGarmin has no version of its own: it moves with the faBolus app. The watch's Details screen shows
`App: <version> · <commit>`. The version is faBolus's `MARKETING_VERSION`, kept in step by
`scripts/check-version-sync.sh`, which compares it with faBolus at `contract/PIN`. The commit is written
at build time into the git-ignored `source/generated/AppRevision.mc` by `scripts/stamp-revision.sh`, with
a trailing `+` when the tree had uncommitted changes. A build without the stamp doesn't compile, so a binary is never stamped with the
wrong tree.

## [Unreleased]

### Added

- The clock screen shows what the phone chose around the time and glucose, in up to eight places: values from the
  phone's status (reservoir, pump battery with charging, active insulin, basal, Control-IQ, the last bolus, sensor
  time, alerts, the link and more) and the watch's own (battery, heart rate, steps, date, seconds and more), each as
  an icon, a value or both, with a circle that fills with its level. A battery's and the cartridge's pictures fill and
  drain with it too, with a bolt while charging. It reads the config's `clock` and the status's
  `reservoir.fullMU`, `reservoir.low` and `cgmSession.endsAt`; without them the screen is as before, with the date
  alone. A value past the phone's window shows "--" and a dashed circle, never a level. A choice this watch doesn't
  know leaves its place empty and keeps the rest of the config. The time and glucose keep their size. No new permission.
- The clock screen can be analog (the config's `clock.analog`): five hand styles, five dials or no ticks, a second
  hand or none, and the glucose as a number or as a dial of its own on the chart's scale. The hands are solid and go over the glucose
  and the places, so one can hide a value for a while; the other screens show it. Without the field the time is
  digital.
- The date at the top of the analog clock can be one line of larger text with no circle, such as MON 23 (the place's
  style `line`).
- On the analog clock with no ticks, the places, the glucose and its dial sit further out, in the room the ticks would
  take. With nothing chosen for the bottom place, a bolus included, the glucose sits lower still.
- The clock screen can show a bolus (the config's `clock.bolus`): a drop at the place chosen for it fills with what's
  delivered, in place of what that place shows. For 3 minutes after one sent from the watch its mark says how it ended,
  the check only when the phone says it was delivered. A tap on it opens the bolus screen, where Cancel is. With
  `bolus.afterSend` the watch goes to the clock screen once a bolus is sent, while the clock is one of its screens and
  shows the bolus. Without the fields both are as before.
- A bolus on a pump with no screen of its own (a Mobi), once the phone's build delivers to one. Its CGM
  reading says "CGM not checked" and the dose is carbs only. From the confirm screen an extended bolus can be
  chosen (the share now and how long the rest takes, only from what the phone's rules allow), and the confirm then
  shows that split for the 1-2-3; the phone refuses any other split. An extended bolus shows as going, with how
  long it has left and its Cancel, all through its later part. When a bolus's outcome is unknown, the bolus
  button says "Review last bolus": the review shows what faBolus sent beside the pump's last bolus and active
  insulin, read just then, and clears the block while that reading is under two minutes old. On such a pump the
  watch's own words point to faBolus, never to the pump. Cancel is offered there whenever the phone blocks a
  bolus for one that may be going, beside the review when the outcome is unknown; and where the phone allows a
  bolus during an extended bolus's later part, the button is Bolus beside Cancel. The app tells the phone it
  handles such a pump (`noScreenPump` on its poll and every bolus request); the phone refuses one to an older
  watch app.
- An alert repeating on the phone until acknowledged (a pump with no screen of its own, or an unknown bolus
  outcome) must be answered: its card closes only by its button, Clear: where the watch may clear it, that
  acknowledges it too; else it sends the contract's `alertAction` `acknowledge` and stops the phone's repeat and
  alarm, and the alert stays listed while it holds. A tap, a swipe or BACK does
  nothing there, and no hint shows. The button closes the card even with the phone out of reach, saying so.
  The bolus's Cancel is never behind it: while a bolus goes or may start, or over the bolus entry, confirm or
  request screen, BACK or a swipe closes it ("swipe to the bolus"), sending nothing, and the alert stays
  listed and repeating on the phone.
- The phone's missed-meal alert reaches the watch with its actions. Its card has one Bolus button, which
  opens the watch's own bolus entry (or goes back to one the card came up over, keeping what was dialed);
  a swipe or BACK dismisses it. Either answer is sent as the contract's `alertAction`, and the phone
  withdraws the alert. The alert never doses: the bolus is confirmed like any other.
- The confirmations the phone asks before a dose (too many boluses, the maximum hourly bolus, low
  insulin) are asked on the watch's request screen. Going on arms the same dose for the 1 → 2 → 3 (or the
  holds) again, never sending by itself, and the new request names what was confirmed.
- From 70 mg/dL up, when a correction changes the dose, the watch asks before arming: "Add a correction?"
  above the target, "Reduce the bolus?" below it, each answer naming the whole dose it gives. A stale
  reading is asked about the same way. With no reading, one too old to include, or one the pump cautions
  against, the dose is carbs only and nothing is asked. The confirm screen shows the dose's split.
- With carbs off on the pump, the calculator takes the food as insulin units ("Food"), and the request
  carries it as `foodMU` in place of carbs.
- The app draws its own banner over every screen in place of the system toast: a note goes after 3
  seconds, and a warning ("Stop it on the pump") stays until a press closes it, a press that does nothing
  else. Most results show on the screen itself instead.
- A suspended pump shows on the main screens: the bolus button says "Suspended", or a chip says "Pump
  suspended", and the bolus entry says so above the number.
- The glucose chart draws dots or a line, as the phone's plot style says (the config's
  `glucose.plotStyle`).
- Opening the app, a tap, a swipe or a button press is reported with the next poll (`userActed`), which the
  phone sends a pump that tracks it as an interaction (a Mobi's Auto-Off timer). Staying open or refreshing
  never is, and the background service's poll never says it.
- The phone's Tia mode (Settings → Bolus & entry, off by default) reaches the watch as the config's
  `bolus.oddCarbs` (`down` or `up`). On, the carb dial takes only odd amounts or none: the step's
  multiples, an even one a gram down or up, so a 5 g step dials 5, 9, 15, 19 rounding down. A pre-fill that
  arrives even starts odd. An unknown rounding refuses the config; a config without the field is off.
- The phone's Auto-accept corrections (Settings → Bolus & entry, off by default) reaches the watch as the
  config's `bolus.autoAcceptCorrection`. On, the watch doesn't ask "Add a correction?" / "Reduce the
  bolus?": the dose screen shows the corrected dose with "Correction added (auto)" or "Bolus reduced
  (auto)", and the confirm screen shows its split. A stale or flagged reading, a BG under 70 and no reading
  are as before. A config without the field is off.
- Details shows a temp rate set on the pump, with its percent ("Basal 1.20/3.00 U/hr · 40% · Temp 150%"),
  and Basal-IQ's stop for a predicted low ("Basal: Basal-IQ suspended"), which isn't the pump's suspension:
  a bolus still goes. The basal complication says "Temp" or "Basal-IQ off" for them.
- Details rows for when the CGM sensor started and was last calibrated, each left out while unknown.
- Ages of a day or more read in days ("3d ago").
- The phone's "Bolus limits not checked" confirmation (the pump's hourly bolus count couldn't be read) is
  asked on the watch, with the phone's words, and confirmed as its own kind, never as the max hourly bolus
  confirmation.
- The watch notices when the phone's messages arrive but its own don't reach the phone, which a sideload
  once left until the watch was restarted. Four asks the phone always answers (a bolus request and its
  resends, or a poll asking for the chart) going unanswered, while the phone's statuses keep coming 45 s
  and more after the first, means the phone can't hear the watch. With bolusing on, the bolus button then
  says "Restart watch: phone can't hear", and a request on its way says to restart the watch (and,
  once there's no answer, to check the pump). Any answer from the phone clears it. A poll keeps asking for
  the chart until it arrives, so a lost one is asked again. The phone's Settings → Watch → Say when the
  phone can't hear the watch, off, mutes the notice and the hold (the config's `bolus.muteOneWayNotice`;
  absent shows it).

### Changed

- After a gap the watch asks only for the readings it missed and joins them to its chart, rather than take the whole chart
  again, and asks again while the phone is still reading them; it takes the whole one when it holds none and every six hours. A chart's points come one number each, half the
  size. The phone must be updated with it: an older faBolus's chart doesn't read.
- The clock screen's icons for active insulin, bolus, basal, stopped insulin, the cartridge, Control-IQ and the sensor are the
  ones the phone and the Mac use. Stopped insulin and Basal-IQ's pause no longer share one, and Control-IQ has one for off.
- The app's own icon is the phone's.
- The calculator corrects from a reading of 20 to 600 mg/dL, as the phone's does; outside that range a
  calculated dose is carbs only.
- A cancel shows as in hand ("Cancelling") for up to 180 s, the phone's worst case, or until the bolus
  stops, and after 5 s with the bolus still going the screen says to use the pump.
- An alert card whose alert leaves the phone's status says "Cleared" and closes itself. With the app
  closed, the background service posts one notification naming every alert, since each Connect IQ
  notification replaces the one before.
- An alert card's button says Clear on every pump, the word the phone uses, instead of Clear on pump, Dismiss or
  Acknowledge. Only the missed-meal alert, which clears nothing, is still dismissed.
- With the app closed, a new alert's notification is posted before the complication is updated, so nothing the
  complication does can delay or lose it. The five-minute background run also puts back the registration that lets
  the phone's messages wake the app, should it ever be gone.
- Headlines and notes no longer end in "…" (Sending, Starting, Delivering, Clearing, Checking phone). On a
  touch watch the bolus screens' hints say "swipe to cancel", "swipe to change" or "swipe to exit", as the
  alert cards say swipe; a button watch still says BACK.
- A card with Clear shows no "tap to close", and a tap beside the button does nothing; BACK or a
  swipe still closes it without clearing. A card with nothing to act on (Pump disconnected) keeps "tap to
  close".
- A malfunction from a pump with no screen shows a short text the card has room for, with the support
  number ("Pump stopped. Call Tandem: 1-877-801-6901"); the phone shows the whole text.
- Once a bolus request reaches the phone, the watch goes back to the bolus screen rather than staying on
  the confirm. The chip over the bolus button, where the reading's age was, says what the request is
  doing, with the dose ("Sending 2.00 U", "Starting 2.00 U", "Delivering 2.00 U"), and the reading's age
  moves above the number meanwhile. The button is Cancel until the bolus ends. Then the button is Bolus
  again, and the chip says how it ended ("Delivered 2.00 U", "Stopped · 0.40 U delivered") for a minute
  before the reading's age comes back to it. The bolus-only screen shows the same line above its button,
  and a bolus started on the phone shows there too. A refusal, a failure, the phone's request to confirm,
  no answer, or an unknown outcome brings the request's screen back with a buzz, with its reason (now up
  to three lines) and Go on. A request cancelled before it started just says "Cancelled". The Cancel button says "Not stopped yet. Use the pump" when a cancel has had
  no answer for 5 seconds, and "Restart watch: phone can't hear" (shortened so it fits the button) when
  the phone can't hear the watch. A request that couldn't go out stays on the confirm, as before.
- The glucose chart draws a reading above its ceiling or below its floor at that edge as a ring, not a dot,
  so it can't pass for a reading at the edge. The phone's plots do the same.

### Fixed

- The trend arrow is level with the middle of the glucose number, where it sat a few pixels low.
- The bolus button no longer stays on "No reply from faBolus" until it's pressed. After a few lost polls the watch
  waited up to two minutes to ask again, while a press asked at once. With the phone in Bluetooth reach it now asks
  at least about every 30 s, and it keeps its usual 15 s until the phone has been silent for a minute, so two lost
  polls no longer close the button. With the phone away the wait still grows to two minutes. Chart asks a silent
  phone didn't answer no longer count towards "Restart watch: phone can't hear", which could show as it came back.
- The Details screen's connection line, "Phone not connected" among them, no longer has its ends cut off by the round
  screen. A row too long for its height is drawn smaller too.
- With the app left open while the phone is out of reach, the chart asks for the readings it missed once the phone is
  back, rather than keep a gap until the app is opened again. A reading the phone places again a few seconds apart is
  held once.
- After an app update, the watch asks the phone for its config again rather than keep the earlier build's
  reading of it.
- A phone heard from in the last minute counts as reachable even when the watch's Bluetooth flag says it
  isn't, and the app polls at once when the phone comes back in reach. Opening the bolus entry asks the
  phone for a fresh status.
- The background service no longer ends when the watch wakes it for a phone message and hands it none, which lost
  the alert that woke it until the next five-minute run. It asks the phone again at once, as does the open app.
- The Details screen shows only the rows chosen on the phone (the config's `detailRows`). The alert count and
  the app's version were always added at the end; both are now rows to move or remove. With a phone app from
  before the field they show as they did.
- A bolus started from an alert card's Bolus closes back to what the card came up over once sent: the
  bolus screen, rather than putting a second one over it (leaving took two BACKs), or another alert card,
  rather than burying it under a new bolus screen. Cards that come up together count the one before as
  under them.
- A status Connect IQ held while the app was closed is no longer shown or used as current when it's handed
  over: a value's age is the older of the phone's view plus the time since it arrived, and the watch's clock
  less when it was measured. A status sent before the one held never replaces it, however late it arrives,
  unless it's current by the watch's clock and the one held was sent ahead of it (the phone's clock put
  right). A stored status ages the same way after a reload, by uptime as well as the wall clock.
- Only a status, bolus outcome or chart counts as hearing from the phone, and only when the phone sent it
  within the last minute, so a queued old message can't open the bolus button. A config or dismiss result,
  which carries no send time, no longer counts. With the watch's clock more than about 30 s fast the button
  can close between messages ("No reply from faBolus"), and more than about 90 s fast it stays closed.
- The phone counts as answering only while both the wall clock and uptime say it was heard within a minute;
  with the clock stepped back (set from the phone), uptime alone decides, so a stepped-back clock neither
  keeps a silent phone live nor refuses the statuses of a talking one.
- The app registers for phone messages again with every poll and whenever the background service has run,
  so a missed registration can't leave the app hearing nothing until it restarts.
- The background service polls whatever the watch's Bluetooth flag says, which can say no phone while the
  phone's messages arrive.
- The background service doesn't post a notification for an alert the app has already shown, unless it
  cleared and came back since. An alert that clears and comes back buzzes once, whichever of the app and
  the service sees it leave and return.
- A value whose age can't be told (after a restart with the watch's clock behind when it arrived) is shown
  marked old ("old", "(old)"), or hidden when old readings are, and never used for a correction.
- A yes to including a stale reading lapses once the reading is too old to include, and when the confirm
  is left or Deliver is pressed again, so the dose can't carry an old correction while the screen says
  "Stale CGM: carbs only".
- Carbs only, chosen for one reading, is asked again when a new reading arrives during the confirm, rather
  than sending the old reading and being refused as "Dose changed".
- With only one of the correction question's doses over the limit, the question is still asked and the
  other can be sent; the half over the limit says so. With Auto-accept corrections on, a corrected dose over
  the limit is over the limit as before.
- Cancel stays on the button whenever a bolus is shown going; when the status showing it is old and the
  phone silent, the button says so, and a press sends the cancel, asks the phone and says it may not reach
  the phone and to stop the bolus on the pump, instead of "Cancel sent".
- The calculator's "no bolus" messages are chosen from the total before rounding down, as on the phone.

## [v0.4.0] — 2026-11-01

The watch app rebuilt for the new faBolus phone app, faBolus 0.4.0.

### Changed

- The watch speaks protocol version 2, from the contract vendored in `contract/` at the faBolus commit in
  `contract/PIN`. A message of another version shows "Update faBolus on phone" or "Update the watch app"
  and is never read.
- The phone sends the watch's settings in a config message: screen order, the default screen, Details
  rows, chart ranges and bounds, complication slots, and the bolus and freshness windows the phone
  enforces.
- Every value carries its measurement time, and ages out on the phone's freshness windows. A stale
  complication shows no number and `--`.
- One alert card per pump alert, with Clear only once the pump has accepted a clear from the phone.
- A cancel stops the bolus request's resends, and the watch shows "Cancelling…" while the phone works on it.
- A bolus request is stamped with the watch's estimate of the phone's clock.
- The whole app passes Connect IQ strict type-checking.

### Added

- An optional "Last auto-correction" Details row.
- Optional names on the complications ("IOB 1.25"), off by default.

### Removed

- The bolus passcode. The 1 → 2 → 3 confirm, the read-only switch and the phone's checks remain.
- The analog clock face and the complication display setting. The clock screen is digital.
- The second build for a public store listing. There's one build, which you sideload or upload as your own
  private beta, and the watch calls it "faBolus".

## Before v0.4.0

An earlier watch app, for the earlier phone app, isn't part of this repository.
