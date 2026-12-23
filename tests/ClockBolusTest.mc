using Toybox.Lang;
using Toybox.Test;
using Toybox.WatchUi as Ui;

// A bolus on the clock screen: the drop says what the phone says and no more, its check only for a delivered one, and
// the watch goes to the clock screen after a bolus only where the user chose that and the clock shows it.
(:typecheck([disableBackgroundCheck, disableGlanceCheck]))
module ClockBolusTest {
    const NOW = Support.NOW;

    // The phone's own config for it: a bolus at the left, and the clock screen after sending.
    function chosen() as Lang.Dictionary { return Support.payloadOf(Rez.JsonData.fixture_config_clock_bolus); }

    function clockOf(p as Lang.Dictionary) as Lang.Dictionary { return p["clock"] as Lang.Dictionary; }

    // The same with these screens on the watch.
    function takes(p as Lang.Dictionary, screens as Lang.Array) as Void {
        p["screens"] = { "order" => screens, "default" => screens[0] };
        Test.assert(Prefs.accept(p, NOW));
    }

    // 2 U sent at NOW, with the clock among the screens.
    function sent() as Lang.String {
        var id = BolusProgressTest.sent();
        takes(chosen(), ["glance", "clock"]);
        return id;
    }

    function delivering(requested as Lang.Number, given as Lang.Number?) as Void {
        var active = { "requestedMU" => requested, "startedAt" => NOW } as Lang.Dictionary;
        if (given != null) { active["deliveredMU"] = given; }
        var gate = { "canBolus" => false, "blockReason" => "bolusInProgress", "active" => active };
        Test.assert(Status.accept(Support.status({ "bolus" => gate }), NOW));
    }

    function idle() as Void { Test.assert(Status.accept(Support.status({ "bolus" => { "canBolus" => true } }), NOW)); }

    function drop(now as Lang.Number) as ClockBolus.Drop { return ClockBolus.current(now) as ClockBolus.Drop; }

    (:test)
    function theChoicesAreThePhones(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        Support.eq(Prefs.clockBolus(), null);
        Test.assert(!Prefs.clockAfterBolus());
        takes(chosen(), ["glance", "clock"]);
        Support.eq(Prefs.clockBolus(), "left");
        Test.assert(Prefs.clockAfterBolus());
        // Not to a screen the watch doesn't have, nor to one that doesn't show the bolus.
        takes(chosen(), ["glance", "details"]);
        Test.assert(!Prefs.clockAfterBolus());
        var p = chosen();
        clockOf(p).remove("bolus");
        takes(p, ["glance", "clock"]);
        Test.assert(!Prefs.clockAfterBolus());
        // A place or a screen this watch doesn't know is none, and costs nothing else.
        p = chosen();
        clockOf(p)["bolus"] = "middle";
        var bolus = p["bolus"] as Lang.Dictionary;
        bolus["afterSend"] = "moon";
        takes(p, ["glance", "clock"]);
        Support.eq(Prefs.clockBolus(), null);
        Test.assert(!Prefs.clockAfterBolus() && Prefs.bolusEnabled());
        return true;
    }

    // From sent to delivered: no level until the phone gives one, never full while it's going, and the check only once
    // it is delivered, for a while.
    (:test)
    function theDropFollowsTheRequest(logger as Test.Logger) as Lang.Boolean {
        var id = sent();
        Support.eq(drop(NOW).line, "Sending 2.00 U");
        Test.assert(drop(NOW).fill == null && drop(NOW).mark.equals("none"));
        BolusProgressTest.outcome(id, "accepted", null, NOW + 1);
        Support.eq(drop(NOW + 1).line, "Starting 2.00 U");
        BolusProgressTest.outcome(id, "delivering", null, NOW + 2);
        Test.assert(drop(NOW + 2).fill == null);
        delivering(2000, 500);
        Test.assert(drop(NOW + 2).fill == 0.25);
        // Every unit reported in, and the phone hasn't said it's delivered: not full, and no check.
        delivering(2000, 2000);
        Test.assert((drop(NOW + 3).fill as Lang.Float) < 1.0 && drop(NOW + 3).mark.equals("none"));
        // Gone from the status isn't delivered either.
        idle();
        Test.assert(drop(NOW + 4).fill == null && drop(NOW + 4).mark.equals("none"));
        BolusProgressTest.outcome(id, "delivered", 2000, NOW + 5);
        var d = drop(NOW + 5);
        Test.assert(d.fill == 1.0 && d.mark.equals("check") && d.line.equals("Delivered 2.00 U"));
        Test.assert(ClockBolus.current(NOW + 5 + ClockBolus.RESULT_SEC - 1) != null);
        Test.assert(ClockBolus.current(NOW + 5 + ClockBolus.RESULT_SEC) == null);
        return true;
    }

    // Another bolus running beside this watch's own never lends it its level.
    (:test)
    function anothersLevelIsntItsOwn(logger as Test.Logger) as Lang.Boolean {
        var id = sent();
        BolusProgressTest.outcome(id, "delivering", null, NOW + 2);
        delivering(3000, 1500);
        Test.assert(drop(NOW + 2).fill == null);
        Support.eq(drop(NOW + 2).text, "2.00");
        return true;
    }

    // The check goes as soon as the phone names another bolus going, and comes back to nothing: a status from before the
    // end still names the one that ended, and doesn't take its check.
    (:test)
    function theCheckNeverStandsOverAnotherBolus(logger as Test.Logger) as Lang.Boolean {
        var id = sent();
        BolusProgressTest.outcome(id, "delivering", null, NOW + 2);
        delivering(2000, 1900);
        BolusProgressTest.outcome(id, "delivered", 2000, NOW + 40);
        Support.eq(drop(NOW + 40).mark, "check");
        var active = { "requestedMU" => 3000, "deliveredMU" => 1500, "startedAt" => NOW + 60 };
        var gate = { "canBolus" => false, "blockReason" => "bolusInProgress", "active" => active };
        Test.assert(Status.accept(Support.status({ "bolus" => gate, "sentAt" => NOW + 61 }), NOW + 61));
        Link.heard(NOW + 61);
        var d = drop(NOW + 61);
        Test.assert(d.mark.equals("none") && d.fill == 0.5 && d.text.equals("3.00"));
        return true;
    }

    // Every other end has its own mark, and none is a check.
    (:test)
    function anotherEndIsNeverACheck(logger as Test.Logger) as Lang.Boolean {
        var id = sent();
        BolusProgressTest.outcome(id, "delivering", null, NOW + 2);
        BolusProgressTest.outcome(id, "stopped", 500, NOW + 5);
        var d = drop(NOW + 5);
        Test.assert(d.mark.equals("stopped") && d.fill == 0.25 && d.line.equals("Stopped at 0.50 U"));
        id = sent();
        BolusProgressTest.outcome(id, "refused", null, NOW + 2);
        d = drop(NOW + 2);
        Test.assert(d.mark.equals("stopped") && d.text.equals("0") && d.line.equals("Not delivered"));
        // Unknown keeps asking for longer than an ending shows.
        id = sent();
        BolusProgressTest.outcome(id, "unknown", null, NOW + 2);
        d = drop(NOW + 2 + ClockBolus.RESULT_SEC * 2);
        Test.assert(d.mark.equals("ask") && d.fill == null && d.line.equals("Outcome unknown"));
        return true;
    }

    // One from the phone or the pump shows while it's going, and then goes with no mark: how it ended isn't this
    // watch's to know. Not heard from lately, it has no level or dose.
    (:test)
    function aBolusFromElsewhere(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        Test.assert(ClockBolus.current(NOW) == null);
        delivering(3000, 1500);
        Test.assert(drop(NOW).fill == 0.5 && drop(NOW).line.equals("Delivering 3.00 U"));
        Support.phoneGone();
        var d = drop(NOW + 3600);
        Test.assert(d.old && d.fill == null && d.text.equals("--"));
        Support.connected();
        idle();
        Test.assert(ClockBolus.current(NOW) == null);
        Test.assert(Status.accept(Support.status({ "bolus" => { "canBolus" => false, "blockReason" => "outcomeUnknown" } }), NOW));
        Test.assert(drop(NOW).mark.equals("ask"));
        return true;
    }

    // The entry and the confirm close, and the clock takes the bolus screen's place.
    (:test)
    function theClockComesAfterABolus(logger as Test.Logger) as Lang.Boolean {
        BolusProgressTest.armedAt(NOW, false);
        takes(chosen(), ["glance", "clock"]);
        Nav.leaveConfirm(new HoldView());
        var o = BolusProgressTest.opened();
        Support.eq(o.size(), 3);
        Support.eq(o.slice(0, 2), ["popped", "popped"]);
        Test.assert((o[2] as Lang.Object) instanceof ClockView);
        // From an alert's card over some other screen, in the entry's place.
        BolusProgressTest.armedAt(NOW, true);
        takes(chosen(), ["glance", "clock"]);
        Nav.leaveConfirm(new HoldView());
        o = BolusProgressTest.opened();
        Support.eq(o.size(), 2);
        Test.assert((o[1] as Lang.Object) instanceof ClockView);
        return true;
    }

    // A card over the clock closes back to that clock, not to a second one over it; one over another card, to that
    // card, which still waits for the user.
    (:test)
    function anAlertsBolusGoesBackToTheClockUnderIt(logger as Test.Logger) as Lang.Boolean {
        MissedMealTest.withAlert(MissedMealTest.item({}), false);
        takes(chosen(), ["glance", "clock"]);
        var a = Alerts.current(MissedMealTest.ID) as Lang.Dictionary;
        var clock = new ClockView();
        clock.onShow();
        var card = Nav.newCard(a, false);
        Test.assert(card.under() == clock);
        clock.onHide();
        Test.assert(Nav.bolusFromAlert(a, NOW, card.under()));
        Nav.testOpened = [];
        Nav.leaveConfirm(new HoldView());
        Support.eq(BolusProgressTest.opened(), ["popped", "popped"]);

        MissedMealTest.withAlert(MissedMealTest.item({}), false);
        takes(chosen(), ["glance", "clock"]);
        Test.assert(Nav.bolusFromAlert(a, NOW, card));
        Nav.testOpened = [];
        Nav.leaveConfirm(new HoldView());
        Support.eq(BolusProgressTest.opened(), ["popped", "popped"]);
        return true;
    }

    // A tap on the drop opens the bolus screen, where Cancel is; with no bolus, or beside it, a tap does nothing.
    (:test)
    function aTapOnTheDropOpensTheBolusScreen(logger as Test.Logger) as Lang.Boolean {
        var id = sent();
        var size = Nav.screenSize();
        var at = ClockPlaces.layout()["left"] as Lang.Array<Lang.Float>;
        var x = size[0] * at[0];
        var y = size[1] * at[1];
        var d = new ClockDelegate();
        Nav.testOpened = [];
        Test.assert(!d.tapAt(size[0] / 2, y, NOW));
        Support.eq(BolusProgressTest.opened().size(), 0);
        Test.assert(d.tapAt(x, y, NOW));
        Test.assert((BolusProgressTest.opened()[0] as Lang.Object) instanceof MainView);
        BolusProgressTest.outcome(id, "delivered", 2000, NOW + 5);
        Test.assert(!d.tapAt(x, y, NOW + 5 + ClockBolus.RESULT_SEC));
        return true;
    }

    // A corner kept for a bolus spreads the rows whether or not one is going, so nothing jumps when it starts.
    (:test)
    function nothingMovesWhenABolusStarts(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        var p = chosen();
        clockOf(p)["bolus"] = "bottomLeft";
        takes(p, ["glance", "clock"]);
        Test.assert(ClockPlaces.cornersUsed());
        takes(chosen(), ["glance", "clock"]);
        Test.assert(!ClockPlaces.cornersUsed());
        return true;
    }
}
