using Toybox.Lang;
using Toybox.System;
using Toybox.Test;

// An alert repeating on the phone until acknowledged, which the watch can't clear on the pump, is acknowledged
// from its card with the contract's alertAction; one the watch can clear offers Clear alone. A deliberate
// action, never a poll on its own, tells the phone the user acted.
(:typecheck([disableBackgroundCheck, disableGlanceCheck]))
module AcknowledgeTest {
    const NOW = Support.NOW;
    const MALFUNCTION = "pumpalert-malfunction-9";
    const OCCLUSION = "pumpalert-2-3";

    // Connected, with the golden acknowledge status, and the card's closing recorded rather than shown.
    function withStatus() as Void {
        Support.connected();
        Nav.testOpened = [];
        Test.assert(Status.accept(Support.payloadOf(Rez.JsonData.fixture_status_acknowledge), NOW));
    }

    function opened() as Lang.Array {
        var o = Nav.testOpened;
        return (o != null) ? o : [];
    }

    (:test)
    function aRepeatingAlertOffersAcknowledgeAndAClearableOneClear(logger as Test.Logger) as Lang.Boolean {
        withStatus();
        var malfunction = new AlertNoticeView(Alerts.current(MALFUNCTION) as Lang.Dictionary, false);
        Test.assert(malfunction.offersAcknowledge());
        Test.assert(!malfunction.clearable() && !malfunction.offersBolus() && !malfunction.swipeDismisses());
        var occlusion = new AlertNoticeView(Alerts.current(OCCLUSION) as Lang.Dictionary, false);
        Test.assert(occlusion.clearable() && !occlusion.offersAcknowledge() && occlusion.mustAct());
        return true;
    }

    // Acknowledge sends the fixture, with a fresh request ID, and closes the card; in its first second it does
    // nothing. Not sent, the card stays and says so.
    (:test)
    function acknowledgeSendsTheFixtureAndClosesTheCard(logger as Test.Logger) as Lang.Boolean {
        withStatus();
        var card = new AlertNoticeView(Alerts.current(MALFUNCTION) as Lang.Dictionary, false);
        card.onShow();
        var d = new AlertCardDelegate(card);
        var size = Nav.screenSize();
        var r = AlertNoticeView.clearRect(size[0], size[1]);
        Test.assert(d.tapAt(r[0] + r[2] / 2, r[1] + r[3] / 2, System.getTimer()));
        Support.eq(Link.testSent.size(), 0);
        var later = System.getTimer() + AlertNoticeView.SETTLE_MS + 1;
        // A tap beside the button neither sends nor closes.
        Test.assert(d.tapAt(size[0] / 2, size[1] * 0.3, later));
        Test.assert(d.tapAt(size[0] / 2, size[1] * 0.9, later));
        Support.eq(Link.testSent.size(), 0);
        Support.eq(opened(), []);
        Test.assert(d.tapAt(r[0] + r[2] / 2, r[1] + r[3] / 2, later));
        var sent = Support.lastSent() as Lang.Dictionary;
        var expected = Support.fixture(Rez.JsonData.fixture_alertAction_acknowledge);
        Wire.payload(expected)["requestId"] = Wire.payload(sent)["requestId"];
        Test.assert(Support.same(sent, expected));
        Support.eq(opened(), ["closed"]);

        // With the phone out of reach the button still closes the card, its one way out.
        withStatus();
        Support.phoneGone();
        card = new AlertNoticeView(Alerts.current(MALFUNCTION) as Lang.Dictionary, false);
        card.onShow();
        d = new AlertCardDelegate(card);
        Test.assert(d.tapAt(r[0] + r[2] / 2, r[1] + r[3] / 2, System.getTimer() + AlertNoticeView.SETTLE_MS + 1));
        Support.eq(opened(), ["closed"]);
        return true;
    }

    // A card that must be answered has no other way out: a swipe or BACK is taken and does nothing, on the
    // acknowledge card and on a repeating one the watch may clear. A Clear card for one that doesn't repeat
    // takes no tap beside its button either, but BACK closes it; a card with no button closes on a tap.
    (:test)
    function aCardThatMustBeAnsweredClosesOnlyByItsButton(logger as Test.Logger) as Lang.Boolean {
        withStatus();
        var ids = [MALFUNCTION, OCCLUSION];
        for (var i = 0; i < ids.size(); i += 1) {
            var card = new AlertNoticeView(Alerts.current(ids[i] as Lang.String) as Lang.Dictionary, false);
            card.onShow();
            Test.assert(card.mustAct());
            var d = new AlertCardDelegate(card);
            Test.assert(d.back());
            Test.assert(d.nextPage());
            Test.assert(d.previousPage());
            var size = Nav.screenSize();
            Test.assert(d.tapAt(size[0] / 2, size[1] * 0.3, System.getTimer() + AlertNoticeView.SETTLE_MS + 1));
        }
        Support.eq(Link.testSent.size(), 0);
        Support.eq(opened(), []);
        // The golden status's low-insulin alert doesn't repeat: Clear on pump; a tap beside it does nothing, and
        // BACK is the system's (it closes the card).
        Support.connected();
        Nav.testOpened = [];
        var size = Nav.screenSize();
        var low = new AlertNoticeView(Alerts.current("pump.alert.2") as Lang.Dictionary, false);
        low.onShow();
        Test.assert(low.clearable() && !low.mustAct());
        var lowCard = new AlertCardDelegate(low);
        Test.assert(lowCard.tapAt(size[0] / 2, size[1] * 0.3, System.getTimer() + AlertNoticeView.SETTLE_MS + 1));
        Support.eq(opened(), []);
        Test.assert(!lowCard.back());
        // "Pump disconnected" has nothing to do: no button, so a tap closes it.
        var down = new AlertNoticeView(Alerts.current("app.pumpDisconnected") as Lang.Dictionary, false);
        Test.assert(!down.clearable() && !down.mustAct() && !down.offersAcknowledge() && !down.offersBolus());
        return true;
    }

    // The bolus's Cancel is never behind a card that must be answered: while a bolus is going, BACK or a swipe
    // closes it (the system's handling), sending nothing, and its hint says so. The card is held again once
    // no bolus is below it.
    (:test)
    function aCardOverABolusLetsBackReachCancel(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        Nav.testOpened = [];
        var acks = Support.payloadOf(Rez.JsonData.fixture_status_acknowledge)["alerts"];
        var delivering = Support.payloadOf(Rez.JsonData.fixture_status_delivering)["bolus"];
        Test.assert(Status.accept(Support.status({ "alerts" => acks, "bolus" => delivering }), NOW));
        Test.assert(BolusFlow.canCancel());
        var ids = [MALFUNCTION, OCCLUSION];
        for (var i = 0; i < ids.size(); i += 1) {
            var card = new AlertNoticeView(Alerts.current(ids[i] as Lang.String) as Lang.Dictionary, false);
            card.onShow();
            Test.assert(card.mustAct() && card.bolusBelow() && !card.heldUntilAnswered());
            var d = new AlertCardDelegate(card);
            // In its first second a BACK meant for the bolus screen doesn't close it unseen.
            Test.assert(d.back());
            card.shownAtForTest(System.getTimer() - AlertNoticeView.SETTLE_MS - 1);
            Test.assert(!d.back());
            Test.assert(!d.nextPage());
        }
        Support.eq(Link.testSent.size(), 0);
        // The bolus ended: held again.
        withStatus();
        Test.assert(!BolusFlow.canCancel());
        var held = new AlertNoticeView(Alerts.current(MALFUNCTION) as Lang.Dictionary, false);
        Test.assert(held.heldUntilAnswered());
        Test.assert(new AlertCardDelegate(held).back());
        return true;
    }

    // The next poll after a deliberate action says the user acted, once; polls on their own never do.
    (:test)
    function onlyADeliberateActionMarksThePoll(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        Test.assert(Link.poll(NOW));
        Support.eq(Wire.payload(Support.lastSent() as Lang.Dictionary)["userActed"] as Lang.Object?, null);
        Link.missed();
        new FaDelegate().onSelect();
        Test.assert(Link.poll(NOW + 20));
        Support.eq(Wire.payload(Support.lastSent() as Lang.Dictionary)["userActed"] as Lang.Object?, true);
        Link.missed();
        Test.assert(Link.poll(NOW + 40));
        Support.eq(Wire.payload(Support.lastSent() as Lang.Dictionary)["userActed"] as Lang.Object?, null);
        return true;
    }
}
