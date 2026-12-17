using Toybox.Graphics as Gfx;
using Toybox.Lang;
using Toybox.System;
using Toybox.WatchUi as Ui;

// A message drawn by the app over whichever screen shows, in place of the system toast, which the app can't
// style or place. Most of what a press does shows on the screen itself (the button says "Cancelling" or
// "Checking phone…"); this is for what can't. Two kinds:
// - a note says what happened where the screen can't ("Cancel sent" of a bolus started elsewhere, which
//   leaves the button "Cancel"). It goes by itself after a few seconds. A tap on it closes it and nothing
//   else; the rest of the screen works as before;
// - a warning asks the user to act ("Stop it on the pump"). It stays until the user closes it with a tap,
//   a swipe or a button, and that press does nothing else. A warning is never covered by a note.
// Every screen extends FaView, which draws the banner last, and every delegate extends FaDelegate, which
// gives a warning the press first.
module Banner {
    // How long a note shows.
    const NOTE_MS = 3000;
    // A warning can appear under a press already on its way (a failed cancel arrives at any moment), so for
    // this long it takes presses without closing.
    const SETTLE_MS = 600;
    // One press can arrive twice (a tap is both a tap and a select), so for this long after a warning
    // closes presses still go to nothing.
    const AFTER_MS = 500;
    // Warnings waiting under the one showing, newest last. More than this is more than anyone reads.
    const MAX_WARNINGS = 3;

    var _note as Lang.String? = null;
    var _noteAt as Lang.Number = 0;
    // The warnings, the last one showing. Each [text, shownAtMs].
    var _warnings as Lang.Array<[Lang.String, Lang.Number]> = [] as Lang.Array<[Lang.String, Lang.Number]>;
    var _closedAt as Lang.Number? = null;
    // A note was drawn and hasn't been drawn away since, and where: [x, y, w, h].
    var _noteDrawn as Lang.Boolean = false;
    var _noteBox as Lang.Array<Lang.Numeric>? = null;

    function note(text as Lang.String) as Void { noteAt(text, System.getTimer()); }

    function warn(text as Lang.String) as Void { warnAt(text, System.getTimer()); }

    // A new note replaces one showing. Under a warning it isn't shown at all: by the time the warning is
    // closed it is old news.
    function noteAt(text as Lang.String, nowMs as Lang.Number) as Void {
        if (_warnings.size() > 0) { return; }
        _note = text;
        _noteAt = nowMs;
        Ui.requestUpdate();
    }

    // A new warning shows at once, over any note and any older warning; the older ones show again as each
    // is closed. The same warning again moves to the top, as if new.
    function warnAt(text as Lang.String, nowMs as Lang.Number) as Void {
        _note = null;
        for (var i = _warnings.size() - 1; i >= 0; i -= 1) {
            if (_warnings[i][0].equals(text)) { _warnings.remove(_warnings[i]); }
        }
        if (_warnings.size() >= MAX_WARNINGS) { _warnings = _warnings.slice(1, null); }
        _warnings.add([text, nowMs]);
        Ui.requestUpdate();
    }

    // What shows now and whether it's a warning, or null.
    function showing(nowMs as Lang.Number) as [Lang.String, Lang.Boolean]? {
        var n = _warnings.size();
        if (n > 0) { return [_warnings[n - 1][0], true]; }
        var note = _note;
        if (note != null && nowMs - _noteAt >= 0 && nowMs - _noteAt < NOTE_MS) { return [note, false]; }
        return null;
    }

    function textAt(nowMs as Lang.Number) as Lang.String? {
        var s = showing(nowMs);
        return (s == null) ? null : s[0];
    }

    function warningShown() as Lang.Boolean { return _warnings.size() > 0; }

    // The press is the banner's, so the screen under it gets none of it: a warning shows (and, settled,
    // closes), or one just closed and this is the same press arriving again. A note takes nothing.
    function takesPress() as Lang.Boolean { return takesPressAt(System.getTimer()); }

    function takesPressAt(nowMs as Lang.Number) as Lang.Boolean {
        var n = _warnings.size();
        if (n > 0) {
            if (nowMs - _warnings[n - 1][1] >= SETTLE_MS) {
                _warnings = _warnings.slice(0, n - 1);
                // The one under it is shown from now, and settles from now.
                if (n > 1) { _warnings[n - 2][1] = nowMs; }
                _closedAt = nowMs;
                Ui.requestUpdate();
            }
            return true;
        }
        var closed = _closedAt;
        return closed != null && nowMs - closed >= 0 && nowMs - closed < AFTER_MS;
    }

    // A tap: as any press, and one on a note closes it and goes no further, so a tap meant for the note
    // never presses what it covers.
    function takesTap(x as Lang.Numeric, y as Lang.Numeric) as Lang.Boolean { return takesTapAt(x, y, System.getTimer()); }

    function takesTapAt(x as Lang.Numeric, y as Lang.Numeric, nowMs as Lang.Number) as Lang.Boolean {
        if (takesPressAt(nowMs)) { return true; }
        var box = _noteBox;
        var s = showing(nowMs);
        if (s == null || s[1] || box == null) { return false; }
        if (x < box[0] || x > box[0] + box[2] || y < box[1] || y > box[1] + box[3]) { return false; }
        _note = null;
        _closedAt = nowMs;
        Ui.requestUpdate();
        return true;
    }

    // From the app's one-second tick: true once a note drawn on screen has run out, so the screen is drawn
    // again without it.
    function expired(nowMs as Lang.Number) as Lang.Boolean {
        if (!_noteDrawn || showing(nowMs) != null) { return false; }
        _noteDrawn = false;
        _note = null;
        return true;
    }

    // For tests: none showing, none waiting.
    function reset() as Void {
        _note = null;
        _noteAt = 0;
        _warnings = [] as Lang.Array<[Lang.String, Lang.Number]>;
        _closedAt = null;
        _noteDrawn = false;
        _noteBox = null;
    }

    // MARK: Drawing. All of it inside the round screen's circle, so the bezel cuts none of it.

    // The note: a pill over the main screen's age chip, under the glucose and above the button, so it hides
    // neither the reading nor the button just pressed, where the round screen is wide. As wide as its text
    // needs.
    function noteRect(dc as Gfx.Dc, text as Lang.String) as [Lang.Numeric, Lang.Numeric, Lang.Numeric, Lang.Numeric, Lang.String] {
        var w = dc.getWidth();
        var h = dc.getHeight();
        var font = Gfx.FONT_XTINY;
        var lineH = dc.getFontHeight(font);
        var maxW = w * 0.80;
        var pad = lineH * 0.7;
        // As few lines as it takes, at most three (a font's lines sit further apart than its height, hence
        // the slack).
        var fitted = Gfx.fitTextToArea(text, font, maxW - pad * 2, lineH * 3.6, true);
        if (fitted == null) { fitted = text; }
        var parts = splitLines(fitted);
        var lines = parts.size();
        var tw = 0;
        for (var i = 0; i < parts.size(); i += 1) {
            var pw = dc.getTextWidthInPixels(parts[i], font);
            if (pw > tw) { tw = pw; }
        }
        var bw = tw + pad * 2;
        if (bw > maxW) { bw = maxW; }
        var bh = lineH * lines + lineH * 0.45;
        // One line sits exactly over the age chip; more grow upward, away from the button.
        var bottom = h * 0.595 + lineH * 0.725;
        return [w / 2 - bw / 2, bottom - bh, bw, bh, fitted];
    }

    function splitLines(text as Lang.String) as Lang.Array<Lang.String> {
        var out = [] as Lang.Array<Lang.String>;
        var rest = text;
        var at = rest.find("\n");
        while (at != null) {
            out.add(rest.substring(0, at) as Lang.String);
            rest = rest.substring(at + 1, null) as Lang.String;
            at = rest.find("\n");
        }
        out.add(rest);
        return out;
    }

    // The warning: a card across the middle, wide and tall enough for three lines, its corners inside the
    // circle.
    function warningRect(w as Lang.Number, h as Lang.Number) as Lang.Array<Lang.Numeric> {
        return [w * 0.09, h * 0.26, w * 0.82, h * 0.48];
    }

    // The message in the largest font that holds all of it, down to the smallest, cut short only there.
    function fit(text as Lang.String, width as Lang.Numeric, height as Lang.Numeric) as [Lang.String, Gfx.FontType] {
        var fonts = [Gfx.FONT_SMALL, Gfx.FONT_TINY] as Lang.Array<Gfx.FontType>;
        for (var i = 0; i < fonts.size(); i += 1) {
            var f = Gfx.fitTextToArea(text, fonts[i], width, height, false);
            if (f != null) { return [f, fonts[i]]; }
        }
        var cut = Gfx.fitTextToArea(text, Gfx.FONT_XTINY, width, height, true);
        return [(cut != null) ? cut : text, Gfx.FONT_XTINY];
    }

    function draw(dc as Gfx.Dc) as Void {
        var nowMs = System.getTimer();
        var s = showing(nowMs);
        if (s == null) { return; }
        if (s[1]) { drawWarning(dc, s[0]); } else { drawNote(dc, s[0]); _noteDrawn = true; }
    }

    function drawNote(dc as Gfx.Dc, text as Lang.String) as Void {
        var r = noteRect(dc, text);
        var x = r[0];
        var y = r[1];
        var bw = r[2];
        var bh = r[3];
        _noteBox = [x, y, bw, bh];
        var radius = dc.getFontHeight(Gfx.FONT_XTINY) * 0.6;
        // A black edge lifts it off whatever is drawn under it.
        dc.setColor(Gfx.COLOR_BLACK, Gfx.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(x - 3, y - 3, bw + 6, bh + 6, radius + 3);
        dc.setColor(0x262626, Gfx.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(x, y, bw, bh, radius);
        dc.setColor(0x5C6BE6, Gfx.COLOR_TRANSPARENT);
        dc.setPenWidth(2);
        dc.drawRoundedRectangle(x, y, bw, bh, radius);
        dc.setPenWidth(1);
        dc.setColor(Gfx.COLOR_WHITE, Gfx.COLOR_TRANSPARENT);
        dc.drawText(x + bw / 2, y + bh / 2, Gfx.FONT_XTINY, r[4], Gfx.TEXT_JUSTIFY_CENTER | Gfx.TEXT_JUSTIFY_VCENTER);
    }

    function drawWarning(dc as Gfx.Dc, text as Lang.String) as Void {
        var w = dc.getWidth();
        var h = dc.getHeight();
        var r = warningRect(w, h);
        var x = r[0];
        var y = r[1];
        var bw = r[2];
        var bh = r[3];
        var cx = w / 2;
        var vc = Gfx.TEXT_JUSTIFY_CENTER | Gfx.TEXT_JUSTIFY_VCENTER;
        var radius = w * 0.07;
        // The screen under it dimmed, so the card reads as on top and what it covers as out of reach: every
        // other row blacked out (the watch draws no transparency).
        dc.setColor(Gfx.COLOR_BLACK, Gfx.COLOR_TRANSPARENT);
        for (var row = 0; row < h; row += 2) { dc.drawLine(0, row, w, row); }
        dc.fillRoundedRectangle(x - 4, y - 4, bw + 8, bh + 8, radius + 4);
        dc.setColor(0x3A2200, Gfx.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(x, y, bw, bh, radius);
        dc.setColor(Gfx.COLOR_ORANGE, Gfx.COLOR_TRANSPARENT);
        dc.setPenWidth(3);
        dc.drawRoundedRectangle(x, y, bw, bh, radius);
        dc.setPenWidth(1);
        // A "!" in a circle: drawn, as the fonts' glyphs differ by device.
        var ir = h * 0.035;
        var iy = y + h * 0.065;
        dc.fillCircle(cx, iy, ir);
        dc.setColor(0x3A2200, Gfx.COLOR_TRANSPARENT);
        var bar = ir * 0.24;
        dc.fillRectangle(cx - bar / 2, iy - ir * 0.62, bar, ir * 0.78);
        dc.fillRectangle(cx - bar / 2, iy + ir * 0.34, bar, bar);
        var footerY = y + bh - h * 0.055;
        var top = iy + ir + h * 0.01;
        var bottom = footerY - dc.getFontHeight(Gfx.FONT_XTINY) / 2 - h * 0.01;
        var f = fit(text, bw * 0.84, bottom - top);
        dc.setColor(Gfx.COLOR_WHITE, Gfx.COLOR_TRANSPARENT);
        dc.drawText(cx, (top + bottom) / 2, f[1], f[0], vc);
        dc.setColor(Gfx.COLOR_LT_GRAY, Gfx.COLOR_TRANSPARENT);
        dc.drawText(cx, footerY, Gfx.FONT_XTINY, Nav.isTouch() ? "tap to close" : "press to close", vc);
    }
}

// A screen the banner can show over: it draws itself in draw(), and the banner over that.
class FaView extends Ui.View {
    function initialize() { View.initialize(); }

    function onUpdate(dc as Gfx.Dc) as Void {
        draw(dc);
        Banner.draw(dc);
    }

    function draw(dc as Gfx.Dc) as Void {}
}

// A screen's input, which a warning takes first: the delegate's own handlers are tap(), select() and so on,
// called only with no warning in the way. A key's press and release (the two-button hold) aren't
// behaviours and come straight to the delegate, which asks Banner itself.
class FaDelegate extends Ui.BehaviorDelegate {
    function initialize() { BehaviorDelegate.initialize(); }

    // Every tap, swipe and button press is the user acting on purpose, which the next poll tells the phone.
    function onTap(evt as Ui.ClickEvent) as Lang.Boolean {
        Link.userActed();
        var c = evt.getCoordinates();
        return Banner.takesTap(c[0], c[1]) ? true : tap(evt);
    }
    function onSelect() as Lang.Boolean {
        Link.userActed();
        return Banner.takesPress() ? true : select();
    }
    function onBack() as Lang.Boolean {
        Link.userActed();
        return Banner.takesPress() ? true : back();
    }
    function onMenu() as Lang.Boolean {
        Link.userActed();
        return Banner.takesPress() ? true : menu();
    }
    function onNextPage() as Lang.Boolean {
        Link.userActed();
        return Banner.takesPress() ? true : nextPage();
    }
    function onPreviousPage() as Lang.Boolean {
        Link.userActed();
        return Banner.takesPress() ? true : previousPage();
    }

    // False lets the system do what it does by default, as BehaviorDelegate's own handlers do.
    function tap(evt as Ui.ClickEvent) as Lang.Boolean { return false; }
    function select() as Lang.Boolean { return false; }
    function back() as Lang.Boolean { return false; }
    function menu() as Lang.Boolean { return false; }
    function nextPage() as Lang.Boolean { return false; }
    function previousPage() as Lang.Boolean { return false; }
}
