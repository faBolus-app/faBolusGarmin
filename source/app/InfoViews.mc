using Toybox.Graphics as Gfx;
using Toybox.Lang;
using Toybox.Math;
using Toybox.System;
using Toybox.WatchUi as Ui;

// The digital clock with glucose under it, and around them what the user chose (ClockPlaces).
class ClockView extends FaView {
    function initialize() { FaView.initialize(); }

    function onShow() as Void {
        ClockPlaces.showing = true;
        Nav.clockShown(self);
    }
    function onHide() as Void {
        ClockPlaces.showing = false;
        Nav.clockHidden(self);
    }

    function draw(dc as Gfx.Dc) as Void {
        var now = Status.now();
        dc.setColor(Gfx.COLOR_WHITE, Gfx.COLOR_BLACK);
        dc.clear();
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        // The places come first, so neither the time nor the glucose is ever covered by one.
        if (Prefs.clockAnalog()) {
            drawAnalog(dc, now);
            return;
        }
        ClockPlaces.draw(dc, now);
        drawDigital(dc, cx, ClockPlaces.partY("timeY", h), timeText());
        drawGlucose(dc, cx, ClockPlaces.partY("glucoseY", h), Gfx.FONT_NUMBER_MILD, ClockPlaces.partY("ageY", h), now);
    }

    // The hands go over everything, solid: what one hides for a while is on the other screens too.
    private function drawAnalog(dc as Gfx.Dc, now as Lang.Number) as Void {
        ClockFace.drawDial(dc, Prefs.clockDial());
        drawReading(dc, now);
        ClockPlaces.draw(dc, now);
        ClockFace.drawHands(dc, Prefs.clockHands(), clockTime(), Prefs.clockSecondHand());
    }

    private function drawReading(dc as Gfx.Dc, now as Lang.Number) as Void {
        var w = dc.getWidth();
        if (Prefs.clockGlucoseDial()) {
            GlucoseDial.draw(dc, now);
            return;
        }
        drawGlucose(dc, w / 2, ClockPlaces.partY("glucoseY", w), Gfx.FONT_NUMBER_MILD, ClockPlaces.partY("ageY", w), now);
    }

    function clockTime() as [Lang.Number, Lang.Number, Lang.Number] {
        var t = System.getClockTime();
        return [t.hour, t.min, t.sec];
    }

    function timeText() as [Lang.String, Lang.String] {
        var t = System.getClockTime();
        return digitalText(t.hour, t.min, System.getDeviceSettings().is24Hour);
    }

    // 12- or 24-hour as the watch is set.
    static function digitalText(hour as Lang.Number, minute as Lang.Number, is24 as Lang.Boolean) as [Lang.String, Lang.String] {
        if (is24) { return [hour.format("%02d") + ":" + minute.format("%02d"), ""]; }
        var suffix = (hour >= 12) ? "PM" : "AM";
        var hr = hour % 12;
        if (hr == 0) { hr = 12; }
        return [hr.format("%d") + ":" + minute.format("%02d"), suffix];
    }

    private function drawDigital(dc as Gfx.Dc, cx as Lang.Numeric, cy as Lang.Numeric, text as [Lang.String, Lang.String]) as Void {
        var vc = Gfx.TEXT_JUSTIFY_CENTER | Gfx.TEXT_JUSTIFY_VCENTER;
        dc.setColor(Gfx.COLOR_WHITE, Gfx.COLOR_TRANSPARENT);
        dc.drawText(cx, cy, Gfx.FONT_NUMBER_HOT, text[0], vc);
        // AM/PM small, beside the time's top right, so the time stays centred.
        if (!text[1].equals("")) {
            var tw = dc.getTextWidthInPixels(text[0], Gfx.FONT_NUMBER_HOT);
            var fh = dc.getFontHeight(Gfx.FONT_NUMBER_HOT);
            dc.setColor(Gfx.COLOR_LT_GRAY, Gfx.COLOR_TRANSPARENT);
            dc.drawText(cx + tw / 2 + 4, cy - fh * 0.22, Gfx.FONT_XTINY, text[1],
                        Gfx.TEXT_JUSTIFY_LEFT | Gfx.TEXT_JUSTIFY_VCENTER);
        }
    }

    // The reading, and its age in the same chip as the glance.
    private function drawGlucose(dc as Gfx.Dc, cx as Lang.Numeric, cy as Lang.Numeric, font as Gfx.FontType,
                                 chipY as Lang.Numeric, now as Lang.Number) as Void {
        Screens.drawGlucose(dc, cx, cy, font, now);
        if (!Glucose.isHidden(now)) { Screens.drawAgeChip(dc, cx, chipY, now); }
    }
}

// A tap on the bolus's drop opens the bolus screen, where Cancel is.
class ClockDelegate extends ScreenDelegate {
    function initialize() { ScreenDelegate.initialize("clock"); }

    function tap(evt as Ui.ClickEvent) as Lang.Boolean {
        var c = evt.getCoordinates();
        return tapAt(c[0], c[1], Status.now());
    }

    // Separate from tap so tests can drive it.
    function tapAt(x as Lang.Numeric, y as Lang.Numeric, now as Lang.Number) as Lang.Boolean {
        if (!ClockBolus.covers(x, y, now)) { return false; }
        Nav.show(Nav.bolusScreenId(), Ui.SLIDE_RIGHT);
        return true;
    }
}

// The glucose chart over the chosen range, placed by each point's time.
class CgmView extends FaView {
    function initialize() { FaView.initialize(); }

    function onShow() as Void {
        if (History.stale(Status.now())) { Link.wantHistory(); }
    }

    // The gridlines strictly inside the plot: every 100 mg/dL, or every 50 when that leaves fewer than two.
    static function gridlines(floor as Lang.Number, ceiling as Lang.Number) as Lang.Array<Lang.Number> {
        var lines = multiplesBetween(floor, ceiling, 100);
        if (lines.size() < 2) { lines = multiplesBetween(floor, ceiling, 50); }
        return lines;
    }

    // The height a reading is drawn at: its own value, or the plot's edge when it is past it. The phone's
    // plots follow the same rule (GlucosePlotScale.placement there).
    static function pinned(mgdl as Lang.Number, floor as Lang.Number, ceiling as Lang.Number) as Lang.Number {
        if (mgdl < floor) { return floor; }
        if (mgdl > ceiling) { return ceiling; }
        return mgdl;
    }

    // Whether a reading is past the plot's edge, bounds included on the plot. Such a reading is drawn at the
    // edge marked, so it never reads as a reading at the edge: a ring among dots, a dotted segment in a line.
    static function capped(mgdl as Lang.Number, floor as Lang.Number, ceiling as Lang.Number) as Lang.Boolean {
        return pinned(mgdl, floor, ceiling) != mgdl;
    }

    // Whether the line joins two neighbouring readings: a missed reading or two is joined, a longer gap (a
    // sensor change) isn't, so it never draws as readings. The phone's line plots use the same 15 minutes.
    static function joined(t0 as Lang.Number, t1 as Lang.Number) as Lang.Boolean {
        return t1 - t0 <= 15 * 60;
    }

    // A capped segment: dots about 7 pixels apart, since the screen has no dashed line. Each dot is wider than the
    // line, so a capped run stays as easy to see as the line itself.
    static function drawDotted(dc as Gfx.Dc, x0 as Lang.Float, y0 as Lang.Float, x1 as Lang.Float, y1 as Lang.Float) as Void {
        var dx = x1 - x0;
        var dy = y1 - y0;
        var n = (Math.sqrt(dx * dx + dy * dy) / 7).toNumber();
        if (n < 1) { n = 1; }
        for (var i = 0; i <= n; i += 1) {
            var f = i.toFloat() / n;
            dc.fillCircle(x0 + dx * f, y0 + dy * f, 2);
        }
    }

    static function multiplesBetween(floor as Lang.Number, ceiling as Lang.Number, step as Lang.Number) as Lang.Array<Lang.Number> {
        var out = [] as Lang.Array<Lang.Number>;
        var v = (floor / step + 1) * step;
        if (v <= floor) { v += step; }
        while (v < ceiling) {
            out.add(v);
            v += step;
        }
        return out;
    }

    function draw(dc as Gfx.Dc) as Void {
        var now = Status.now();
        var floor = Prefs.plotFloor();
        var ceiling = Prefs.plotCeiling();
        var vmin = floor.toFloat();
        var vmax = ceiling.toFloat();
        dc.setColor(Gfx.COLOR_WHITE, Gfx.COLOR_BLACK);
        dc.clear();
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        var vc = Gfx.TEXT_JUSTIFY_CENTER | Gfx.TEXT_JUSTIFY_VCENTER;
        var stale = Glucose.stale(now);
        var gone = Glucose.isHidden(now);

        dc.setColor((stale && !gone) ? Gfx.COLOR_ORANGE : Gfx.COLOR_LT_GRAY, Gfx.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 0.11, Gfx.FONT_XTINY, gone ? "--" : Glucose.ageText(now), vc);
        Screens.drawGlucose(dc, cx, h * 0.22, Gfx.FONT_NUMBER_MEDIUM, now);
        dc.setColor(Gfx.COLOR_LT_GRAY, Gfx.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 0.32, Gfx.FONT_XTINY, Display.glucoseUnit(Prefs.glucoseUnit()), vc);

        // The gridline labels sit right of the plot, inside the round screen at the plot's lower edge.
        var left = w * 0.16;
        var right = w * 0.78;
        var top = h * 0.42;
        var bottom = h * 0.82;
        var lines = gridlines(floor, ceiling);
        for (var i = 0; i < lines.size(); i += 1) {
            var v = lines[i];
            var y = bottom - ((v - vmin) / (vmax - vmin)) * (bottom - top);
            dc.setColor(0x333333, Gfx.COLOR_TRANSPARENT);
            dc.drawLine(left, y, right, y);
            dc.setColor(Gfx.COLOR_LT_GRAY, Gfx.COLOR_TRANSPARENT);
            dc.drawText(right + w * 0.02, y, Gfx.FONT_XTINY, Display.glucose(v, Prefs.glucoseUnit()),
                        Gfx.TEXT_JUSTIFY_LEFT | Gfx.TEXT_JUSTIFY_VCENTER);
        }

        var at = History.times();
        var mgdl = History.values();
        var start = now - CgmView.hours() * 3600;
        // The points' times are the phone's clock; placed on this watch's.
        var offset = Status.clockOffset();
        // In time order, as the phone sends them: each reading's place, its own value and whether it is capped.
        var xs = [] as Lang.Array<Lang.Float>;
        var ys = [] as Lang.Array<Lang.Float>;
        var ts = [] as Lang.Array<Lang.Number>;
        var gs = [] as Lang.Array<Lang.Number>;
        for (var k = 0; k < at.size() && k < mgdl.size(); k += 1) {
            var at0 = at[k];
            var g = mgdl[k];
            if (!(at0 instanceof Lang.Number) || !(g instanceof Lang.Number)) { continue; }
            var t = at0 + offset;
            if (t < start || t > now) { continue; }
            var v = pinned(g, floor, ceiling).toFloat();
            xs.add(left + (t - start).toFloat() / (now - start).toFloat() * (right - left));
            ys.add(bottom - ((v - vmin) / (vmax - vmin)) * (bottom - top));
            ts.add(t);
            gs.add(g);
        }
        var line = Prefs.plotStyle().equals("line");
        var drawn = xs.size();
        dc.setPenWidth(2);
        for (var k = 0; k < drawn; k += 1) {
            var g = gs[k];
            var cap = capped(g, floor, ceiling);
            // Coloured by the reading's own value; a segment by the reading it ends at.
            dc.setColor(Display.rangeColor(g), Gfx.COLOR_TRANSPARENT);
            var fromPrevious = line && k > 0 && joined(ts[k - 1], ts[k]);
            var toNext = line && k + 1 < drawn && joined(ts[k], ts[k + 1]);
            if (fromPrevious) {
                if (cap || capped(gs[k - 1], floor, ceiling)) {
                    drawDotted(dc, xs[k - 1], ys[k - 1], xs[k], ys[k]);
                } else {
                    dc.drawLine(xs[k - 1], ys[k - 1], xs[k], ys[k]);
                }
            }
            // A dot per reading; in a line, only for a reading no segment reaches, so none goes undrawn.
            if (!fromPrevious && !toNext) {
                if (cap) {
                    dc.drawCircle(xs[k], ys[k], 3);
                } else {
                    dc.fillCircle(xs[k], ys[k], 2);
                }
            }
        }
        dc.setPenWidth(1);
        if (drawn == 0) {
            dc.setColor(Gfx.COLOR_DK_GRAY, Gfx.COLOR_TRANSPARENT);
            dc.drawText(cx, (top + bottom) / 2, Gfx.FONT_XTINY, "no history", vc);
        }
        dc.setColor(Gfx.COLOR_LT_GRAY, Gfx.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 0.90, Gfx.FONT_XTINY, CgmView.hours().toString() + " Hours (tap)", vc);
    }

    // The chosen range, from the phone's list; tapping moves to the next.
    static var _hoursIndex as Lang.Number = 0;

    static function hours() as Lang.Number {
        var list = Prefs.chartHours();
        if (list.size() == 0) { return 3; }
        var v = list[_hoursIndex % list.size()];
        return (v instanceof Lang.Number) ? v : 3;
    }

    static function nextRange() as Void { _hoursIndex += 1; }
}

class CgmDelegate extends FaDelegate {
    function initialize() { FaDelegate.initialize(); }
    private function cycle() as Lang.Boolean {
        CgmView.nextRange();
        Ui.requestUpdate();
        return true;
    }
    function tap(evt as Ui.ClickEvent) as Lang.Boolean { return cycle(); }
    function select() as Lang.Boolean { return cycle(); }
    function nextPage() as Lang.Boolean { return Nav.goNext("history"); }
    function previousPage() as Lang.Boolean { return Nav.goPrev("history"); }
}

// The pump's values, as rows in the order the phone sets. Each value older than its window is marked.
class DetailsView extends FaView {

    // Each visit starts on the first page.
    function initialize() {
        FaView.initialize();
        _page = 0;
    }

    static function amount(key as Lang.String, now as Lang.Number) as Lang.String {
        var mU = Status.field(key, "mU");
        if (mU == null) { return "--"; }
        return Display.units(mU) + " U" + mark(key, now);
    }

    // " (old)" once the value under `key` is older than the phone's window for it: IOB's own, the
    // calculator's settings', and the pump status window for the rest. Also when its age can't be told.
    static function mark(key as Lang.String, now as Lang.Number) as Lang.String {
        var age = Status.ageOf(key, now);
        var window = Prefs.pumpStatusStaleSeconds();
        if (key.equals("iob")) { window = Prefs.iobStaleSeconds(); }
        if (key.equals("calculator")) { window = Prefs.therapyStaleSeconds(); }
        if (Status.part(key) == null) { return ""; }
        return (age == null || age > window) ? " (old)" : "";
    }

    // A row's text, or null when the row has nothing to show.
    static function row(id as Lang.String, now as Lang.Number) as Lang.String? {
        var unit = Prefs.glucoseUnit();
        if (id.equals("iob")) { return "Active Insulin: " + amount("iob", now); }
        // Whole units, as the pump shows the reservoir, rounded down.
        if (id.equals("reservoir")) {
            var mU = Status.field("reservoir", "mU");
            return "Reservoir: " + ((mU == null) ? "--" : (mU / 1000).toString() + " U" + mark("reservoir", now));
        }
        // Its time is when it was given, not how old a reading is, so it's never marked old.
        if (id.equals("lastBolus")) {
            var mU = Status.field("lastBolus", "mU");
            return "Last bolus: " + ((mU == null) ? "--" : Display.units(mU) + " U");
        }
        if (id.equals("battery")) {
            var pct = Status.field("battery", "percent");
            if (pct == null) { return "Battery: --"; }
            return "Battery: " + pct.toString() + "%" + (Status.charging() ? " · Charging" : "") + mark("battery", now);
        }
        if (id.equals("cgm")) {
            var old = (!Glucose.isHidden(now) && Glucose.stale(now)) ? " (old)" : "";
            return "CGM: " + Glucose.text(now) + " " + Display.glucoseUnit(unit) + old;
        }
        var ratio = Status.field("calculator", "carbRatioMg");
        if (id.equals("carbRatio")) {
            return "Carb ratio: " + ((ratio != null && ratio > 0) ? (ratio.toFloat() / 1000.0).format("%.1f") + " g/U" + mark("calculator", now) : "--");
        }
        var isf = Status.field("calculator", "isf");
        if (id.equals("isf")) {
            return "ISF: " + ((isf != null && isf > 0) ? Display.glucose(isf, unit) + " " + Display.isfUnit(unit) + mark("calculator", now) : "--");
        }
        var target = Status.field("calculator", "target");
        if (id.equals("target")) {
            return "Target: " + ((target != null && target > 0) ? Display.glucose(target, unit) + " " + Display.glucoseUnit(unit) + mark("calculator", now) : "--");
        }
        var max = Status.field("calculator", "maxBolusMU");
        if (id.equals("maxBolus")) { return "Max bolus: " + ((max != null) ? Display.units(max) + " U" + mark("calculator", now) : "--"); }
        if (id.equals("maxBasal")) {
            // A suspension needs no maximum to say, so it shows on a pump whose maximum isn't read.
            if (Status.basalSuspended()) { return "Basal: suspended" + mark("basal", now); }
            if (Status.basalIQSuspended()) { return "Basal: Basal-IQ suspended" + mark("basal", now); }
            var maxBasal = Status.field("maxBasal", "mUPerHour");
            if (maxBasal == null || maxBasal <= 0) { return null; }
            var rate = Status.field("basal", "mUPerHour");
            if (rate == null) { return null; }
            var pct = (rate * 100 + maxBasal / 2) / maxBasal;
            if (pct > 100) { pct = 100; }
            var temp = "";
            if (Status.tempRate()) {
                var tempPct = Status.field("basal", "tempPercent");
                temp = " · Temp" + ((tempPct != null) ? " " + tempPct.toString() + "%" : "");
            }
            return "Basal " + Display.units(rate) + "/" + Display.units(maxBasal) + " U/hr · " + pct.toString() + "%" + temp + mark("basal", now);
        }
        // The CGM session's times, each left out while it isn't known.
        if (id.equals("sensorStarted")) {
            var age = Status.ageSince(Status.field("cgmSession", "startedAt"), now);
            return (age == null) ? null : "Sensor started: " + Display.ago(age);
        }
        if (id.equals("lastCalibration")) {
            var age = Status.ageSince(Status.field("cgmSession", "lastCalibrationAt"), now);
            return (age == null) ? null : "Last calibration: " + Display.ago(age);
        }
        // Left out while none is known: no recent auto-correction is the usual case, not a missing value.
        if (id.equals("autoCorrection")) {
            var age = Status.ageOf("lastAutoCorrection", now);
            return (age == null) ? null : "Auto-correction: " + Display.ago(age);
        }
        if (id.equals("alerts")) {
            var n = Alerts.shown().size();
            return n > 0 ? "Alerts: " + n.toString() : "No alerts";
        }
        if (id.equals("version")) { return AppVersion.label(); }
        return null;
    }

    static function rowY(count as Lang.Number, i as Lang.Number, top as Lang.Float, bottom as Lang.Float) as Lang.Float {
        if (count <= 1) { return (top + bottom) / 2.0; }
        return top + (bottom - top) / (count - 1) * i;
    }

    // The page shown when the rows don't fit on one; a tap moves to the next.
    static var _page as Lang.Number = 0;

    static function nextPage() as Void { _page += 1; }

    // How many rows fit between top and bottom (fractions of `h`) without overlapping.
    static function perPage(h as Lang.Number, fontHeight as Lang.Number, top as Lang.Float, bottom as Lang.Float) as Lang.Number {
        var n = (((bottom - top) * h) / fontHeight).toNumber() + 1;
        return (n < 1) ? 1 : n;
    }

    // The rows the phone chose, all of them and nothing else, less any with nothing to show.
    static function rows(now as Lang.Number) as Lang.Array<Lang.String> {
        var rows = [] as Lang.Array<Lang.String>;
        var order = Prefs.details();
        for (var i = 0; i < order.size(); i += 1) {
            var id = order[i];
            if (id instanceof Lang.String) {
                var r = row(id, now);
                if (r != null) { rows.add(r); }
            }
        }
        return rows;
    }

    // Where the connection line is, as a fraction of the screen's height.
    static const LINK_Y = 0.155;

    // Smaller where the round screen would cut its ends off.
    private function drawFitted(dc as Gfx.Dc, x as Lang.Numeric, y as Lang.Numeric, text as Lang.String) as Void {
        dc.drawText(x, y, ClockPlaces.lineFont(dc, y, text, 0), text, Gfx.TEXT_JUSTIFY_CENTER | Gfx.TEXT_JUSTIFY_VCENTER);
    }

    function draw(dc as Gfx.Dc) as Void {
        var now = Status.now();
        dc.setColor(Gfx.COLOR_WHITE, Gfx.COLOR_BLACK);
        dc.clear();
        var h = dc.getHeight();
        var cx = dc.getWidth() / 2;
        var vc = Gfx.TEXT_JUSTIFY_CENTER | Gfx.TEXT_JUSTIFY_VCENTER;
        dc.setColor(Gfx.COLOR_LT_GRAY, Gfx.COLOR_TRANSPARENT);
        drawFitted(dc, cx, h * LINK_Y, Display.linkLine(now));
        var shown = rows(now);
        if (shown.size() == 0) {
            dc.drawText(cx, h / 2, Gfx.FONT_XTINY, "Nothing to show", vc);
            return;
        }
        var top = 0.24;
        var bottom = 0.80;
        var per = perPage(h, dc.getFontHeight(Gfx.FONT_XTINY), top, bottom);
        var pages = (shown.size() + per - 1) / per;
        var page = _page % pages;
        var first = page * per;
        var count = shown.size() - first;
        if (count > per) { count = per; }
        dc.setColor(Gfx.COLOR_WHITE, Gfx.COLOR_TRANSPARENT);
        for (var i = 0; i < count; i += 1) {
            // A full page spaces its rows to the edges; the last page keeps the same spacing.
            drawFitted(dc, cx, h * rowY(per, i, top, bottom), shown[first + i]);
        }
        if (pages > 1) {
            dc.setColor(Gfx.COLOR_DK_GRAY, Gfx.COLOR_TRANSPARENT);
            dc.drawText(cx, h * 0.88, Gfx.FONT_XTINY, (page + 1).toString() + "/" + pages.toString()
                        + (Nav.isTouch() ? " · tap" : " · START"), vc);
        }
    }
}

class DetailsDelegate extends FaDelegate {
    function initialize() { FaDelegate.initialize(); }
    private function page() as Lang.Boolean {
        DetailsView.nextPage();
        Ui.requestUpdate();
        return true;
    }
    function tap(evt as Ui.ClickEvent) as Lang.Boolean { return page(); }
    function select() as Lang.Boolean { return Nav.isTouch() ? false : page(); }
    function nextPage() as Lang.Boolean { return Nav.goNext("details"); }
    function previousPage() as Lang.Boolean { return Nav.goPrev("details"); }
}
