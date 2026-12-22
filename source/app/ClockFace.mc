using Toybox.Graphics as Gfx;
using Toybox.Lang;
using Toybox.Math;

// The clock screen's analog face: its dial and hands, each in the style chosen on the phone. The hands are drawn over the
// glucose, as a faint outline where they cross the reading (ClockView), so no digit or decimal point is lost under
// one. The places are drawn over the hands.
module ClockFace {
    const MARK = 0xE6E6E6;
    const MINOR = 0x5A5A5A;
    const SHADE = 0x9C9C9C;
    const SECOND = 0xFF6A3D;
    // How solid a hand's filling and outline are over the reading, of 255.
    const OVER_FILL = 28;
    const OVER_LINE = 105;

    // The hour and minute hands' angles, clockwise from twelve, in radians. The hour hand moves with the minutes.
    function hourAngle(hour as Lang.Number, minute as Lang.Number) as Lang.Float {
        return (((hour % 12) + minute / 60.0) * Math.PI / 6.0).toFloat();
    }

    function sixtieth(n as Lang.Number) as Lang.Float { return (n * Math.PI / 30.0).toFloat(); }

    // MARK: The dial, all of it outside the places.

    function drawDial(dc as Gfx.Dc, style as Lang.String) as Void {
        dc.setAntiAlias(true);
        var c = dc.getWidth() / 2.0;
        if (style.equals("track")) { drawTrack(dc, c); return; }
        for (var i = 0; i < 60; i += 1) {
            var a = sixtieth(i);
            var hour = i % 5 == 0;
            var quarter = i % 15 == 0;
            if (style.equals("minimal")) {
                if (quarter) { bar(dc, c, a, c * 0.93, c * 0.985, c * 0.012, MARK); } else if (hour) { dot(dc, c, a, c * 0.965, 2.5, MARK); }
            } else if (!hour) {
                dot(dc, c, a, c * 0.965, 1.5, MINOR);
            } else if (style.equals("numbers")) {
                dc.setColor(quarter ? Gfx.COLOR_WHITE : 0xB0B0B0, Gfx.COLOR_TRANSPARENT);
                ClockPlaces.drawText(dc, c + c * 0.93 * Math.sin(a), c - c * 0.93 * Math.cos(a), (i == 0) ? "12" : (i / 5).toString(), 24);
            } else if (style.equals("diver")) {
                if (i == 0) {
                    // A triangle at twelve says which way is up.
                    dc.setColor(MARK, Gfx.COLOR_TRANSPARENT);
                    dc.fillPolygon([[c - c * 0.05, c * 0.012], [c + c * 0.05, c * 0.012], [c, c * 0.095]]);
                } else if (quarter) {
                    bar(dc, c, a, c * 0.905, c * 0.985, c * 0.022, MARK);
                } else {
                    dot(dc, c, a, c * 0.945, c * 0.032, MARK);
                }
            } else {
                bar(dc, c, a, c * 0.94, c * 0.985, c * (quarter ? 0.017 : 0.010), MARK);
            }
        }
    }

    // Two thin rings with a tie each minute, heavier at the hours.
    function drawTrack(dc as Gfx.Dc, c as Lang.Float) as Void {
        dc.setPenWidth(1);
        dc.setColor(SHADE, Gfx.COLOR_TRANSPARENT);
        dc.drawCircle(c, c, c * 0.925);
        dc.drawCircle(c, c, c * 0.98);
        for (var i = 0; i < 60; i += 1) {
            var hour = i % 5 == 0;
            bar(dc, c, sixtieth(i), c * (hour ? 0.90 : 0.925), c * 0.98, c * (hour ? 0.013 : 0.004), hour ? MARK : SHADE);
        }
    }

    // MARK: The hands.

    // `over` draws them faint, as they cross the reading.
    function drawHands(dc as Gfx.Dc, style as Lang.String, time as [Lang.Number, Lang.Number, Lang.Number], second as Lang.Boolean,
                       over as Lang.Boolean) as Void {
        var c = dc.getWidth() / 2.0;
        hand(dc, c, style, hourAngle(time[0], time[1]), c * 0.56, c * 0.050, over);
        hand(dc, c, style, sixtieth(time[1]), c * 0.87, c * 0.034, over);
        if (second) {
            var a = sixtieth(time[2]);
            bar(dc, c, a, -c * 0.16, c * 0.985, c * (over ? 0.005 : 0.008), SECOND);
        }
        dc.setColor(second ? SECOND : Gfx.COLOR_WHITE, Gfx.COLOR_TRANSPARENT);
        dc.fillCircle(c, c, c * 0.055);
        dc.setColor(Gfx.COLOR_BLACK, Gfx.COLOR_TRANSPARENT);
        dc.fillCircle(c, c, c * 0.02);
    }

    // One whose tip goes behind a place shows a tip at the edge too, as wide as itself, so both can always be read.
    function hand(dc as Gfx.Dc, c as Lang.Float, style as Lang.String, a as Lang.Float, to as Lang.Float, half as Lang.Float,
                  over as Lang.Boolean) as Void {
        shape(dc, c, style, a, 0.0, to, half, over);
        var tip = to - half * 2;
        if (ClockPlaces.covers(c + tip * Math.sin(a), c - tip * Math.cos(a), (c * 2).toNumber())) {
            shape(dc, c, style.equals("slim") ? "baton" : style, a, c * 0.90, c * 0.995, half, over);
        }
    }

    // A hand's outline: how far out each point of its right side is, of its length, and how wide there, of `half`.
    function outline(style as Lang.String) as Lang.Array<[Lang.Float, Lang.Float]> {
        if (style.equals("baton")) { return [[0.0, 0.62], [1.0, 0.62]]; }
        if (style.equals("slim")) { return [[0.0, 0.30], [1.0, 0.30]]; }
        if (style.equals("dauphine")) { return [[0.0, 0.45], [0.24, 1.15], [1.0, 0.0]]; }
        if (style.equals("leaf")) { return [[0.0, 0.30], [0.25, 0.62], [0.48, 1.0], [0.62, 1.02], [0.78, 0.75], [0.92, 0.32], [1.0, 0.0]]; }
        return [[0.0, 0.62], [0.88, 1.0], [1.0, 0.0]];
    }

    function shape(dc as Gfx.Dc, c as Lang.Float, style as Lang.String, a as Lang.Float, from as Lang.Float, to as Lang.Float,
                   half as Lang.Float, over as Lang.Boolean) as Void {
        var s = Math.sin(a);
        var k = Math.cos(a);
        var side = outline(style);
        var right = [] as Lang.Array<Gfx.Point2D>;
        var left = [] as Lang.Array<Gfx.Point2D>;
        for (var i = 0; i < side.size(); i += 1) {
            var out = from + (to - from) * side[i][0];
            var wide = half * side[i][1];
            right.add([c + out * s + wide * k, c - out * k + wide * s]);
            left.add([c + out * s - wide * k, c - out * k - wide * s]);
        }
        var points = right.slice(0, null);
        for (var i = left.size() - 1; i >= 0; i -= 1) { points.add(left[i]); }
        if (over) {
            dc.setFill(Gfx.createColor(OVER_FILL, 255, 255, 255));
            dc.fillPolygon(points);
            dc.setStroke(Gfx.createColor(OVER_LINE, 255, 255, 255));
            edge(dc, points, 2);
            return;
        }
        // Black around it keeps the minute hand apart from the hour hand under it.
        dc.setColor(Gfx.COLOR_BLACK, Gfx.COLOR_TRANSPARENT);
        edge(dc, points, 6);
        if (style.equals("sword")) {
            dc.setColor(0x505050, Gfx.COLOR_TRANSPARENT);
            dc.fillPolygon(points);
            dc.setColor(Gfx.COLOR_WHITE, Gfx.COLOR_TRANSPARENT);
            edge(dc, points, 3);
            return;
        }
        dc.setColor(Gfx.COLOR_WHITE, Gfx.COLOR_TRANSPARENT);
        dc.fillPolygon(points);
        if (style.equals("dauphine")) {
            // One side in shade, as a faceted hand catches the light.
            right.add([c + from * s, c - from * k]);
            dc.setColor(SHADE, Gfx.COLOR_TRANSPARENT);
            dc.fillPolygon(right);
        }
    }

    function edge(dc as Gfx.Dc, points as Lang.Array<Gfx.Point2D>, pen as Lang.Number) as Void {
        dc.setPenWidth(pen);
        for (var i = 0; i < points.size(); i += 1) {
            var p = points[i];
            var q = points[(i + 1) % points.size()];
            dc.drawLine(p[0], p[1], q[0], q[1]);
        }
        dc.setPenWidth(1);
    }

    function dot(dc as Gfx.Dc, c as Lang.Float, a as Lang.Float, out as Lang.Float, size as Lang.Float, color as Lang.Number) as Void {
        dc.setColor(color, Gfx.COLOR_TRANSPARENT);
        dc.fillCircle(c + out * Math.sin(a), c - out * Math.cos(a), size);
    }

    // A straight bar along the angle `a`, from `from` to `to` out from the middle, `half` half its width.
    function bar(dc as Gfx.Dc, c as Lang.Float, a as Lang.Float, from as Lang.Float, to as Lang.Float, half as Lang.Float,
                 color as Lang.Number) as Void {
        var s = Math.sin(a);
        var k = Math.cos(a);
        dc.setColor(color, Gfx.COLOR_TRANSPARENT);
        dc.fillPolygon([[c + from * s + half * k, c - from * k + half * s], [c + to * s + half * k, c - to * k + half * s],
                        [c + to * s - half * k, c - to * k - half * s], [c + from * s - half * k, c - from * k - half * s]]);
    }
}

// The glucose as a dial of its own on an analog face: a scale over the chart's own range, coloured as the glucose is, a
// marker at the reading, and inside it the age, the number and, in the gap at the bottom, the trend. An old or missing reading has no marker and a grey
// scale, so the dial never points at it.
module GlucoseDial {
    // The scale runs over the top from lower left to lower right, degrees counterclockwise from three o'clock.
    const START = 225;
    const SPAN = 270;

    // How far along the scale a reading is, 0 to 1; one past an end stays at it.
    function along(mgdl as Lang.Number, floor as Lang.Number, ceiling as Lang.Number) as Lang.Float {
        var f = (mgdl - floor).toFloat() / (ceiling - floor);
        return (f < 0.0) ? 0.0 : ((f > 1.0) ? 1.0 : f);
    }

    function draw(dc as Gfx.Dc, now as Lang.Number) as Void {
        var spot = ClockPlaces.layout()["dial"];
        if (!(spot instanceof Lang.Array)) { return; }
        var x = dc.getWidth() * spot[0];
        var y = dc.getHeight() * spot[1];
        var r = dc.getWidth() * spot[2];
        var g = Status.glucose();
        var current = g != null && !Glucose.stale(now) && !Glucose.isHidden(now);
        dc.setPenWidth(r > 80 ? 5 : 4);
        var floor = Prefs.plotFloor();
        var ceiling = Prefs.plotCeiling();
        // Each band dim, so the marker and the number carry the reading.
        var ends = [floor, Display.GLUCOSE_LOW, Display.GLUCOSE_HIGH + 1, Display.GLUCOSE_VERY_HIGH + 1, ceiling];
        var colors = [0x8A2020, 0x1F7A35, 0x8A7A10, 0x8A4A10];
        for (var i = 0; i < 4; i += 1) {
            var from = START - SPAN * along(ends[i], floor, ceiling);
            var to = START - SPAN * along(ends[i + 1], floor, ceiling);
            if (from - to < 2) { continue; }
            dc.setColor(current ? colors[i] : 0x3A3A3A, Gfx.COLOR_TRANSPARENT);
            dc.drawArc(x, y, r, Gfx.ARC_CLOCKWISE, from, to + 1);
        }
        dc.setPenWidth(1);
        if (current && g != null) {
            var a = Math.toRadians(START - SPAN * along(g, floor, ceiling));
            var mx = x + r * Math.cos(a);
            var my = y - r * Math.sin(a);
            dc.setColor(Gfx.COLOR_BLACK, Gfx.COLOR_TRANSPARENT);
            dc.fillCircle(mx, my, r * 0.06 + 6);
            dc.setColor(Gfx.COLOR_WHITE, Gfx.COLOR_TRANSPARENT);
            dc.fillCircle(mx, my, r * 0.06 + 3);
        }
        var color = Glucose.color(now);
        var trend = Glucose.isHidden(now) ? null : Glucose.trend(now);
        if (trend != null) { TrendArrow.draw(dc, x, y + r * 0.66, r * 0.17, trend, color); }
        var text = Glucose.text(now);
        var size = (r * 0.80).toNumber();
        var font = ClockPlaces.face(size);
        while (font != null && size > 20 && dc.getTextWidthInPixels(text, font) > r * 1.45) {
            size -= 2;
            font = ClockPlaces.face(size);
        }
        dc.setColor(color, Gfx.COLOR_TRANSPARENT);
        ClockPlaces.drawText(dc, x, y, text, size);
        if (!Glucose.isHidden(now)) {
            var age = Glucose.age(now);
            dc.setColor(Glucose.stale(now) ? Gfx.COLOR_ORANGE : Gfx.COLOR_LT_GRAY, Gfx.COLOR_TRANSPARENT);
            ClockPlaces.drawText(dc, x, y - r * 0.56, (age == null) ? "old" : ClockItems.shortTime(age), (r * 0.27 + 6).toNumber());
        }
    }
}
