using Toybox.Graphics as Gfx;
using Toybox.Lang;
using Toybox.Math;
using Toybox.WatchUi as Ui;

// Choosing an extended bolus for the armed dose, from the confirm screen: the share of the food's insulin now
// (the correction always goes now) and how long the rest takes, each stepped only through what the rules allow,
// with the split it gives shown live. "Use this split" takes it back to the confirm screen, which shows the split
// for the 1 → 2 → 3: the phone's two-step confirm. BACK goes back with nothing changed. Nothing is sent here.
class ExtendedView extends BolusFlowView {
    var percent as Lang.Number = 50;
    var duration as Lang.Number = 7200;
    // Which row UP and DOWN step on a button watch: 0 the share now, 1 the duration.
    var row as Lang.Number = 0;

    function initialize() {
        BolusFlowView.initialize();
        var start = BolusFlow.extendStart();
        if (start != null) {
            percent = start[0];
            duration = start[1];
        }
    }

    // The steppers sit wide of the value, so the longest ("1h 30m", "90% now") clears them.
    static function minusCenter(i as Lang.Number, w as Lang.Number, h as Lang.Number) as Lang.Array<Lang.Numeric> {
        return [w * 0.15, h * (i == 0 ? 0.34 : 0.54)];
    }
    static function plusCenter(i as Lang.Number, w as Lang.Number, h as Lang.Number) as Lang.Array<Lang.Numeric> {
        return [w * 0.85, h * (i == 0 ? 0.34 : 0.54)];
    }
    static function stepRadius(w as Lang.Number) as Lang.Numeric { return w * 0.09; }
    static function useRect(w as Lang.Number, h as Lang.Number) as Lang.Array<Lang.Numeric> {
        return [w / 2 - w * 0.30, h * 0.70, w * 0.60, h * 0.13];
    }

    // The split for the choice, [nowMU, laterMU], or null when it doesn't fit (the dose moved under it).
    function split() as Lang.Array<Lang.Number>? { return BolusFlow.extendPlan(percent, duration); }

    // Steps the share now to the next one that fits at this duration; at either end it stays.
    function stepPercent(direction as Lang.Number) as Void {
        percent = next(BolusFlow.extendPercents(duration), percent, direction);
    }

    // Steps the duration to the next one that fits this share.
    function stepDuration(direction as Lang.Number) as Void {
        duration = next(BolusFlow.extendDurations(percent), duration, direction);
    }

    static function next(options as Lang.Array<Lang.Number>, current as Lang.Number, direction as Lang.Number)
        as Lang.Number {
        var best = current;
        for (var i = 0; i < options.size(); i += 1) {
            var o = options[i];
            if (direction > 0 && o > current && (best == current || o < best)) { best = o; }
            if (direction < 0 && o < current && (best == current || o > best)) { best = o; }
        }
        return best;
    }

    function draw(dc as Gfx.Dc) as Void {
        dc.setColor(Gfx.COLOR_WHITE, Gfx.COLOR_BLACK);
        dc.clear();
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        var vc = Gfx.TEXT_JUSTIFY_CENTER | Gfx.TEXT_JUSTIFY_VCENTER;
        var touch = Nav.isTouch();
        dc.setColor(Gfx.COLOR_LT_GRAY, Gfx.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 0.15, Gfx.FONT_XTINY, "Extend " + Display.units(BolusFlow.armedDose()) + " U", vc);
        var s = split();
        // The value, and under it what it gives: the share now, then how long the rest takes.
        var labels = [percent.toString() + "% now", Display.duration(duration)];
        var details = s != null
            ? [Display.units(s[0]) + " U now", Display.units(s[1]) + " U later"]
            : ["", ""];
        var r = stepRadius(w);
        for (var i = 0; i < 2; i += 1) {
            var mc = minusCenter(i, w, h);
            var pc = plusCenter(i, w, h);
            dc.setColor(!touch && row == i ? 0x3A4A9A : 0x333333, Gfx.COLOR_TRANSPARENT);
            dc.fillCircle(mc[0], mc[1], r);
            dc.fillCircle(pc[0], pc[1], r);
            dc.setColor(Gfx.COLOR_WHITE, Gfx.COLOR_TRANSPARENT);
            dc.drawText(mc[0], mc[1], Gfx.FONT_MEDIUM, "-", vc);
            dc.drawText(pc[0], pc[1], Gfx.FONT_MEDIUM, "+", vc);
            dc.setColor(0x8AB4FF, Gfx.COLOR_TRANSPARENT);
            dc.drawText(cx, mc[1] - h * 0.025, Gfx.FONT_SMALL, labels[i], vc);
            dc.setColor(Gfx.COLOR_LT_GRAY, Gfx.COLOR_TRANSPARENT);
            dc.drawText(cx, mc[1] + h * 0.05, Gfx.FONT_XTINY, details[i], vc);
        }
        var ur = useRect(w, h);
        dc.setColor(s != null ? 0x5C6BE6 : 0x333333, Gfx.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(ur[0], ur[1], ur[2], ur[3], 10);
        dc.setColor(s != null ? Gfx.COLOR_WHITE : Gfx.COLOR_DK_GRAY, Gfx.COLOR_TRANSPARENT);
        dc.drawText(cx, ur[1] + ur[3] / 2, Gfx.FONT_TINY, touch ? "Use this split" : "Use (START)", vc);
        dc.setColor(Gfx.COLOR_DK_GRAY, Gfx.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 0.89, Gfx.FONT_XTINY, touch ? "swipe to cancel" : "MENU row · BACK cancels", vc);
    }
}

class ExtendedDelegate extends FaDelegate {
    private var _view as ExtendedView;

    function initialize(view as ExtendedView) {
        FaDelegate.initialize();
        _view = view;
    }

    private function near(x as Lang.Numeric, y as Lang.Numeric, c as Lang.Array<Lang.Numeric>, r as Lang.Numeric)
        as Lang.Boolean {
        var dx = x - c[0];
        var dy = y - c[1];
        return Math.sqrt(dx * dx + dy * dy) <= r * 1.3;
    }

    function tap(evt as Ui.ClickEvent) as Lang.Boolean {
        var c = evt.getCoordinates();
        var size = Nav.screenSize();
        var w = size[0];
        var h = size[1];
        var r = ExtendedView.stepRadius(w);
        for (var i = 0; i < 2; i += 1) {
            if (near(c[0], c[1], ExtendedView.minusCenter(i, w, h), r)) { return step(i, -1); }
            if (near(c[0], c[1], ExtendedView.plusCenter(i, w, h), r)) { return step(i, 1); }
        }
        if (Nav.inRect(c[0], c[1], ExtendedView.useRect(w, h))) { return use(); }
        return true;
    }

    function previousPage() as Lang.Boolean { return Nav.isTouch() ? false : step(_view.row, 1); }
    function nextPage() as Lang.Boolean { return Nav.isTouch() ? false : step(_view.row, -1); }
    function menu() as Lang.Boolean {
        if (Nav.isTouch()) { return false; }
        _view.row = 1 - _view.row;
        Ui.requestUpdate();
        return true;
    }
    function select() as Lang.Boolean { return Nav.isTouch() ? false : use(); }

    private function step(row as Lang.Number, direction as Lang.Number) as Lang.Boolean {
        if (row == 0) { _view.stepPercent(direction); } else { _view.stepDuration(direction); }
        Ui.requestUpdate();
        return true;
    }

    // Takes the split to the confirm screen under this one, which shows it for 1 → 2 → 3. A choice that no
    // longer fits takes nothing.
    private function use() as Lang.Boolean {
        if (!BolusFlow.extend(_view.percent, _view.duration, Status.now())) { return true; }
        Nav.popTop(Ui.SLIDE_RIGHT);
        return true;
    }
}
