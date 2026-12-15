using Toybox.Lang;
using Toybox.System;
using Toybox.Test;

// The missed-meal alert's Bolus and Dismiss: read from the status, answered with the contract's alertAction,
// and Bolus opening the watch's own bolus entry, empty or from the alert's pre-fill, never a dose.
(:typecheck([disableBackgroundCheck, disableGlanceCheck]))
module MissedMealTest {
    const NOW = Support.NOW;
    const ID = "advice.missedMeal";

    // The golden missed-meal alert, with these fields replaced; a null value leaves the field out.
    function item(changes as Lang.Dictionary) as Lang.Dictionary {
        var alerts = Support.payloadOf(Rez.JsonData.fixture_status_missed_meal)["alerts"] as Lang.Array;
        var a = alerts[0] as Lang.Dictionary;
        var keys = changes.keys();
        for (var i = 0; i < keys.size(); i += 1) {
            var v = changes[keys[i]];
            if (v == null) { a.remove(keys[i]); } else { a[keys[i]] = v; }
        }
        return a;
    }

    // Connected, with the golden status listing only `a` (and carbs off on the pump when asked), past the
    // first-bolus intro, and the bolus entry's views recorded rather than shown.
    function withAlert(a as Lang.Dictionary, carbsOff as Lang.Boolean) as Void {
        Support.connected();
        Store.save(Store.INTRO_SHOWN, true);
        Nav.testOpened = [];
        var changes = { "alerts" => [a] } as Lang.Dictionary;
        if (carbsOff) { changes["calculator"] = Support.payloadOf(Rez.JsonData.fixture_status_carbs_off)["calculator"]; }
        Test.assert(Status.accept(Support.status(changes), NOW));
    }

    // The message sent of `kind`, the last one.
    function sentOf(kind as Lang.String) as Lang.Dictionary? {
        var found = null as Lang.Dictionary?;
        for (var i = 0; i < Link.testSent.size(); i += 1) {
            var m = Link.testSent[i];
            if (m instanceof Lang.Dictionary && Wire.text(m, "kind", "").equals(kind)) { found = m; }
        }
        return found;
    }

    // `sent` is the fixture but for its requestId, which is fresh for every message.
    function isFixture(sent as Lang.Dictionary?, fixture as Lang.ResourceId) as Lang.Boolean {
        if (sent == null) { return false; }
        var id = Wire.str(Wire.payload(sent), "requestId", Wire.MAX_ID);
        if (id == null || id.length() == 0) { return false; }
        var expected = Support.fixture(fixture);
        Wire.payload(expected)["requestId"] = id;
        return Support.same(sent, expected);
    }

    function opened() as Lang.Array {
        var o = Nav.testOpened;
        return (o != null) ? o : [];
    }

    // The first view the entry opened is the entry itself; otherwise the first-bolus intro.
    function openedEntry() as Lang.Boolean {
        var first = opened()[0] as Lang.Object;
        return first instanceof BolusEntryView;
    }

    function openedIntro() as Lang.Boolean {
        var first = opened()[0] as Lang.Object;
        return first instanceof BolusIntroView;
    }

    (:test)
    function theMissedMealFixtureReads(logger as Test.Logger) as Lang.Boolean {
        Support.fresh();
        Test.assert(Status.accept(Support.payloadOf(Rez.JsonData.fixture_status_missed_meal), NOW));
        var alerts = Status.alerts();
        Support.eq(alerts.size(), 1);
        var a = alerts[0] as Lang.Dictionary;
        Support.eq(Alerts.idOf(a), ID);
        Support.eq(a["severity"] as Lang.Object?, "info");
        Test.assert(!Alerts.dismissable(a));
        Support.eq(Alerts.actions(a), ["bolus", "dismiss"]);
        Support.eq(a["prefillCarbs"] as Lang.Object?, 35);
        Support.eq(a["prefillFoodMU"] as Lang.Object?, null);
        // Its card offers both, in place of Clear.
        var card = new AlertNoticeView(a, false);
        Support.eq(card.actions(), ["bolus", "dismiss"]);
        Test.assert(!card.clearable());
        return true;
    }

    // An action this watch doesn't know is left out, and the alert is still read; an unreadable pre-fill is
    // no pre-fill.
    (:test)
    function unknownActionsAndBadPrefillsAreLeftOut(logger as Test.Logger) as Lang.Boolean {
        withAlert(item({ "actions" => ["snooze", "dismiss", "bolus", "dismiss"], "prefillCarbs" => 1000 }), false);
        var a = Alerts.current(ID) as Lang.Dictionary;
        Support.eq(Alerts.actions(a), ["bolus", "dismiss"]);
        Support.eq(a["prefillCarbs"] as Lang.Object?, null);
        withAlert(item({ "actions" => ["snooze"], "prefillCarbs" => -1 }), false);
        a = Alerts.current(ID) as Lang.Dictionary;
        Support.eq(Alerts.actions(a), []);
        Test.assert(!a.hasKey("actions") && !a.hasKey("prefillCarbs"));
        withAlert(item({ "actions" => "bolus" }), false);
        Support.eq(Alerts.actions(Alerts.current(ID) as Lang.Dictionary), []);
        return true;
    }

    // The golden status's alerts offer nothing: no Bolus, closing their cards answers nothing, and the pump
    // alert keeps its Clear.
    (:test)
    function anAlertWithoutActionsOffersNone(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        var list = Alerts.shown();
        for (var i = 0; i < list.size(); i += 1) {
            var card = new AlertNoticeView(list[i] as Lang.Dictionary, false);
            Support.eq(card.actions(), []);
            Test.assert(!card.offersBolus() && !card.swipeDismisses());
        }
        Test.assert((new AlertNoticeView(Alerts.current("pump.alert.2") as Lang.Dictionary, false)).clearable());
        return true;
    }

    // The missed-meal card has a Bolus button, inside the round screen, and a swipe dismisses it; one that
    // offers only Dismiss has no button.
    (:test)
    function theCardOffersBolusAndSwipesToDismiss(logger as Test.Logger) as Lang.Boolean {
        withAlert(item({}), false);
        var card = new AlertNoticeView(Alerts.current(ID) as Lang.Dictionary, false);
        Test.assert(card.offersBolus() && card.swipeDismisses() && !card.clearable());
        var size = Nav.screenSize();
        var r = AlertNoticeView.bolusRect(size[0], size[1]);
        // Its bottom corners are inside the circle.
        var dx = r[2] / 2;
        var dy = r[1] + r[3] - size[1] / 2;
        Test.assert(dx * dx + dy * dy < (size[0] / 2) * (size[0] / 2));
        withAlert(item({ "actions" => ["dismiss"] }), false);
        card = new AlertNoticeView(Alerts.current(ID) as Lang.Dictionary, false);
        Test.assert(!card.offersBolus() && card.swipeDismisses());
        return true;
    }

    // Dismiss sends the contract's alertAction, a fresh request ID each time, and nothing else.
    (:test)
    function dismissSendsTheFixture(logger as Test.Logger) as Lang.Boolean {
        Test.assert(Support.same(Wire.alertAction("1793534395-r6-119200", ID, "dismiss"),
                                 Support.fixture(Rez.JsonData.fixture_alertAction_dismiss)));
        Test.assert(Support.same(Wire.alertAction("1793534395-r5-119100", ID, "bolus"),
                                 Support.fixture(Rez.JsonData.fixture_alertAction_bolus)));
        withAlert(item({}), false);
        Test.assert(Alerts.act(ID, "dismiss", NOW));
        var first = Support.lastSent();
        Test.assert(isFixture(first, Rez.JsonData.fixture_alertAction_dismiss));
        Test.assert(Alerts.act(ID, "dismiss", NOW));
        var second = Support.lastSent() as Lang.Dictionary;
        Test.assert(!Support.same(Wire.payload(first as Lang.Dictionary)["requestId"] as Lang.Object?,
                                  Wire.payload(second)["requestId"] as Lang.Object?));
        Support.eq(Support.sentKinds(), ["alertAction", "alertAction"]);
        Support.eq(opened().size(), 0);
        // One that doesn't reach the phone says so on the Alerts screen; an earlier one's error doesn't.
        Alerts.actionDismissFailed(Wire.text(Wire.payload(first as Lang.Dictionary), "requestId", ""));
        Support.eq(Alerts.note(), null);
        Alerts.actionDismissFailed(Wire.text(Wire.payload(second), "requestId", ""));
        Support.eq(Alerts.note(), "Not sent — try again");
        Support.phoneGone();
        Test.assert(!Alerts.act(ID, "dismiss", NOW));
        return true;
    }

    // On the missed-meal card a tap off the Bolus button sends nothing and keeps the card; a swipe or BACK
    // sends Dismiss and closes it. In its first second neither does anything.
    (:test)
    function onlyASwipeOrBackDismisses(logger as Test.Logger) as Lang.Boolean {
        withAlert(item({}), false);
        var card = new AlertNoticeView(Alerts.current(ID) as Lang.Dictionary, false);
        card.onShow();
        var d = new AlertCardDelegate(card);
        Test.assert(d.swipedAt(System.getTimer()));
        var later = System.getTimer() + AlertNoticeView.SETTLE_MS + 1;
        var size = Nav.screenSize();
        Test.assert(d.tapAt(size[0] / 2, size[1] * 0.3, later));
        Test.assert(d.tapAt(size[0] / 2, size[1] * 0.9, later));
        Test.assert(d.tapAt(size[0] * 0.1, size[1] / 2, later));
        Support.eq(Link.testSent.size(), 0);
        Support.eq(opened(), []);
        Test.assert(d.swipedAt(later));
        Test.assert(isFixture(Support.lastSent(), Rez.JsonData.fixture_alertAction_dismiss));
        Support.eq(Support.sentKinds(), ["alertAction"]);
        Support.eq(opened(), ["closed"]);
        // The Bolus button is the one tap that acts. The delegate reads the watch's own clock, so the phone is
        // heard from, and the status sent, now.
        withAlert(item({}), false);
        var now = Status.now();
        Test.assert(Status.accept(Support.status({ "alerts" => [item({})], "sentAt" => now }), now));
        Link.heard(now);
        card = new AlertNoticeView(Alerts.current(ID) as Lang.Dictionary, false);
        card.onShow();
        d = new AlertCardDelegate(card);
        var r = AlertNoticeView.bolusRect(size[0], size[1]);
        Test.assert(d.tapAt(r[0] + r[2] / 2, r[1] + r[3] / 2, System.getTimer() + AlertNoticeView.SETTLE_MS + 1));
        Test.assert(isFixture(sentOf("alertAction"), Rez.JsonData.fixture_alertAction_bolus));
        Test.assert(openedEntry());
        // A card for an alert without actions keeps the system's BACK and sends nothing.
        Support.connected();
        var plain = new AlertNoticeView(Alerts.current("app.pumpDisconnected") as Lang.Dictionary, false);
        plain.onShow();
        Test.assert(!(new AlertCardDelegate(plain)).swipedAt(later));
        Support.eq(Link.testSent.size(), 0);
        return true;
    }

    // Bolus sends the contract's alertAction, then opens the bolus entry, empty without a pre-fill. Nothing
    // is dosed: no bolus request goes until the user confirms one there.
    (:test)
    function bolusOpensAnEmptyEntryWithoutAPrefill(logger as Test.Logger) as Lang.Boolean {
        withAlert(item({ "prefillCarbs" => null }), false);
        BolusFlow.carbs = 20;
        Test.assert(Nav.bolusFromAlert(Alerts.current(ID) as Lang.Dictionary, NOW, null));
        Test.assert(isFixture(sentOf("alertAction"), Rez.JsonData.fixture_alertAction_bolus));
        Support.eq(Support.sentKinds(), ["alertAction", "poll"]);
        Support.eq(opened().size(), 1);
        Test.assert(openedEntry());
        Support.eq(BolusFlow.mode, Prefs.defaultMode());
        Support.eq(BolusFlow.carbs, 0);
        Support.eq(BolusFlow.foodMU, 0);
        Support.eq(BolusFlow.unitsMU, 0);
        return true;
    }

    // With a pre-fill the entry starts from it, in the calculator, for the user to change and confirm.
    (:test)
    function bolusStartsFromTheCarbPrefill(logger as Test.Logger) as Lang.Boolean {
        withAlert(item({}), false);
        BolusFlow.mode = "units";
        Test.assert(Nav.bolusFromAlert(Alerts.current(ID) as Lang.Dictionary, NOW, null));
        Support.eq(BolusFlow.mode, "carbs");
        Support.eq(BolusFlow.carbs, 35);
        Support.eq(BolusFlow.foodMU, 0);
        Test.assert(openedEntry());
        Test.assert(sentOf("bolus") == null);
        // The first time, the intro comes first; the pre-fill waits under it.
        withAlert(item({}), false);
        Store.save(Store.INTRO_SHOWN, false);
        Test.assert(Nav.bolusFromAlert(Alerts.current(ID) as Lang.Dictionary, NOW, null));
        Test.assert(openedIntro());
        Support.eq(BolusFlow.carbs, 35);
        return true;
    }

    // With carbs off the food pre-fill is insulin units; one of the other kind, or past the dial, isn't used.
    (:test)
    function aPrefillOfTheOtherKindIsNotUsed(logger as Test.Logger) as Lang.Boolean {
        withAlert(item({}), true);
        Test.assert(Nav.bolusFromAlert(Alerts.current(ID) as Lang.Dictionary, NOW, null));
        Support.eq(BolusFlow.carbs, 0);
        Support.eq(BolusFlow.foodMU, 0);
        Test.assert(!BolusFlow.foodNeedsRedial());

        withAlert(item({ "prefillCarbs" => null, "prefillFoodMU" => 2500 }), false);
        Test.assert(Nav.bolusFromAlert(Alerts.current(ID) as Lang.Dictionary, NOW, null));
        Support.eq(BolusFlow.carbs, 0);
        Support.eq(BolusFlow.foodMU, 0);

        withAlert(item({ "prefillCarbs" => null, "prefillFoodMU" => 2500 }), true);
        Test.assert(Nav.bolusFromAlert(Alerts.current(ID) as Lang.Dictionary, NOW, null));
        Support.eq(BolusFlow.mode, "carbs");
        Support.eq(BolusFlow.foodMU, 2500);
        Support.eq(BolusFlow.carbs, 0);

        withAlert(item({ "prefillCarbs" => BolusFlow.MAX_CARBS + 1 }), false);
        Test.assert(Nav.bolusFromAlert(Alerts.current(ID) as Lang.Dictionary, NOW, null));
        Support.eq(BolusFlow.carbs, 0);
        return true;
    }

    // A card over a bolus being entered closes back to it as it is: food already dialed is kept, and only
    // an empty entry takes the pre-fill. Either way the phone hears Bolus, and no new entry opens.
    (:test)
    function bolusGoesBackToAnEntryAlreadyOpen(logger as Test.Logger) as Lang.Boolean {
        withAlert(item({}), false);
        BolusFlow.mode = "carbs";
        BolusFlow.carbs = 20;
        var entry = new BolusEntryView();
        Test.assert(Nav.bolusFromAlert(Alerts.current(ID) as Lang.Dictionary, NOW, entry));
        Support.eq(BolusFlow.carbs, 20);
        Support.eq(BolusFlow.mode, "carbs");
        Support.eq(opened(), ["closed"]);
        Test.assert(isFixture(sentOf("alertAction"), Rez.JsonData.fixture_alertAction_bolus));
        Support.eq(Support.sentKinds(), ["alertAction"]);

        withAlert(item({}), false);
        BolusFlow.mode = "units";
        BolusFlow.unitsMU = 2000;
        Test.assert(Nav.bolusFromAlert(Alerts.current(ID) as Lang.Dictionary, NOW, entry));
        Support.eq(BolusFlow.mode, "units");
        Support.eq(BolusFlow.unitsMU, 2000);
        Support.eq(BolusFlow.carbs, 0);

        withAlert(item({}), false);
        Test.assert(BolusFlow.entryEmpty());
        Test.assert(Nav.bolusFromAlert(Alerts.current(ID) as Lang.Dictionary, NOW, entry));
        Support.eq(BolusFlow.mode, "carbs");
        Support.eq(BolusFlow.carbs, 35);
        Support.eq(opened(), ["closed"]);

        // Over a confirm already armed, the card only closes: nothing under it changes.
        withAlert(item({}), false);
        Test.assert(Nav.bolusFromAlert(Alerts.current(ID) as Lang.Dictionary, NOW, new HoldView()));
        Support.eq(BolusFlow.carbs, 0);
        Support.eq(opened(), ["closed"]);
        return true;
    }

    // Over the request screen the watch brought back, the card closes and the entry takes the request
    // screen's place: that request has ended, and Bolus means a new one.
    (:test)
    function aCardOverTheRequestScreenOpensANewEntry(logger as Test.Logger) as Lang.Boolean {
        withAlert(item({}), false);
        var request = new HoldView();
        request.sent = true;
        request.asRequest = true;
        Test.assert(Nav.bolusFromAlert(Alerts.current(ID) as Lang.Dictionary, NOW, request));
        var o = opened();
        Support.eq(o.size(), 2);
        Support.eq(o[0] as Lang.Object, "closed");
        Test.assert((o[1] as Lang.Object) instanceof BolusEntryView);
        return true;
    }

    // A card right over the screen with the bolus button knows it: a bolus started from the card closes back
    // to that screen once sent, rather than putting a second one over it. Over the glucose-only screen it
    // closes to the bolus screen.
    (:test)
    function aCardOverTheBolusScreenClosesBackToIt(logger as Test.Logger) as Lang.Boolean {
        withAlert(item({}), false);
        var a = Alerts.current(ID) as Lang.Dictionary;
        var main = new MainView(true);
        main.onShow();
        var card = Nav.newCard(a, false);
        Test.assert(card.under() == main);
        main.onHide();
        Test.assert(Nav.bolusFromAlert(a, NOW, card.under()));
        Test.assert((opened()[0] as Lang.Object) instanceof BolusEntryView);
        Nav.testOpened = [];
        Nav.leaveConfirm(new HoldView());
        Support.eq(opened(), ["popped", "popped"]);

        // The bolus-only screen is the screen with the bolus button too.
        withAlert(item({}), false);
        var only = new BolusOnlyView();
        only.onShow();
        Test.assert(Nav.newCard(a, false).under() == only);
        only.onHide();

        // Over the glucose-only screen the entry closes to the bolus screen.
        withAlert(item({}), false);
        var glucose = new MainView(false);
        glucose.onShow();
        var other = Nav.newCard(a, false);
        Test.assert(other.under() == null);
        glucose.onHide();
        Test.assert(Nav.bolusFromAlert(a, NOW, other.under()));
        Nav.testOpened = [];
        Nav.leaveConfirm(new HoldView());
        var o = opened();
        Support.eq(o.size(), 2);
        Support.eq(o[0] as Lang.Object, "popped");
        Test.assert((o[1] as Lang.Object) instanceof MainView);
        return true;
    }

    // A card over another card covers that card, shown or pushed just before it in the same announce (it shows
    // only once the push is done): a bolus started from the top card closes back to the card under it, still
    // waiting for the user, rather than burying it under a new bolus screen.
    (:test)
    function aCardOverACardClosesBackToIt(logger as Test.Logger) as Lang.Boolean {
        withAlert(item({}), false);
        var a = Alerts.current(ID) as Lang.Dictionary;
        var main = new MainView(true);
        main.onShow();
        // Two at once, over the glance: the second covers the first, not the glance it hasn't left yet.
        Nav.pushAlert(a, false);
        Nav.pushAlert(a, false);
        var first = opened()[0] as AlertNoticeView;
        var second = opened()[1] as AlertNoticeView;
        Test.assert(first.under() == main);
        Test.assert(second.under() == first);
        main.onHide();
        second.onShow();
        // Shown, a card still covers the one under it; once one shows, the batch is over.
        Test.assert(Nav.newCard(a, false).under() == second);
        Nav.testOpened = [];
        Test.assert(Nav.bolusFromAlert(a, NOW, second.under()));
        Nav.testOpened = [];
        Nav.leaveConfirm(new HoldView());
        Support.eq(opened(), ["popped", "popped"]);
        return true;
    }

    // The card learns what it covers from the bolus screens themselves, when it's pushed: one pushed while
    // the entry shows covers it, and Bolus on it goes back there with what was dialed. One from the Alerts
    // screen, or pushed once the entry is gone, covers nothing.
    (:test)
    function theCardKnowsTheEntryItCovers(logger as Test.Logger) as Lang.Boolean {
        withAlert(item({}), false);
        var a = Alerts.current(ID) as Lang.Dictionary;
        var entry = new BolusEntryView();
        entry.onShow();
        Test.assert(Nav.flowView() == entry);
        var card = Nav.newCard(a, false);
        Test.assert(card.under() == entry);
        Test.assert(Nav.newCard(a, true).under() == null);
        // Covered by the card, the entry is no longer the one showing; the card still knows it.
        entry.onHide();
        Test.assert(Nav.flowView() == null);
        Test.assert(card.under() == entry);
        Test.assert(Nav.newCard(a, false).under() == null);
        BolusFlow.mode = "carbs";
        BolusFlow.carbs = 20;
        Test.assert(Nav.bolusFromAlert(a, NOW, card.under()));
        Support.eq(BolusFlow.carbs, 20);
        Support.eq(opened(), ["closed"]);
        // The confirm records itself too, and an entry shown again after the card closes is current again.
        var hold = new HoldView();
        hold.onShow();
        Test.assert(Nav.flowView() == hold);
        hold.onHide();
        entry.onShow();
        Test.assert(Nav.flowView() == entry);
        entry.onHide();
        return true;
    }

    // A card pushed over a card that covers the bolus entry covers the entry too, so Bolus on it goes back to
    // what was dialed rather than starting over.
    (:test)
    function aCardOverACardStillKnowsTheEntry(logger as Test.Logger) as Lang.Boolean {
        withAlert(item({}), false);
        var a = Alerts.current(ID) as Lang.Dictionary;
        var entry = new BolusEntryView();
        entry.onShow();
        var first = Nav.newCard(a, false);
        entry.onHide();
        first.onShow();
        var second = Nav.newCard(a, false);
        Test.assert(second.under() == entry);
        first.onHide();
        Test.assert(Nav.cardView() == null);
        // Once the first card has closed, a new one covers nothing it doesn't see.
        Test.assert(Nav.newCard(a, false).under() == null);
        return true;
    }

    // Answered on the phone, the alert leaves the status and its card closes itself, sending nothing: only
    // the user's swipe or BACK sends Dismiss.
    (:test)
    function aCardClosingItselfSendsNoDismiss(logger as Test.Logger) as Lang.Boolean {
        withAlert(item({}), false);
        var card = new AlertNoticeView(Alerts.current(ID) as Lang.Dictionary, false);
        var stack = new TestViewStack([new TestEntryView(), card]);
        Test.assert(Status.accept(Support.status({ "alerts" => [], "sentAt" => NOW + 5 }), NOW + 5));
        Alerts.onStatus(NOW + 5);
        Test.assert(card.cleared());
        Test.assert(Nav.closeClearedAlert(stack, 10000));
        Support.eq(stack.size(), 1);
        Support.eq(Link.testSent.size(), 0);
        return true;
    }

    // When a bolus can't start, Bolus sends nothing and opens nothing; the card stays.
    (:test)
    function bolusWaitsWhenABolusCantStart(logger as Test.Logger) as Lang.Boolean {
        withAlert(item({}), false);
        Support.phoneGone();
        Test.assert(!Nav.bolusFromAlert(Alerts.current(ID) as Lang.Dictionary, NOW, null));
        Support.eq(Link.testSent.size(), 0);
        Support.eq(opened().size(), 0);
        Test.assert(BolusFlow.startBlock(NOW) != null);
        return true;
    }

    // Answered on the phone, or cleared by a bolus: the next status leaves it out, and its card offers
    // nothing more.
    (:test)
    function aWithdrawnAlertOffersNothing(logger as Test.Logger) as Lang.Boolean {
        withAlert(item({}), false);
        var card = new AlertNoticeView(Alerts.current(ID) as Lang.Dictionary, false);
        Support.eq(card.actions(), ["bolus", "dismiss"]);
        Test.assert(Status.accept(Support.status({ "alerts" => [], "sentAt" => NOW + 5 }), NOW + 5));
        Support.eq(card.actions(), []);
        // A swipe now sends nothing: there's nothing left to dismiss.
        Test.assert(!card.offersBolus() && !card.swipeDismisses());
        return true;
    }
}
