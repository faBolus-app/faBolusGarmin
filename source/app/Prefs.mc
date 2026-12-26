using Toybox.Lang;

// The watch's preferences, set on the phone and sent as the config message: in full when the watch
// connects, on any change, and whenever the watch's poll names a revision other than the phone's.
//
// The revision is the phone's digest of the content, so the watch only ever compares it for equality.
// Until a config arrives every preference has its default, and bolusing is off.
module Prefs {
    (:background, :glance)
    var _c as Lang.Dictionary? = null;
    (:background, :glance)
    var _r as Lang.Number = 0;
    // The config held was saved by another build: the one before an update. Its values are used, but this
    // build doesn't claim its revision. The earlier build kept what its own rules read, which this one's
    // may not match, and the phone resends a config only to a watch naming another revision; naming none
    // gets the config again.
    (:background, :glance)
    var _inherited as Lang.Boolean = false;

    (:background)
    const SCREENS = ["glance", "glucose", "clock", "bolusonly", "alerts", "history", "details"];
    (:background)
    const DETAILS = ["iob", "reservoir", "battery", "cgm", "lastBolus", "carbRatio", "isf", "target", "maxBolus",
                     "maxBasal", "autoCorrection", "sensorStarted", "lastCalibration"];
    // The rows a phone from before `detailRows` can't name, so its watch shows them after the others.
    (:background)
    const LATER_DETAILS = ["alerts", "version"];
    (:background)
    const SLOTS = ["iob", "reservoir", "battery", "basal"];
    (:background)
    const CHART_HOURS = [3, 6, 12, 24];
    // The clock screen's places, what each can show (ClockItems draws them), and how.
    (:background)
    const CLOCK_PLACES = ["top", "topLeft", "topRight", "left", "right", "bottomLeft", "bottomRight", "bottom"];
    (:background)
    const CLOCK_ITEMS = ["reservoir", "battery", "iob", "basal", "controlIQ", "lastBolus", "lastBolusTime", "autoCorrection",
                         "sensorStarted", "sensorLeft", "lastCalibration", "carbRatio", "isf", "target", "alerts", "link",
                         "watchBattery", "heartRate", "steps", "floors", "activeMinutes", "distance", "calories", "stress",
                         "respiration", "notifications", "weather", "date", "seconds"];
    (:background)
    const CLOCK_STYLES = ["icon", "value", "both", "plain", "bareIcon", "line"];
    // The analog face's hands and dials (ClockFace).
    (:background)
    const CLOCK_HANDS = ["sword", "baton", "dauphine", "leaf", "slim"];
    (:background)
    const CLOCK_DIALS = ["marks", "numbers", "track", "diver", "minimal", "none"];

    // Takes a config payload. Returns false, changing nothing, when it doesn't read: a config is used
    // whole or not at all, so the watch never mixes two of them.
    (:background)
    function accept(p as Lang.Dictionary, receivedAt as Lang.Number) as Lang.Boolean {
        var clean = cleaned(p);
        if (clean == null) { return false; }
        _c = clean;
        _r = receivedAt;
        _inherited = false;
        return true;
    }

    (:background)
    function cleaned(p as Lang.Dictionary) as Lang.Dictionary? {
        var revision = Wire.str(p, "revision", Wire.MAX_ID);
        var bolus = Wire.obj(p, "bolus");
        var screens = Wire.obj(p, "screens");
        var complication = Wire.obj(p, "complication");
        var glucose = Wire.obj(p, "glucose");
        var windows = Wire.obj(p, "freshness");
        if (windows == null || revision == null || bolus == null || screens == null || complication == null || glucose == null) {
            return null;
        }
        var enabled = Wire.bool(bolus, "enabled");
        var readOnly = Wire.bool(bolus, "readOnly");
        var mode = Wire.token(bolus, "defaultMode", ["carbs", "units"]);
        var unitsStep = Wire.int(bolus, "unitsStepMU", 10, 10000);
        var carbStep = Wire.int(bolus, "carbStepG", 1, 50);
        var order = tokens(Wire.arr(screens, "order", 32), SCREENS);
        var first = Wire.token(screens, "default", SCREENS);
        var details = tokens(Wire.arr(p, "details", 32), DETAILS);
        if (details != null) {
            details = p.hasKey("detailRows")
                ? tokens(Wire.arr(p, "detailRows", 32), DETAILS.slice(null, null).addAll(LATER_DETAILS) as Lang.Array)
                : details.addAll(LATER_DETAILS);
        }
        var hours = numbers(Wire.arr(p, "chartHours", 4), CHART_HOURS);
        var slots = tokens(Wire.arr(complication, "slots", 3), SLOTS);
        var labels = Wire.bool(complication, "labels");
        var unit = Wire.token(glucose, "unit", ["mgdl", "mmol"]);
        var stale = Wire.int(glucose, "staleMinutes", 0, 60);
        var includable = Wire.int(glucose, "includableMinutes", 0, 240);
        var floor = Wire.int(glucose, "plotFloor", 0, 400);
        var ceiling = Wire.int(glucose, "plotCeiling", 100, 600);
        var iobMinutes = Wire.int(windows as Lang.Dictionary, "iobMinutes", 0, 60);
        var therapyMinutes = Wire.int(windows as Lang.Dictionary, "therapyMinutes", 0, 240);
        var statusMinutes = Wire.int(windows as Lang.Dictionary, "pumpStatusMinutes", 0, 240);
        if (enabled == null || readOnly == null || mode == null || unitsStep == null || carbStep == null
            || labels == null || order == null || order.size() == 0 || first == null || !Wire.contains(order, first)
            || details == null || hours == null || hours.size() == 0 || slots == null
            || unit == null || stale == null || includable == null || iobMinutes == null || therapyMinutes == null || statusMinutes == null || floor == null || ceiling == null || floor >= ceiling) {
            return null;
        }
        var out = {
            "revision" => revision, "bolusEnabled" => enabled, "readOnly" => readOnly, "defaultMode" => mode,
            "unitsStepMU" => unitsStep, "carbStepG" => carbStep, "screenOrder" => order, "defaultScreen" => first,
            "details" => details, "chartHours" => hours,
            "complicationSlots" => slots, "complicationLabels" => labels, "glucoseUnit" => unit, "staleMinutes" => stale, "includableMinutes" => includable, "iobMinutes" => iobMinutes, "therapyMinutes" => therapyMinutes,
            "pumpStatusMinutes" => statusMinutes,
            "plotFloor" => floor, "plotCeiling" => ceiling
        } as Lang.Dictionary;
        // Absent: off, so the correction question is asked. Anything but a boolean is refused, as on the phone.
        if (bolus.hasKey("autoAcceptCorrection")) {
            var auto = Wire.bool(bolus, "autoAcceptCorrection");
            if (auto == null) { return null; }
            out["autoAcceptCorrection"] = auto;
        }
        // Absent: not muted, so the watch says when the phone can't hear it. Anything but a boolean is
        // refused, as on the phone.
        if (bolus.hasKey("muteOneWayNotice")) {
            var mute = Wire.bool(bolus, "muteOneWayNotice");
            if (mute == null) { return null; }
            out["muteOneWayNotice"] = mute;
        }
        // Absent: Tia mode off. A rounding this watch doesn't know is refused, as any unknown token is.
        if (bolus.hasKey("oddCarbs")) {
            var odd = Wire.token(bolus, "oddCarbs", ["down", "up"]);
            if (odd == null) { return null; }
            out["oddCarbs"] = odd;
        }
        // Absent, or a screen this watch doesn't know: the bolus screen. Only where it goes next, so it never costs the
        // bolus settings.
        if ("clock".equals(bolus["afterSend"] as Lang.Object?)) { out["clockAfterBolus"] = true; }
        // Absent: dots. A style this watch doesn't know is refused, as any unknown token is.
        if (glucose.hasKey("plotStyle")) {
            var style = Wire.token(glucose, "plotStyle", ["dots", "line"]);
            if (style == null) { return null; }
            out["plotStyle"] = style;
        }
        var clock = Wire.obj(p, "clock");
        if (clock != null) { takeClock(clock, out); }
        // Absent: never hide a stale reading.
        var hide = Wire.int(glucose, "hideDelayMinutes", 0, 1440);
        if (hide != null) { out["hideDelayMinutes"] = hide; }
        return out;
    }

    // The clock screen's choices. Unlike the rest of the config, what this watch doesn't know is left out and the
    // rest is kept: it changes only what is drawn, and mustn't cost the bolus settings. A place whose item isn't known
    // stays empty.
    (:background)
    function takeClock(clock as Lang.Dictionary, out as Lang.Dictionary) as Void {
        var named = Wire.obj(clock, "places");
        if (named == null) { return; }
        var places = {} as Lang.Dictionary;
        for (var i = 0; i < CLOCK_PLACES.size(); i += 1) {
            var shown = Wire.obj(named, CLOCK_PLACES[i]);
            if (shown == null) { continue; }
            var item = Wire.token(shown, "show", CLOCK_ITEMS);
            var style = Wire.token(shown, "style", CLOCK_STYLES);
            if (item != null) { places[CLOCK_PLACES[i]] = [item, (style != null) ? style : "both"]; }
        }
        out["clockPlaces"] = places;
        var full = Wire.int(clock, "reservoirFullMU", 1, Wire.MAX_MU);
        if (full != null) { out["clockReservoirFullMU"] = full; }
        if (Wire.bool(clock, "plainColors") == true) { out["clockPlainColors"] = true; }
        var minutes = Wire.int(clock, "settingsMinutes", 0, 240);
        if (minutes != null) { out["settingsMinutes"] = minutes; }
        var drop = Wire.token(clock, "bolus", CLOCK_PLACES);
        if (drop != null) { out["clockBolus"] = drop; }
        // Hands or a dial this watch doesn't know are drawn as the first of each.
        var analog = Wire.obj(clock, "analog");
        if (analog == null) { return; }
        out["clockAnalog"] = true;
        var hands = Wire.token(analog, "hands", CLOCK_HANDS);
        if (hands != null) { out["clockHands"] = hands; }
        var dial = Wire.token(analog, "dial", CLOCK_DIALS);
        if (dial != null) { out["clockDial"] = dial; }
        if (Wire.bool(analog, "secondHand") == true) { out["clockSecondHand"] = true; }
        if (Wire.bool(analog, "glucoseDial") == true) { out["clockGlucoseDial"] = true; }
    }

    // The strings of `list` that are in `allowed`, in order; null when `list` is null or holds anything
    // else, or a value twice.
    (:background)
    function tokens(list as Lang.Array?, allowed as Lang.Array) as Lang.Array? {
        if (list == null) { return null; }
        var out = [] as Lang.Array;
        for (var i = 0; i < list.size(); i += 1) {
            var v = list[i];
            if (!(v instanceof Lang.String) || !Wire.contains(allowed, v) || Wire.contains(out, v)) { return null; }
            out.add(v);
        }
        return out;
    }

    (:background)
    function numbers(list as Lang.Array?, allowed as Lang.Array) as Lang.Array? {
        if (list == null) { return null; }
        var out = [] as Lang.Array;
        for (var i = 0; i < list.size(); i += 1) {
            var v = list[i];
            if (!(v instanceof Lang.Number) || allowed.indexOf(v) < 0 || out.indexOf(v) >= 0) { return null; }
            out.add(v);
        }
        return out;
    }

    // MARK: Storage. The app saves to CONFIG, the background service to BG_CONFIG.

    (:background)
    function save(key as Lang.String) as Void {
        var c = _c;
        if (c != null) { Store.save(key, { "c" => c, "r" => _r, "b" => Store.build() }); }
    }

    // Loads the config matching the status's revision when one does, else the newer copy.
    (:background, :glance)
    function load(statusRevision as Lang.String?) as Void {
        var a = Store.record(Store.CONFIG);
        var b = Store.record(Store.BG_CONFIG);
        var rec = null;
        if (statusRevision != null) {
            if (revisionOf(a) != null && statusRevision.equals(revisionOf(a))) { rec = a; }
            else if (revisionOf(b) != null && statusRevision.equals(revisionOf(b))) { rec = b; }
        }
        if (rec == null) { rec = Store.newer(a, b); }
        if (rec == null) { return; }
        var c = rec["c"];
        var r = rec["r"];
        if (c instanceof Lang.Dictionary && r instanceof Lang.Number) {
            _c = c;
            _r = r;
            _inherited = !Store.build().equals((rec as Lang.Dictionary)["b"] as Lang.Object?);
        }
    }

    (:background, :glance)
    function revisionOf(rec as Lang.Dictionary?) as Lang.String? {
        if (rec == null) { return null; }
        var c = rec["c"];
        if (!(c instanceof Lang.Dictionary)) { return null; }
        var v = c["revision"];
        return (v instanceof Lang.String) ? v : null;
    }

    // For tests: back to the defaults, as after a storage wipe.
    function clear() as Void {
        _c = null;
        _r = 0;
        _inherited = false;
    }

    // MARK: Reading. Each has the default the watch uses before a config arrives.

    (:background, :glance)
    function revision() as Lang.String? {
        var c = _c;
        if (c == null || _inherited) { return null; }
        var v = c["revision"];
        return (v instanceof Lang.String) ? v : null;
    }

    (:background, :glance)
    function value(key as Lang.String) as Lang.Object? {
        var c = _c;
        return (c == null) ? null : c[key] as Lang.Object?;
    }

    (:background, :glance)
    function flag(key as Lang.String, otherwise as Lang.Boolean) as Lang.Boolean {
        var v = value(key);
        return (v instanceof Lang.Boolean) ? v : otherwise;
    }

    (:background, :glance)
    function number(key as Lang.String, otherwise as Lang.Number) as Lang.Number {
        var v = value(key);
        return (v instanceof Lang.Number) ? v : otherwise;
    }

    (:background, :glance)
    function text(key as Lang.String, otherwise as Lang.String) as Lang.String {
        var v = value(key);
        return (v instanceof Lang.String) ? v : otherwise;
    }

    (:background)
    function list(key as Lang.String, otherwise as Lang.Array) as Lang.Array {
        var v = value(key);
        return (v instanceof Lang.Array) ? v : otherwise;
    }

    // Off until the phone turns it on.
    function bolusEnabled() as Lang.Boolean { return flag("bolusEnabled", false); }
    function readOnly() as Lang.Boolean { return flag("readOnly", false); }
    function defaultMode() as Lang.String { return text("defaultMode", "carbs"); }
    function unitsStep() as Lang.Number { return number("unitsStepMU", 50); }
    function carbStep() as Lang.Number { return number("carbStepG", 5); }
    function screenOrder() as Lang.Array { return list("screenOrder", ["glance", "alerts", "history", "details"]); }
    function defaultScreen() as Lang.String { return text("defaultScreen", "glance"); }
    function details() as Lang.Array {
        return list("details", ["iob", "reservoir", "battery", "cgm", "lastBolus", "carbRatio", "isf", "target",
                                "maxBolus", "alerts", "version"]);
    }
    function chartHours() as Lang.Array { return list("chartHours", [3, 6, 12, 24]); }
    (:background)
    function complicationSlots() as Lang.Array { return list("complicationSlots", ["iob", "reservoir", "battery"]); }
    // Each slot's label names what it shows; off (the default), the value alone.
    (:background)
    function complicationLabels() as Lang.Boolean { return flag("complicationLabels", false); }
    (:background, :glance)
    function glucoseUnit() as Lang.String { return text("glucoseUnit", "mgdl"); }
    // IOB, the calculator's settings, and the pump's status values (reservoir, battery, basal) count as
    // current while younger than these: the phone's own windows. 0 counts nothing as current.
    (:background)
    function iobStaleSeconds() as Lang.Number { return number("iobMinutes", 5) * 60; }
    (:background)
    function therapyStaleSeconds() as Lang.Number { return number("therapyMinutes", 15) * 60; }
    (:background)
    function pumpStatusStaleSeconds() as Lang.Number { return number("pumpStatusMinutes", 15) * 60; }
    // A stale reading younger than this may be included in a correction when the user chooses to.
    function includableSeconds() as Lang.Number { return number("includableMinutes", 15) * 60; }
    // Seconds after which glucose is shown marked as stale; 0 marks every reading.
    (:background, :glance)
    function staleSeconds() as Lang.Number { return number("staleMinutes", 6) * 60; }
    // Seconds after going stale before glucose is hidden; null never hides it.
    (:background, :glance)
    function hideDelaySeconds() as Lang.Number? {
        var v = value("hideDelayMinutes");
        return (v instanceof Lang.Number) ? v * 60 : null;
    }
    // What each place of the clock screen shows, by the place's name: [item, style]. The date alone until the phone
    // says otherwise, as the screen has always been.
    function clockPlaces() as Lang.Dictionary {
        var v = value("clockPlaces");
        return (v instanceof Lang.Dictionary) ? v : { "top" => ["date", "value"] };
    }
    // The clock screen tells the time with hands; digital until the phone says otherwise.
    function clockAnalog() as Lang.Boolean { return flag("clockAnalog", false); }
    // The analog face's hands and dial (ClockFace draws them).
    function clockHands() as Lang.String { return text("clockHands", "sword"); }
    function clockDial() as Lang.String { return text("clockDial", "marks"); }
    // An analog face's second hand.
    function clockSecondHand() as Lang.Boolean { return flag("clockSecondHand", false); }
    // The glucose as a dial of its own on an analog face.
    function clockGlucoseDial() as Lang.Boolean { return flag("clockGlucoseDial", false); }
    // The place that shows a bolus while one is going (ClockBolus), or null for none.
    function clockBolus() as Lang.String? {
        var v = value("clockBolus");
        return (v instanceof Lang.String) ? v : null;
    }
    // Once a bolus is sent the watch goes to the clock screen: only while that is one of the watch's screens (a swipe
    // leads nowhere from one that isn't) and shows the bolus, so its progress is never out of sight by a setting alone.
    function clockAfterBolus() as Lang.Boolean {
        return flag("clockAfterBolus", false) && clockBolus() != null && Wire.contains(screenOrder(), "clock");
    }
    // The amount the reservoir's circle is full at, when the user gave one.
    function reservoirFull() as Lang.Number? {
        var v = value("clockReservoirFullMU");
        return (v instanceof Lang.Number) ? v : null;
    }
    // Icons and circles in one colour, warnings aside.
    function clockPlainColors() as Lang.Boolean { return flag("clockPlainColors", false); }
    // The phone's window for Control-IQ and the CGM session, which it reads less often than the rest.
    function settingsStaleSeconds() as Lang.Number {
        var v = value("settingsMinutes");
        return (v instanceof Lang.Number) ? v * 60 : pumpStatusStaleSeconds();
    }
    function plotFloor() as Lang.Number { return number("plotFloor", 40); }
    function plotCeiling() as Lang.Number { return number("plotCeiling", 300); }
    // "dots" or "line": how the chart draws its readings.
    function plotStyle() as Lang.String {
        var v = value("plotStyle");
        return (v instanceof Lang.String) ? v : "dots";
    }
    // The phone's Auto-accept corrections: the calculator's correction question is answered yes for the
    // user, so the watch doesn't ask it. Off until a config says otherwise.
    function autoAcceptCorrection() as Lang.Boolean {
        var v = value("autoAcceptCorrection");
        return (v instanceof Lang.Boolean) ? v as Lang.Boolean : false;
    }
    // The phone's Say when the phone can't hear the watch, off: the watch neither says so nor holds its
    // bolus button for it. Shown until a config says otherwise.
    function muteOneWayNotice() as Lang.Boolean {
        var v = value("muteOneWayNotice");
        return (v instanceof Lang.Boolean) ? v as Lang.Boolean : false;
    }
    // The phone's Tia mode: "down" or "up", how an even carb amount is made odd; null while it's off.
    function oddCarbs() as Lang.String? {
        var v = value("oddCarbs");
        return (v instanceof Lang.String) ? v as Lang.String : null;
    }
}
