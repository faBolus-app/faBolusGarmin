using Toybox.Lang;
using Toybox.WatchUi as Ui;

// Reviewing, from the watch, a bolus whose outcome is unknown on a pump with no screen of its own, and clearing
// its block, as the phone's own review does (owner: clearable from the app or the watch). The phone reads the
// pump's last bolus and IOB just then and sends them beside what faBolus sent (unknownReview); the user compares
// them and may clear (clearUnknown), which the phone does only for the outcomes that review listed and never on
// a reading over two minutes old. The outcomes stay unknown, for the pump's records to settle later.
module Review {
    // How long the phone's read stays usable for clearing (faBolusCore PumpRecordsReview.usableFor).
    const USABLE_SEC = 120;
    // An ask with no answer is sent again this often, and given up on after NO_ANSWER_SEC. The phone answers a
    // repeat as before, never with a new read.
    const RESEND_SEC = 10;
    const NO_ANSWER_SEC = 60;
    const MAX_OUTCOMES = 8;
    const PROBLEMS = ["checkOnPump", "nothingToReview", "pumpNotRead", "reviewOnPhone", "bolusRunning"];
    const RESULTS = ["cleared", "stale", "refused"];

    // "idle"; "reading" (asked for the review); "shown" (a review held); "none" (the phone said why there's
    // none, `_problem`); "clearing"; "cleared", "stale", "refused" (the phone's answer to the clear); "noAnswer".
    var _state as Lang.String = "idle";
    var _reviewId as Lang.String? = null;
    var _clearId as Lang.String? = null;
    var _askedAt as Lang.Number = 0;
    var _lastSendAt as Lang.Number = 0;
    var _msg as Lang.Dictionary? = null;
    // The review as read: "readAt" (phone's clock), "outcomes" ([mU, at] each), "lastBolus" ([mU, deliveredMU,
    // at] or absent), "iobMU".
    var _review as Lang.Dictionary? = null;
    var _problem as Lang.String? = null;

    function reset() as Void {
        _state = "idle";
        _reviewId = null;
        _clearId = null;
        _askedAt = 0;
        _lastSendAt = 0;
        _msg = null;
        _review = null;
        _problem = null;
    }

    function state() as Lang.String { return _state; }
    function review() as Lang.Dictionary? { return _review; }
    function problem() as Lang.String? { return _problem; }

    // Asks the phone for a review, read from the pump now. False when it couldn't go (the phone isn't reachable).
    function start(now as Lang.Number) as Lang.Boolean {
        reset();
        var id = Link.newRequestId(now);
        _reviewId = id;
        return ask("reading", Wire.reviewUnknown(id), now);
    }

    // Clears the outcomes the review held listed, while its read is fresh. False, sending nothing, otherwise.
    function clear(now as Lang.Number) as Lang.Boolean {
        var reviewId = _reviewId;
        if (!canClear(now) || reviewId == null) { return false; }
        var id = Link.newRequestId(now);
        _clearId = id;
        return ask("clearing", Wire.clearUnknown(id, reviewId), now);
    }

    function ask(state as Lang.String, msg as Lang.Dictionary, now as Lang.Number) as Lang.Boolean {
        _askedAt = now;
        _lastSendAt = now;
        _msg = msg;
        if (!Link.transmit(msg, new BolusListener(), now)) {
            _state = "noAnswer";
            return false;
        }
        Link.asked(now);
        _state = state;
        return true;
    }

    // Sends an unanswered ask again, and gives up on it after NO_ANSWER_SEC. True when the state changed.
    function tick(now as Lang.Number) as Lang.Boolean {
        var msg = _msg;
        if (msg == null || (!_state.equals("reading") && !_state.equals("clearing"))) { return false; }
        if (now < _lastSendAt) { _lastSendAt = now; }
        if (now - _askedAt > NO_ANSWER_SEC || now < _askedAt) {
            _state = "noAnswer";
            return true;
        }
        if (now - _lastSendAt >= RESEND_SEC) {
            _lastSendAt = now;
            if (Link.hand(msg, new BolusListener())) { Link.asked(now); }
        }
        return false;
    }

    // The phone's review, or why there's none. Taken only as the answer to the ask still waiting; a review that
    // doesn't read whole is no review, as the user would compare against part of it.
    function onReview(p as Lang.Dictionary, now as Lang.Number) as Lang.Boolean {
        var id = Wire.str(p, "requestId", Wire.MAX_ID);
        var mine = _reviewId;
        if (id == null || mine == null || !id.equals(mine) || !_state.equals("reading")) { return false; }
        Link.answered();
        var problem = Wire.token(p, "problem", PROBLEMS);
        if (problem != null) {
            _problem = problem;
            _state = "none";
            Ui.requestUpdate();
            return true;
        }
        var review = cleaned(p);
        if (review == null) {
            _problem = "pumpNotRead";
            _state = "none";
        } else {
            _review = review;
            _state = "shown";
        }
        Ui.requestUpdate();
        return true;
    }

    function cleaned(p as Lang.Dictionary) as Lang.Dictionary? {
        var readAt = Wire.int(p, "readAt", Wire.EPOCH_MIN, Wire.EPOCH_MAX);
        var iob = Wire.int(p, "iobMU", 0, Wire.MAX_MU);
        var list = Wire.arr(p, "outcomes", MAX_OUTCOMES);
        if (readAt == null || iob == null || list == null || list.size() == 0) { return null; }
        var outcomes = [] as Lang.Array;
        for (var i = 0; i < list.size(); i += 1) {
            var o = list[i];
            if (!(o instanceof Lang.Dictionary)) { return null; }
            var mu = Wire.int(o, "mU", 0, Wire.MAX_MU);
            var at = Wire.int(o, "at", Wire.EPOCH_MIN, Wire.EPOCH_MAX);
            if (mu == null || at == null) { return null; }
            outcomes.add([mu, at]);
        }
        var out = { "readAt" => readAt, "iobMU" => iob, "outcomes" => outcomes } as Lang.Dictionary;
        var last = Wire.obj(p, "lastBolus");
        if (last != null) {
            var mu = Wire.int(last, "mU", 0, Wire.MAX_MU);
            var given = Wire.int(last, "deliveredMU", 0, Wire.MAX_MU);
            var at = Wire.int(last, "at", Wire.EPOCH_MIN, Wire.EPOCH_MAX);
            if (mu == null || given == null || at == null) { return null; }
            out["lastBolus"] = [mu, given, at];
        }
        // An extended bolus's later part, as the pump last recorded it (`at` when it ended).
        var later = Wire.obj(p, "lastExtended");
        if (later != null) {
            var mu = Wire.int(later, "mU", 0, Wire.MAX_MU);
            var given = Wire.int(later, "deliveredMU", 0, Wire.MAX_MU);
            var at = Wire.int(later, "at", Wire.EPOCH_MIN, Wire.EPOCH_MAX);
            if (mu == null || given == null || at == null) { return null; }
            out["lastExtended"] = [mu, given, at];
        }
        return out;
    }

    // The phone's answer to the clear waiting.
    function onClearResult(p as Lang.Dictionary, now as Lang.Number) as Lang.Boolean {
        var id = Wire.str(p, "requestId", Wire.MAX_ID);
        var mine = _clearId;
        var result = Wire.token(p, "result", RESULTS);
        if (id == null || mine == null || result == null || !id.equals(mine) || !_state.equals("clearing")) {
            return false;
        }
        Link.answered();
        _state = result;
        Ui.requestUpdate();
        return true;
    }

    // How old the review's read of the pump is, by the phone's clock; null with none held.
    function readAge(now as Lang.Number) as Lang.Number? {
        var r = _review;
        if (r == null) { return null; }
        return Status.phoneNow(now) - (r["readAt"] as Lang.Number);
    }

    // The review may be cleared now: one is held, its read is fresh by the phone's rule, and this watch may
    // bolus. The phone checks all of it again.
    function canClear(now as Lang.Number) as Lang.Boolean {
        var age = readAge(now);
        return _state.equals("shown") && age != null && age >= -Status.CLOCK_SEC && age <= USABLE_SEC
            && Prefs.bolusEnabled() && !Prefs.readOnly();
    }

    // Why there's no review, in a few words for the screen.
    function problemText(problem as Lang.String?) as Lang.String {
        if (problem == null) { return ""; }
        if (problem.equals("checkOnPump")) { return "Check the pump's history for this bolus."; }
        if (problem.equals("nothingToReview")) { return "Nothing to clear: bolusing isn't blocked."; }
        if (problem.equals("reviewOnPhone")) { return "Too many to list here. Review them in faBolus on the phone."; }
        if (problem.equals("bolusRunning")) { return "The pump is still delivering it. Clear it once it ends, or cancel it."; }
        return "Couldn't read the pump just now. Keep the phone near it and try again.";
    }
}
