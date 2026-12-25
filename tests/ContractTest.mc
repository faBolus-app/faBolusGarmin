using Toybox.Lang;
using Toybox.Test;

// Every golden fixture, as the phone's Swift wrote it: the ones the phone sends read into the values they
// carry, and the ones the watch sends are built exactly. contract/ is faBolus's at contract/PIN.
(:typecheck([disableBackgroundCheck, disableGlanceCheck]))
module ContractTest {
    const NOW = Support.NOW;

    // A temp rate set on the pump, with its percent, and the CGM session's start and last calibration.
    (:test)
    function aTempRateAndTheSessionTimesRead(logger as Test.Logger) as Lang.Boolean {
        Support.fresh();
        Test.assert(Status.accept(Support.payloadOf(Rez.JsonData.fixture_status_temp_rate), NOW));
        Test.assert(Status.tempRate() && !Status.basalSuspended() && !Status.basalIQSuspended());
        Support.eq(Status.field("basal", "tempPercent"), 150);
        Support.eq(DetailsView.row("maxBasal", NOW), "Basal 1.20/3.00 U/hr · 40% · Temp 150%");
        Support.eq(DetailsView.row("sensorStarted", NOW), "Sensor started: 3d ago");
        Support.eq(DetailsView.row("lastCalibration", NOW), "Last calibration: 5h ago");
        return true;
    }

    // A suspended pump says so on either pump, marked old once the read is, and in the Basal row even where the
    // pump's maximum isn't read. The bolus button says it in place of a ready Bolus; where the button says
    // something else (a Cancel) or there's none, a chip does. Basal-IQ's stop is not a suspension.
    (:test)
    function aSuspendedPumpSaysSo(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        var p = Support.status({ "basal" => { "suspended" => true, "at" => NOW - 60 } });
        p.remove("maxBasal");
        Test.assert(Status.accept(p, NOW));
        Support.eq(Screens.suspendedText(NOW, false), "Pump suspended");
        Support.eq(Screens.suspendedOnButton(NOW), "Suspended");
        Support.eq(Screens.suspendedChip(NOW, true), null);
        Support.eq(Screens.suspendedChip(NOW, false), "Pump suspended");
        // The pump refuses it, but the watch doesn't block it: the entry opens and says so.
        Support.eq(BolusFlow.startBlock(NOW), null);
        Support.eq(DetailsView.row("maxBasal", NOW), "Basal: suspended");
        var old = NOW + Prefs.pumpStatusStaleSeconds();
        Support.eq(Screens.suspendedText(old, false), "Pump suspended (old)");
        Support.eq(Screens.suspendedText(old, true), "Suspended (old)");
        Test.assert(Status.accept(Support.status({ "basal" => { "suspended" => true, "at" => NOW - 60 }, "pumpScreen" => false }),
                                  NOW + 1));
        Support.eq(Screens.suspendedText(NOW + 1, false), "Pump suspended");
        // A bolus going (as the status says, though a suspension stops it): the button is its Cancel.
        var delivering = Support.payloadOf(Rez.JsonData.fixture_status_delivering);
        Test.assert(Status.accept(delivering, NOW + 2));
        Test.assert(Status.basalSuspended());
        Support.eq(Screens.suspendedOnButton(NOW + 2), null);
        Support.eq(Screens.suspendedChip(NOW + 2, true), "Pump suspended");
        Test.assert(Status.accept(Support.payloadOf(Rez.JsonData.fixture_status_basal_iq), NOW + 3));
        Support.eq(Screens.suspendedText(NOW + 3, false), null);
        Test.assert(Status.accept(Support.payloadOf(Rez.JsonData.fixture_status), NOW + 4));
        Support.eq(Screens.suspendedText(NOW + 4, false), null);
        return true;
    }

    // Basal-IQ's stop shows as its own, never as the pump's suspension, and a session with no calibration
    // leaves that row out.
    (:test)
    function aBasalIQSuspensionReads(logger as Test.Logger) as Lang.Boolean {
        Support.fresh();
        Test.assert(Status.accept(Support.payloadOf(Rez.JsonData.fixture_status_basal_iq), NOW));
        Test.assert(Status.basalIQSuspended() && !Status.basalSuspended() && !Status.tempRate());
        Support.eq(DetailsView.row("maxBasal", NOW), "Basal: Basal-IQ suspended");
        Support.eq(DetailsView.row("sensorStarted", NOW), "Sensor started: 1d ago");
        Support.eq(DetailsView.row("lastCalibration", NOW), null);
        return true;
    }

    (:test)
    function statusReads(logger as Test.Logger) as Lang.Boolean {
        Support.fresh();
        Test.assert(Status.accept(Support.payloadOf(Rez.JsonData.fixture_status), NOW));
        Support.eq(Status.sentAt(), NOW);
        Support.eq(Status.pumpLink(), "connected");
        Support.eq(Status.glucose(), 142);
        Support.eq(Status.trend(), "up45");
        Test.assert(!Status.glucoseFromBackup());
        Support.eq(Status.ageOf("glucose", NOW), 80);
        Support.eq(Status.field("iob", "mU"), 1250);
        Support.eq(Status.ageOf("iob", NOW), 20);
        Support.eq(Status.field("reservoir", "mU"), 143500);
        Support.eq(Status.field("battery", "percent"), 72);
        Test.assert(!Status.charging());
        Test.assert(!Status.basalSuspended());
        Support.eq(Status.field("basal", "mUPerHour"), 850);
        Support.eq(Status.field("lastBolus", "mU"), 3200);
        Support.eq(Status.field("calculator", "carbRatioMg"), 7500);
        Support.eq(Status.field("calculator", "isf"), 40);
        Support.eq(Status.field("calculator", "target"), 110);
        Support.eq(Status.field("calculator", "maxBolusMU"), 25000);
        Test.assert(Status.controlIQEnabled());
        Support.eq(Status.field("maxBasal", "mUPerHour"), 3000);
        Support.eq(Status.ageOf("lastAutoCorrection", NOW), 2700);
        Test.assert(Status.canBolus());
        Support.eq(Status.blockReason(), null);
        Support.eq(Status.remoteLimit(), 10000);
        Support.eq(Status.activeBolus(), null);
        var alerts = Status.alerts();
        Support.eq(alerts.size(), 2);
        var first = alerts[0] as Lang.Dictionary;
        Support.eq(first["id"] as Lang.Object?, "pump.alert.2");
        Test.assert(Alerts.dismissable(first));
        Test.assert(!Alerts.dismissable(alerts[1] as Lang.Dictionary));
        Support.eq(Status.revision(), Wire.text(Support.payloadOf(Rez.JsonData.fixture_config), "revision", ""));
        return true;
    }

    (:test)
    function minimalStatusReads(logger as Test.Logger) as Lang.Boolean {
        Support.fresh();
        Test.assert(Status.accept(Support.payloadOf(Rez.JsonData.fixture_status_minimal), NOW));
        Support.eq(Status.pumpLink(), "connecting");
        Support.eq(Status.glucose(), null);
        Support.eq(Status.ageOf("glucose", NOW), null);
        Test.assert(!Status.canBolus());
        Support.eq(Status.blockReason(), "pumpNotConnected");
        Support.eq(Status.alerts().size(), 0);
        return true;
    }

    (:test)
    function deliveringStatusReads(logger as Test.Logger) as Lang.Boolean {
        Support.fresh();
        Test.assert(Status.accept(Support.payloadOf(Rez.JsonData.fixture_status_delivering), NOW));
        Support.eq(Status.glucose(), 38);
        Test.assert(Status.glucoseFromBackup());
        Support.eq(Status.trend(), null);
        Support.eq(Status.ageOf("glucose", NOW), 900);
        Test.assert(Status.basalSuspended());
        Support.eq(Status.blockReason(), "bolusInProgress");
        var active = Status.activeBolus() as Lang.Dictionary;
        Support.eq(active["requestedMU"] as Lang.Object?, 4000);
        Support.eq(active["deliveredMU"] as Lang.Object?, 1250);
        Support.eq(active["startedAt"] as Lang.Object?, NOW - 30);
        // A bolus the pump is delivering can always be cancelled from the watch.
        Test.assert(BolusFlow.canCancel());
        return true;
    }

    // The Details rows are the ones the phone lists and nothing else: the alert count where it was put, and the
    // app's version gone. An empty list shows none, and a row this watch doesn't know refuses the config.
    (:test)
    function detailRowsAreTheUsersOwn(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        Test.assert(Prefs.accept(Support.payloadOf(Rez.JsonData.fixture_config_detail_rows), NOW));
        Test.assert(Support.same(Prefs.details(), ["iob", "alerts", "maxBasal"]));
        var rows = DetailsView.rows(NOW);
        Support.eq(rows.size(), 3);
        Support.eq(rows[1], "Alerts: 2");
        var none = Support.payloadOf(Rez.JsonData.fixture_config_detail_rows);
        none["detailRows"] = [];
        Test.assert(Prefs.accept(none, NOW));
        Support.eq(DetailsView.rows(NOW).size(), 0);
        var bad = Support.payloadOf(Rez.JsonData.fixture_config_detail_rows);
        bad["detailRows"] = ["iob", "weather"];
        Test.assert(!Prefs.accept(bad, NOW));
        // A phone from before the field: the two after its own rows, as always.
        Test.assert(Prefs.accept(Support.payloadOf(Rez.JsonData.fixture_config), NOW));
        rows = DetailsView.rows(NOW);
        Support.eq(rows[rows.size() - 1], AppVersion.label());
        return true;
    }

    (:test)
    function configReads(logger as Test.Logger) as Lang.Boolean {
        Support.fresh();
        var p = Support.payloadOf(Rez.JsonData.fixture_config);
        Test.assert(Prefs.accept(p, NOW));
        Support.eq(Prefs.revision(), Wire.text(p, "revision", "?"));
        Test.assert(Prefs.bolusEnabled());
        Test.assert(!Prefs.readOnly());
        Support.eq(Prefs.defaultMode(), "carbs");
        Support.eq(Prefs.unitsStep(), 50);
        Support.eq(Prefs.carbStep(), 5);
        Test.assert(Support.same(Prefs.screenOrder(), ["glance", "alerts", "history", "details"]));
        Support.eq(Prefs.defaultScreen(), "glance");
        Test.assert(Support.same(Prefs.details(),
                                 ["iob", "reservoir", "battery", "cgm", "lastBolus", "carbRatio", "isf", "target", "maxBolus",
                                  "alerts", "version"]));
        Test.assert(Support.same(Prefs.chartHours(), [3, 6, 12, 24]));
        Test.assert(Support.same(Prefs.complicationSlots(), ["iob", "reservoir", "battery"]));
        Test.assert(!Prefs.complicationLabels());
        Support.eq(Prefs.iobStaleSeconds(), 300);
        Support.eq(Prefs.therapyStaleSeconds(), 900);
        Support.eq(Prefs.pumpStatusStaleSeconds(), 900);
        Support.eq(Prefs.glucoseUnit(), "mgdl");
        Support.eq(Prefs.staleSeconds(), 360);
        Support.eq(Prefs.hideDelaySeconds(), null);
        // A config without a plot style draws dots.
        Support.eq(Prefs.plotStyle(), "dots");
        Support.eq(Prefs.plotFloor(), 40);
        Support.eq(Prefs.plotCeiling(), 300);
        return true;
    }

    (:test)
    function configPlotStyleReads(logger as Test.Logger) as Lang.Boolean {
        Support.fresh();
        var p = Support.payloadOf(Rez.JsonData.fixture_config_line);
        Test.assert(Prefs.accept(p, NOW));
        Support.eq(Prefs.plotStyle(), "line");
        // A style this watch doesn't know: the whole config is refused, and the one it had stays.
        var bad = Support.payloadOf(Rez.JsonData.fixture_config_line);
        var glucose = bad["glucose"] as Lang.Dictionary;
        glucose["plotStyle"] = "bars";
        Test.assert(!Prefs.accept(bad, NOW + 1));
        Support.eq(Prefs.plotStyle(), "line");
        return true;
    }

    (:test)
    function configAutoAcceptCorrectionReads(logger as Test.Logger) as Lang.Boolean {
        Support.fresh();
        // Absent: off, so the question is asked.
        Test.assert(Prefs.accept(Support.payloadOf(Rez.JsonData.fixture_config), NOW));
        Test.assert(!Prefs.autoAcceptCorrection());
        Test.assert(Prefs.accept(Support.payloadOf(Rez.JsonData.fixture_config_auto_correction), NOW));
        Test.assert(Prefs.autoAcceptCorrection());
        // Anything but a boolean: the whole config is refused, and the one it had stays.
        var bad = Support.payloadOf(Rez.JsonData.fixture_config_auto_correction);
        var bolus = bad["bolus"] as Lang.Dictionary;
        bolus["autoAcceptCorrection"] = "yes";
        Test.assert(!Prefs.accept(bad, NOW + 1));
        Test.assert(Prefs.autoAcceptCorrection());
        return true;
    }

    (:test)
    function configMuteOneWayNoticeReads(logger as Test.Logger) as Lang.Boolean {
        Support.fresh();
        // Absent: not muted, so the notice shows.
        Test.assert(Prefs.accept(Support.payloadOf(Rez.JsonData.fixture_config), NOW));
        Test.assert(!Prefs.muteOneWayNotice());
        Test.assert(Prefs.accept(Support.payloadOf(Rez.JsonData.fixture_config_mute_one_way), NOW));
        Test.assert(Prefs.muteOneWayNotice());
        // Anything but a boolean: the whole config is refused, and the one it had stays.
        var bad = Support.payloadOf(Rez.JsonData.fixture_config_mute_one_way);
        var bolus = bad["bolus"] as Lang.Dictionary;
        bolus["muteOneWayNotice"] = 1;
        Test.assert(!Prefs.accept(bad, NOW + 1));
        Test.assert(Prefs.muteOneWayNotice());
        return true;
    }

    (:test)
    function historyReads(logger as Test.Logger) as Lang.Boolean {
        Support.fresh();
        Test.assert(History.accept(Support.payloadOf(Rez.JsonData.fixture_history)));
        Support.eq(History.times().size(), 6);
        Support.eq(History.values()[5] as Lang.Object?, 142);
        Support.eq(History.times()[5] as Lang.Object?, NOW - 1500 + 5 * 300);
        // And one with only the last two, joined to the first four.
        History._at = History._at.slice(0, 4);
        History._mgdl = History._mgdl.slice(0, 4);
        Test.assert(History.accept(Support.payloadOf(Rez.JsonData.fixture_history_after)));
        Support.eq(History.values(), [118, 121, 127, 133, 138, 142]);
        return true;
    }

    // The outcomes, applied to the request they name; a later message that would move it back is ignored.
    (:test)
    function outcomesRead(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        BolusFlow._id = "1793534390-7-118220";
        BolusFlow._msg = {};
        BolusFlow._state = "sending";
        Test.assert(BolusFlow.onOutcome(Support.payloadOf(Rez.JsonData.fixture_bolusOutcome_delivering), NOW));
        Support.eq(BolusFlow.state(), "delivering");
        Support.eq(BolusFlow.requestedMU(), 4000);
        Test.assert(BolusFlow.onOutcome(Support.payloadOf(Rez.JsonData.fixture_bolusOutcome_delivered), NOW));
        Support.eq(BolusFlow.state(), "delivered");
        Support.eq(BolusFlow.deliveredMU(), 4000);
        Test.assert(!BolusFlow.onOutcome(Support.payloadOf(Rez.JsonData.fixture_bolusOutcome_delivering), NOW));
        Support.eq(BolusFlow.state(), "delivered");
        // The failure names another request.
        Test.assert(!BolusFlow.onOutcome(Support.payloadOf(Rez.JsonData.fixture_bolusOutcome_failed), NOW));
        BolusFlow._id = "1793534390-8-120004";
        BolusFlow._state = "sending";
        Test.assert(BolusFlow.onOutcome(Support.payloadOf(Rez.JsonData.fixture_bolusOutcome_failed), NOW));
        Support.eq(BolusFlow.state(), "failed");
        Support.eq(BolusFlow.text(), "Remote control is turned off — remotes are read-only.");
        Support.eq(BolusFlow.headline(NOW), "Not delivered");
        Test.assert(!BolusFlow.confirmable(NOW));
        return true;
    }

    // The phone asks for confirmations before the dose goes: the watch arms the same dose again with them,
    // the user confirms it as before, and the new request names them. Nothing is sent until then.
    (:test)
    function aDoseToConfirmIsSentAgainWithWhatWasConfirmed(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        BolusFlow.mode = "units";
        BolusFlow.unitsMU = 4000;
        Test.assert(BolusFlow.arm(NOW));
        Test.assert(BolusFlow.send(NOW));
        var first = BolusFlow.requestId() as Lang.String;
        var p = Support.payloadOf(Rez.JsonData.fixture_bolusOutcome_confirm);
        p["requestId"] = first;
        Test.assert(BolusFlow.onOutcome(p, NOW + 2));
        Support.eq(BolusFlow.state(), "failed");
        Support.eq(BolusFlow.headline(NOW + 2), "Confirm");
        Support.eq(BolusFlow.text(), "Too many boluses: the pump may not track IOB. Low insulin: 4.00 U left.");
        Test.assert(BolusFlow.confirmable(NOW + 2));
        var sentBefore = Link.testSent.size();
        Test.assert(BolusFlow.armConfirmed(NOW + 3));
        Support.eq(Link.testSent.size(), sentBefore);
        Support.eq(BolusFlow.armedDose(), 4000);
        Test.assert(BolusFlow.send(NOW + 4));
        var sent = Wire.payload(Support.lastSent() as Lang.Dictionary);
        Test.assert(!(sent["requestId"] as Lang.String).equals(first));
        Support.eq(sent["mU"] as Lang.Object?, 4000);
        Test.assert(Support.same(sent["confirmed"] as Lang.Object?, ["tooManyBoluses", "lowInsulin"]));
        // What was confirmed goes with that request only.
        Test.assert(!BolusFlow.confirmable(NOW + 4));
        Support.eq(BolusFlow.armedConfirmed().size(), 0);
        return true;
    }

    // The phone couldn't check the pump's bolus limits for this dose: the watch asks it with the phone's
    // words, and the new request names it as its own kind. It is never sent as maxHourlyBolus, a different
    // question the phone matches by kind, and a list asking both keeps both apart.
    (:test)
    function limitsNotCheckedIsConfirmedAsItsOwnKind(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        BolusFlow.mode = "units";
        BolusFlow.unitsMU = 2000;
        Test.assert(BolusFlow.arm(NOW));
        Test.assert(BolusFlow.send(NOW));
        var first = BolusFlow.requestId() as Lang.String;
        var p = Support.payloadOf(Rez.JsonData.fixture_bolusOutcome_confirm_limits_not_checked);
        p["requestId"] = first;
        Test.assert(BolusFlow.onOutcome(p, NOW + 2));
        Support.eq(BolusFlow.state(), "failed");
        Support.eq(BolusFlow.headline(NOW + 2), "Confirm");
        Support.eq(BolusFlow.text(), "Bolus limits not checked: the pump's hourly count couldn't be read.");
        Test.assert(BolusFlow.confirmable(NOW + 2));
        Test.assert(BolusFlow.armConfirmed(NOW + 3));
        Test.assert(Support.same(BolusFlow.armedConfirmed(), ["bolusLimitsNotChecked"]));
        Test.assert(BolusFlow.send(NOW + 4));
        var sent = Wire.payload(Support.lastSent() as Lang.Dictionary);
        Test.assert(!(sent["requestId"] as Lang.String).equals(first));
        Support.eq(sent["mU"] as Lang.Object?, 2000);
        Test.assert(Support.same(sent["confirmed"] as Lang.Object?, ["bolusLimitsNotChecked"]));
        // Both asked: both confirmed, each as itself.
        var second = BolusFlow.requestId() as Lang.String;
        p["requestId"] = second;
        p["confirm"] = ["maxHourlyBolus", "bolusLimitsNotChecked"];
        Test.assert(BolusFlow.onOutcome(p, NOW + 6));
        Test.assert(BolusFlow.armConfirmed(NOW + 7));
        Test.assert(BolusFlow.send(NOW + 8));
        sent = Wire.payload(Support.lastSent() as Lang.Dictionary);
        Test.assert(Support.same(sent["confirmed"] as Lang.Object?, ["maxHourlyBolus", "bolusLimitsNotChecked"]));
        return true;
    }

    // Too late, or a request that went through, can't be confirmed again; a confirm list the phone can't
    // send (unknown or repeated tokens, or on a delivered request) is ignored.
    (:test)
    function onlyAYoungUndeliveredRequestIsConfirmed(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        BolusFlow.mode = "units";
        BolusFlow.unitsMU = 4000;
        Test.assert(BolusFlow.arm(NOW));
        Test.assert(BolusFlow.send(NOW));
        var p = Support.payloadOf(Rez.JsonData.fixture_bolusOutcome_confirm);
        p["requestId"] = BolusFlow.requestId() as Lang.String;
        p["confirm"] = ["lowInsulin", "lowInsulin"];
        Test.assert(BolusFlow.onOutcome(p, NOW + 2));
        Test.assert(!BolusFlow.confirmable(NOW + 2));
        BolusFlow._state = "sending";
        p["confirm"] = ["lowInsulin"];
        Test.assert(BolusFlow.onOutcome(p, NOW + 2));
        Test.assert(BolusFlow.confirmable(NOW + 2));
        Test.assert(!BolusFlow.confirmable(NOW + BolusFlow.ARM_SEC + 1));
        Test.assert(!BolusFlow.armConfirmed(NOW + BolusFlow.ARM_SEC + 1));
        return true;
    }

    (:test)
    function dismissResultReads(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        Alerts._dismissId = "1793534395-r3-119001";
        Support.eq(Alerts.shown().size(), 2);
        Test.assert(Alerts.onDismissResult(Support.payloadOf(Rez.JsonData.fixture_dismissResult), NOW));
        Support.eq(Alerts.shown().size(), 1);
        Support.eq(Alerts.idOf(Alerts.shown()[0] as Lang.Dictionary), "app.pumpDisconnected");
        // A status straight after the clear may still list it (the pump hasn't been read again): it stays
        // hidden. A minute on, a status that still lists it is believed.
        Alerts.onStatus(NOW + 5);
        Support.eq(Alerts.shown().size(), 1);
        Alerts.onStatus(NOW + Alerts.CLEARED_SEC);
        Support.eq(Alerts.shown().size(), 2);
        // One a status leaves out is gone, and isn't held hidden for when it returns.
        Alerts._dismissId = "1793534395-r3-119001";
        Test.assert(Alerts.onDismissResult(Support.payloadOf(Rez.JsonData.fixture_dismissResult), NOW + 70));
        Test.assert(Status.accept(Support.payloadOf(Rez.JsonData.fixture_status_minimal), NOW + 71));
        Alerts.onStatus(NOW + 71);
        Test.assert(Status.accept(Support.payloadOf(Rez.JsonData.fixture_status), NOW + 72));
        Alerts.onStatus(NOW + 72);
        Support.eq(Alerts.shown().size(), 2);
        return true;
    }

    (:test)
    function incompatibleReads(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        Support.eq(Inbound.handle(Support.fixture(Rez.JsonData.fixture_incompatible), NOW), Wire.INCOMPATIBLE);
        Test.assert(Link.watchTooOld());
        Support.eq(BolusFlow.startBlock(NOW), "Update the watch app");
        return true;
    }

    // What the watch sends, exactly as the fixtures the phone's tests decode.
    (:test)
    function watchMessagesAreTheFixtures(logger as Test.Logger) as Lang.Boolean {
        var revision = Wire.text(Support.payloadOf(Rez.JsonData.fixture_config), "revision", "?");
        Test.assert(Support.same(Wire.poll(revision, "1793534390-7-118220", true, false, false),
                                 Support.fixture(Rez.JsonData.fixture_poll)));
        Test.assert(Support.same(Wire.withHistoryAfter(Wire.poll(revision, null, true, false, false), NOW - 600),
                                 Support.fixture(Rez.JsonData.fixture_poll_history_after)));
        Test.assert(Support.same(Wire.poll(null, null, false, true, false),
                                 Support.fixture(Rez.JsonData.fixture_poll_empty)));
        Test.assert(Support.same(Wire.poll(revision, null, false, false, true),
                                 Support.fixture(Rez.JsonData.fixture_poll_user_acted)));
        Test.assert(Support.same(Wire.alertAction("1793534395-r7-119300", "pumpalert-malfunction-9", "acknowledge"),
                                 Support.fixture(Rez.JsonData.fixture_alertAction_acknowledge)));
        Test.assert(Support.same(Wire.bolusUnits("1793534390-7-118220", NOW - 10, 4000, []),
                                 Support.fixture(Rez.JsonData.fixture_bolus_units)));
        Test.assert(Support.same(Wire.bolusCarbs("1793534390-9-118999", NOW - 10, 45, 6000, 142, false, [], false),
                                 Support.fixture(Rez.JsonData.fixture_bolus_carbs)));
        Test.assert(Support.same(Wire.bolusCarbs("1793534390-10-119500", NOW - 10, 30, 4000, 160, true, [], false),
                                 Support.fixture(Rez.JsonData.fixture_bolus_carbs_stale)));
        Test.assert(Support.same(Wire.bolusCarbs("1793534390-13-121520", NOW - 10, 45, 6000, 142, false,
                                                 ["tooManyBoluses", "lowInsulin"], false),
                                 Support.fixture(Rez.JsonData.fixture_bolus_carbs_confirmed)));
        Test.assert(Support.same(Wire.bolusCarbs("1793534390-14-121600", NOW - 10, 45, 6000, 142, false, [], true),
                                 Support.fixture(Rez.JsonData.fixture_bolus_carbs_no_correction)));
        Test.assert(Support.same(Wire.bolusCalculator("1793534390-15-121700", NOW - 10, null, 3000, 3800, 142, false, [],
                                                      false),
                                 Support.fixture(Rez.JsonData.fixture_bolus_insulin_food)));
        Test.assert(Support.same(Wire.bolusUnits("1793534390-16-121720", NOW - 10, 2000, ["bolusLimitsNotChecked"]),
                                 Support.fixture(Rez.JsonData.fixture_bolus_units_limits_not_checked_confirmed)));
        Test.assert(Support.same(Wire.cancel("1793534399-11-121000", "1793534390-7-118220"),
                                 Support.fixture(Rez.JsonData.fixture_cancel)));
        Test.assert(Support.same(Wire.dismiss("1793534395-r3-119001", "pump.alert.2"),
                                 Support.fixture(Rez.JsonData.fixture_dismiss)));
        // And a change to any field is caught.
        Test.assert(!Support.same(Wire.bolusUnits("1793534390-7-118220", NOW - 10, 4050, []),
                                  Support.fixture(Rez.JsonData.fixture_bolus_units)));
        return true;
    }

    // The calculator on the golden status gives the dose the golden carb request carries, which the
    // phone's own tests accept.
    (:test)
    function theCarbFixtureIsWhatTheCalculatorSays(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        BolusFlow.mode = "carbs";
        BolusFlow.carbs = 45;
        Support.eq(BolusFlow.estimate(NOW), 6000);
        var est = Wire.int(Support.payloadOf(Rez.JsonData.fixture_bolus_carbs), "estimateMU", 0, 100000);
        Support.eq(est, 6000);
        return true;
    }

    // A whole bolus through the flow: the message sent carries the dose dialed, the send time and the
    // request ID the phone will answer to.
    (:test)
    function aConfirmedBolusSendsTheRequest(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        BolusFlow.mode = "units";
        BolusFlow.unitsMU = 4000;
        Test.assert(BolusFlow.arm(NOW));
        Test.assert(BolusFlow.send(NOW));
        var sent = Support.lastSent() as Lang.Dictionary;
        Support.eq(sent["kind"] as Lang.Object?, "bolus");
        var p = Wire.payload(sent);
        Support.eq(p["mode"] as Lang.Object?, "units");
        Support.eq(p["mU"] as Lang.Object?, 4000);
        Support.eq(p["sentAt"] as Lang.Object?, NOW);
        Support.eq(p["requestId"] as Lang.Object?, BolusFlow.requestId());
        Support.eq(BolusFlow.state(), "sending");
        // The fixture's keys, and noScreenPump: every request says this app handles a pump with no screen.
        Support.eq(p.size(), Support.payloadOf(Rez.JsonData.fixture_bolus_units).size() + 1);
        Test.assert(Wire.bool(p, "noScreenPump") == true);
        return true;
    }
}
