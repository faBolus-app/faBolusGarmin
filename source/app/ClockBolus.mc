using Toybox.Graphics as Gfx;
using Toybox.Lang;
using Toybox.Math;

// A bolus on the clock screen, at the place the user chose for it: a drop that fills with what's delivered, in place of
// what that place usually shows, while one is going and for a while after this watch's own has ended. Its mark says how
// it ended. The check is only for a request the phone says was delivered: never for one sent, nor for one that is no
// longer in the status.
module ClockBolus {
    // How long the drop says how this watch's bolus ended, before the place shows its own value again.
    const RESULT_SEC = 180;

    class Drop {
        // The dose as short as the drop holds, and as a line says it.
        var text as Lang.String;
        var line as Lang.String;
        // How much of the drop is full; null while how much has gone in isn't known, and the drop is an outline.
        var fill as Lang.Float? = null;
        // "none", "check", "stopped" or "ask".
        var mark as Lang.String = "none";
        // What is known is old: the bolus may have ended.
        var old as Lang.Boolean = false;

        function initialize(text_ as Lang.String, line_ as Lang.String) {
            text = text_;
            line = line_;
        }
    }

    // The drop now, or null when no bolus is going and none of this watch's has just ended.
    function current(now as Lang.Number) as Drop? {
        var active = Status.activeBolus();
        // How this watch's own ended never stands over another now going: a status received since it ended that still
        // names a bolus names another.
        if (active == null || BolusFlow.open() || !BolusFlow.endedBefore(Status.receivedAt())) {
            var own = ofRequest(now);
            if (own != null) { return own; }
        }
        if (active != null) {
            var mu = Wire.int(active, "requestedMU", 0, Wire.MAX_MU);
            var dose = (mu != null) ? Display.units(mu) : "";
            var going = new Drop(dose, "Delivering" + (mu != null ? " " + dose + " U" : ""));
            // Not heard from lately: it may have ended, or may still be going.
            if (BolusFlow.activeBolusOld(now)) {
                going.old = true;
                going.text = "--";
                going.line = "Bolus --";
            } else {
                going.fill = delivered(active, mu);
            }
            return going;
        }
        // One from anywhere whose outcome isn't known blocks the next.
        if (Status.present() && "outcomeUnknown".equals(Status.blockReason())) { return asks("Check bolus"); }
        return null;
    }

    // This watch's request, while it's open and for RESULT_SEC after it ended.
    function ofRequest(now as Lang.Number) as Drop? {
        if (BolusFlow.requestId() == null) { return null; }
        var state = BolusFlow.state();
        var mu = BolusFlow.requestedMU();
        var dose = (mu != null) ? Display.units(mu) : "";
        if (BolusFlow.busy()) {
            var going = new Drop(dose, BolusFlow.headline(now) + (mu != null ? " " + dose + " U" : ""));
            var active = Status.activeBolus();
            // The status's bolus is this one only while it's the same dose: another can run beside an extended one.
            if (state.equals("delivering") && active != null && mu != null && !BolusFlow.activeBolusOld(now)
                && mu == Wire.int(active, "requestedMU", 0, Wire.MAX_MU)) {
                going.fill = delivered(active, mu);
            }
            return going;
        }
        // An open question stays for as long as the watch still asks the phone about it.
        if (state.equals("unknown") || state.equals("noAnswer")) {
            return (BolusFlow.awaitingId(now) != null) ? asks(BolusFlow.headline(now)) : null;
        }
        if (!BolusFlow.changedWithin(RESULT_SEC, now)) { return null; }
        var given = BolusFlow.deliveredMU();
        if (state.equals("delivered")) {
            var shown = (given != null) ? given : mu;
            var units = (shown != null) ? Display.units(shown) : "";
            var done = new Drop(units, "Delivered" + (shown != null ? " " + units + " U" : ""));
            done.fill = 1.0;
            done.mark = "check";
            return done;
        }
        if (state.equals("stopped")) {
            var stopped = new Drop((given != null) ? Display.units(given) : "--",
                                   "Stopped" + (given != null ? " at " + Display.units(given) + " U" : ""));
            if (given != null && mu != null) { stopped.fill = part(given, mu); }
            stopped.mark = "stopped";
            return stopped;
        }
        if (BolusFlow.confirmable(now)) { return asks("Phone asks"); }
        // Refused, failed or not sent: nothing went in.
        var none = new Drop("0", BolusFlow.cancelledBeforeStart() ? "Cancelled" : "Not delivered");
        none.fill = 0.0;
        none.mark = "stopped";
        return none;
    }

    function asks(line as Lang.String) as Drop {
        var d = new Drop("?", line);
        d.mark = "ask";
        return d;
    }

    function delivered(active as Lang.Dictionary, requested as Lang.Number?) as Lang.Float? {
        var given = Wire.int(active, "deliveredMU", 0, Wire.MAX_MU);
        return (given == null || requested == null) ? null : part(given, requested);
    }

    // Never full while it's going: full is for one that has been delivered.
    function part(given as Lang.Number, requested as Lang.Number) as Lang.Float? {
        if (requested <= 0) { return null; }
        var f = given.toFloat() / requested.toFloat();
        return (f > 0.95) ? 0.95 : f;
    }

    // MARK: Drawing

    const STEPS = 48;

    // A teardrop `height` tall about (x, y), its point up.
    function outline(x as Lang.Numeric, y as Lang.Numeric, height as Lang.Numeric) as Lang.Array<Gfx.Point2D> {
        var points = [] as Lang.Array<Gfx.Point2D>;
        for (var i = 0; i < STEPS; i += 1) {
            var t = i * 2.0 * Math.PI / STEPS;
            var side = Math.sin(t / 2.0).toFloat();
            points.add([x + height * WIDTH * Math.sin(t) * side * Math.sqrt(side), y - height / 2.0 * Math.cos(t)] as Gfx.Point2D);
        }
        return points;
    }
    // The curve's scale, which makes the drop 0.7 as wide as it is tall.
    const WIDTH = 0.45;

    function color(d as Drop) as Lang.Number {
        if (d.old) { return ClockItems.DIM; }
        if (d.mark.equals("ask") || d.mark.equals("stopped")) { return ClockItems.LOW; }
        if (Prefs.clockPlainColors()) { return ClockItems.PLAIN; }
        return ClockItems.INSULIN;
    }

    function drawDrop(dc as Gfx.Dc, x as Lang.Numeric, y as Lang.Numeric, height as Lang.Numeric, d as Drop,
                      worded as Lang.Boolean) as Void {
        dc.setAntiAlias(true);
        var pen = (height > 60) ? 3.0 : ((height > 40) ? 2.5 : 2.0);
        dc.setColor(color(d), Gfx.COLOR_TRANSPARENT);
        dc.fillPolygon(outline(x, y, height));
        dc.setColor(Gfx.COLOR_BLACK, Gfx.COLOR_TRANSPARENT);
        dc.fillPolygon(outline(x, y + pen * 0.35, height - pen * 2.6));
        var fill = d.fill;
        if (fill != null && fill > 0.0) {
            var inside = height - pen * 2.6;
            var top = y + pen * 0.35 + inside / 2.0 - ClockPlaces.levelPixels(inside.toFloat(), fill);
            dc.setClip(x - height / 2, top, height, height);
            // Darker behind the dose, so its digits read on it.
            dc.setColor(worded ? shade(color(d)) : color(d), Gfx.COLOR_TRANSPARENT);
            dc.fillPolygon(outline(x, y + pen * 0.35, inside));
            dc.clearClip();
        }
        if (worded) {
            var r = new ClockReading("bolus", color(d));
            r.text = d.text;
            r.known = !d.old;
            ClockPlaces.drawFitted(dc, x, y + height * 0.15, r, height * 0.56, height * 0.32);
        }
        if (!d.mark.equals("none")) {
            // At the drop's shoulder, clear of the dose in its belly; further out on a small drop, which it would hide.
            var out = worded ? 0.27 : 0.42;
            drawMark(dc, x + height * out, y - height * 0.23, height * (worded ? 0.155 : 0.21), d.mark);
        }
    }

    function shade(color as Lang.Number) as Lang.Number {
        var r = ((color >> 16) & 0xFF) * 45 / 100;
        var g = ((color >> 8) & 0xFF) * 45 / 100;
        var b = (color & 0xFF) * 45 / 100;
        return (r << 16) | (g << 8) | b;
    }

    // How it ended, in a small disc.
    function drawMark(dc as Gfx.Dc, x as Lang.Numeric, y as Lang.Numeric, r as Lang.Numeric, mark as Lang.String) as Void {
        dc.setColor(Gfx.COLOR_BLACK, Gfx.COLOR_TRANSPARENT);
        dc.fillCircle(x, y, r + 2);
        dc.setColor(mark.equals("check") ? DONE : ClockItems.LOW, Gfx.COLOR_TRANSPARENT);
        dc.fillCircle(x, y, r);
        dc.setColor(Gfx.COLOR_BLACK, Gfx.COLOR_TRANSPARENT);
        dc.setPenWidth((r > 9) ? 3 : 2);
        if (mark.equals("check")) {
            dc.drawLine(x - r * 0.48, y + r * 0.02, x - r * 0.12, y + r * 0.40);
            dc.drawLine(x - r * 0.12, y + r * 0.40, x + r * 0.50, y - r * 0.36);
        } else if (mark.equals("stopped")) {
            dc.fillRectangle(x - r * 0.38, y - r * 0.38, r * 0.78, r * 0.78);
        } else {
            dc.fillRectangle(x - r * 0.13, y - r * 0.58, r * 0.28, r * 0.68);
            dc.fillCircle(x, y + r * 0.42, r * 0.17);
        }
        dc.setPenWidth(1);
    }
    const DONE = 0x3FD67A;

    // The drop at its place: over a circle's spot, or before its words on a line.
    function draw(dc as Gfx.Dc, x as Lang.Numeric, y as Lang.Numeric, radius as Lang.Numeric, d as Drop) as Void {
        if (radius > 0) {
            drawDrop(dc, x, y, radius * 2.3, d, true);
            return;
        }
        var vc = Gfx.TEXT_JUSTIFY_CENTER | Gfx.TEXT_JUSTIFY_VCENTER;
        var gap = d.mark.equals("none") ? 32 : 40;
        var font = ClockPlaces.lineFont(dc, y, d.line, gap);
        drawDrop(dc, x - dc.getTextWidthInPixels(d.line, font) / 2 - gap / 2 + 12, y, 30, d, false);
        dc.setColor(d.old ? ClockItems.DIM : Gfx.COLOR_LT_GRAY, Gfx.COLOR_TRANSPARENT);
        dc.drawText(x + gap / 2, y, font, d.line, vc);
    }

    // A tap here is on the drop: a generous finger's width about it.
    function covers(tapX as Lang.Numeric, tapY as Lang.Numeric, now as Lang.Number) as Lang.Boolean {
        var name = Prefs.clockBolus();
        if (name == null || current(now) == null) { return false; }
        var at = ClockPlaces.layout()[name];
        if (!(at instanceof Lang.Array)) { return false; }
        var size = Nav.screenSize();
        var dx = (tapX - size[0] * at[0]).abs();
        var dy = (tapY - size[1] * at[1]).abs();
        // A line is wide and low.
        return (at[2] == 0.0) ? (dx <= size[0] * 0.3 && dy <= size[1] * 0.07) : (dx <= size[0] * 0.13 && dy <= size[1] * 0.13);
    }
}
