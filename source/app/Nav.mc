using Toybox.Application.Storage;
using Toybox.Lang;
using Toybox.System;
using Toybox.WatchUi as Ui;

// The screens, in the order the phone sets, and the bolus flow's pushes.
module Nav {
    function viewFor(id as Lang.String) as [Ui.Views, Ui.InputDelegates] {
        if (id.equals("alerts")) { return [new AlertsListView(), new AlertsListDelegate()]; }
        if (id.equals("history")) { return [new CgmView(), new CgmDelegate()]; }
        if (id.equals("details")) { return [new DetailsView(), new DetailsDelegate()]; }
        if (id.equals("glucose")) { return [new MainView(false), new MainDelegate(false, "glucose")]; }
        if (id.equals("clock")) { return [new ClockView(), new ScreenDelegate("clock")]; }
        if (id.equals("bolusonly")) { return [new BolusOnlyView(), new BolusOnlyDelegate()]; }
        return [new MainView(true), new MainDelegate(true, "glance")];
    }

    function initialView() as [Ui.Views, Ui.InputDelegates] { return viewFor(Prefs.defaultScreen()); }

    function indexOf(id as Lang.String) as Lang.Number {
        var order = Prefs.screenOrder();
        for (var i = 0; i < order.size(); i += 1) {
            var o = order[i];
            if (o instanceof Lang.String && o.equals(id)) { return i; }
        }
        return -1;
    }

    // Next and previous in the order; at either end the swipe is swallowed.
    function goNext(current as Lang.String) as Lang.Boolean {
        var order = Prefs.screenOrder();
        var i = indexOf(current);
        if (i < 0 || i + 1 >= order.size()) { return true; }
        var vd = viewFor(order[i + 1] as Lang.String);
        Ui.switchToView(vd[0], vd[1], Ui.SLIDE_UP);
        return true;
    }

    function goPrev(current as Lang.String) as Lang.Boolean {
        var order = Prefs.screenOrder();
        var i = indexOf(current);
        if (i <= 0) { return true; }
        var vd = viewFor(order[i - 1] as Lang.String);
        Ui.switchToView(vd[0], vd[1], Ui.SLIDE_DOWN);
        return true;
    }

    // Cancel, from the main screen's button or the request screen's: sends the cancel, and warns when it may
    // not stop the bolus. A cancel of this watch's own request turns the button to "Cancelling"; one of a
    // bolus started elsewhere leaves it "Cancel", so a note says it went. The phone hasn't answered lately:
    // ask it now, so the button shows what it says.
    function pressCancel(now as Lang.Number) as Void {
        // A cleared alert's card closed itself just now: the press may have been meant for the card.
        if (!pressAfterCardTaken(System.getTimer())) { return; }
        var sent = BolusFlow.cancel(now);
        var warning = BolusFlow.cancelWarning(sent, now);
        if (warning != null) {
            Banner.warn(warning);
        } else if (!BolusFlow.cancelling(now)) {
            Banner.note("Cancel sent");
        }
        if (!Link.phoneLive(now)) { Controller.askPhone(now); }
    }

    // A press of a blocked bolus button that asked the phone. What came of it shows on the button itself,
    // where the user is looking, for exactly as long as it lasts: "Checking phone…" until the phone answers
    // or the ask runs out, and then whatever the button says; an ask that couldn't go, for a few seconds.
    var _askedAt as Lang.Number = 0;
    var _askWent as Lang.Boolean = false;
    const NOT_SENT_SEC = 3;

    function asked(went as Lang.Boolean, now as Lang.Number) as Void {
        _askedAt = now;
        _askWent = went;
    }

    // What the button says in place of its reason, or null.
    function askText(now as Lang.Number) as Lang.String? {
        if (_askedAt == 0 || now < _askedAt) { return null; }
        if (_askWent) {
            return (Link.outstanding() && now - _askedAt < Link.REPLY_SEC) ? "Checking phone…" : null;
        }
        return (now - _askedAt < NOT_SENT_SEC) ? "Not sent — try again" : null;
    }

    // From the app's tick: true once the button's word has run out, so the button is drawn again.
    function askEnded(now as Lang.Number) as Lang.Boolean {
        if (_askedAt == 0 || askText(now) != null) { return false; }
        _askedAt = 0;
        return true;
    }

    // For tests: as at launch.
    function reset() as Void { _askedAt = 0; }

    // The bolus button. With a bolus to cancel it cancels; otherwise it opens entry when a bolus may start.
    function pressBolus() as Void { pressBolusAt(Status.now()); }

    // Separate from pressBolus so tests can drive the clock.
    function pressBolusAt(now as Lang.Number) as Void {
        if (BolusFlow.canCancel()) {
            pressCancel(now);
            Ui.requestUpdate();
            return;
        }
        if (!BolusFlow.canStart(now)) {
            // The phone can't hear the watch: the button already says to restart the watch. Ask again in case
            // it's back (a chart ask still standing goes with the poll, and its answer clears the block).
            // The phone hasn't answered lately: ask it now rather than at the next poll, which can be two
            // minutes off, so the button opens as soon as it answers.
            if (Link.sayOneWay(now) || !Link.phoneLive(now)) {
                asked(Controller.checkPhone(now), now);
                Ui.requestUpdate();
            }
            return;
        }
        BolusFlow.forgetIfSettled();
        BolusFlow.reset();
        // The entry's dose and gate rest on what the phone says now: ask it at once, with a fresh CGM read.
        Controller.checkPhone(now);
        if (!introShown()) {
            Store.save(Store.INTRO_SHOWN, true);
            Ui.pushView(new BolusIntroView(), new BolusIntroDelegate(), Ui.SLIDE_LEFT);
            return;
        }
        var v = new BolusEntryView();
        Ui.pushView(v, new BolusEntryDelegate(v), Ui.SLIDE_LEFT);
    }

    function introShown() as Lang.Boolean {
        var v = Storage.getValue(Store.INTRO_SHOWN);
        return v instanceof Lang.Boolean && v;
    }

    function continueToEntry() as Void {
        var v = new BolusEntryView();
        Ui.switchToView(v, new BolusEntryDelegate(v), Ui.SLIDE_LEFT);
    }

    // The 1 → 2 → 3 confirm (touch) or the two-button hold.
    function openConfirm(replace as Lang.Boolean) as Void {
        var v = new HoldView();
        var d = new HoldDelegate(v);
        if (replace) { Ui.switchToView(v, d, Ui.SLIDE_LEFT); } else { Ui.pushView(v, d, Ui.SLIDE_LEFT); }
    }

    // An alert's card, new or tapped in the list.
    function pushAlert(a as Lang.Dictionary, fromList as Lang.Boolean) as Void {
        var v = new AlertNoticeView(a, fromList);
        Ui.pushView(v, new AlertCardDelegate(v), Ui.SLIDE_UP);
    }

    // When a cleared alert's card last closed itself, by System.getTimer().
    var _cardClosedAtMs as Lang.Number? = null;

    // Closes the card on top of `stack` if its alert has cleared and nobody is pressing it: one card a call,
    // so cards stacked over it close one by one, each judged when it's on top (a card under another can't be
    // popped, and shows "Cleared" until it surfaces). Anything but an alert card is never popped. True when
    // one closed.
    function closeClearedAlert(stack as ViewStack, nowMs as Lang.Number) as Lang.Boolean {
        var top = stack.top();
        if (!(top instanceof AlertNoticeView) || !top.closesAt(nowMs)) { return false; }
        stack.pop();
        _cardClosedAtMs = nowMs;
        return true;
    }

    // A press counts unless a card closed itself within its settle time: the press may have been meant for
    // the card, as one that lands on a card just shown may be meant for the screen beneath.
    function pressAfterCardTaken(nowMs as Lang.Number) as Lang.Boolean {
        var at = _cardClosedAtMs;
        return at == null || nowMs - at >= AlertNoticeView.SETTLE_MS || nowMs < at;
    }

    function resetCards() as Void { _cardClosedAtMs = null; }

    function isTouch() as Lang.Boolean {
        var s = System.getDeviceSettings();
        return (s has :isTouchScreen) ? (s.isTouchScreen == true) : false;
    }

    function inRect(x as Lang.Numeric, y as Lang.Numeric, r as Lang.Array<Lang.Numeric>) as Lang.Boolean {
        return x >= r[0] && x <= r[0] + r[2] && y >= r[1] && y <= r[1] + r[3];
    }

    function screenSize() as [Lang.Number, Lang.Number] {
        var s = System.getDeviceSettings();
        return [s.screenWidth, s.screenHeight];
    }
}

// The app's view stack, as `Nav.closeClearedAlert` sees it; tests give their own.
class ViewStack {
    function initialize() {}

    function top() as Ui.View? {
        if (!(Ui has :getCurrentView)) { return null; }
        return Ui.getCurrentView()[0];
    }

    function pop() as Void { Ui.popView(Ui.SLIDE_DOWN); }
}

// Swipes between the screens, for a screen with nothing else to press.
class ScreenDelegate extends FaDelegate {
    private var _id as Lang.String;
    function initialize(id as Lang.String) {
        FaDelegate.initialize();
        _id = id;
    }
    function nextPage() as Lang.Boolean { return Nav.goNext(_id); }
    function previousPage() as Lang.Boolean { return Nav.goPrev(_id); }
}
