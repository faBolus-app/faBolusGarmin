using Toybox.Graphics as Gfx;
using Toybox.Lang;
using Toybox.Timer;
using Toybox.WatchUi as Ui;

// The review of a bolus whose outcome is unknown, on a pump with no screen of its own (Review): what faBolus
// sent beside the pump's last bolus and active insulin, read just now, and the button that clears the block
// while that read is fresh. Opened by the bolus button, which says "Review last bolus" then. BACK closes it with
// nothing sent.
class ReviewView extends FaView {
    private var _closeTimer as Timer.Timer?;

    function initialize() { FaView.initialize(); }

    function onHide() as Void {
        var t = _closeTimer;
        if (t != null) { t.stop(); }
        _closeTimer = null;
    }

    static function buttonRect(w as Lang.Number, h as Lang.Number) as Lang.Array<Lang.Numeric> {
        return [w / 2 - w * 0.32, h * 0.76, w * 0.64, h * 0.13];
    }

    // The button's label and whether a press does something, or null for none.
    static function button(now as Lang.Number) as [Lang.String, Lang.Boolean]? {
        var state = Review.state();
        if (state.equals("shown")) {
            return Review.canClear(now) ? ["Clear, allow bolus", true] : ["Read again", true];
        }
        if (state.equals("stale") || state.equals("noAnswer")) { return ["Read again", true]; }
        if (state.equals("none") && "pumpNotRead".equals(Review.problem())) { return ["Try again", true]; }
        // Still delivering: nothing to clear, but its Cancel, never gated, as on the phone.
        if (state.equals("none") && "bolusRunning".equals(Review.problem())) { return [CANCEL, true]; }
        return null;
    }

    // A press of the button: clears while the read is fresh, else reads again.
    static const CANCEL = "Cancel bolus";

    static function press(now as Lang.Number) as Void {
        var b = button(now);
        if (b == null || !b[1]) { return; }
        if (b[0].equals(CANCEL)) {
            Nav.pressCancel(now);
            Ui.requestUpdate();
            return;
        }
        if (Review.state().equals("shown") && Review.canClear(now)) {
            if (!Review.clear(now)) { Banner.warn("Phone not connected — not cleared"); }
        } else {
            Review.start(now);
        }
        Ui.requestUpdate();
    }

    function closeSoon() as Void { Nav.popTop(Ui.SLIDE_DOWN); }

    function draw(dc as Gfx.Dc) as Void {
        var now = Status.now();
        dc.setColor(Gfx.COLOR_WHITE, Gfx.COLOR_BLACK);
        dc.clear();
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        var vc = Gfx.TEXT_JUSTIFY_CENTER | Gfx.TEXT_JUSTIFY_VCENTER;
        var state = Review.state();
        dc.setColor(Gfx.COLOR_YELLOW, Gfx.COLOR_TRANSPARENT);
        // Short enough for the round screen's narrow top.
        dc.drawText(cx, h * 0.15, Gfx.FONT_TINY, "Bolus unknown", vc);
        if (state.equals("shown")) {
            drawReview(dc, w, h, cx, vc, now);
        } else {
            var text = "";
            if (state.equals("reading")) { text = "Reading the pump"; }
            else if (state.equals("clearing")) { text = "Clearing"; }
            else if (state.equals("none")) { text = Review.problemText(Review.problem()); }
            else if (state.equals("cleared")) { text = "Cleared. You can bolus again. The outcome stays unknown."; }
            else if (state.equals("stale")) { text = "The pump's reading is no longer fresh. Read it again."; }
            else if (state.equals("refused")) { text = "This watch can't clear it. Clear it in faBolus on the phone."; }
            else if (state.equals("noAnswer")) { text = "No answer from the phone."; }
            dc.setColor(Gfx.COLOR_WHITE, Gfx.COLOR_TRANSPARENT);
            dc.drawText(cx, h * 0.45, Gfx.FONT_XTINY, Gfx.fitTextToArea(text, Gfx.FONT_XTINY, w * 0.80, h * 0.36, true),
                        vc);
            if (state.equals("cleared") && _closeTimer == null) {
                var t = new Timer.Timer();
                t.start(method(:closeSoon), 4000, false);
                _closeTimer = t;
            }
        }
        var b = button(now);
        if (b != null) {
            var r = buttonRect(w, h);
            var clears = b[0].equals("Clear, allow bolus");
            var cancels = b[0].equals(CANCEL);
            dc.setColor(cancels ? Gfx.COLOR_RED : (clears ? 0xB05A00 : 0x5C6BE6), Gfx.COLOR_TRANSPARENT);
            dc.fillRoundedRectangle(r[0], r[1], r[2], r[3], 10);
            dc.setColor(Gfx.COLOR_WHITE, Gfx.COLOR_TRANSPARENT);
            dc.drawText(cx, r[1] + r[3] / 2, Gfx.FONT_XTINY, Nav.isTouch() ? b[0] : b[0] + " (START)", vc);
        } else {
            dc.setColor(Gfx.COLOR_DK_GRAY, Gfx.COLOR_TRANSPARENT);
            dc.drawText(cx, h * 0.86, Gfx.FONT_XTINY, Nav.isTouch() ? "swipe to close" : "BACK to close", vc);
        }
    }

    // faBolus's boluses whose outcome is unknown, the pump's last bolus and its active insulin, each with how long
    // ago, and how old the reading is: the user compares them before clearing.
    private function drawReview(dc as Gfx.Dc, w as Lang.Number, h as Lang.Number, cx as Lang.Number,
                                vc as Lang.Number, now as Lang.Number) as Void {
        var r = Review.review();
        if (r == null) { return; }
        var phoneNow = Status.phoneNow(now);
        var outcomes = r["outcomes"] as Lang.Array;
        var newest = outcomes[outcomes.size() - 1] as Lang.Array<Lang.Number>;
        // Each a grey label over its value, so the longest value has the screen's whole width.
        var sentLabel = outcomes.size() > 1 ? "faBolus sent (newest of " + outcomes.size().toString() + ")" : "faBolus sent";
        var sent = Display.units(newest[0]) + " U · " + Display.ago(phoneNow - newest[1]);
        var last = r["lastBolus"];
        var pump = "None finished";
        if (last instanceof Lang.Array) {
            var l = last as Lang.Array<Lang.Number>;
            pump = Display.units(l[1]) + " of " + Display.units(l[0]) + " U · " + Display.ago(phoneNow - l[2]);
        }
        // An extended bolus's later part: what the pump last recorded of it, on its own line under the bolus.
        var laterPart = r["lastExtended"];
        var later = null as Lang.String?;
        if (laterPart instanceof Lang.Array) {
            var e = laterPart as Lang.Array<Lang.Number>;
            later = "later " + Display.units(e[1]) + " of " + Display.units(e[0]) + " U · " + Display.ago(phoneNow - e[2]);
        }
        var iob = "Active insulin " + Display.units(r["iobMU"] as Lang.Number) + " U";
        var age = Review.readAge(now);
        var read = (age != null && age > Review.USABLE_SEC) ? "Read too long ago to clear" : "Read just now";
        dc.setColor(Gfx.COLOR_LT_GRAY, Gfx.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 0.245, Gfx.FONT_XTINY, sentLabel, vc);
        dc.drawText(cx, h * 0.40, Gfx.FONT_XTINY, "Pump's last bolus", vc);
        dc.setColor(Gfx.COLOR_WHITE, Gfx.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 0.315, Gfx.FONT_XTINY, sent, vc);
        dc.drawText(cx, h * 0.47, Gfx.FONT_XTINY, pump, vc);
        // With a later part the rest moves down a line, still clear of the button.
        var y = 0.57;
        if (later != null) {
            dc.drawText(cx, h * 0.535, Gfx.FONT_XTINY, later, vc);
            y = 0.61;
        }
        dc.drawText(cx, h * y, Gfx.FONT_XTINY, iob, vc);
        dc.setColor(Gfx.COLOR_LT_GRAY, Gfx.COLOR_TRANSPARENT);
        dc.drawText(cx, h * (y + 0.075), Gfx.FONT_XTINY, read, vc);
    }
}

class ReviewDelegate extends FaDelegate {
    function initialize() { FaDelegate.initialize(); }

    function tap(evt as Ui.ClickEvent) as Lang.Boolean {
        var c = evt.getCoordinates();
        var size = Nav.screenSize();
        if (Nav.inRect(c[0], c[1], ReviewView.buttonRect(size[0], size[1]))) { ReviewView.press(Status.now()); }
        return true;
    }

    function select() as Lang.Boolean {
        if (Nav.isTouch()) { return false; }
        ReviewView.press(Status.now());
        return true;
    }
}
