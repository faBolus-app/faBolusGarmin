using Toybox.Lang;
using Toybox.Test;

// The chart's points: what was missed while the phone was out of reach is asked for, and a reading is held once.
(:typecheck([disableBackgroundCheck, disableGlanceCheck]))
module HistoryTest {
    const NOW = Support.NOW;

    // A status sent at `sent` with a reading measured at `at`.
    function reading(mgdl as Lang.Number, at as Lang.Number, sent as Lang.Number) as Void {
        Controller.phoneDataAt(Support.message("status", Support.status({ "sentAt" => sent,
            "glucose" => { "mgdl" => mgdl, "at" => at, "backup" => false, "trend" => "flat" } })), sent);
    }

    function asksForHistory(now as Lang.Number) as Lang.Boolean {
        Test.assert(Link.poll(now));
        return Support.same(Wire.payload(Support.lastSent() as Lang.Dictionary)["history"] as Lang.Object?, true);
    }

    function chart(points as Lang.Array<Lang.Number>, sent as Lang.Number) as Void {
        var mgdl = [] as Lang.Array<Lang.Number>;
        for (var i = 0; i < points.size(); i += 1) { mgdl.add(100 + i); }
        Controller.phoneDataAt(Support.message("history", { "sentAt" => sent, "at" => points, "mgdl" => mgdl }), sent);
    }

    // The app stays open while the phone is away for half an hour. The first reading after it asks for the ones
    // missed, though the chart's newest point is current again, and asks until they come.
    (:test)
    function whatWasMissedIsAskedFor(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        reading(120, NOW, NOW + 10);
        reading(121, NOW + 300, NOW + 310);
        Test.assert(!asksForHistory(NOW + 315));
        reading(130, NOW + 2100, NOW + 2110);
        Test.assert(!History.stale(NOW + 2110));
        Test.assert(asksForHistory(NOW + 2115));
        reading(130, NOW + 2100, NOW + 2125);
        Test.assert(asksForHistory(NOW + 2130));
        chart([NOW, NOW + 300, NOW + 600, NOW + 900, NOW + 1200, NOW + 1500, NOW + 1800, NOW + 2100], NOW + 2132);
        Support.eq(History.times().size(), 8);
        Test.assert(!asksForHistory(NOW + 2145));
        // The next one follows on, and asks for nothing.
        reading(131, NOW + 2400, NOW + 2410);
        Test.assert(!asksForHistory(NOW + 2415));
        return true;
    }

    // One missed reading is asked for too; readings that come a little late or early aren't a gap.
    (:test)
    function oneMissedIsAGapAndALateOneIsnt(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        reading(120, NOW, NOW + 10);
        reading(121, NOW + 330, NOW + 340);
        reading(122, NOW + 600, NOW + 610);
        Test.assert(!asksForHistory(NOW + 615));
        reading(123, NOW + 1200, NOW + 1210);
        Test.assert(asksForHistory(NOW + 1215));
        return true;
    }

    // The phone places one reading a little differently each time it reads the pump's clock again.
    (:test)
    function aReadingPlacedAgainIsHeldOnce(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        reading(120, NOW, NOW + 10);
        reading(120, NOW + 2, NOW + 60);
        reading(120, NOW + 11, NOW + 120);
        reading(121, NOW + 300, NOW + 310);
        Support.eq(History.times(), [NOW, NOW + 300]);
        Support.eq(History.values(), [120, 121]);
        return true;
    }
}
