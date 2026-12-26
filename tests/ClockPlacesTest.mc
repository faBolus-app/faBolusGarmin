using Toybox.Graphics as Gfx;
using Toybox.Lang;
using Toybox.Math;
using Toybox.System;
using Toybox.Test;

// The clock screen's places: what the phone chose reaches them, and no value past the phone's window for it, or never
// read, shows as current or as a level.
(:typecheck([disableBackgroundCheck, disableGlanceCheck]))
module ClockPlacesTest {
    const NOW = Support.NOW;

    function configured() as Lang.Dictionary { return Support.payloadOf(Rez.JsonData.fixture_config_clock); }

    function levels() as Void {
        Support.connected();
        Test.assert(Status.accept(Support.payloadOf(Rez.JsonData.fixture_status_levels), NOW));
    }

    (:test)
    function thePlacesAreThePhones(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        // The date alone with no choice made, as the screen has always been, and no part moved.
        Test.assert(Support.same(Prefs.clockPlaces(), { "top" => ["date", "value"] }));
        Test.assert(!ClockPlaces.cornersUsed());
        Test.assert(Prefs.accept(configured(), NOW));
        Test.assert(Support.same(Prefs.clockPlaces(), { "left" => ["reservoir", "icon"], "right" => ["battery", "both"],
                                                        "topLeft" => ["watchBattery", "value"],
                                                        "bottomRight" => ["controlIQ", "bareIcon"], "bottom" => ["lastBolusTime", "plain"] }));
        Support.eq(Prefs.reservoirFull(), 300000);
        Test.assert(Prefs.clockPlainColors() && ClockPlaces.cornersUsed());
        Support.eq(Prefs.settingsStaleSeconds(), 900);
        // The rest of the config is as without it.
        Test.assert(Prefs.bolusEnabled());
        return true;
    }

    // An item, a style or a place this watch doesn't know leaves that place empty (or drawn as usual) and keeps the
    // rest, the bolus settings with it. An emptied screen stays empty.
    (:test)
    function anUnknownChoiceCostsOnlyItsPlace(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        var p = configured();
        var clock = p["clock"] as Lang.Dictionary;
        clock["places"] = { "left" => { "show" => "horoscope", "style" => "icon" }, "middle" => { "show" => "iob", "style" => "icon" },
                            "right" => { "show" => "iob", "style" => "neon" }, "top" => "date" };
        Test.assert(Prefs.accept(p, NOW));
        Test.assert(Support.same(Prefs.clockPlaces(), { "right" => ["iob", "both"] }));
        Test.assert(Prefs.bolusEnabled());
        clock["places"] = {};
        Test.assert(Prefs.accept(p, NOW));
        Support.eq(Prefs.clockPlaces().size(), 0);
        return true;
    }

    // Every item the config can name is drawn: none falls through to the unknown one.
    (:test)
    function everyItemReads(logger as Test.Logger) as Lang.Boolean {
        levels();
        for (var i = 0; i < Prefs.CLOCK_ITEMS.size(); i += 1) {
            var r = ClockItems.reading(Prefs.CLOCK_ITEMS[i], NOW);
            Test.assertMessage(!r.icon.equals("=?"), Prefs.CLOCK_ITEMS[i]);
            Test.assertMessage("=".equals(r.icon.substring(0, 1)) || Support.isSet(ClockPlaces.iconIds(r.icon)), r.icon);
        }
        return true;
    }

    // The reservoir's circle is drawn against the size the phone sent, or the user's own amount, and not at all with
    // neither. Low is the pump's word, never worked out here.
    (:test)
    function theReservoirsLevel(logger as Test.Logger) as Lang.Boolean {
        levels();
        var r = ClockItems.reading("reservoir", NOW);
        Support.eq(r.text, "14");
        Test.assert(r.gauge && r.fill == 0.07 && r.color == ClockItems.LOW);
        Test.assert(Prefs.accept(configured(), NOW));
        Support.eq((ClockItems.reading("reservoir", NOW).fill as Lang.Float * 300 + 0.5).toNumber(), 14);
        // No size known: the units, and no circle to fill.
        Support.connected();
        r = ClockItems.reading("reservoir", NOW);
        Support.eq(r.text, "143");
        Test.assert(!r.gauge && r.fill == null && r.color != ClockItems.LOW);
        // Its picture then has marks, not an empty outline that would read as none left.
        Support.eq(r.icon, "cartridge");
        // Nor does that picture alone say how much is left, so the units show with it in every style.
        Test.assert(!r.iconAlone);
        // Few units with no word from the pump isn't low; none left is empty.
        Test.assert(Status.accept(Support.status({ "reservoir" => { "mU" => 3000, "at" => NOW - 40 } }), NOW));
        Test.assert(ClockItems.reading("reservoir", NOW).color == ClockItems.INSULIN);
        Test.assert(Status.accept(Support.status({ "reservoir" => { "mU" => 0, "at" => NOW - 40, "fullMU" => 200000 } }), NOW));
        r = ClockItems.reading("reservoir", NOW);
        Test.assert(r.known && r.fill == 0.0 && r.color == ClockItems.EMPTY);
        return true;
    }

    // Past its window each value says "--" with no level: a gauge is then neither full nor empty.
    (:test)
    function anOldValueIsUnknown(logger as Test.Logger) as Lang.Boolean {
        levels();
        var gauges = ["reservoir", "battery"];
        for (var i = 0; i < gauges.size(); i += 1) {
            var last = ClockItems.reading(gauges[i], NOW + 900 - 40);
            Test.assertMessage(last.known && last.fill != null, gauges[i]);
            var old = ClockItems.reading(gauges[i], NOW + 900 - 40 + 1);
            Test.assertMessage(!old.known && old.gauge && old.fill == null, gauges[i]);
            Support.eq(old.text, "--");
            Support.eq(old.line, "--");
            Support.eq(ClockPlaces.tint(old), ClockItems.DIM);
        }
        Test.assert(ClockItems.reading("iob", NOW + 300 - 20).known);
        Test.assert(!ClockItems.reading("iob", NOW + 300 - 20 + 1).known);
        var late = NOW + 3600;
        var all = ["reservoir", "battery", "iob", "basal", "controlIQ", "lastBolus", "lastBolusTime", "autoCorrection",
                   "sensorStarted", "sensorLeft", "lastCalibration", "carbRatio", "isf", "target", "alerts"];
        for (var i = 0; i < all.size(); i += 1) {
            var r = ClockItems.reading(all[i], late);
            Test.assertMessage(!r.known && r.fill == null && r.text.equals("--"), all[i]);
        }
        // A charging pump that went quiet isn't shown charging.
        Test.assert(!ClockItems.reading("battery", late).charging);
        // With nothing read at all, the same.
        Support.fresh();
        for (var i = 0; i < all.size(); i += 1) { Test.assertMessage(!ClockItems.reading(all[i], NOW).known, all[i]); }
        return true;
    }

    (:test)
    function theBatteriesChargeAndRunLow(logger as Test.Logger) as Lang.Boolean {
        levels();
        var r = ClockItems.reading("battery", NOW);
        Test.assert(r.icon.equals("battery") && r.charging);
        Support.eq(r.line, "41% charging");
        Test.assert(ClockItems.battery(20, false, "battery").color == ClockItems.EMPTY);
        Test.assert(ClockItems.battery(21, false, "battery").color == ClockItems.POWER);
        // Charging is never a warning, as on the phone.
        Test.assert(ClockItems.battery(5, true, "battery").color == ClockItems.POWER);
        return true;
    }

    // No level short of full closes its circle, and none with anything left leaves it empty: an arc from an angle to
    // itself draws the whole circle, so a nearly empty one must never round to it.
    (:test)
    function aCircleIsFullOnlyWhenFull(logger as Test.Logger) as Lang.Boolean {
        Support.eq(ClockPlaces.sweep(0.0), 0);
        Support.eq(ClockPlaces.sweep(0.0001), 4);
        Support.eq(ClockPlaces.sweep(0.5), 180);
        Support.eq(ClockPlaces.sweep(0.9999), 354);
        Support.eq(ClockPlaces.sweep(1.0), 360);
        // The picture's own level likewise.
        Test.assert(ClockPlaces.levelPixels(10.0, 0.01) == 2.0);
        Test.assert(ClockPlaces.levelPixels(8.0, 0.5) == 4.0);
        Test.assert(ClockPlaces.levelPixels(8.0, 0.99) == 7.0);
        Test.assert(ClockPlaces.levelPixels(8.0, 1.0) == 8.0);
        return true;
    }

    (:test)
    function basalSaysWhyItIsStopped(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        Support.eq(ClockItems.reading("basal", NOW).line, "0.85 U/hr");
        Test.assert(Status.accept(Support.payloadOf(Rez.JsonData.fixture_status_temp_rate), NOW));
        Support.eq(ClockItems.reading("basal", NOW).line, "1.20 U/hr 150%");
        Test.assert(Status.accept(Support.payloadOf(Rez.JsonData.fixture_status_basal_iq), NOW));
        Support.eq(ClockItems.reading("basal", NOW).line, "Basal-IQ stop");
        Test.assert(Status.accept(Support.status({ "basal" => { "suspended" => true, "at" => NOW - 60 } }), NOW));
        var r = ClockItems.reading("basal", NOW);
        Support.eq(r.line, "Suspended");
        Test.assert(r.color == ClockItems.EMPTY);
        return true;
    }

    // The sensor's time left as the phone writes it, against the session's length.
    (:test)
    function theSensorsTimeLeft(logger as Test.Logger) as Lang.Boolean {
        levels();
        var r = ClockItems.reading("sensorLeft", NOW);
        Support.eq(r.text, "7d");
        Test.assert((r.fill as Lang.Float - 0.7).abs() < 0.001);
        Support.eq(ClockItems.sensorTime(86400 + 1), "2d");
        Support.eq(ClockItems.sensorTime(5 * 3600), "<6h");
        Support.eq(ClockItems.sensorTime(4 * 3600), "<6h");
        // A pump that reports no end: unknown, not ended.
        Support.connected();
        Test.assert(Status.accept(Support.payloadOf(Rez.JsonData.fixture_status_temp_rate), NOW));
        Test.assert(!ClockItems.reading("sensorLeft", NOW).known);
        Support.eq(ClockItems.reading("sensorStarted", NOW).text, "3d");
        return true;
    }

    // The alert count and the link follow the phone: no count, and no "0", from one that isn't answering.
    (:test)
    function alertsAndTheLink(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        Support.eq(ClockItems.reading("alerts", NOW).line, "2 alerts");
        Support.eq(ClockItems.reading("link", NOW).text, "OK");
        Support.phoneGone();
        Test.assert(!ClockItems.reading("alerts", NOW).known);
        Support.eq(ClockItems.reading("link", NOW).line, "Phone not connected");
        return true;
    }

    // One plain colour leaves the warnings theirs.
    (:test)
    function plainColoursKeepWarnings(logger as Test.Logger) as Lang.Boolean {
        levels();
        Test.assert(Prefs.accept(configured(), NOW));
        Support.eq(ClockPlaces.tint(ClockItems.reading("iob", NOW)), ClockItems.PLAIN);
        Support.eq(ClockPlaces.tint(ClockItems.reading("reservoir", NOW)), ClockItems.LOW);
        return true;
    }

    // The seconds are drawn each second only while the clock screen shows them.
    (:test)
    function secondsRedrawOnlyWhileShown(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        ClockPlaces.showing = true;
        Test.assert(!ClockPlaces.wantsEverySecond());
        var p = configured();
        var clock = p["clock"] as Lang.Dictionary;
        clock["places"] = { "topRight" => { "show" => "seconds", "style" => "both" } };
        Test.assert(Prefs.accept(p, NOW));
        Test.assert(ClockPlaces.wantsEverySecond());
        ClockPlaces.showing = false;
        Test.assert(!ClockPlaces.wantsEverySecond());
        return true;
    }

    (:test)
    function shortTimes(logger as Test.Logger) as Lang.Boolean {
        Support.eq(ClockItems.shortTime(59), "now");
        Support.eq(ClockItems.shortTime(2700), "45m");
        Support.eq(ClockItems.shortTime(3900), "1h05");
        Support.eq(ClockItems.shortTime(43200), "12h");
        Support.eq(ClockItems.shortTime(3 * 86400), "3d");
        return true;
    }

    // The analog face as the phone chose it; hands or a dial this watch doesn't know are the first of each, and without
    // the field the time is digital.
    (:test)
    function theAnalogFaceIsThePhones(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        Test.assert(!Prefs.clockAnalog());
        var p = Support.payloadOf(Rez.JsonData.fixture_config_clock_analog);
        Test.assert(Prefs.accept(p, NOW));
        Test.assert(Prefs.clockAnalog() && Prefs.clockSecondHand() && Prefs.clockGlucoseDial() && Prefs.bolusEnabled());
        Support.eq(Prefs.clockHands(), "dauphine");
        Support.eq(Prefs.clockDial(), "numbers");
        Test.assert(Support.same(Prefs.clockPlaces(), { "top" => ["date", "line"] }));
        ClockPlaces.showing = true;
        Test.assert(ClockPlaces.wantsEverySecond());
        ClockPlaces.showing = false;
        var clock = p["clock"] as Lang.Dictionary;
        clock["analog"] = { "hands" => "spade", "dial" => "sundial" };
        Test.assert(Prefs.accept(p, NOW));
        Test.assert(Prefs.clockAnalog() && !Prefs.clockSecondHand() && !Prefs.clockGlucoseDial());
        Support.eq(Prefs.clockHands(), "sword");
        Support.eq(Prefs.clockDial(), "marks");
        clock["analog"] = { "hands" => "leaf", "dial" => "none" };
        Test.assert(Prefs.accept(p, NOW));
        Support.eq(Prefs.clockDial(), "none");
        Test.assert(Prefs.accept(configured(), NOW));
        Test.assert(!Prefs.clockAnalog());
        return true;
    }

    // The date in one line is larger than a circle's and the usual line's text, and stays clear of the circles in the
    // upper corners, whatever the day.
    (:test)
    function theDatesLineFits(logger as Test.Logger) as Lang.Boolean {
        var dc = screen();
        var days = ["MON 23", "TUE 28", "WED 30", "THU 20", "FRI 25", "SAT 26", "SUN 24"];
        var corner = ClockPlaces.ANALOG["topLeft"] as Lang.Array<Lang.Float>;
        for (var i = 0; i < days.size(); i += 1) {
            var size = ClockPlaces.wideLineSize(dc, days[i]);
            Test.assertMessage(size > dc.getFontHeight(Gfx.FONT_XTINY), days[i] + " " + size);
            var width = dc.getTextWidthInPixels(days[i], ClockPlaces.face(size) as Gfx.VectorFont);
            Test.assertMessage(dc.getWidth() / 2 - width / 2 > dc.getWidth() * (corner[0] + corner[2]), days[i] + " " + width);
        }
        return true;
    }

    // The Details screen's connection line, every one there is, ends inside the round screen.
    (:test)
    function theConnectionLineFits(logger as Test.Logger) as Lang.Boolean {
        var dc = screen();
        var lines = ["Update faBolus on phone", "Update the watch app", "Phone not connected", "Waiting for phone",
                     "No reply from faBolus", "Pump connected", "Connecting to pump", "Pump not connected"];
        var r = dc.getWidth() / 2.0;
        var y = dc.getHeight() * DetailsView.LINK_Y;
        for (var i = 0; i < lines.size(); i += 1) {
            var font = ClockPlaces.lineFont(dc, y, lines[i], 0);
            // At the top of the text, where the screen is narrowest.
            var up = r - y + dc.getFontHeight(font) / 2.0;
            var room = 2 * Math.sqrt(r * r - up * up);
            var width = dc.getTextWidthInPixels(lines[i], font);
            Test.assertMessage(width < room, lines[i] + " " + width + " in " + room.format("%.0f"));
        }
        return true;
    }

    // Something of the screen's size to measure text on.
    function screen() as Gfx.Dc {
        var s = System.getDeviceSettings();
        var b = Gfx.createBufferedBitmap({ :width => s.screenWidth, :height => s.screenHeight }).get();
        return (b as Gfx.BufferedBitmap).getDc();
    }

    // The hour hand moves with the minutes, and twelve is straight up in either half of the day.
    (:test)
    function theHandsAngles(logger as Test.Logger) as Lang.Boolean {
        Test.assert(ClockFace.hourAngle(0, 0) == 0.0 && ClockFace.hourAngle(12, 0) == 0.0);
        Support.eq(Math.toDegrees(ClockFace.hourAngle(18, 30)).format("%.1f"), "195.0");
        Support.eq(Math.toDegrees(ClockFace.sixtieth(45)).format("%.1f"), "270.0");
        return true;
    }

    // Every place on the analog face stays inside the dial's marks, or with none inside the screen, and clear of the
    // others and the glucose's dial, but for the bottom one, which reaches into the gap in that dial's scale.
    (:test)
    function theAnalogPlacesFit(logger as Test.Logger) as Lang.Boolean {
        placesFit(ClockPlaces.ANALOG, 0.44);
        placesFit(ClockPlaces.ANALOG_OPEN, 0.48);
        placesFit(ClockPlaces.ANALOG_LOW, 0.48);
        return true;
    }

    function placesFit(layout as Lang.Dictionary<Lang.String, Lang.Float or Lang.Array<Lang.Float> >, edge as Lang.Float) as Void {
        var spots = ["dial"] as Lang.Array<Lang.String>;
        spots.addAll(ClockPlaces.NAMES);
        for (var i = 0; i < spots.size(); i += 1) {
            var at = layout[spots[i]] as Lang.Array<Lang.Float>?;
            if (at == null) { continue; }
            if (i > 0 || edge > 0.44) { Test.assertMessage(apart(at, [0.5, 0.5, 0.0]) + at[2] < edge, spots[i]); }
            for (var k = 0; k < i; k += 1) {
                var other = layout[spots[k]] as Lang.Array<Lang.Float>;
                var gap = "bottom".equals(spots[i]) && k == 0;
                Test.assertMessage(gap || apart(at, other) > at[2] + other[2], spots[i] + " " + spots[k]);
            }
        }
    }

    // Only the dial with nothing around the edge spreads the places out, and there each is further from the middle. The
    // glucose goes lower still with nothing at the bottom, but not where a bolus shows there: it mustn't move for one.
    (:test)
    function noMarksGiveThePlacesRoom(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        var p = Support.payloadOf(Rez.JsonData.fixture_config_clock_analog);
        Test.assert(Prefs.accept(p, NOW) && ClockPlaces.layout() == ClockPlaces.ANALOG);
        var clock = p["clock"] as Lang.Dictionary;
        clock["analog"] = { "hands" => "sword", "dial" => "none" };
        Test.assert(Prefs.accept(p, NOW) && ClockPlaces.layout() == ClockPlaces.ANALOG_LOW);
        clock["bolus"] = "bottom";
        Test.assert(Prefs.accept(p, NOW) && ClockPlaces.layout() == ClockPlaces.ANALOG_OPEN);
        clock["bolus"] = "left";
        Test.assert(Prefs.accept(p, NOW) && ClockPlaces.layout() == ClockPlaces.ANALOG_LOW);
        clock["places"] = { "bottom" => { "show" => "seconds", "style" => "both" } };
        Test.assert(Prefs.accept(p, NOW) && ClockPlaces.layout() == ClockPlaces.ANALOG_OPEN);
        for (var i = 0; i < ClockPlaces.NAMES.size(); i += 1) {
            var name = ClockPlaces.NAMES[i];
            var marked = ClockPlaces.ANALOG[name] as Lang.Array<Lang.Float>;
            var open = ClockPlaces.ANALOG_OPEN[name] as Lang.Array<Lang.Float>;
            Test.assertMessage(apart(open, [0.5, 0.5, 0.0]) > apart(marked, [0.5, 0.5, 0.0]) && open[2] == marked[2], name);
            // Only the glucose moves for the bottom's sake.
            if (!name.equals("bottom")) { Test.assertMessage(Support.same(ClockPlaces.ANALOG_LOW[name], open), name); }
        }
        Test.assert(Prefs.accept(configured(), NOW));
        return true;
    }

    function apart(a as Lang.Array<Lang.Float>, b as Lang.Array<Lang.Float>) as Lang.Float {
        var dx = a[0] - b[0];
        var dy = a[1] - b[1];
        return Math.sqrt(dx * dx + dy * dy).toFloat();
    }

    // The glucose dial's marker stays on its scale, and the scale is the chart's.
    (:test)
    function theGlucoseDialsMarker(logger as Test.Logger) as Lang.Boolean {
        Test.assert(GlucoseDial.along(40, 40, 300) == 0.0 && GlucoseDial.along(300, 40, 300) == 1.0);
        Test.assert(GlucoseDial.along(170, 40, 300) == 0.5);
        Test.assert(GlucoseDial.along(20, 40, 300) == 0.0 && GlucoseDial.along(400, 40, 300) == 1.0);
        return true;
    }
}
