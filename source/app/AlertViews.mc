using Toybox.Graphics as Gfx;
using Toybox.Lang;
using Toybox.System;
using Toybox.WatchUi as Ui;

// The phone's active alerts. Tapping one asks to clear it on the pump when it can be cleared, and shows
// it otherwise.
class AlertsListView extends FaView {
    static const MAX_ROWS = 4;

    function initialize() { FaView.initialize(); }

    static function rowRect(i as Lang.Number, w as Lang.Number, h as Lang.Number) as Lang.Array<Lang.Numeric> {
        return [w * 0.12, h * (0.20 + 0.16 * i), w * 0.76, h * 0.15];
    }

    function draw(dc as Gfx.Dc) as Void {
        dc.setColor(Gfx.COLOR_WHITE, Gfx.COLOR_BLACK);
        dc.clear();
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        var vc = Gfx.TEXT_JUSTIFY_CENTER | Gfx.TEXT_JUSTIFY_VCENTER;
        dc.setColor(Gfx.COLOR_LT_GRAY, Gfx.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 0.13, Gfx.FONT_XTINY, "Alerts", vc);
        var list = Alerts.shown();
        if (list.size() == 0) {
            dc.setColor(Gfx.COLOR_GREEN, Gfx.COLOR_TRANSPARENT);
            dc.drawText(cx, h / 2, Gfx.FONT_SMALL, Status.present() ? "No alerts" : "Waiting for phone", vc);
            return;
        }
        var shown = (list.size() < MAX_ROWS) ? list.size() : MAX_ROWS;
        for (var i = 0; i < shown; i += 1) {
            var a = list[i] as Lang.Dictionary;
            var r = rowRect(i, w, h);
            var critical = Wire.text(a, "severity", "").equals("critical");
            dc.setColor(critical ? 0x4A0000 : 0x3A2A00, Gfx.COLOR_TRANSPARENT);
            dc.fillRoundedRectangle(r[0], r[1], r[2], r[3], 8);
            dc.setColor(critical ? Gfx.COLOR_RED : Gfx.COLOR_YELLOW, Gfx.COLOR_TRANSPARENT);
            dc.drawText(cx, r[1] + r[3] / 2, Gfx.FONT_XTINY, Wire.text(a, "title", "Alert"), vc);
            if (!Nav.isTouch() && i == 0) {
                dc.setPenWidth(2);
                dc.drawRoundedRectangle(r[0], r[1], r[2], r[3], 8);
                dc.setPenWidth(1);
            }
        }
        var note = Alerts.note();
        dc.setColor(note != null ? Gfx.COLOR_ORANGE : Gfx.COLOR_DK_GRAY, Gfx.COLOR_TRANSPARENT);
        // Low enough to clear a fourth row, where the round screen is narrow: every note is one short line.
        dc.drawText(cx, h * 0.875, Gfx.FONT_XTINY,
                    (note != null) ? note : (Nav.isTouch() ? "tap an alert" : "START: top alert"), vc);
    }
}

class AlertsListDelegate extends FaDelegate {
    function initialize() { FaDelegate.initialize(); }

    function tap(evt as Ui.ClickEvent) as Lang.Boolean {
        var c = evt.getCoordinates();
        var size = Nav.screenSize();
        var list = Alerts.shown();
        var n = (list.size() < AlertsListView.MAX_ROWS) ? list.size() : AlertsListView.MAX_ROWS;
        for (var i = 0; i < n; i += 1) {
            if (Nav.inRect(c[0], c[1], AlertsListView.rowRect(i, size[0], size[1]))) {
                Nav.pushAlert(list[i] as Lang.Dictionary, true);
                return true;
            }
        }
        return true;
    }

    function select() as Lang.Boolean {
        if (Nav.isTouch()) { return false; }
        var list = Alerts.shown();
        if (list.size() > 0) { Nav.pushAlert(list[0] as Lang.Dictionary, true); }
        return true;
    }

    function nextPage() as Lang.Boolean { return Nav.goNext("alerts"); }
    function previousPage() as Lang.Boolean { return Nav.goPrev("alerts"); }
}

// An alert's card: what it is, in its severity's colour, and what it says. One the pump lets a remote clear has
// a "Clear on pump" button ("Dismiss" on a pump with no screen), the one dismiss path: a tap beside it does
// nothing, and BACK or a swipe closes the card without clearing. A card with no button closes on a tap. The
// alert stays listed until the pump confirms it cleared. Once the phone's status no longer lists it (cleared on
// the pump or the phone), the card says "Cleared" and closes itself (`Nav.closeClearedAlert`). The missed-meal
// alert offers Bolus and Dismiss instead of Clear: a Bolus button, and a swipe or BACK dismisses it. A tap
// beside the button does nothing there, so the one tap that acts is the button's. An alert repeating on the
// phone until acknowledged must be answered: its card closes only by its button, Clear on pump where the watch
// may clear it, else Acknowledge, which stops the phone's repeat and alarm (the alert stays listed while it
// holds). Nothing else closes it, short of the alert clearing; the button always does, even with the phone out
// of reach. The bolus's Cancel is never behind it: while a bolus goes or may start, or over a bolus being
// entered or its request screen, BACK or a swipe closes it too, sending nothing, and the alert stays listed and
// repeating on the phone.
class AlertNoticeView extends FaView {
    private var _alert as Lang.Dictionary;
    // Opened from the Alerts screen, which it closes back to, rather than come up over another screen.
    public var fromList as Lang.Boolean;

    function initialize(alert as Lang.Dictionary, fromList as Lang.Boolean) {
        FaView.initialize();
        _alert = alert;
        self.fromList = fromList;
    }

    // What the card came up over that matters to its Bolus, held weakly so a closed screen isn't kept: a bolus
    // being entered, which Bolus goes back to rather than starting another; or the screen with the bolus
    // button, or another card, which a bolus started from the card closes back to once sent. Set by
    // Nav.newCard, which pushes it.
    private var _under as Lang.WeakReference? = null;

    function covers(v as Ui.View?) as Void { _under = (v != null) ? v.weak() : null; }

    function under() as Ui.View? {
        var u = _under;
        if (u == null || !u.stillAlive()) { return null; }
        var v = u.get();
        return (v instanceof Ui.View) ? v : null;
    }

    function alert() as Lang.Dictionary { return _alert; }

    // A card can appear under a press meant for the screen it covers (START confirms a bolus there), so
    // for its first second it takes no press.
    static const SETTLE_MS = 1000;
    private var _shownAtMs as Lang.Number? = null;

    function onShow() as Void {
        _shownAtMs = System.getTimer();
        Nav.cardShown(self);
    }

    function onHide() as Void { Nav.cardHidden(self); }

    // For tests: when the card showed, so its settle time can be passed without waiting.
    function shownAtForTest(ms as Lang.Number) as Void { _shownAtMs = ms; }

    function takesPressAt(nowMs as Lang.Number) as Lang.Boolean {
        var at = _shownAtMs;
        return at != null && nowMs - at >= SETTLE_MS;
    }

    // The latest press or key on the card. A card closing itself under a press would hand the press to the
    // screen beneath (START cancels a bolus there), so it waits until nobody has pressed it for SETTLE_MS.
    private var _pressedAtMs as Lang.Number? = null;

    function pressedAt(nowMs as Lang.Number) as Void { _pressedAtMs = nowMs; }

    // The phone's latest status no longer lists the alert (or the pump confirmed this watch's clear). Before
    // any status there is nothing to judge by.
    function cleared() as Lang.Boolean {
        return Status.present() && Alerts.current(Alerts.idOf(_alert)) == null;
    }

    // Cleared, and left alone long enough to close without taking a press meant for it.
    function closesAt(nowMs as Lang.Number) as Lang.Boolean {
        var at = _pressedAtMs;
        return cleared() && (at == null || nowMs - at >= SETTLE_MS);
    }

    // What the latest status says, not the card's copy: an alert that went, or that a remote may no longer
    // clear, offers no Clear. One offering Bolus or Dismiss offers those instead.
    function clearable() as Lang.Boolean {
        var now = Alerts.current(Alerts.idOf(_alert));
        if (now == null || !Alerts.dismissable(now)) { return false; }
        var acts = Alerts.actions(now);
        return !Wire.contains(acts, "bolus") && !Wire.contains(acts, "dismiss");
    }

    // What the alert offers by the latest status: none once the phone has withdrawn it (answered on the
    // phone, or a bolus delivered).
    function actions() as Lang.Array {
        var now = Alerts.current(Alerts.idOf(_alert));
        return (now != null) ? Alerts.actions(now) : [];
    }

    function offersBolus() as Lang.Boolean { return Wire.contains(actions(), "bolus"); }

    // It repeats on the phone until acknowledged: the card closes only by its button, unless a bolus is below it.
    function mustAct() as Lang.Boolean { return Wire.contains(actions(), "acknowledge"); }

    // A bolus whose Cancel the card mustn't stand in front of: one going or that may be about to start, or a
    // bolus being entered or confirmed, or its request screen, under the card.
    function bolusBelow() as Lang.Boolean {
        var u = under();
        return BolusFlow.canCancel() || Nav.inBolusFlow(u) || Nav.isRequestScreen(u);
    }

    // Only its button closes it: one that must be answered, with no bolus below.
    function heldUntilAnswered() as Lang.Boolean { return mustAct() && !bolusBelow(); }

    // The Acknowledge button, for one that must be answered and can't be cleared from here.
    function offersAcknowledge() as Lang.Boolean { return mustAct() && !clearable(); }

    // A swipe or BACK dismisses the alert when it offers Dismiss, here and on the phone. One the phone has
    // already withdrawn closes without sending anything.
    function swipeDismisses() as Lang.Boolean { return Wire.contains(actions(), "dismiss"); }

    // Every card's one button, Bolus, Clear on pump or Acknowledge, is this size: a large target, with the text
    // above it starting higher to make room.
    static function buttonRect(w as Lang.Number, h as Lang.Number) as Lang.Array<Lang.Numeric> {
        return [w * 0.20, h * 0.62, w * 0.60, h * 0.18];
    }

    static function bolusRect(w as Lang.Number, h as Lang.Number) as Lang.Array<Lang.Numeric> { return buttonRect(w, h); }

    static function clearRect(w as Lang.Number, h as Lang.Number) as Lang.Array<Lang.Numeric> { return buttonRect(w, h); }

    // A button with its label in the largest font that fits inside it, measured in the watch's own fonts: "Bolus"
    // in the large one, a longer label a size or two down.
    function drawButton(dc as Gfx.Dc, touchLabel as Lang.String, keyLabel as Lang.String) as Void {
        var w = dc.getWidth();
        var r = buttonRect(w, dc.getHeight());
        dc.setColor(0x333333, Gfx.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(r[0], r[1], r[2], r[3], 10);
        dc.setColor(Gfx.COLOR_WHITE, Gfx.COLOR_TRANSPARENT);
        var label = Nav.isTouch() ? touchLabel : keyLabel;
        var fonts = [Gfx.FONT_SMALL, Gfx.FONT_TINY, Gfx.FONT_XTINY] as Lang.Array<Gfx.FontDefinition>;
        var font = Gfx.FONT_XTINY as Gfx.FontDefinition;
        for (var i = 0; i < fonts.size(); i += 1) {
            if (dc.getTextWidthInPixels(label, fonts[i]) <= r[2] - w * 0.06) {
                font = fonts[i];
                break;
            }
        }
        dc.drawText(w / 2, r[1] + r[3] / 2, font, label, Gfx.TEXT_JUSTIFY_CENTER | Gfx.TEXT_JUSTIFY_VCENTER);
    }

    function draw(dc as Gfx.Dc) as Void {
        dc.setColor(Gfx.COLOR_WHITE, Gfx.COLOR_BLACK);
        dc.clear();
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        var vc = Gfx.TEXT_JUSTIFY_CENTER | Gfx.TEXT_JUSTIFY_VCENTER;
        var touch = Nav.isTouch();
        var clear = clearable();
        var gone = cleared();
        var bolus = offersBolus();
        var ack = offersAcknowledge();
        var mustAct = mustAct();
        var dismisses = swipeDismisses();
        var critical = Wire.text(_alert, "severity", "").equals("critical");
        // A cleared card keeps its title, greyed, so the user sees which alert went.
        dc.setColor(gone ? Gfx.COLOR_LT_GRAY : critical ? Gfx.COLOR_RED : Gfx.COLOR_YELLOW, Gfx.COLOR_TRANSPARENT);
        // Up to two lines, inside the round screen's width near the top; the explanation starts below them.
        var lineH = dc.getFontHeight(Gfx.FONT_SMALL);
        // The fit needs a little headroom over two lines' height to wrap rather than truncate.
        var fitted = Gfx.fitTextToArea(Wire.text(_alert, "title", "Alert"), Gfx.FONT_SMALL, w * 0.72, lineH * 2 + lineH / 2,
                                       true);
        var title = (fitted != null) ? fitted : Wire.text(_alert, "title", "Alert");
        var titleH = (title.find("\n") != null) ? lineH * 2 : lineH;
        var button = bolus || clear || ack;
        var titleTop = button ? h * 0.12 : h * 0.16;
        dc.drawText(cx, titleTop + titleH / 2, Gfx.FONT_SMALL, title, vc);
        var body = gone ? "Cleared" : Wire.text(_alert, "body", "");
        if (body.length() > 0) {
            dc.setColor(gone ? Gfx.COLOR_GREEN : Gfx.COLOR_WHITE, Gfx.COLOR_TRANSPARENT);
            var bodyTop = titleTop + titleH + h * 0.02;
            var bodyH = (button ? h * 0.60 : h * 0.80) - bodyTop;
            dc.drawText(cx, bodyTop + bodyH / 2, Gfx.FONT_XTINY,
                        Gfx.fitTextToArea(body, Gfx.FONT_XTINY, w * 0.80, bodyH, true), vc);
        }
        // A pump with no screen: the phone's Dismiss, as Tandem's Mobi app words it.
        if (clear) {
            if (Status.noPumpScreen()) {
                drawButton(dc, "Dismiss", "START: dismiss");
            } else {
                drawButton(dc, "Clear on pump", "START: clear on pump");
            }
        }
        if (ack) { drawButton(dc, "Acknowledge", "START: acknowledge"); }
        if (bolus) { drawButton(dc, "Bolus", "START: bolus"); }
        // One that must be answered, over a bolus: BACK or a swipe goes back to the bolus and its Cancel.
        if (mustAct && bolusBelow()) {
            dc.setColor(Gfx.COLOR_DK_GRAY, Gfx.COLOR_TRANSPARENT);
            dc.drawText(cx, h * 0.85, Gfx.FONT_XTINY, touch ? "swipe to the bolus" : "BACK to the bolus", vc);
            return;
        }
        // A card with Clear or Acknowledge shows only its button. One that must be answered can't be closed
        // otherwise, and one the watch may clear is for clearing (BACK still closes it, unhinted).
        if (mustAct || clear) { return; }
        dc.setColor(Gfx.COLOR_DK_GRAY, Gfx.COLOR_TRANSPARENT);
        var close = dismisses ? (touch ? "swipe to dismiss" : "BACK to dismiss")
            : (touch ? "tap to close" : (bolus ? "BACK to close" : "START to close"));
        dc.drawText(cx, h * 0.85, Gfx.FONT_XTINY, close, vc);
    }
}

class AlertCardDelegate extends FaDelegate {
    private var _view as AlertNoticeView;

    function initialize(view as AlertNoticeView) {
        FaDelegate.initialize();
        _view = view;
    }

    function tap(evt as Ui.ClickEvent) as Lang.Boolean {
        _view.pressedAt(System.getTimer());
        var c = evt.getCoordinates();
        return tapAt(c[0], c[1], System.getTimer());
    }

    // A tap at (x, y). On a card the swipe dismisses, a tap beside the button does nothing: one dismissing
    // it read as the button's doing. On one with Clear or Acknowledge, a tap beside the button does nothing either.
    function tapAt(x as Lang.Numeric, y as Lang.Numeric, nowMs as Lang.Number) as Lang.Boolean {
        if (!_view.takesPressAt(nowMs)) { return true; }
        var size = Nav.screenSize();
        if (_view.offersBolus() && Nav.inRect(x, y, AlertNoticeView.bolusRect(size[0], size[1]))) { return bolus(); }
        if (_view.clearable() && Nav.inRect(x, y, AlertNoticeView.clearRect(size[0], size[1]))) { return clear(); }
        if (_view.offersAcknowledge() && Nav.inRect(x, y, AlertNoticeView.clearRect(size[0], size[1]))) {
            return acknowledge();
        }
        return (_view.swipeDismisses() || _view.mustAct() || _view.clearable()) ? true : close();
    }

    function select() as Lang.Boolean {
        if (Nav.isTouch()) { return false; }
        if (!_view.takesPressAt(System.getTimer())) { return true; }
        if (_view.offersBolus()) { return bolus(); }
        if (_view.clearable()) { return clear(); }
        if (_view.offersAcknowledge()) { return acknowledge(); }
        return _view.swipeDismisses() ? true : close();
    }

    // A swipe or BACK on a card whose alert offers Dismiss; on one held until answered, nothing; any other card,
    // a held one over a bolus included, keeps the system's handling (BACK closes it, sending nothing). One that
    // must be answered takes nothing in its first second either: a press meant for the screen beneath mustn't
    // close an alarm unseen.
    function back() as Lang.Boolean {
        if (mustActSettling() || _view.heldUntilAnswered()) { return true; }
        return swipedAt(System.getTimer());
    }
    function nextPage() as Lang.Boolean {
        if (mustActSettling() || _view.heldUntilAnswered()) { return true; }
        return Nav.isTouch() ? swipedAt(System.getTimer()) : false;
    }
    function previousPage() as Lang.Boolean {
        if (mustActSettling() || _view.heldUntilAnswered()) { return true; }
        return Nav.isTouch() ? swipedAt(System.getTimer()) : false;
    }

    private function mustActSettling() as Lang.Boolean {
        return _view.mustAct() && !_view.takesPressAt(System.getTimer());
    }

    // Dismisses the alert: the phone withdraws it, here and there, and the card closes. Only the user's swipe
    // or BACK does: a card closing itself once its alert has cleared (Nav.closeClearedAlert) sends nothing.
    function swipedAt(nowMs as Lang.Number) as Lang.Boolean {
        if (!_view.swipeDismisses()) { return false; }
        if (!_view.takesPressAt(nowMs)) { return true; }
        if (!Alerts.act(Alerts.idOf(_view.alert()), "dismiss", Status.now())) {
            Banner.note("Phone not connected — not dismissed");
        }
        Nav.closeCard();
        return true;
    }

    // Tells the phone, which withdraws the alert, and opens the bolus entry in the card's place, or goes back
    // to the bolus the card came up over. When a bolus can't start, nothing is sent and the card stays,
    // saying why.
    private function bolus() as Lang.Boolean {
        var a = Alerts.current(Alerts.idOf(_view.alert()));
        if (a == null) { return close(); }
        var now = Status.now();
        if (!Nav.bolusFromAlert(a, now, _view.under())) {
            var block = BolusFlow.startBlock(now);
            Banner.note(block != null ? block : "Can't bolus now");
        }
        return true;
    }

    // A key going down, or a finger, before the press it makes: the card doesn't close itself under it.
    function onKeyPressed(evt as Ui.KeyEvent) as Lang.Boolean {
        _view.pressedAt(System.getTimer());
        return false;
    }

    function onDrag(evt as Ui.DragEvent) as Lang.Boolean {
        _view.pressedAt(System.getTimer());
        return false;
    }

    // Asks the phone to clear it on the pump; what happened shows on the Alerts screen. A card that came up
    // over another screen closes back to that one, which doesn't show it, so it says it in a note there.
    private function clear() as Lang.Boolean {
        var sent = Alerts.dismiss(Alerts.idOf(_view.alert()), Status.now());
        var note = clearNote(sent, _view.fromList);
        if (note != null) { Banner.note(note); }
        return close();
    }

    // Tells the phone the user has seen it: its repeat and alarm stop there. The card closes; the alert stays
    // listed while it holds. Not sent (the phone out of reach), it says so and the card still closes: it is
    // the card's one way out, so the watch is never held on it.
    private function acknowledge() as Lang.Boolean {
        if (!Alerts.act(Alerts.idOf(_view.alert()), "acknowledge", Status.now())) {
            Banner.note("Phone not connected — not acknowledged");
        }
        Nav.closeCard();
        return true;
    }

    static function clearNote(sent as Lang.Boolean, fromList as Lang.Boolean) as Lang.String? {
        if (fromList) { return null; }
        if (!sent) { return Status.noPumpScreen() ? "Phone not connected — not dismissed" : "Phone not connected — not cleared"; }
        return Status.noPumpScreen() ? "Dismissing" : "Clearing on pump";
    }

    private function close() as Lang.Boolean {
        Ui.popView(Ui.SLIDE_DOWN);
        return true;
    }
}
