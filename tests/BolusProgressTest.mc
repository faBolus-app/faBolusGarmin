using Toybox.Lang;
using Toybox.Test;

// A sent bolus shows on the bolus screen: the confirm closes once the request is with the phone, the line
// under the reading says what the request is doing (and how it ended, for a while), and the button is
// Cancel until it ends. A request that needs the user brings its own screen back.
(:typecheck([disableBackgroundCheck, disableGlanceCheck]))
module BolusProgressTest {
    const NOW = Support.NOW;

    // Connected, past the first-bolus intro, with 2 U armed at `at` from an entry opened by the bolus button
    // (or in an alert card's place). The confirm screen sends by the watch's clock, so a test that presses it
    // arms by that clock too.
    function armedAt(at as Lang.Number, inCardsPlace as Lang.Boolean) as Void {
        Support.connected();
        Link.heard(at);
        Store.save(Store.INTRO_SHOWN, true);
        Nav.openEntry(at, null, inCardsPlace);
        BolusFlow.mode = "units";
        BolusFlow.unitsMU = 2000;
        Test.assert(BolusFlow.arm(at));
        Nav.testOpened = [];
    }

    function sent() as Lang.String {
        armedAt(NOW, false);
        Test.assert(BolusFlow.send(NOW));
        return BolusFlow.requestId() as Lang.String;
    }

    function outcome(id as Lang.String, token as Lang.String, deliveredMU as Lang.Number?, at as Lang.Number)
        as Lang.Boolean {
        var p = Support.outcome(id, token);
        p["requestedMU"] = 2000;
        if (deliveredMU != null) { p["deliveredMU"] = deliveredMU; }
        return BolusFlow.onOutcome(p, at);
    }

    function opened() as Lang.Array {
        var o = Nav.testOpened;
        return (o != null) ? o : [];
    }

    function line(now as Lang.Number) as Lang.String? {
        var l = BolusFlow.screenLine(now);
        return (l != null) ? l[0] : null;
    }

    function tone(now as Lang.Number) as Lang.String? {
        var l = BolusFlow.screenLine(now);
        return (l != null) ? l[1] : null;
    }

    // From the bolus button: the confirm and the entry under it close, back to the screen pressed.
    (:test)
    function theConfirmClosesOnceTheRequestIsSent(logger as Test.Logger) as Lang.Boolean {
        armedAt(Status.now(), false);
        var v = new HoldView();
        v.deliver();
        Test.assert(v.sent);
        Support.eq(BolusFlow.state(), "sending");
        Support.eq(opened(), ["popped", "popped"]);
        return true;
    }

    // In an alert card's place, the screen under the entry may have no bolus button: it closes to the
    // bolus screen.
    (:test)
    function anEntryInACardsPlaceClosesToTheBolusScreen(logger as Test.Logger) as Lang.Boolean {
        armedAt(Status.now(), true);
        new HoldView().deliver();
        var o = opened();
        Support.eq(o.size(), 2);
        Support.eq(o[0] as Lang.Object, "popped");
        Test.assert((o[1] as Lang.Object) instanceof MainView);
        return true;
    }

    // Nothing went out: the confirm stays to say so, and BACK goes back to the dose.
    (:test)
    function aRequestThatDidntGoOutStays(logger as Test.Logger) as Lang.Boolean {
        armedAt(Status.now(), false);
        Link.testTransmitFails = true;
        var v = new HoldView();
        v.deliver();
        Link.testTransmitFails = false;
        Test.assert(v.sent);
        Support.eq(BolusFlow.state(), "notSent");
        Support.eq(opened(), []);
        return true;
    }

    // The line follows the request with its dose; Cancel shows while it's going. Delivered, the button is
    // Bolus again and the line says what went in, then gives way to the reading's age.
    (:test)
    function theLineFollowsTheRequest(logger as Test.Logger) as Lang.Boolean {
        var id = sent();
        Support.eq(line(NOW), "Sending 2.00 U");
        Support.eq(tone(NOW), "going");
        Test.assert(BolusFlow.canCancel());
        Test.assert(outcome(id, "received", null, NOW + 1));
        Support.eq(line(NOW + 1), "Starting 2.00 U");
        Test.assert(outcome(id, "delivering", null, NOW + 2));
        Support.eq(line(NOW + 2), "Delivering 2.00 U");
        Test.assert(BolusFlow.canCancel());
        Test.assert(outcome(id, "delivered", 2000, NOW + 40));
        Test.assert(!BolusFlow.canCancel());
        Support.eq(line(NOW + 40), "Delivered 2.00 U");
        Support.eq(tone(NOW + 40), "done");
        Support.eq(line(NOW + 40 + BolusFlow.RESULT_SEC - 1), "Delivered 2.00 U");
        Support.eq(BolusFlow.screenLine(NOW + 40 + BolusFlow.RESULT_SEC), null);
        return true;
    }

    // Stopped, it says how much went in.
    (:test)
    function aStoppedBolusSaysWhatWentIn(logger as Test.Logger) as Lang.Boolean {
        var id = sent();
        Test.assert(outcome(id, "delivering", null, NOW + 2));
        Test.assert(outcome(id, "stopped", 400, NOW + 5));
        Support.eq(line(NOW + 5), "Stopped · 0.40 U delivered");
        Support.eq(tone(NOW + 5), "warn");
        return true;
    }

    // A refusal brings the request's screen back once, with its reason; the user's BACK isn't undone by a
    // repeat of the same word. A delivered bolus brings nothing back.
    (:test)
    function aRefusalBringsTheRequestScreenBack(logger as Test.Logger) as Lang.Boolean {
        var id = sent();
        Test.assert(outcome(id, "failed", null, NOW + 3));
        Test.assert(BolusFlow.needsUser(NOW + 3));
        Support.eq(line(NOW + 3), "Not delivered");
        Support.eq(tone(NOW + 3), "bad");
        Nav.noticeRequest(NOW + 3);
        var o = opened();
        Support.eq(o.size(), 1);
        var v = o[0] as HoldView;
        Test.assert(v.sent);
        Test.assert(v.asRequest);
        Nav.noticeRequest(NOW + 4);
        Support.eq(opened().size(), 1);
        // It closes back to the screen it came up over.
        Nav.testOpened = [];
        Nav.leaveConfirm(v);
        Support.eq(opened(), ["popped"]);
        // A delivered bolus needs nothing more.
        var other = sent();
        Test.assert(outcome(other, "delivered", 2000, NOW + 30));
        Nav.noticeRequest(NOW + 30);
        Support.eq(opened(), []);
        return true;
    }

    // The phone's question comes back too, as the request screen with Go on, and the line says it asks.
    (:test)
    function thePhonesQuestionComesBack(logger as Test.Logger) as Lang.Boolean {
        // By the watch's clock, as the confirm screen sends by it.
        var t = Status.now();
        armedAt(t, false);
        Test.assert(BolusFlow.send(t));
        var p = Support.payloadOf(Rez.JsonData.fixture_bolusOutcome_confirm);
        p["requestId"] = BolusFlow.requestId() as Lang.String;
        Test.assert(BolusFlow.onOutcome(p, t));
        Support.eq(line(t), "Phone asks to confirm");
        Nav.noticeRequest(t);
        var v = opened()[0] as HoldView;
        Test.assert(v.offersGoOn(t));
        // Confirmed and sent again from there, it closes back to where it came up.
        v.reconfirmAt(t);
        Test.assert(!v.sent);
        Nav.testOpened = [];
        v.deliver();
        Support.eq(BolusFlow.state(), "sending");
        Support.eq(opened(), ["popped"]);
        return true;
    }

    // No answer after long enough: the request screen comes back from the app's tick, while the app is in
    // front. A message's outcome brings it back at once.
    (:test)
    function theAppBringsItBackWhileInFront(logger as Test.Logger) as Lang.Boolean {
        var id = sent();
        Controller.initialView();
        Controller.tickAt(NOW + BolusFlow.NO_ANSWER_SEC + 1);
        Support.eq(BolusFlow.state(), "noAnswer");
        Support.eq(opened().size(), 1);
        Support.eq(line(NOW + BolusFlow.NO_ANSWER_SEC + 1), "No answer");
        Controller.phoneDataAt(Support.message("bolusOutcome", Support.outcome(id, "unknown")),
                               NOW + BolusFlow.NO_ANSWER_SEC + 2);
        Support.eq(opened().size(), 2);
        Controller.reset();
        return true;
    }

    // Not over a bolus being entered: the line says how the last one ended instead.
    (:test)
    function notOverABolusBeingEntered(logger as Test.Logger) as Lang.Boolean {
        var id = sent();
        var entry = new BolusEntryView();
        entry.onShow();
        Test.assert(outcome(id, "failed", null, NOW + 3));
        Nav.noticeRequest(NOW + 3);
        Support.eq(opened(), []);
        entry.onHide();
        // Nor later, for the same word.
        Nav.noticeRequest(NOW + 4);
        Support.eq(opened(), []);
        return true;
    }

    // Nor over its own screen with cards stacked on it: the screen is still there under them.
    (:test)
    function notTwiceUnderStackedCards(logger as Test.Logger) as Lang.Boolean {
        var id = sent();
        var request = new HoldView();
        request.sent = true;
        request.asRequest = true;
        request.onShow();
        var a = { "id" => "pump.alert.2", "title" => "Low insulin", "severity" => "warning" } as Lang.Dictionary;
        var lower = Nav.newCard(a, false);
        request.onHide();
        lower.onShow();
        var upper = Nav.newCard(a, false);
        Test.assert(upper.under() == lower);
        lower.onHide();
        upper.onShow();
        Test.assert(outcome(id, "failed", null, NOW + 3));
        Nav.noticeRequest(NOW + 3);
        Support.eq(opened(), []);
        upper.onHide();
        return true;
    }

    // A request loaded from storage ended before: neither its screen nor its line comes back.
    (:test)
    function aLoadedRequestIsPast(logger as Test.Logger) as Lang.Boolean {
        var id = sent();
        Test.assert(outcome(id, "failed", null, NOW + 3));
        BolusFlow.load(NOW + 5);
        Test.assert(!BolusFlow.needsUser(NOW + 5));
        Support.eq(BolusFlow.screenLine(NOW + 5), null);
        Nav.noticeRequest(NOW + 5);
        Support.eq(opened(), []);
        return true;
    }

    // Cancelled before it started, the phone refuses the request with "Nothing was delivered": that's what
    // the user asked for, so the line says "Cancelled" and nothing comes back or buzzes.
    (:test)
    function aCancelBeforeItStartsIsQuiet(logger as Test.Logger) as Lang.Boolean {
        var id = sent();
        Test.assert(outcome(id, "received", null, NOW + 1));
        Test.assert(BolusFlow.cancel(NOW + 1));
        var p = Support.outcome(id, "refused");
        p["message"] = "Cancelled before it started. Nothing was delivered.";
        Test.assert(BolusFlow.onOutcome(p, NOW + 2));
        Test.assert(!BolusFlow.needsUser(NOW + 2));
        Support.eq(line(NOW + 2), "Cancelled");
        Support.eq(tone(NOW + 2), "warn");
        Nav.noticeRequest(NOW + 2);
        Support.eq(opened(), []);
        return true;
    }

    // BACK on the request screen just closes it, even with a dose from the correction question armed again
    // by Go on: there's no question under it. Delivered, it closes itself, one screen.
    (:test)
    function theRequestScreenClosesItself(logger as Test.Logger) as Lang.Boolean {
        sent();
        var v = new HoldView();
        v.asRequest = true;
        BolusFlow._armedChoice = "Correction added";
        Test.assert(!new HoldDelegate(v).back());
        BolusFlow._armedChoice = null;
        v.sent = true;
        v.goHome();
        Support.eq(opened(), ["popped"]);
        return true;
    }

    // A cancel the pump hasn't answered says so on the button, and to use the pump.
    (:test)
    function aSlowCancelSaysSoOnTheButton(logger as Test.Logger) as Lang.Boolean {
        var id = sent();
        Test.assert(outcome(id, "delivering", null, NOW + 1));
        Support.eq(BolusFlow.cancelButtonHint(NOW + 1), null);
        Test.assert(BolusFlow.cancel(NOW + 2));
        Support.eq(BolusFlow.cancelButtonHint(NOW + 3), null);
        Support.eq(BolusFlow.cancelButtonHint(NOW + 2 + BolusFlow.CANCEL_SLOW_SEC), BolusFlow.CANCEL_HINT_SHORT);
        return true;
    }

    // A bolus going from anywhere else shows on the line too, as the button under it is Cancel.
    (:test)
    function aBolusFromElsewhereShows(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        var gate = { "canBolus" => false, "blockReason" => "bolusActive",
                     "active" => { "requestedMU" => 3000, "deliveredMU" => 1000, "startedAt" => NOW - 20 } };
        Test.assert(Status.accept(Support.status({ "bolus" => gate }), NOW));
        Test.assert(BolusFlow.canCancel());
        Support.eq(line(NOW), "Delivering 3.00 U");
        return true;
    }

    // The bolus screen is the first screen when it has the button, else the first in the order that does.
    (:test)
    function theBolusScreenIsOneWithTheButton(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        Support.eq(Nav.bolusScreenId(), "glance");
        return true;
    }
}
