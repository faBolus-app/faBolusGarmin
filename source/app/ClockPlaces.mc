using Toybox.Activity;
using Toybox.ActivityMonitor;
using Toybox.Graphics as Gfx;
using Toybox.Lang;
using Toybox.Math;
using Toybox.System;
using Toybox.Time;
using Toybox.Time.Gregorian;
using Toybox.Weather;
using Toybox.WatchUi as Ui;

// What the user put around the time and the glucose on the clock screen: up to eight places, each showing one
// value or nothing, set on the phone. The app draws them itself; the complications other watch faces show are
// BgComplication's.

// One value as it is drawn. A gauge with no `fill` is one whose level isn't known now: its circle is drawn dashed
// and never as a level, full or empty.
class ClockReading {
    var icon as Lang.String;
    // As short as fits a circle, and as written on a line of its own.
    var text as Lang.String = "--";
    var line as Lang.String = "--";
    var color as Lang.Number;
    var gauge as Lang.Boolean = false;
    var fill as Lang.Float? = null;
    var known as Lang.Boolean = false;
    // Its icon says something without the value. Not so for one that usually has a level and has none to draw.
    var iconAlone as Lang.Boolean = true;
    // A bolt over the icon.
    var charging as Lang.Boolean = false;

    function initialize(icon_ as Lang.String, color_ as Lang.Number) {
        icon = icon_;
        color = color_;
    }

    function say(text_ as Lang.String, line_ as Lang.String) as Void {
        text = text_;
        line = line_;
        known = true;
    }

    function level(value as Lang.Numeric, full as Lang.Numeric) as Void {
        if (full <= 0) { return; }
        var f = value.toFloat() / full.toFloat();
        fill = (f < 0.0) ? 0.0 : ((f > 1.0) ? 1.0 : f);
    }
}

module ClockItems {
    const INSULIN = 0x5FB3FF;
    const POWER = 0x5CE1C0;
    const SENSOR = 0xB9A3FF;
    const BODY = 0xFF9EC4;
    const PLAIN = 0xD0D0D0;
    const LOW = 0xFFC400;
    const EMPTY = 0xFF4040;
    const DIM = 0x808080;
    // The phone's own cut-off for colouring a battery low (BatteryChargingPresentation).
    const BATTERY_LOW = 20;
    // A weather report and a heart rate sample older than these aren't shown as current.
    const WEATHER_SEC = 7200;
    const HEART_SEC = 300;

    // The value of `id` now. Each is judged by the phone's own window for it; past it, or never read, it says
    // "--" and no level.
    function reading(id as Lang.String, now as Lang.Number) as ClockReading {
        if (id.equals("reservoir")) { return reservoir(now); }
        if (id.equals("battery")) { return pumpBattery(now); }
        if (id.equals("iob")) {
            var r = new ClockReading("iob", INSULIN);
            var mU = Status.freshField("iob", "mU", Prefs.iobStaleSeconds(), now);
            if (mU != null) { r.say(Display.units(mU), Display.units(mU) + " U"); }
            return r;
        }
        if (id.equals("basal")) { return basal(now); }
        if (id.equals("controlIQ")) { return controlIQ(now); }
        if (id.equals("lastBolus") || id.equals("lastBolusTime")) { return lastBolus(id.equals("lastBolusTime"), now); }
        if (id.equals("autoCorrection")) {
            return since("auto", INSULIN, pumpHeard(now) ? Status.ageOf("lastAutoCorrection", now) : null);
        }
        if (id.equals("sensorStarted")) { return since("sensor", SENSOR, sessionAge("startedAt", now)); }
        if (id.equals("sensorLeft")) { return sensorLeft(now); }
        if (id.equals("lastCalibration")) { return since("calibrate", SENSOR, sessionAge("lastCalibrationAt", now)); }
        if (id.equals("carbRatio") || id.equals("isf") || id.equals("target")) { return setting(id, now); }
        if (id.equals("alerts")) { return alerts(now); }
        if (id.equals("link")) { return link(now); }
        return watchReading(id, now);
    }

    function reservoir(now as Lang.Number) as ClockReading {
        var r = new ClockReading("reservoir", INSULIN);
        // A circle only where the cartridge's size is known or the user gave one: the level of a cartridge whose
        // size isn't known can't be drawn.
        var full = Prefs.reservoirFull();
        if (full == null) { full = Status.field("reservoir", "fullMU"); }
        r.gauge = full != null;
        var mU = Status.freshField("reservoir", "mU", Prefs.pumpStatusStaleSeconds(), now);
        if (mU == null) { return r; }
        // Whole units, as the pump shows the reservoir, rounded down.
        var units = (mU / 1000).toString();
        r.say(units, units + " U");
        // With no size its picture has marks in place of a level: an empty one would say it is empty.
        if (full != null) { r.level(mU, full); } else if (mU > 0) {
            r.icon = "cartridge";
            r.iconAlone = false;
        }
        // Low and empty are the pump's to say; the watch never works them out from the units.
        if (Status.reservoirLow()) { r.color = LOW; }
        if (mU == 0) { r.color = EMPTY; }
        return r;
    }

    function battery(percent as Lang.Number?, charging as Lang.Boolean, icon as Lang.String) as ClockReading {
        var r = new ClockReading(icon, POWER);
        r.gauge = true;
        if (percent == null) { return r; }
        r.say(percent.toString() + "%", percent.toString() + "%" + (charging ? " charging" : ""));
        r.level(percent, 100);
        r.charging = charging;
        if (percent <= BATTERY_LOW && !charging) { r.color = EMPTY; }
        return r;
    }

    function pumpBattery(now as Lang.Number) as ClockReading {
        return battery(Status.freshField("battery", "percent", Prefs.pumpStatusStaleSeconds(), now), Status.charging(), "battery");
    }

    function basal(now as Lang.Number) as ClockReading {
        var r = new ClockReading("basal", INSULIN);
        var age = Status.ageOf("basal", now);
        if (age == null || age > Prefs.pumpStatusStaleSeconds()) { return r; }
        if (Status.basalSuspended()) {
            r.icon = "stopped";
            r.color = EMPTY;
            r.say("Off", "Suspended");
            return r;
        }
        // Basal only: a bolus still goes, so it isn't in the suspension's red.
        if (Status.basalIQSuspended()) {
            r.icon = "paused";
            r.color = LOW;
            r.say("0.00", "Basal-IQ stop");
            return r;
        }
        var rate = Status.field("basal", "mUPerHour");
        if (rate == null) { return r; }
        var line = Display.units(rate) + " U/hr";
        if (Status.tempRate()) {
            r.icon = "temp";
            var pct = Status.field("basal", "tempPercent");
            if (pct != null) { line += " " + pct.toString() + "%"; }
        }
        r.say(Display.units(rate), line);
        return r;
    }

    function controlIQ(now as Lang.Number) as ClockReading {
        var r = new ClockReading("ciq", INSULIN);
        var age = Status.ageOf("controlIQ", now);
        if (age == null || age > Prefs.settingsStaleSeconds()) { return r; }
        if (!Status.controlIQEnabled()) {
            r.icon = "ciqoff";
            r.color = DIM;
            r.say("Off", "Control-IQ off");
            return r;
        }
        var activity = Status.controlIQActivity();
        if (activity.equals("sleep")) {
            r.icon = "sleep";
            r.color = SENSOR;
            r.say("Zzz", "Sleep");
        } else if (activity.equals("exercise")) {
            r.icon = "exercise";
            r.color = POWER;
            r.say("Exer", "Exercise");
        } else {
            r.say("On", "Control-IQ on");
        }
        return r;
    }

    // The phone has read the pump within the pump status window. Past it a bolus or an auto-correction given since
    // isn't known here, so how long ago the last one was isn't either.
    function pumpHeard(now as Lang.Number) as Lang.Boolean {
        var keys = ["iob", "reservoir", "battery", "basal"];
        for (var i = 0; i < keys.size(); i += 1) {
            var age = Status.ageOf(keys[i], now);
            if (age != null && age <= Prefs.pumpStatusStaleSeconds()) { return true; }
        }
        return false;
    }

    function lastBolus(when as Lang.Boolean, now as Lang.Number) as ClockReading {
        var heard = pumpHeard(now);
        if (when) { return since("since", INSULIN, heard ? Status.ageOf("lastBolus", now) : null); }
        var r = new ClockReading("bolus", INSULIN);
        var mU = heard ? Status.field("lastBolus", "mU") : null;
        if (mU != null) { r.say(Display.units(mU), Display.units(mU) + " U"); }
        return r;
    }

    function since(icon as Lang.String, color as Lang.Number, age as Lang.Number?) as ClockReading {
        var r = new ClockReading(icon, color);
        if (age != null) { r.say(shortTime(age), Display.ago(age)); }
        return r;
    }

    // "now", "45m", "1h05", "12h", "3d".
    function shortTime(seconds as Lang.Number) as Lang.String {
        var m = seconds / 60;
        if (m < 1) { return "now"; }
        if (m < 60) { return m.toString() + "m"; }
        var h = m / 60;
        if (h < 10) { return h.toString() + "h" + (m % 60).format("%02d"); }
        if (h < 24) { return h.toString() + "h"; }
        return (h / 24).toString() + "d";
    }

    function sessionFresh(now as Lang.Number) as Lang.Boolean {
        var age = Status.ageOf("cgmSession", now);
        return age != null && age <= Prefs.settingsStaleSeconds();
    }

    function sessionAge(name as Lang.String, now as Lang.Number) as Lang.Number? {
        return sessionFresh(now) ? Status.ageSince(Status.field("cgmSession", name), now) : null;
    }

    function sensorLeft(now as Lang.Number) as ClockReading {
        var r = new ClockReading("sensor", SENSOR);
        r.gauge = true;
        var ends = Status.field("cgmSession", "endsAt");
        if (ends == null || !sessionFresh(now)) { return r; }
        var left = ends - Status.phoneNow(now);
        if (left <= 0) {
            r.color = LOW;
            r.say("End", "Sensor ended");
            r.level(0, 1);
            return r;
        }
        r.say(sensorTime(left), sensorTime(left) + " left");
        var started = Status.field("cgmSession", "startedAt");
        if (started != null && ends > started) { r.level(left, ends - started); } else {
            r.gauge = false;
            r.iconAlone = false;
        }
        if (left < 86400) { r.color = LOW; }
        return r;
    }

    // The time left as the phone writes it (PumpDisplay.sensorTimeRemaining): whole days rounded up, and under a day
    // no more than so many hours.
    function sensorTime(left as Lang.Number) as Lang.String {
        if (left >= 86400) { return ((left + 86399) / 86400).toString() + "d"; }
        var h = left / 3600;
        return "<" + (h + (h % 2 == 0 ? 2 : 1)).toString() + "h";
    }

    // The calculator's settings, written as short as a circle holds; they have letters in place of an icon.
    function setting(id as Lang.String, now as Lang.Number) as ClockReading {
        var name = id.equals("carbRatio") ? "I:C" : (id.equals("isf") ? "ISF" : "Tgt");
        var r = new ClockReading("=" + name, PLAIN);
        var field = id.equals("carbRatio") ? "carbRatioMg" : id;
        var v = Status.freshField("calculator", field, Prefs.therapyStaleSeconds(), now);
        if (v == null || v <= 0) { return r; }
        var unit = Prefs.glucoseUnit();
        var text = id.equals("carbRatio") ? (v.toFloat() / 1000.0).format("%.1f") : Display.glucose(v, unit);
        var units = id.equals("carbRatio") ? " g/U" : (id.equals("isf") ? " " + Display.isfUnit(unit) : " " + Display.glucoseUnit(unit));
        r.say(text, text + units);
        return r;
    }

    function alerts(now as Lang.Number) as ClockReading {
        var r = new ClockReading("alerts", DIM);
        // No count from a phone that isn't answering: "0" would say all is well.
        if (!Status.present() || !Link.phoneLive(now)) { return r; }
        var shown = Alerts.shown();
        var n = shown.size();
        r.say(n.toString(), (n == 0) ? "No alerts" : n.toString() + ((n == 1) ? " alert" : " alerts"));
        for (var i = 0; i < n; i += 1) {
            var a = shown[i];
            if (a instanceof Lang.Dictionary && "critical".equals(a["severity"] as Lang.Object?)) { r.color = EMPTY; return r; }
        }
        if (n > 0) { r.color = LOW; }
        return r;
    }

    // Always current: it is what the watch knows of its own link.
    function link(now as Lang.Number) as ClockReading {
        var r = new ClockReading("unlinked", LOW);
        var line = Display.linkLine(now);
        var up = Link.phoneLive(now) && Status.present();
        if (up && Status.pumpLink().equals("connected")) {
            r.icon = "link";
            r.color = POWER;
            r.say("OK", line);
        } else if (up && !Status.pumpLink().equals("disconnected")) {
            r.say("...", line);
        } else {
            r.color = EMPTY;
            r.say(up ? "Pump" : "Phone", line);
        }
        return r;
    }

    // MARK: What the watch measures itself. None needs a permission.

    function watchReading(id as Lang.String, now as Lang.Number) as ClockReading {
        if (id.equals("watchBattery")) {
            var stats = System.getSystemStats();
            return battery(stats.battery.toNumber(), stats.charging, "watch");
        }
        if (id.equals("heartRate")) {
            var r = new ClockReading("heart", BODY);
            var bpm = heartRate(now);
            if (bpm != null) { r.say(bpm.toString(), bpm.toString() + " bpm"); }
            return r;
        }
        if (id.equals("notifications")) {
            var n = System.getDeviceSettings().notificationCount;
            var r = new ClockReading("messages", (n > 0) ? PLAIN : DIM);
            r.say(n.toString(), n.toString() + ((n == 1) ? " message" : " messages"));
            return r;
        }
        if (id.equals("date")) {
            var d = Gregorian.info(Time.now(), Time.FORMAT_MEDIUM);
            var r = new ClockReading("=" + (d.day_of_week as Lang.String).toUpper(), Gfx.COLOR_LT_GRAY);
            r.say((d.day as Lang.Number).toString(), (d.day_of_week as Lang.String).toUpper() + " " + (d.day as Lang.Number).toString());
            return r;
        }
        if (id.equals("seconds")) {
            var s = System.getClockTime().sec;
            var r = new ClockReading("=sec", PLAIN);
            r.gauge = true;
            r.say(s.format("%02d"), s.format("%02d") + " s");
            r.level(s, 60);
            return r;
        }
        if (id.equals("weather")) { return weather(now); }
        return activity(id);
    }

    function heartRate(now as Lang.Number) as Lang.Number? {
        var info = Activity.getActivityInfo();
        var bpm = (info != null) ? info.currentHeartRate : null;
        if (bpm != null) { return bpm; }
        var sample = ActivityMonitor.getHeartRateHistory(1, true).next();
        if (sample == null) { return null; }
        var when = sample.when;
        var past = sample.heartRate;
        if (when == null || past == null || past == ActivityMonitor.INVALID_HR_SAMPLE) { return null; }
        return (now - when.value() <= HEART_SEC) ? past : null;
    }

    function weather(now as Lang.Number) as ClockReading {
        var r = new ClockReading("weather", PLAIN);
        var c = Weather.getCurrentConditions();
        if (c == null) { return r; }
        var t = c.temperature;
        var at = c.observationTime;
        if (t == null || at == null || now - at.value() > WEATHER_SEC) { return r; }
        var f = System.getDeviceSettings().temperatureUnits == System.UNIT_STATUTE;
        var shown = f ? t * 9.0 / 5.0 + 32.0 : t.toFloat();
        r.say(shown.format("%.0f") + "°", shown.format("%.0f") + (f ? "°F" : "°C"));
        return r;
    }

    // Today's totals, against the watch's own goal where it has one.
    function activity(id as Lang.String) as ClockReading {
        var info = ActivityMonitor.getInfo();
        if (id.equals("steps")) { return total("steps", info.steps, info.stepGoal, " steps", true); }
        if (id.equals("floors")) { return total("floors", info.floorsClimbed, info.floorsClimbedGoal, " floors", true); }
        if (id.equals("activeMinutes")) {
            var week = info.activeMinutesWeek;
            return total("active", (week != null) ? week.total : null, info.activeMinutesWeekGoal, " min", true);
        }
        if (id.equals("calories")) { return total("calories", info.calories, null, " kcal", false); }
        if (id.equals("stress")) {
            var s = info.stressScore;
            var r = total("stress", (s != null) ? s.toNumber() : null, 100, " stress", true);
            return r;
        }
        if (id.equals("respiration")) { return total("breath", info.respirationRate, null, " breaths/min", false); }
        if (id.equals("distance")) {
            var r = new ClockReading("distance", BODY);
            var cm = info.distance;
            if (cm == null) { return r; }
            var miles = System.getDeviceSettings().distanceUnits == System.UNIT_STATUTE;
            var d = (cm / (miles ? 160934.4 : 100000.0)).format("%.1f");
            r.say(d, d + (miles ? " mi" : " km"));
            return r;
        }
        return new ClockReading("=?", DIM);
    }

    function total(icon as Lang.String, n as Lang.Number?, goal as Lang.Number?, unit as Lang.String, gauge as Lang.Boolean) as ClockReading {
        var r = new ClockReading(icon, BODY);
        r.gauge = gauge && goal != null && goal > 0;
        if (n == null) { return r; }
        var text = (n < 10000) ? n.toString() : (n / 1000.0).format("%.1f") + "k";
        r.say(text, text + unit);
        if (r.gauge && goal != null) { r.level(n, goal); } else { r.iconAlone = false; }
        return r;
    }
}

module ClockPlaces {
    // Where the screen's own parts and each place are, as fractions of the screen: a height for a part, and a place's
    // centre and radius, 0 for a line of text. The time and the glucose keep their sizes in both. With no corner in
    // use no part moves from where it has always been; a corner in use spreads the rows, so the circles have room
    // between them.
    const WIDE = {
        "timeY" => 0.35, "glucoseY" => 0.62, "ageY" => 0.79,
        "top" => [0.5, 0.18, 0.0], "left" => [0.145, 0.62, 0.098], "right" => [0.855, 0.62, 0.098], "bottom" => [0.5, 0.905, 0.0]
    } as Lang.Dictionary<Lang.String, Lang.Float or Lang.Array<Lang.Float> >;
    const CORNERS = {
        "timeY" => 0.405, "glucoseY" => 0.625, "ageY" => 0.77,
        "top" => [0.5, 0.11, 0.0], "topLeft" => [0.21, 0.213, 0.066], "topRight" => [0.79, 0.213, 0.066],
        "left" => [0.128, 0.625, 0.09], "right" => [0.872, 0.625, 0.09],
        "bottomLeft" => [0.213, 0.815, 0.064], "bottomRight" => [0.787, 0.815, 0.064], "bottom" => [0.5, 0.897, 0.0]
    } as Lang.Dictionary<Lang.String, Lang.Float or Lang.Array<Lang.Float> >;
    // The analog face: every place is a circle inside the dial, and the glucose is under the middle, or a dial of its own.
    const ANALOG = {
        "glucoseY" => 0.655, "ageY" => 0.783, "dial" => [0.5, 0.712, 0.142],
        "top" => [0.5, 0.155, 0.080], "topLeft" => [0.25, 0.25, 0.064], "topRight" => [0.75, 0.25, 0.064],
        "left" => [0.167, 0.5, 0.090], "right" => [0.833, 0.5, 0.090],
        "bottomLeft" => [0.21, 0.74, 0.06], "bottomRight" => [0.79, 0.74, 0.06], "bottom" => [0.5, 0.887, 0.046]
    } as Lang.Dictionary<Lang.String, Lang.Float or Lang.Array<Lang.Float> >;
    // The same with nothing around the edge: the places take the room the marks would, which spreads them out.
    const ANALOG_OPEN = {
        "glucoseY" => 0.685, "ageY" => 0.813, "dial" => [0.5, 0.75, 0.142],
        "top" => [0.5, 0.115, 0.080], "topLeft" => [0.21, 0.21, 0.064], "topRight" => [0.79, 0.21, 0.064],
        "left" => [0.125, 0.5, 0.090], "right" => [0.875, 0.5, 0.090],
        "bottomLeft" => [0.185, 0.76, 0.06], "bottomRight" => [0.815, 0.76, 0.06], "bottom" => [0.5, 0.924, 0.046]
    } as Lang.Dictionary<Lang.String, Lang.Float or Lang.Array<Lang.Float> >;
    // And with nothing at the bottom, not even a bolus to come: the glucose takes that room.
    const ANALOG_LOW = {
        "glucoseY" => 0.73, "ageY" => 0.862, "dial" => [0.5, 0.80, 0.142],
        "top" => [0.5, 0.115, 0.080], "topLeft" => [0.21, 0.21, 0.064], "topRight" => [0.79, 0.21, 0.064],
        "left" => [0.125, 0.5, 0.090], "right" => [0.875, 0.5, 0.090],
        "bottomLeft" => [0.185, 0.76, 0.06], "bottomRight" => [0.815, 0.76, 0.06]
    } as Lang.Dictionary<Lang.String, Lang.Float or Lang.Array<Lang.Float> >;
    const NAMES = ["top", "topLeft", "topRight", "left", "right", "bottomLeft", "bottomRight", "bottom"];

    const CORNERS_ONLY = ["topLeft", "topRight", "bottomLeft", "bottomRight"];

    function cornersUsed() as Lang.Boolean {
        var chosen = Prefs.clockPlaces();
        // A corner kept for a bolus counts while there is none, so nothing moves when one starts.
        var drop = Prefs.clockBolus();
        if (drop != null && CORNERS_ONLY.indexOf(drop) >= 0) { return true; }
        return chosen.hasKey("topLeft") || chosen.hasKey("topRight") || chosen.hasKey("bottomLeft") || chosen.hasKey("bottomRight");
    }

    // Kept for a bolus counts as used here too: the glucose stays where it is when one starts.
    function bottomUsed() as Lang.Boolean {
        return Prefs.clockPlaces().hasKey("bottom") || "bottom".equals(Prefs.clockBolus());
    }

    function layout() as Lang.Dictionary<Lang.String, Lang.Float or Lang.Array<Lang.Float> > {
        if (Prefs.clockAnalog()) {
            if (!Prefs.clockDial().equals("none")) { return ANALOG; }
            return bottomUsed() ? ANALOG_OPEN : ANALOG_LOW;
        }
        return cornersUsed() ? CORNERS : WIDE;
    }

    // The height of one of the screen's own parts.
    function partY(name as Lang.String, h as Lang.Number) as Lang.Float {
        var y = layout()[name];
        return (y instanceof Lang.Float) ? y * h : 0.0;
    }

    // In a big circle alone, beside a value there, beside one in a small circle, and alone with no circle.
    const ICON_SIZES = [40, 28, 20, 56];

    // Kept while the app runs: loading one takes a read of the app's file.
    var _icons as Lang.Dictionary<Lang.ResourceId, Ui.BitmapResource> = {} as Lang.Dictionary<Lang.ResourceId, Ui.BitmapResource>;

    function draw(dc as Gfx.Dc, now as Lang.Number) as Void {
        var chosen = Prefs.clockPlaces();
        var layout = layout();
        var analog = Prefs.clockAnalog();
        var bolusAt = Prefs.clockBolus();
        var bolus = (bolusAt != null) ? ClockBolus.current(now) : null;
        for (var i = 0; i < NAMES.size(); i += 1) {
            var name = NAMES[i];
            var c = chosen[name];
            var at = layout[name];
            // A bolus takes its place's circle or line while it shows.
            if (bolus != null && name.equals(bolusAt) && at instanceof Lang.Array) {
                ClockBolus.draw(dc, dc.getWidth() * at[0], dc.getHeight() * at[1], dc.getWidth() * at[2], bolus);
                continue;
            }
            if (!(c instanceof Lang.Array) || !(at instanceof Lang.Array)) { continue; }
            var x = dc.getWidth() * at[0];
            var y = dc.getHeight() * at[1];
            var r = ClockItems.reading(c[0] as Lang.String, now);
            var style = c[1] as Lang.String;
            if (style.equals("line")) {
                if (analog && name.equals("top")) {
                    drawWideLine(dc, x, y, r);
                    continue;
                }
                // Only the top of the analog face has the width for one.
                style = "plain";
            }
            if (analog) {
                // The day's number alone would say little; on a line it comes with its name.
                if (style.equals("value") && "date".equals(c[0] as Lang.Object?)) { style = "both"; }
            }
            if (at[2] == 0.0) { drawLine(dc, x, y, r, style); } else { drawCircle(dc, x, y, dc.getWidth() * at[2], r, style); }
        }
        dc.setPenWidth(1);
    }

    // A reading's colour: dim while its value isn't known, and one plain colour where the user chose that, except a
    // warning's.
    function tint(r as ClockReading) as Lang.Number {
        if (!r.known) { return ClockItems.DIM; }
        var warns = r.color == ClockItems.LOW || r.color == ClockItems.EMPTY || r.color == ClockItems.DIM;
        return (Prefs.clockPlainColors() && !warns) ? ClockItems.PLAIN : r.color;
    }

    // The seconds are on the clock screen now showing, so the app's tick draws it every second rather than every five.
    var showing as Lang.Boolean = false;
    function wantsEverySecond() as Lang.Boolean {
        if (!showing) { return false; }
        if (Prefs.clockAnalog() && Prefs.clockSecondHand()) { return true; }
        var chosen = Prefs.clockPlaces().values();
        for (var i = 0; i < chosen.size(); i += 1) {
            var c = chosen[i];
            if (c instanceof Lang.Array && "seconds".equals(c[0] as Lang.Object?)) { return true; }
        }
        return false;
    }

    // Degrees of the circle a level covers, 0 to 360. A level short of full is never the whole circle, and one with
    // anything left is never none.
    function sweep(fill as Lang.Float) as Lang.Number {
        if (fill <= 0.0) { return 0; }
        if (fill >= 1.0) { return 360; }
        var d = (fill * 360.0 + 0.5).toNumber();
        return (d < 4) ? 4 : ((d > 354) ? 354 : d);
    }

    function drawCircle(dc as Gfx.Dc, x as Lang.Numeric, y as Lang.Numeric, radius as Lang.Numeric, r as ClockReading,
                        style as Lang.String) as Void {
        dc.setAntiAlias(true);
        var pen = (radius > 30) ? 5 : 4;
        var bare = style.equals("bareIcon");
        var circled = !bare && !style.equals("plain");
        if (circled) {
            if (r.gauge) { drawGauge(dc, x, y, radius, pen, r); } else {
                dc.setColor(0x222222, Gfx.COLOR_TRANSPARENT);
                dc.fillCircle(x, y, radius + pen / 2);
            }
        }
        var small = radius <= 30;
        var inside = circled ? radius * 1.62 : radius * 2.2;
        // An icon alone can't say its value isn't known, and letters alone say nothing, so those show both, as does an
        // icon with no level to draw.
        if ((bare || style.equals("icon")) && r.known && r.iconAlone && !"=".equals(r.icon.substring(0, 1))) {
            drawIcon(dc, x, y, r, bare ? (small ? 0 : 3) : (small ? 1 : 0));
        } else if (style.equals("value")) {
            drawFitted(dc, x, y, r, inside, radius * 0.98);
        } else {
            drawIcon(dc, x, y - radius * 0.38, r, small ? 2 : 1);
            drawFitted(dc, x, y + radius * 0.42, r, inside, radius * 0.74);
        }
    }

    function drawGauge(dc as Gfx.Dc, x as Lang.Numeric, y as Lang.Numeric, radius as Lang.Numeric, pen as Lang.Number,
                       r as ClockReading) as Void {
        dc.setPenWidth(pen);
        dc.setColor(0x3A3A3A, Gfx.COLOR_TRANSPARENT);
        var fill = r.fill;
        if (fill == null) {
            for (var a = 0; a < 360; a += 30) { dc.drawArc(x, y, radius, Gfx.ARC_COUNTER_CLOCKWISE, a, a + 12); }
            return;
        }
        dc.drawCircle(x, y, radius);
        var degrees = sweep(fill);
        dc.setColor(tint(r), Gfx.COLOR_TRANSPARENT);
        if (degrees >= 360) {
            dc.drawCircle(x, y, radius);
        } else if (degrees > 0) {
            // From twelve o'clock, clockwise.
            dc.drawArc(x, y, radius, Gfx.ARC_CLOCKWISE, 90, (450 - degrees) % 360);
        }
    }

    function drawIcon(dc as Gfx.Dc, x as Lang.Numeric, y as Lang.Numeric, r as ClockReading, size as Lang.Number) as Void {
        if ("=".equals(r.icon.substring(0, 1))) {
            dc.setColor(tint(r), Gfx.COLOR_TRANSPARENT);
            drawText(dc, x, y, r.icon.substring(1, r.icon.length()) as Lang.String, [28, 20, 16, 28][size]);
            return;
        }
        drawBitmap(dc, x, y, r.icon, size, tint(r));
        var fill = r.fill;
        if (r.known && fill != null) { drawIconLevel(dc, x, y, r.icon, ICON_SIZES[size], fill, tint(r)); }
        if (r.known && r.charging) { drawBitmap(dc, x, y, "bolt", size, Gfx.COLOR_WHITE); }
    }

    function drawBitmap(dc as Gfx.Dc, x as Lang.Numeric, y as Lang.Numeric, name as Lang.String, size as Lang.Number,
                        color as Lang.Number) as Void {
        var ids = iconIds(name);
        if (ids == null) { return; }
        var id = ids[size];
        var b = _icons[id];
        if (b == null) {
            b = Ui.loadResource(id) as Ui.BitmapResource;
            _icons[id] = b;
        }
        dc.drawBitmap2(x - b.getWidth() / 2, y - b.getHeight() / 2, b, { :tintColor => color });
    }

    // Fills the picture of a battery from its left, or a cartridge or the watch's face from its bottom, by its level. The
    // pictures are outlines, so one drawn with no level (an old or unknown value) shows none. `side` is the icon's size.
    function drawIconLevel(dc as Gfx.Dc, x as Lang.Numeric, y as Lang.Numeric, name as Lang.String, side as Lang.Number,
                           fill as Lang.Float, color as Lang.Number) as Void {
        // Left, top, width and height of the inside, on the icons' 24-unit grid.
        var inside = ({ "battery" => [4.0, 8.5, 13.5, 7.0], "reservoir" => [7.9, 5.9, 8.2, 13.6], "watch" => [8.2, 9.2, 7.6, 5.6] }
                      as Lang.Dictionary<Lang.String, Lang.Array<Lang.Float> >)[name];
        if (inside == null || fill <= 0.0) { return; }
        var unit = side / 24.0;
        var left = x - side / 2 + inside[0] * unit;
        var top = y - side / 2 + inside[1] * unit;
        var w = inside[2] * unit;
        var h = inside[3] * unit;
        dc.setColor(color, Gfx.COLOR_TRANSPARENT);
        if (name.equals("battery")) {
            dc.fillRectangle(left, top, levelPixels(w, fill), h);
        } else {
            var full = levelPixels(h, fill);
            dc.fillRectangle(left, top + h - full, w, full);
        }
    }

    // A fifth of the picture while anything is left, which is as little as can be seen in a small one (the circle says
    // how much), and a pixel short of full until it is.
    function levelPixels(length as Lang.Float, fill as Lang.Float) as Lang.Float {
        var n = length * fill;
        if (n < length * 0.2) { return length * 0.2; }
        return (fill < 1.0 && n > length - 1.0) ? length - 1.0 : n;
    }

    // The value as large as the circle holds.
    function drawFitted(dc as Gfx.Dc, x as Lang.Numeric, y as Lang.Numeric, r as ClockReading, width as Lang.Numeric,
                        height as Lang.Numeric) as Void {
        dc.setColor(r.known ? Gfx.COLOR_WHITE : ClockItems.DIM, Gfx.COLOR_TRANSPARENT);
        var size = height.toNumber();
        var font = face(size);
        while (font != null && size > 14 && dc.getTextWidthInPixels(r.text, font) > width) {
            size -= 1;
            font = face(size);
        }
        drawText(dc, x, y, r.text, size);
    }

    function drawText(dc as Gfx.Dc, x as Lang.Numeric, y as Lang.Numeric, text as Lang.String, size as Lang.Number) as Void {
        var font = face(size);
        dc.drawText(x, y, (font != null) ? font : Gfx.FONT_XTINY, text, Gfx.TEXT_JUSTIFY_CENTER | Gfx.TEXT_JUSTIFY_VCENTER);
    }

    var _faces as Lang.Dictionary<Lang.Number, Gfx.VectorFont> = {} as Lang.Dictionary<Lang.Number, Gfx.VectorFont>;
    function face(size as Lang.Number) as Gfx.VectorFont? {
        var f = _faces[size];
        if (f == null) {
            f = Gfx.getVectorFont({ :face => ["RobotoCondensedBold", "RobotoRegular"], :size => size });
            if (f != null) { _faces[size] = f; }
        }
        return f;
    }

    // A line across the top of the analog face, larger than a circle holds. The width leaves the upper corners' circles
    // clear.
    const WIDE_LINE = 0.36;
    const WIDE_LINE_SIZE = 42;
    function drawWideLine(dc as Gfx.Dc, x as Lang.Numeric, y as Lang.Numeric, r as ClockReading) as Void {
        dc.setColor(r.known ? Gfx.COLOR_WHITE : ClockItems.DIM, Gfx.COLOR_TRANSPARENT);
        drawText(dc, x, y, r.line, wideLineSize(dc, r.line));
    }

    function wideLineSize(dc as Gfx.Dc, text as Lang.String) as Lang.Number {
        var size = WIDE_LINE_SIZE;
        var font = face(size);
        while (font != null && size > 16 && dc.getTextWidthInPixels(text, font) > dc.getWidth() * WIDE_LINE) {
            size -= 1;
            font = face(size);
        }
        return size;
    }

    // One line of text, its icon before it, inside the round screen at its height: a long one is drawn smaller.
    function drawLine(dc as Gfx.Dc, x as Lang.Numeric, y as Lang.Numeric, r as ClockReading, style as Lang.String) as Void {
        var vc = Gfx.TEXT_JUSTIFY_CENTER | Gfx.TEXT_JUSTIFY_VCENTER;
        var letters = "=".equals(r.icon.substring(0, 1));
        var icon = !style.equals("value") && !letters;
        var gap = icon ? 32 : 0;
        var text = (letters && !r.known) ? (r.icon.substring(1, r.icon.length()) as Lang.String) + " --" : r.line;
        var font = lineFont(dc, y, text, gap);
        if (icon) { drawIcon(dc, x - dc.getTextWidthInPixels(text, font) / 2 - 2, y, r, 1); }
        dc.setColor(r.known ? Gfx.COLOR_LT_GRAY : ClockItems.DIM, Gfx.COLOR_TRANSPARENT);
        dc.drawText(x + gap / 2, y, font, text, vc);
    }

    // The font that keeps a line, and `gap` for its icon, inside the round screen at `y`.
    function lineFont(dc as Gfx.Dc, y as Lang.Numeric, text as Lang.String, gap as Lang.Number) as Gfx.FontType {
        var half = dc.getHeight() / 2.0;
        var off = (y - half).abs() + dc.getFontHeight(Gfx.FONT_XTINY) / 2;
        var room = 2 * Math.sqrt(half * half - off * off) - 16 - gap;
        var font = Gfx.FONT_XTINY as Gfx.FontType;
        var size = dc.getFontHeight(Gfx.FONT_XTINY);
        while (dc.getTextWidthInPixels(text, font) > room && size > 16) {
            size -= 2;
            var smaller = face(size);
            if (smaller == null) { break; }
            font = smaller;
        }
        return font;
    }

    // An icon's sizes, in ICON_SIZES' order.
    function iconIds(name as Lang.String) as Lang.Array<Lang.ResourceId>? {
        switch (name) {
            case "active":
                return [Rez.Drawables.ClockActiveLarge, Rez.Drawables.ClockActiveMedium, Rez.Drawables.ClockActiveSmall,
                        Rez.Drawables.ClockActiveHuge];
            case "alerts":
                return [Rez.Drawables.ClockAlertsLarge, Rez.Drawables.ClockAlertsMedium, Rez.Drawables.ClockAlertsSmall,
                        Rez.Drawables.ClockAlertsHuge];
            case "auto":
                return [Rez.Drawables.ClockAutoLarge, Rez.Drawables.ClockAutoMedium, Rez.Drawables.ClockAutoSmall,
                        Rez.Drawables.ClockAutoHuge];
            case "basal":
                return [Rez.Drawables.ClockBasalLarge, Rez.Drawables.ClockBasalMedium, Rez.Drawables.ClockBasalSmall,
                        Rez.Drawables.ClockBasalHuge];
            case "battery":
                return [Rez.Drawables.ClockBatteryLarge, Rez.Drawables.ClockBatteryMedium, Rez.Drawables.ClockBatterySmall,
                        Rez.Drawables.ClockBatteryHuge];
            case "bolt":
                return [Rez.Drawables.ClockBoltLarge, Rez.Drawables.ClockBoltMedium, Rez.Drawables.ClockBoltSmall,
                        Rez.Drawables.ClockBoltHuge];
            case "bolus":
                return [Rez.Drawables.ClockBolusLarge, Rez.Drawables.ClockBolusMedium, Rez.Drawables.ClockBolusSmall,
                        Rez.Drawables.ClockBolusHuge];
            case "breath":
                return [Rez.Drawables.ClockBreathLarge, Rez.Drawables.ClockBreathMedium, Rez.Drawables.ClockBreathSmall,
                        Rez.Drawables.ClockBreathHuge];
            case "calibrate":
                return [Rez.Drawables.ClockCalibrateLarge, Rez.Drawables.ClockCalibrateMedium, Rez.Drawables.ClockCalibrateSmall,
                        Rez.Drawables.ClockCalibrateHuge];
            case "calories":
                return [Rez.Drawables.ClockCaloriesLarge, Rez.Drawables.ClockCaloriesMedium, Rez.Drawables.ClockCaloriesSmall,
                        Rez.Drawables.ClockCaloriesHuge];
            case "cartridge":
                return [Rez.Drawables.ClockCartridgeLarge, Rez.Drawables.ClockCartridgeMedium, Rez.Drawables.ClockCartridgeSmall,
                        Rez.Drawables.ClockCartridgeHuge];
            case "ciq":
                return [Rez.Drawables.ClockCiqLarge, Rez.Drawables.ClockCiqMedium, Rez.Drawables.ClockCiqSmall,
                        Rez.Drawables.ClockCiqHuge];
            case "ciqoff":
                return [Rez.Drawables.ClockCiqOffLarge, Rez.Drawables.ClockCiqOffMedium, Rez.Drawables.ClockCiqOffSmall,
                        Rez.Drawables.ClockCiqOffHuge];
            case "distance":
                return [Rez.Drawables.ClockDistanceLarge, Rez.Drawables.ClockDistanceMedium, Rez.Drawables.ClockDistanceSmall,
                        Rez.Drawables.ClockDistanceHuge];
            case "exercise":
                return [Rez.Drawables.ClockExerciseLarge, Rez.Drawables.ClockExerciseMedium, Rez.Drawables.ClockExerciseSmall,
                        Rez.Drawables.ClockExerciseHuge];
            case "floors":
                return [Rez.Drawables.ClockFloorsLarge, Rez.Drawables.ClockFloorsMedium, Rez.Drawables.ClockFloorsSmall,
                        Rez.Drawables.ClockFloorsHuge];
            case "heart":
                return [Rez.Drawables.ClockHeartLarge, Rez.Drawables.ClockHeartMedium, Rez.Drawables.ClockHeartSmall,
                        Rez.Drawables.ClockHeartHuge];
            case "iob":
                return [Rez.Drawables.ClockIobLarge, Rez.Drawables.ClockIobMedium, Rez.Drawables.ClockIobSmall,
                        Rez.Drawables.ClockIobHuge];
            case "link":
                return [Rez.Drawables.ClockLinkLarge, Rez.Drawables.ClockLinkMedium, Rez.Drawables.ClockLinkSmall,
                        Rez.Drawables.ClockLinkHuge];
            case "messages":
                return [Rez.Drawables.ClockMessagesLarge, Rez.Drawables.ClockMessagesMedium, Rez.Drawables.ClockMessagesSmall,
                        Rez.Drawables.ClockMessagesHuge];
            case "paused":
                return [Rez.Drawables.ClockPausedLarge, Rez.Drawables.ClockPausedMedium, Rez.Drawables.ClockPausedSmall,
                        Rez.Drawables.ClockPausedHuge];
            case "reservoir":
                return [Rez.Drawables.ClockReservoirLarge, Rez.Drawables.ClockReservoirMedium, Rez.Drawables.ClockReservoirSmall,
                        Rez.Drawables.ClockReservoirHuge];
            case "sensor":
                return [Rez.Drawables.ClockSensorLarge, Rez.Drawables.ClockSensorMedium, Rez.Drawables.ClockSensorSmall,
                        Rez.Drawables.ClockSensorHuge];
            case "since":
                return [Rez.Drawables.ClockSinceLarge, Rez.Drawables.ClockSinceMedium, Rez.Drawables.ClockSinceSmall,
                        Rez.Drawables.ClockSinceHuge];
            case "sleep":
                return [Rez.Drawables.ClockSleepLarge, Rez.Drawables.ClockSleepMedium, Rez.Drawables.ClockSleepSmall,
                        Rez.Drawables.ClockSleepHuge];
            case "steps":
                return [Rez.Drawables.ClockStepsLarge, Rez.Drawables.ClockStepsMedium, Rez.Drawables.ClockStepsSmall,
                        Rez.Drawables.ClockStepsHuge];
            case "stopped":
                return [Rez.Drawables.ClockStoppedLarge, Rez.Drawables.ClockStoppedMedium, Rez.Drawables.ClockStoppedSmall,
                        Rez.Drawables.ClockStoppedHuge];
            case "stress":
                return [Rez.Drawables.ClockStressLarge, Rez.Drawables.ClockStressMedium, Rez.Drawables.ClockStressSmall,
                        Rez.Drawables.ClockStressHuge];
            case "temp":
                return [Rez.Drawables.ClockTempLarge, Rez.Drawables.ClockTempMedium, Rez.Drawables.ClockTempSmall,
                        Rez.Drawables.ClockTempHuge];
            case "unlinked":
                return [Rez.Drawables.ClockUnlinkedLarge, Rez.Drawables.ClockUnlinkedMedium, Rez.Drawables.ClockUnlinkedSmall,
                        Rez.Drawables.ClockUnlinkedHuge];
            case "watch":
                return [Rez.Drawables.ClockWatchLarge, Rez.Drawables.ClockWatchMedium, Rez.Drawables.ClockWatchSmall,
                        Rez.Drawables.ClockWatchHuge];
            case "weather":
                return [Rez.Drawables.ClockWeatherLarge, Rez.Drawables.ClockWeatherMedium, Rez.Drawables.ClockWeatherSmall,
                        Rez.Drawables.ClockWeatherHuge];
        }
        return null;
    }
}
