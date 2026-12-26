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
        if (id.equals("clock")) { return [new ClockView(), new ClockDelegate()]; }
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
    // where the user is looking, for exactly as long as it lasts: "Checking phone" until the phone answers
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
            return (Link.outstanding() && now - _askedAt < Link.REPLY_SEC) ? "Checking phone" : null;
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
    function reset() as Void {
        _askedAt = 0;
        _entryClosesBack = true;
        _entryOver = "screen";
        _clockShown = null;
        _requestShownFor = null;
        _bolusScreenShown = null;
        _cardPushed = null;
    }

    // The bolus button. With a bolus to cancel it cancels; otherwise it opens entry when a bolus may start.
    function pressBolus() as Void { pressBolusAt(Status.now()); }

    // Separate from pressBolus so tests can drive the clock.
    function pressBolusAt(now as Lang.Number) as Void {
        if (BolusFlow.canCancel()) {
            pressCancel(now);
            Ui.requestUpdate();
            return;
        }
        pressStartAt(now);
    }

    // The start half of a split button (BolusFlow.splitButton), or the button when nothing can be cancelled:
    // the review, or the entry when a bolus may start.
    function pressStartAt(now as Lang.Number) as Void {
        // An unknown outcome blocks a bolus on a pump with no screen: the button opens its review, where it may
        // be cleared beside a fresh read of the pump.
        if (BolusFlow.reviewOffered(now)) {
            openReview(now);
            return;
        }
        if (!BolusFlow.canStart(now)) {
            // The phone can't hear the watch: the button already says to restart the watch. Ask again in case
            // it's back (a chart ask still standing goes with the poll, and its answer clears the block).
            // The phone hasn't answered lately: ask it now rather than at the next poll, which can be half a
            // minute off, so the button opens as soon as it answers.
            if (Link.sayOneWay(now) || !Link.phoneLive(now)) {
                asked(Controller.checkPhone(now), now);
                Ui.requestUpdate();
            }
            return;
        }
        openEntry(now, null, false);
    }

    // Bolus, on an alert that offers it (the missed-meal alert): tells the phone, which withdraws the alert,
    // then opens the bolus button's own entry in the card's place. The alert never doses: the entry starts
    // from its pre-fill when it carries one the entry can take, and the dose is confirmed as any other. False,
    // sending nothing, when a bolus can't start now; the card stays, and BolusFlow.startBlock says why.
    //
    // A card that came up over a bolus being entered (`under`) closes back to it as it is, so what the user
    // dialed is never lost: the pre-fill goes in only when that entry is still empty. One over the request
    // screen closes, and the entry takes the request screen's place: the request it showed has ended.
    function bolusFromAlert(a as Lang.Dictionary, now as Lang.Number, under as Ui.View?) as Lang.Boolean {
        if (!BolusFlow.canStart(now)) { return false; }
        Alerts.act(Alerts.idOf(a), "bolus", now);
        if (inBolusFlow(under)) {
            if ((under instanceof BolusEntryView || under instanceof BolusIntroView) && BolusFlow.entryEmpty()) {
                fillFrom(a);
            }
            closeCard();
            return true;
        }
        if (isRequestScreen(under)) { closeCard(); }
        openEntry(now, a, true);
        // Right over the screen with the bolus button, the entry closes back to it once the request is sent,
        // rather than putting a second one over it; over another card, back to that card, which is still
        // waiting for the user and would otherwise be buried under a new bolus screen.
        // A clock screen the watch goes to after a bolus is closed back to the same way.
        var toClock = under instanceof ClockView && Prefs.clockAfterBolus();
        if (isBolusScreen(under) || under instanceof AlertNoticeView || toClock) { _entryClosesBack = true; }
        _entryOver = (under instanceof AlertNoticeView) ? "card" : (toClock ? "clock" : "screen");
        return true;
    }

    // A screen of a bolus not yet sent: the entry, the first-bolus intro before it, or a question or confirm
    // after it. Not the request screen (noticeRequest), which shows a request already sent.
    function inBolusFlow(v as Ui.View?) as Lang.Boolean {
        return v instanceof BolusEntryView || v instanceof BolusIntroView || v instanceof CorrectionView
            || v instanceof StaleBolusView || (v instanceof HoldView && !(v as HoldView).asRequest);
    }

    function isRequestScreen(v as Ui.View?) as Lang.Boolean {
        return v instanceof HoldView && (v as HoldView).asRequest;
    }

    function fillFrom(a as Lang.Dictionary) as Void {
        BolusFlow.prefill(Wire.int(a, "prefillCarbs", 0, Wire.MAX_CARBS_G), Wire.int(a, "prefillFoodMU", 0, Wire.MAX_MU));
    }

    // The bolus screen showing now, or null. Each of them records itself when shown and clears itself when
    // hidden (BolusFlowView), so the code pushing an alert's card knows whether it covers a bolus being
    // entered, without asking the system what's on top. Held weakly, so a closed screen isn't kept.
    var _flowShown as Lang.WeakReference? = null;

    function flowShown(v as Ui.View) as Void { _flowShown = v.weak(); }

    function flowHidden(v as Ui.View) as Void {
        if (flowView() == v) { _flowShown = null; }
    }

    function flowView() as Ui.View? {
        var w = _flowShown;
        if (w == null || !w.stillAlive()) { return null; }
        var v = w.get();
        return (v instanceof Ui.View) ? v : null;
    }

    // The review of the unknown outcome, asked of the phone as it opens.
    function openReview(now as Lang.Number) as Void {
        Review.start(now);
        open(new ReviewView(), new ReviewDelegate(), false);
    }

    // A fresh entry, started from `prefillFrom`'s pre-fill when it has one; `replace` takes the place of the
    // view on top (an alert's card) rather than going over it.
    function openEntry(now as Lang.Number, prefillFrom as Lang.Dictionary?, replace as Lang.Boolean) as Void {
        _entryClosesBack = !replace;
        _entryOver = "screen";
        BolusFlow.forgetIfSettled();
        BolusFlow.reset();
        if (prefillFrom != null) { fillFrom(prefillFrom); }
        // The entry's dose and gate rest on what the phone says now: ask it at once, with a fresh CGM read.
        Controller.checkPhone(now);
        if (!introShown()) {
            Store.save(Store.INTRO_SHOWN, true);
            open(new BolusIntroView(), new BolusIntroDelegate(), replace);
            return;
        }
        var v = new BolusEntryView();
        open(v, new BolusEntryDelegate(v), replace);
    }

    // For tests: when set, the entry's views are added here rather than shown, and a card closed (back to a
    // bolus, or dismissed) as "closed".
    var testOpened as Lang.Array? = null;

    function closeCard() as Void {
        var opened = testOpened;
        if (opened != null) {
            opened.add("closed");
        } else {
            Ui.popView(Ui.SLIDE_DOWN);
        }
    }

    function open(v as Ui.View, d as Ui.BehaviorDelegate, replace as Lang.Boolean) as Void {
        var opened = testOpened;
        if (opened != null) {
            opened.add(v);
        } else if (replace) {
            Ui.switchToView(v, d, Ui.SLIDE_LEFT);
        } else {
            Ui.pushView(v, d, Ui.SLIDE_LEFT);
        }
    }

    function introShown() as Lang.Boolean {
        var v = Storage.getValue(Store.INTRO_SHOWN);
        return v instanceof Lang.Boolean && v;
    }

    function continueToEntry() as Void {
        var v = new BolusEntryView();
        Ui.switchToView(v, new BolusEntryDelegate(v), Ui.SLIDE_LEFT);
    }

    // Once sent, the entry closes back to what's under it: the screen with the bolus button (its own press,
    // or an alert card's Bolus with that screen right under the card), or another alert card.
    var _entryClosesBack as Lang.Boolean = true;
    // What the entry closes back to: another alert's "card", still waiting for the user; the "clock"; or a "screen".
    var _entryOver as Lang.String = "screen";

    // Once the request is with the phone, its progress shows on the bolus screen, on the line under the
    // reading and on the button (Cancel until it ends), rather than on a screen of its own: the confirm and
    // the entry under it close. An entry that took the place of an alert card over a screen without the
    // bolus button closes to the bolus screen. The request screen brought back over another screen
    // (noticeRequest) closes back to it. Where the user chose the clock screen for after a bolus, it takes the place of
    // the bolus screen, and shows the same progress as a drop (ClockBolus).
    function leaveConfirm(v as HoldView) as Void {
        if (v.asRequest) {
            popTop(Ui.SLIDE_RIGHT);
            return;
        }
        popTop(Ui.SLIDE_IMMEDIATE);
        var toClock = Prefs.clockAfterBolus() && _entryOver.equals("screen");
        if (_entryClosesBack) {
            popTop(toClock ? Ui.SLIDE_IMMEDIATE : Ui.SLIDE_RIGHT);
            if (!toClock) { return; }
        }
        show(toClock ? "clock" : bolusScreenId(), Ui.SLIDE_RIGHT);
    }

    // Puts a screen in the place of the one on top.
    function show(id as Lang.String, transition as Ui.SlideType) as Void {
        var vd = viewFor(id);
        var opened = testOpened;
        if (opened != null) {
            opened.add(vd[0]);
        } else {
            Ui.switchToView(vd[0], vd[1], transition);
        }
    }

    function popTop(transition as Ui.SlideType) as Void {
        var opened = testOpened;
        if (opened != null) {
            opened.add("popped");
        } else {
            Ui.popView(transition);
        }
    }

    // The screen with the bolus button: the first screen when it has one, else the first in the order that
    // does, else the glance.
    function bolusScreenId() as Lang.String {
        var first = Prefs.defaultScreen();
        if (first.equals("glance") || first.equals("bolusonly")) { return first; }
        var order = Prefs.screenOrder();
        for (var i = 0; i < order.size(); i += 1) {
            var o = order[i];
            if (o instanceof Lang.String && (o.equals("glance") || o.equals("bolusonly"))) { return o; }
        }
        return "glance";
    }

    // The request (and its state) whose screen was last brought back, or found already showing.
    var _requestShownFor as Lang.String? = null;

    // The request ended in something the user has to read or answer (BolusFlow.needsUser): its screen comes
    // back over whatever shows, with a buzz, once for each state it reaches, as the user is no longer looking
    // at it. Not over a bolus being entered or confirmed (a newer one), nor when its screen is already up
    // (it shows the new state itself), even under an alert card: the bolus screen's line says how it ended.
    // From the app's tick and each message, while the app is in front.
    function noticeRequest(now as Lang.Number) as Void {
        var key = BolusFlow.attentionKey(now);
        if (key == null || key.equals(_requestShownFor)) { return; }
        _requestShownFor = key;
        var shown = flowView();
        if (inBolusFlow(shown) || isRequestScreen(shown)) { return; }
        var card = cardView();
        var under = (card != null) ? card.under() : null;
        // Through a stack of cards, each covering the one before, to what the first came up over. Bounded:
        // a card only ever covers an older one.
        for (var i = 0; i < 8 && under instanceof AlertNoticeView; i += 1) { under = (under as AlertNoticeView).under(); }
        if (inBolusFlow(under) || isRequestScreen(under)) { return; }
        var v = new HoldView();
        v.sent = true;
        v.asRequest = true;
        open(v, new HoldDelegate(v), false);
        if (testOpened == null && Alerts.vibrationAllowed()) { Alerts.buzz(false); }
    }

    // The 1 → 2 → 3 confirm (touch) or the two-button hold.
    function openConfirm(replace as Lang.Boolean) as Void {
        var v = new HoldView();
        var d = new HoldDelegate(v);
        if (replace) { Ui.switchToView(v, d, Ui.SLIDE_LEFT); } else { Ui.pushView(v, d, Ui.SLIDE_LEFT); }
    }

    // An alert's card, new or tapped in the list.
    function pushAlert(a as Lang.Dictionary, fromList as Lang.Boolean) as Void {
        var v = newCard(a, fromList);
        var opened = testOpened;
        if (opened != null) {
            opened.add(v);
        } else {
            Ui.pushView(v, new AlertCardDelegate(v), Ui.SLIDE_UP);
        }
        _cardPushed = v.weak();
    }

    // The card pushed last, until a card shows: several pushed at once (Controller.announce) show only once
    // the push is done, the top one first, so until then the one pushed before is what a new one covers.
    var _cardPushed as Lang.WeakReference? = null;

    function cardPushed() as AlertNoticeView? {
        var w = _cardPushed;
        if (w == null || !w.stillAlive()) { return null; }
        var v = w.get();
        return (v instanceof AlertNoticeView) ? v : null;
    }

    // The card, with what it comes up over that matters to its Bolus: a bolus being entered, the screen with
    // the bolus button, the clock screen, or another card. One from the Alerts screen covers none. A card over another card
    // covers the bolus being entered that one covers, so it's still the one Bolus goes back to; otherwise it
    // covers that card, the one pushed just before it when they come up together.
    function newCard(a as Lang.Dictionary, fromList as Lang.Boolean) as AlertNoticeView {
        var v = new AlertNoticeView(a, fromList);
        if (!fromList) {
            var covered = flowView();
            var card = cardView();
            if (card == null) { card = cardPushed(); }
            if (covered == null && card != null) {
                var u = card.under();
                covered = inBolusFlow(u) ? u : card;
            }
            if (covered == null) { covered = bolusScreenView(); }
            if (covered == null) { covered = clockView(); }
            v.covers(covered);
        }
        return v;
    }

    // The screen with the bolus button showing now (the glance, or the bolus-only screen), or null; recorded
    // as the bolus screens are, held weakly.
    var _bolusScreenShown as Lang.WeakReference? = null;

    function bolusScreenShown(v as Ui.View) as Void { _bolusScreenShown = v.weak(); }

    function bolusScreenHidden(v as Ui.View) as Void {
        if (bolusScreenView() == v) { _bolusScreenShown = null; }
    }

    function bolusScreenView() as Ui.View? {
        var w = _bolusScreenShown;
        if (w == null || !w.stillAlive()) { return null; }
        var v = w.get();
        return (v instanceof Ui.View) ? v : null;
    }

    // The clock screen showing now, or null, recorded the same way.
    var _clockShown as Lang.WeakReference? = null;

    function clockShown(v as ClockView) as Void { _clockShown = v.weak(); }

    function clockHidden(v as ClockView) as Void {
        if (clockView() == v) { _clockShown = null; }
    }

    function clockView() as ClockView? {
        var w = _clockShown;
        if (w == null || !w.stillAlive()) { return null; }
        var v = w.get();
        return (v instanceof ClockView) ? v : null;
    }

    function isBolusScreen(v as Ui.View?) as Lang.Boolean {
        return v instanceof BolusOnlyView || (v instanceof MainView && (v as MainView).showsBolus());
    }

    // The alert card showing now, or null; recorded as the bolus screens are (AlertNoticeView's onShow and
    // onHide), held weakly.
    var _cardShown as Lang.WeakReference? = null;

    function cardShown(v as AlertNoticeView) as Void {
        _cardShown = v.weak();
        _cardPushed = null;
    }

    function cardHidden(v as AlertNoticeView) as Void {
        if (cardView() == v) { _cardShown = null; }
    }

    function cardView() as AlertNoticeView? {
        var w = _cardShown;
        if (w == null || !w.stillAlive()) { return null; }
        var v = w.get();
        return (v instanceof AlertNoticeView) ? v : null;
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
