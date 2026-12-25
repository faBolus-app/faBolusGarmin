using Toybox.Application.Storage;
using Toybox.Lang;

// Glucose history for the chart: sent by the phone only when asked, whole or only what was missed, and between
// those, each status's reading is appended. Oldest first, one point per measurement time.
module History {
    const MAX_POINTS = 288;
    // Ask again when the newest point is older than this, or there is none.
    const REFRESH_SEC = 600;
    // A reading this long after the newest point has at least one missed between them: they come every five minutes.
    const GAP_SEC = 450;
    // The whole chart is asked for again when the last one is older than this.
    const FULL_SEC = 21600;
    // Readings missed are asked for again, with each new one, for this long after the first that followed them. The phone
    // may have to read them from the pump first; ones the sensor never took never come.
    const GAP_TRIES_SEC = 1800;
    // A point is its time after `base` times this, plus the reading, which is always less.
    const PACK = 1024;
    // Points closer than this are one reading: the phone places it seconds apart each time it reads the pump's clock.
    const SAME_SEC = 30;

    var _at as Lang.Array = [];
    var _mgdl as Lang.Array = [];
    // When the phone sent the last whole chart, by its clock; 0 for none.
    var _fullAt as Lang.Number = 0;
    // The last point before the first readings missed since the chart was last filled in.
    var _gapAfter as Lang.Number?;
    // The reading that showed they were missed.
    var _gapSeenAt as Lang.Number = 0;

    function reset() as Void {
        _at = [];
        _mgdl = [];
        _fullAt = 0;
        _gapAfter = null;
        _gapSeenAt = 0;
    }

    // Takes a history payload. One that says what it starts after fills in what was missed, beside what's held; any
    // other is the whole chart, in place of it. False, changing nothing, when it doesn't read (each point a time and
    // a reading in one number, the times rising), or when what it follows on from isn't held.
    function accept(p as Lang.Dictionary) as Lang.Boolean {
        var base = p["base"];
        var packed = Wire.arr(p, "points", 144);
        var sentAt = p["sentAt"];
        if (packed == null || !(base instanceof Lang.Number) || base < Wire.EPOCH_MIN
            || !(sentAt instanceof Lang.Number)) {
            return false;
        }
        var at = [] as Lang.Array;
        var mgdl = [] as Lang.Array;
        var last = 0;
        for (var i = 0; i < packed.size(); i += 1) {
            var n = packed[i];
            if (!(n instanceof Lang.Number) || n < 0) { return false; }
            var t = base + n / PACK;
            var v = n % PACK;
            if (t <= last || v > Wire.MAX_GLUCOSE) { return false; }
            at.add(t);
            mgdl.add(v);
            last = t;
        }
        var after = p["after"];
        if (after == null) {
            _at = at;
            _mgdl = mgdl;
            _fullAt = sentAt;
        } else if (!(after instanceof Lang.Number) || _at.size() == 0 || (_at[0] as Lang.Number) > after) {
            return false;
        } else {
            merge(at, mgdl);
        }
        _gapAfter = sentAt - _gapSeenAt < GAP_TRIES_SEC ? hole(_gapAfter) : null;
        save();
        return true;
    }

    // The point before the first hole after `from`, up to the reading that showed there was one; null when it is
    // filled in.
    function hole(from as Lang.Number?) as Lang.Number? {
        if (from == null) { return null; }
        for (var i = 1; i < _at.size(); i += 1) {
            var t = _at[i] as Lang.Number;
            var before = _at[i - 1] as Lang.Number;
            if (before > _gapSeenAt) { break; }
            if (t > from && t - before > GAP_SEC) { return before; }
        }
        return null;
    }

    // Readings missed are still to come: asked for again with each new one until they do, or for a while.
    function gapOpen(now as Lang.Number) as Lang.Boolean {
        if (_gapAfter != null && now - _gapSeenAt >= GAP_TRIES_SEC) { _gapAfter = null; }
        return _gapAfter != null;
    }

    // What came joined to what's held, in order. A reading both held and sent is held once.
    function merge(at as Lang.Array, mgdl as Lang.Array) as Void {
        var outAt = [] as Lang.Array;
        var outMgdl = [] as Lang.Array;
        var h = 0;
        var n = 0;
        while (h < _at.size() || n < at.size()) {
            var held = h < _at.size() ? _at[h] as Lang.Number : null;
            var sent = n < at.size() ? at[n] as Lang.Number : null;
            var t;
            var v;
            if (held != null && (sent == null || held <= sent)) {
                t = held;
                v = _mgdl[h];
                h += 1;
            } else {
                t = sent as Lang.Number;
                v = mgdl[n];
                n += 1;
            }
            var size = outAt.size();
            if (size == 0 || t - (outAt[size - 1] as Lang.Number) >= SAME_SEC) {
                outAt.add(t);
                outMgdl.add(v);
            }
        }
        _at = outAt;
        _mgdl = outMgdl;
        trim();
    }

    function trim() as Void {
        if (_at.size() > MAX_POINTS) {
            _at = _at.slice(_at.size() - MAX_POINTS, null);
            _mgdl = _mgdl.slice(_mgdl.size() - MAX_POINTS, null);
        }
    }

    // What the phone is asked to send from: the last point before the readings missed. Null asks for the whole chart:
    // none is held, or the last whole one is old, as a reading the phone itself got late comes only with one.
    function askAfter() as Lang.Number? {
        var n = _at.size();
        if (n == 0) { return null; }
        var newest = _at[n - 1];
        if (!(newest instanceof Lang.Number) || newest - _fullAt > FULL_SEC) { return null; }
        return _gapAfter != null ? _gapAfter : newest;
    }

    // Readings were missed between the newest point and one measured at `at`, as while the phone was out of reach.
    // Asked before that one is added, which makes the chart look up to date.
    function missedBefore(at as Lang.Number) as Lang.Boolean {
        var n = _at.size();
        if (n == 0) { return false; }
        var newest = _at[n - 1];
        if (!(newest instanceof Lang.Number)) { return false; }
        if (at - newest <= GAP_SEC) { return false; }
        if (_gapAfter == null) { _gapAfter = newest; }
        _gapSeenAt = at;
        return true;
    }

    // Adds the status's reading when it's newer than the newest point, and not that one placed again.
    function append(at as Lang.Number, mgdl as Lang.Number) as Void {
        var n = _at.size();
        if (n > 0) {
            var newest = _at[n - 1];
            if (newest instanceof Lang.Number && at - newest < SAME_SEC) { return; }
        }
        _at.add(at);
        _mgdl.add(mgdl);
        trim();
        save();
    }

    function times() as Lang.Array { return _at; }
    function values() as Lang.Array { return _mgdl; }

    // History is worth asking for: none is held, readings missed haven't come, or the newest point is old. The times are the phone's
    // clock, so they're moved onto this watch's first.
    function stale(now as Lang.Number) as Lang.Boolean {
        var n = _at.size();
        if (n == 0 || _gapAfter != null) { return true; }
        var newest = _at[n - 1];
        if (!(newest instanceof Lang.Number)) { return true; }
        return now - (newest + Status.clockOffset()) > REFRESH_SEC;
    }

    function save() as Void {
        var rec = { "at" => _at, "mgdl" => _mgdl, "fullAt" => _fullAt };
        if (_gapAfter != null) {
            rec["gapAfter"] = _gapAfter;
            rec["gapSeenAt"] = _gapSeenAt;
        }
        Store.save(Store.HISTORY, rec);
    }

    function load() as Void {
        var rec = Store.record(Store.HISTORY);
        if (rec == null) { return; }
        var at = rec["at"];
        var mgdl = rec["mgdl"];
        if (at instanceof Lang.Array && mgdl instanceof Lang.Array && at.size() == mgdl.size()) {
            _at = at;
            _mgdl = mgdl;
            var fullAt = rec["fullAt"];
            var gapAfter = rec["gapAfter"];
            _fullAt = fullAt instanceof Lang.Number ? fullAt : 0;
            _gapAfter = gapAfter instanceof Lang.Number ? gapAfter : null;
            var seenAt = rec["gapSeenAt"];
            _gapSeenAt = seenAt instanceof Lang.Number ? seenAt : 0;
        } else {
            Storage.deleteValue(Store.HISTORY);
        }
    }
}
