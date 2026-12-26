using Toybox.Graphics as Gfx;
using Toybox.Lang;
using Toybox.Math;
using Toybox.System;
using Toybox.WatchUi as Ui;

// The glance screen (glucose and the bolus button) and the glucose-only screen.
class MainView extends FaView {
    private var _showBolus as Lang.Boolean;

    function initialize(showBolus as Lang.Boolean) {
        FaView.initialize();
        _showBolus = showBolus;
    }

    function showsBolus() as Lang.Boolean { return _showBolus; }

    // Recorded while shown, so an alert card coming up over it knows (Nav.newCard).
    function onShow() as Void { if (_showBolus) { Nav.bolusScreenShown(self); } }
    function onHide() as Void { Nav.bolusScreenHidden(self); }

    static function buttonRect(w as Lang.Number, h as Lang.Number) as Lang.Array<Lang.Numeric> {
        var bw = w * 0.58;
        var bh = h * 0.15;
        return [w / 2 - bw / 2, h * 0.705, bw, bh];
    }

    function draw(dc as Gfx.Dc) as Void {
        var now = Status.now();
        dc.setColor(Gfx.COLOR_WHITE, Gfx.COLOR_BLACK);
        dc.clear();
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        var vc = Gfx.TEXT_JUSTIFY_CENTER | Gfx.TEXT_JUSTIFY_VCENTER;

        // A hint that more screens are a swipe away.
        dc.setColor(Gfx.COLOR_DK_GRAY, Gfx.COLOR_TRANSPARENT);
        dc.fillPolygon([[cx, h * 0.045], [cx - 9, h * 0.075], [cx + 9, h * 0.075]]);

        Screens.drawGlucose(dc, cx, h * 0.31, Gfx.FONT_NUMBER_HOT, now);
        // The unit is part of the reading, so it sits close under the number, dim; the reading's age is a
        // status, so it gets a chip of its own, orange once the reading is stale. Over the bolus button, a
        // bolus going (or one that just ended) takes that chip, as it's what the button is about, and the
        // reading's age moves above the number: it's never hidden while the reading shows.
        dc.setColor(Gfx.COLOR_DK_GRAY, Gfx.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 0.475, Gfx.FONT_XTINY, Display.glucoseUnit(Prefs.glucoseUnit()), vc);
        var line = _showBolus ? BolusFlow.screenLine(now) : null;
        // A suspended pump delivers nothing: the bolus button says so where it would offer a bolus, and the
        // chip in the bolus line's place where the button says something else or there is none.
        var suspended = Screens.suspendedChip(now, _showBolus);
        if (line != null) {
            Screens.drawBolusLine(dc, cx, h * 0.595, line);
        } else if (suspended != null) {
            Screens.drawSuspended(dc, cx, h * 0.595, suspended);
        }
        var chipUp = line != null || suspended != null;
        if (!Glucose.isHidden(now)) { Screens.drawAgeChip(dc, cx, chipUp ? h * 0.135 : h * 0.595, now); }
        if (_showBolus) {
            Screens.drawBolusButton(dc, buttonRect(w, h), now, Gfx.FONT_SMALL);
        } else {
            dc.setColor(Gfx.COLOR_LT_GRAY, Gfx.COLOR_TRANSPARENT);
            dc.drawText(cx, h * 0.78, Gfx.FONT_XTINY, Display.linkLine(now), vc);
        }
    }
}

class MainDelegate extends FaDelegate {
    private var _showBolus as Lang.Boolean;
    private var _id as Lang.String;

    function initialize(showBolus as Lang.Boolean, id as Lang.String) {
        FaDelegate.initialize();
        _showBolus = showBolus;
        _id = id;
    }

    function press() as Lang.Boolean {
        if (_showBolus) { Nav.pressBolus(); }
        return true;
    }

    function tap(evt as Ui.ClickEvent) as Lang.Boolean {
        var c = evt.getCoordinates();
        var size = Nav.screenSize();
        var r = MainView.buttonRect(size[0], size[1]);
        if (_showBolus && Screens.tapSplit(c[0], c[1], r)) { return true; }
        if (Nav.inRect(c[0], c[1], r)) { return press(); }
        // Taps elsewhere are swallowed, so a stray touch doesn't open the bolus.
        return true;
    }

    function select() as Lang.Boolean { return Nav.isTouch() ? false : press(); }
    function nextPage() as Lang.Boolean { return Nav.goNext(_id); }
    function previousPage() as Lang.Boolean { return Nav.goPrev(_id); }
}

// A screen that is only the bolus button.
class BolusOnlyView extends FaView {
    function initialize() { FaView.initialize(); }

    function onShow() as Void { Nav.bolusScreenShown(self); }
    function onHide() as Void { Nav.bolusScreenHidden(self); }

    static function buttonRect(w as Lang.Number, h as Lang.Number) as Lang.Array<Lang.Numeric> {
        var bw = w * 0.60;
        var bh = h * 0.28;
        return [w / 2 - bw / 2, h / 2 - bh / 2, bw, bh];
    }

    function draw(dc as Gfx.Dc) as Void {
        var now = Status.now();
        dc.setColor(Gfx.COLOR_WHITE, Gfx.COLOR_BLACK);
        dc.clear();
        var w = dc.getWidth();
        var h = dc.getHeight();
        // A bolus going, or one that just ended, says so above the button, as the main screen does.
        var line = BolusFlow.screenLine(now);
        if (line != null) { Screens.drawBolusLine(dc, w / 2, h * 0.29, line); }
        // A suspended pump, as the main screen says it.
        var suspended = Screens.suspendedChip(now, true);
        if (line == null && suspended != null) { Screens.drawSuspended(dc, w / 2, h * 0.29, suspended); }
        Screens.drawBolusButton(dc, buttonRect(w, h), now, Gfx.FONT_MEDIUM);
    }
}

class BolusOnlyDelegate extends FaDelegate {
    function initialize() { FaDelegate.initialize(); }
    function tap(evt as Ui.ClickEvent) as Lang.Boolean {
        var c = evt.getCoordinates();
        var size = Nav.screenSize();
        var r = BolusOnlyView.buttonRect(size[0], size[1]);
        if (Screens.tapSplit(c[0], c[1], r)) { return true; }
        if (Nav.inRect(c[0], c[1], r)) { Nav.pressBolus(); }
        return true;
    }
    function select() as Lang.Boolean {
        if (Nav.isTouch()) { return false; }
        Nav.pressBolus();
        return true;
    }
    function nextPage() as Lang.Boolean { return Nav.goNext("bolusonly"); }
    function previousPage() as Lang.Boolean { return Nav.goPrev("bolusonly"); }
}

// What more than one screen draws.
module Screens {
    // The glucose number with its trend arrow while current; "--" once hidden.
    function drawGlucose(dc as Gfx.Dc, cx as Lang.Numeric, cy as Lang.Numeric, font as Gfx.FontType,
                         now as Lang.Number) as Void {
        var text = Glucose.text(now);
        var color = Glucose.color(now);
        var trend = Glucose.isHidden(now) ? null : Glucose.trend(now);
        // The number and its arrow are centred together.
        var size = dc.getFontHeight(font) / 7;
        var gap = size;
        var aw = (trend != null) ? TrendArrow.width(trend, size) : 0;
        var tw = dc.getTextWidthInPixels(text, font);
        var left = cx - (tw + ((aw > 0) ? gap + aw : 0)) / 2;
        // Text goes on whole pixels, so the arrow starts from the same one.
        var y = cy.toNumber();
        dc.setColor(color, Gfx.COLOR_TRANSPARENT);
        dc.drawText(left + tw / 2, y, font, text, Gfx.TEXT_JUSTIFY_CENTER | Gfx.TEXT_JUSTIFY_VCENTER);
        if (trend != null && aw > 0) { TrendArrow.draw(dc, left + tw + gap + aw / 2, y - digitsRise(font), size, trend, color); }
    }

    // How far the middle of a number font's digits is over the middle of its line, where centred text puts them. The
    // digits' middle is two thirds of the way down to the baseline, as measured on the Venu 3S's number fonts. In whole
    // pixels, which keeps each of them within half a pixel.
    function digitsRise(font as Gfx.FontType) as Lang.Number {
        return (Gfx.getFontHeight(font) / 2.0 - Gfx.getFontAscent(font) * 0.665).toNumber();
    }

    // The reading's age in a small dark chip: light text while current, orange once stale.
    function drawAgeChip(dc as Gfx.Dc, cx as Lang.Numeric, cy as Lang.Numeric, now as Lang.Number) as Void {
        var text = Glucose.ageText(now);
        if (text.length() == 0) { return; }
        var stale = Glucose.stale(now);
        drawChip(dc, cx, cy, text, stale ? Gfx.COLOR_ORANGE : Gfx.COLOR_LT_GRAY, stale ? 0x3A2200 : 0x262626);
    }

    // "Pump suspended" while the status says the pump's delivery is suspended (never Basal-IQ's stop, which
    // still takes a bolus), marked old as the Details row is; null otherwise. `short` drops "Pump", so the
    // button holds it on one line.
    function suspendedText(now as Lang.Number, short as Lang.Boolean) as Lang.String? {
        if (!Status.basalSuspended()) { return null; }
        var age = Status.ageOf("basal", now);
        var old = age == null || age > Prefs.pumpStatusStaleSeconds();
        return (short ? "Suspended" : "Pump suspended") + (old ? " (old)" : "");
    }

    // The bolus button says the pump is suspended in place of a ready Bolus: the phone's gate lets a bolus
    // start, and the pump refuses it, so the button never looks ready. It still opens the entry.
    function suspendedOnButton(now as Lang.Number) as Lang.String? {
        if (BolusFlow.splitButton(now) || BolusFlow.canCancel() || Prefs.readOnly() || BolusFlow.startBlock(now) != null
            || Nav.askText(now) != null) {
            return null;
        }
        return suspendedText(now, true);
    }

    // The suspension as a chip on a screen with (`button`) or without a bolus button: null where the button says
    // it. A bolus line keeps its place over the chip: a suspension stops a bolus, so the two meet only briefly,
    // and the bolus's Cancel and its line matter more then.
    function suspendedChip(now as Lang.Number, button as Lang.Boolean) as Lang.String? {
        if (button && suspendedOnButton(now) != null) { return null; }
        return suspendedText(now, false);
    }

    // In the alerts' critical red, as the phone colours a suspended basal.
    function drawSuspended(dc as Gfx.Dc, cx as Lang.Numeric, cy as Lang.Numeric, text as Lang.String) as Void {
        drawChip(dc, cx, cy, text, Gfx.COLOR_RED, 0x4A0000);
    }

    // The bolus line (BolusFlow.screenLine) in the same chip, coloured by its tone.
    function drawBolusLine(dc as Gfx.Dc, cx as Lang.Numeric, cy as Lang.Numeric, line as [Lang.String, Lang.String])
        as Void {
        drawChip(dc, cx, cy, line[0], toneColor(line[1]), 0x262626);
    }

    function toneColor(tone as Lang.String) as Gfx.ColorType {
        if (tone.equals("done")) { return Gfx.COLOR_GREEN; }
        if (tone.equals("warn")) { return Gfx.COLOR_YELLOW; }
        if (tone.equals("bad")) { return Gfx.COLOR_RED; }
        return 0x8AB4FF;
    }

    function drawChip(dc as Gfx.Dc, cx as Lang.Numeric, cy as Lang.Numeric, text as Lang.String,
                      color as Gfx.ColorType, fill as Gfx.ColorType) as Void {
        var tw = dc.getTextWidthInPixels(text, Gfx.FONT_XTINY);
        var th = dc.getFontHeight(Gfx.FONT_XTINY);
        var pad = th / 2;
        dc.setColor(fill, Gfx.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(cx - tw / 2 - pad, cy - th / 2 - 1, tw + pad * 2, th + 2, (th + 2) / 2);
        dc.setColor(color, Gfx.COLOR_TRANSPARENT);
        dc.drawText(cx, cy, Gfx.FONT_XTINY, text, Gfx.TEXT_JUSTIFY_CENTER | Gfx.TEXT_JUSTIFY_VCENTER);
    }

    // The bolus button: Cancel while a bolus can be cancelled, Bolus when one may start, and otherwise a
    // disabled button that says why (below it, the round screen has no room for a reason). Read-only shows
    // no Bolus button at all.
    // The split button's halves: start on the left, Cancel on the right, with a gap so a finger can't land on both.
    // The pair is wider than the single button, as far as the round screen allows at the main screen's button
    // (its bottom corners stay inside the circle), so each word keeps a margin in its half at the same font.
    function splitHalves(r as Lang.Array<Lang.Numeric>) as Lang.Array<Lang.Array<Lang.Numeric>> {
        var wide = r[2] * 1.17;
        var x = r[0] - (wide - r[2]) / 2;
        var gap = wide * 0.04;
        var half = (wide - gap) / 2;
        return [[x, r[1], half, r[3]], [x + half + gap, r[1], half, r[3]]];
    }

    // A tap on a split button: its half acts. False when the button isn't split, or the tap is on neither half.
    function tapSplit(x as Lang.Numeric, y as Lang.Numeric, r as Lang.Array<Lang.Numeric>) as Lang.Boolean {
        var now = Status.now();
        if (!BolusFlow.splitButton(now)) { return false; }
        var halves = splitHalves(r);
        if (Nav.inRect(x, y, halves[0])) {
            Nav.pressStartAt(now);
        } else if (Nav.inRect(x, y, halves[1])) {
            Nav.pressCancel(now);
        } else {
            return false;
        }
        Ui.requestUpdate();
        return true;
    }

    // Start (Bolus, or Review for an unknown outcome) beside Cancel.
    function drawSplitButton(dc as Gfx.Dc, r as Lang.Array<Lang.Numeric>, now as Lang.Number) as Void {
        var vc = Gfx.TEXT_JUSTIFY_CENTER | Gfx.TEXT_JUSTIFY_VCENTER;
        var halves = splitHalves(r);
        var review = BolusFlow.reviewOffered(now);
        var left = halves[0];
        var right = halves[1];
        dc.setColor(review ? 0xB05A00 : 0x5C6BE6, Gfx.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(left[0], left[1], left[2], left[3], 12);
        dc.setColor(Gfx.COLOR_RED, Gfx.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(right[0], right[1], right[2], right[3], 12);
        dc.setColor(Gfx.COLOR_WHITE, Gfx.COLOR_TRANSPARENT);
        dc.drawText(left[0] + left[2] / 2, left[1] + left[3] / 2, Gfx.FONT_TINY, review ? "Review" : "Bolus", vc);
        // Half a button holds one short word: a cancel in hand shows on the line above, and a press sends again.
        dc.drawText(right[0] + right[2] / 2, right[1] + right[3] / 2, Gfx.FONT_TINY, "Cancel", vc);
    }

    function drawBolusButton(dc as Gfx.Dc, r as Lang.Array<Lang.Numeric>, now as Lang.Number,
                             font as Gfx.FontType) as Void {
        if (BolusFlow.splitButton(now)) {
            drawSplitButton(dc, r, now);
            return;
        }
        var cx = r[0] + r[2] / 2;
        var vc = Gfx.TEXT_JUSTIFY_CENTER | Gfx.TEXT_JUSTIFY_VCENTER;
        var fill = Gfx.COLOR_DK_GRAY;
        var labelColor = Gfx.COLOR_LT_GRAY;
        var label = "Bolus";
        var why = null as Lang.String?;
        if (BolusFlow.canCancel()) {
            fill = Gfx.COLOR_RED;
            labelColor = Gfx.COLOR_WHITE;
            label = BolusFlow.cancelling(now) ? "Cancelling" : "Cancel";
            why = BolusFlow.cancelButtonHint(now);
            // Shown by an old status, with the phone silent since: it may have ended. Cancel still tries.
            if (why == null && BolusFlow.activeBolusOld(now)) { why = "Cancel · bolus status old"; }
        } else if (Prefs.readOnly()) {
            dc.setColor(Gfx.COLOR_LT_GRAY, Gfx.COLOR_TRANSPARENT);
            dc.drawText(cx, r[1] + r[3] / 2, Gfx.FONT_XTINY, "Read-only", vc);
            return;
        } else {
            why = BolusFlow.startBlock(now);
            var suspended = suspendedOnButton(now);
            if (suspended != null) {
                // Not a dead end either: a press opens the entry, which says it again.
                why = suspended;
                fill = 0x4A0000;
                labelColor = Gfx.COLOR_RED;
            } else if (why == null) {
                fill = 0x5C6BE6;
                labelColor = Gfx.COLOR_WHITE;
            } else if (BolusFlow.reviewOffered(now)) {
                // Not a dead end: a press opens the review.
                fill = 0xB05A00;
                labelColor = Gfx.COLOR_WHITE;
            } else {
                // A press asked the phone: what came of it, until the phone answers, in a dim Bolus blue.
                var asked = Nav.askText(now);
                if (asked != null) {
                    why = asked;
                    fill = 0x2A3070;
                    labelColor = Gfx.COLOR_WHITE;
                }
            }
        }
        // A reason takes two lines of the smallest font, so a blocked button grows to hold them.
        var lines = dc.getFontHeight(Gfx.FONT_XTINY) * 2;
        var bh = (why != null && lines + 12 > r[3]) ? lines + 12 : r[3];
        var top = r[1] + r[3] / 2 - bh / 2;
        dc.setColor(fill, Gfx.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(r[0], top, r[2], bh, 12);
        dc.setColor(labelColor, Gfx.COLOR_TRANSPARENT);
        if (why != null) {
            dc.drawText(cx, r[1] + r[3] / 2, Gfx.FONT_XTINY,
                        Gfx.fitTextToArea(why, Gfx.FONT_XTINY, r[2] * 0.90, lines + 6, true), vc);
        } else {
            dc.drawText(cx, r[1] + r[3] / 2, font, label, vc);
        }
    }
}

// The trend arrow, drawn: the watch's fonts can't show the arrow glyphs. The glance draws it too.
(:glance)
module TrendArrow {
    // The arrow's direction for a trend token, and whether it's doubled; null for an unknown token.
    function direction(token as Lang.String) as [Lang.Float, Lang.Float, Lang.Boolean]? {
        if (token.equals("flat")) { return [1.0, 0.0, false]; }
        if (token.equals("up")) { return [0.0, -1.0, false]; }
        if (token.equals("upup")) { return [0.0, -1.0, true]; }
        if (token.equals("up45")) { return [0.7071, -0.7071, false]; }
        if (token.equals("down")) { return [0.0, 1.0, false]; }
        if (token.equals("downdown")) { return [0.0, 1.0, true]; }
        if (token.equals("down45")) { return [0.7071, 0.7071, false]; }
        return null;
    }

    // How wide the arrow drawn at `size` is, for centering it with the number.
    function width(token as Lang.String, size as Lang.Numeric) as Lang.Number {
        var d = direction(token);
        if (d == null) { return 0; }
        return (size * ((d[2] as Lang.Boolean) ? 3.2 : 2.0)).toNumber();
    }

    // One arrow centred on (cx, cy): a shaft ending at the head's base, so the head's point is its end.
    function one(dc as Gfx.Dc, cx as Lang.Float, cy as Lang.Float, dx as Lang.Float, dy as Lang.Float, s as Lang.Float)
        as Void {
        var hl = s * 0.85;
        var hw = s * 0.62;
        var tipx = cx + dx * s;
        var tipy = cy + dy * s;
        var bx = tipx - dx * hl;
        var by = tipy - dy * hl;
        var px = -dy;
        var py = dx;
        // The shaft is a filled bar, so its tail is cut square to the arrow in every direction (a thick
        // line's end isn't, on a diagonal).
        var half = s * 0.16;
        var tx = cx - dx * s;
        var ty = cy - dy * s;
        var ex = bx + dx * 2;
        var ey = by + dy * 2;
        dc.fillPolygon([[tx + px * half, ty + py * half], [ex + px * half, ey + py * half],
                        [ex - px * half, ey - py * half], [tx - px * half, ty - py * half]]);
        dc.fillPolygon([[tipx, tipy], [bx + px * hw, by + py * hw], [bx - px * hw, by - py * hw]]);
    }

    // Centred on (cx, cy). A doubled arrow is two arrows side by side.
    function draw(dc as Gfx.Dc, cx as Lang.Numeric, cy as Lang.Numeric, size as Lang.Numeric, token as Lang.String,
                  color as Gfx.ColorType) as Void {
        var d = direction(token);
        if (d == null) { return; }
        var dx = d[0] as Lang.Float;
        var dy = d[1] as Lang.Float;
        var s = size.toFloat();
        dc.setColor(color, Gfx.COLOR_TRANSPARENT);
        if (d[2] as Lang.Boolean) {
            one(dc, cx.toFloat() - s * 0.6, cy.toFloat(), dx, dy, s);
            one(dc, cx.toFloat() + s * 0.6, cy.toFloat(), dx, dy, s);
        } else {
            one(dc, cx.toFloat(), cy.toFloat(), dx, dy, s);
        }
    }
}
