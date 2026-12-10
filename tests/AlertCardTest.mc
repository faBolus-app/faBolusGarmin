using Toybox.Lang;
using Toybox.Test;
using Toybox.WatchUi as Ui;

// A card whose alert leaves the phone's status (cleared on the pump, on the phone, or by this watch with the
// pump's confirmation) says so and closes itself, once nobody is pressing it. Stacked cards each close when
// they're on top, and nothing but an alert card is ever popped.
(:typecheck([disableBackgroundCheck, disableGlanceCheck]))
module AlertCardTest {
    const NOW = Support.NOW;
    const LOW = "pump.alert.2";
    const DOWN = "app.pumpDisconnected";

    function card(id as Lang.String) as AlertNoticeView {
        return new AlertNoticeView(Alerts.current(id) as Lang.Dictionary, false);
    }

    // The status with only these alerts of the golden one's, received `at`.
    function listing(ids as Lang.Array, at as Lang.Number) as Void {
        var all = (Support.payloadOf(Rez.JsonData.fixture_status)["alerts"] as Lang.Array);
        var kept = [] as Lang.Array;
        for (var i = 0; i < all.size(); i += 1) {
            var a = all[i] as Lang.Dictionary;
            if (Wire.contains(ids, Alerts.idOf(a))) { kept.add(a); }
        }
        Test.assert(Status.accept(Support.status({ "alerts" => kept }), at));
        Alerts.onStatus(at);
    }

    (:test)
    function aCardClosesWhenThePumpClearsItsAlert(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        var screen = new TestEntryView();
        var low = card(LOW);
        var stack = new TestViewStack([screen, low]);
        Test.assert(!low.cleared());
        Test.assert(!Nav.closeClearedAlert(stack, 10000));
        // The next status leaves it out.
        listing([DOWN], NOW + 5);
        Test.assert(low.cleared());
        Test.assert(Nav.closeClearedAlert(stack, 10000));
        Support.eq(stack.size(), 1);
        // The screen beneath is never popped.
        Test.assert(!Nav.closeClearedAlert(stack, 20000));
        Test.assert(stack.top() == screen);
        return true;
    }

    // Cleared from the phone, the status leaves it out just the same; cleared by this watch, the pump's
    // confirmation closes it even while a status sent before the pump's next read still lists it.
    (:test)
    function aCardClosesWhenThePhoneOrThisWatchClearsIt(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        var low = card(LOW);
        var stack = new TestViewStack([new TestEntryView(), low]);
        Test.assert(Alerts.dismiss(LOW, NOW));
        var id = Alerts._dismissId as Lang.String;
        Test.assert(Alerts.onDismissResult({ "requestId" => id, "alertId" => LOW, "result" => "cleared" }, NOW + 1));
        listing([LOW, DOWN], NOW + 2);
        Test.assert(low.cleared());
        Test.assert(Nav.closeClearedAlert(stack, 10000));
        Support.eq(stack.size(), 1);
        return true;
    }

    // Two cards, the newer on top. Only the one on top can close: one under a card whose alert stands says
    // "Cleared" until the user closes the card over it, then closes; both cleared close one a call.
    (:test)
    function stackedCardsCloseOneByOneAndNothingElse(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        var screen = new TestEntryView();
        var low = card(LOW);
        var down = card(DOWN);
        var stack = new TestViewStack([screen, low, down]);
        listing([DOWN], NOW + 5);
        Test.assert(low.cleared());
        Test.assert(!Nav.closeClearedAlert(stack, 10000));
        Support.eq(stack.size(), 3);
        stack.pop();
        Test.assert(Nav.closeClearedAlert(stack, 11000));
        Test.assert(stack.top() == screen);

        Support.connected();
        low = card(LOW);
        down = card(DOWN);
        stack = new TestViewStack([screen, low, down]);
        listing([], NOW + 5);
        Test.assert(Nav.closeClearedAlert(stack, 10000));
        Test.assert(stack.top() == low);
        Test.assert(Nav.closeClearedAlert(stack, 11000));
        Test.assert(!Nav.closeClearedAlert(stack, 12000));
        Test.assert(stack.top() == screen);
        return true;
    }

    // A card pressed within its settle time doesn't close under the press, which would land on the screen
    // beneath; a bolus cancel pressed just after a card closed itself isn't taken either.
    (:test)
    function aCardBeingPressedWaits(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        var low = card(LOW);
        var stack = new TestViewStack([new TestEntryView(), low]);
        listing([DOWN], NOW + 5);
        low.pressedAt(10000);
        Test.assert(!Nav.closeClearedAlert(stack, 10000 + AlertNoticeView.SETTLE_MS - 1));
        Test.assert(Nav.closeClearedAlert(stack, 10000 + AlertNoticeView.SETTLE_MS));
        var closedAt = 10000 + AlertNoticeView.SETTLE_MS;
        Test.assert(!Nav.pressAfterCardTaken(closedAt + 1));
        Test.assert(!Nav.pressAfterCardTaken(closedAt + AlertNoticeView.SETTLE_MS - 1));
        Test.assert(Nav.pressAfterCardTaken(closedAt + AlertNoticeView.SETTLE_MS));
        return true;
    }

    // Before any status, or with a status that still lists it, a card stays.
    (:test)
    function aCardStaysWhileItsAlertStands(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        var low = card(LOW);
        listing([LOW, DOWN], NOW + 5);
        Test.assert(!low.cleared());
        Support.fresh();
        Test.assert(!Status.present());
        Test.assert(!low.cleared());
        return true;
    }

    // The app's tick closes a cleared card while the app is open.
    (:test)
    function theTickClosesACardInTheForeground(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        var low = card(LOW);
        var stack = new TestViewStack([new TestEntryView(), low]);
        Controller.setViews(stack);
        Controller.initialView();
        listing([DOWN], NOW + 5);
        Controller.tickAt(NOW + 6);
        Support.eq(stack.size(), 1);
        Controller.reset();
        return true;
    }
}

// A view stack the tests hold, bottom first.
(:typecheck([disableBackgroundCheck, disableGlanceCheck]))
class TestViewStack extends ViewStack {
    var views as Lang.Array;

    function initialize(v as Lang.Array) {
        ViewStack.initialize();
        views = v;
    }

    function top() as Ui.View? { return views.size() > 0 ? views[views.size() - 1] as Ui.View : null; }

    function pop() as Void { if (views.size() > 0) { views = views.slice(0, views.size() - 1); } }

    function size() as Lang.Number { return views.size(); }
}
