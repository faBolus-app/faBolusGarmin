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

    // The points read 100, 101 and so on. `after` null is a whole chart.
    function chartAfter(points as Lang.Array<Lang.Number>, after as Lang.Number?, sent as Lang.Number) as Void {
        var base = points.size() > 0 ? points[0] : sent;
        var packed = [] as Lang.Array<Lang.Number>;
        for (var i = 0; i < points.size(); i += 1) { packed.add((points[i] - base) * 1024 + 100 + i); }
        var p = { "sentAt" => sent, "base" => base, "points" => packed };
        if (after != null) { p["after"] = after; }
        Controller.phoneDataAt(Support.message("history", p), sent);
    }

    function chart(points as Lang.Array<Lang.Number>, sent as Lang.Number) as Void { chartAfter(points, null, sent); }

    function askedAfter(now as Lang.Number) as Lang.Object? {
        Test.assert(asksForHistory(now));
        return Wire.payload(Support.lastSent() as Lang.Dictionary)["historyAfter"] as Lang.Object?;
    }

    // With a whole chart held, only what was missed is asked for, and it goes in beside the readings that came since.
    (:test)
    function onlyWhatWasMissedIsSent(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        chart([NOW - 600, NOW - 300, NOW], NOW + 5);
        reading(130, NOW + 1500, NOW + 1505);
        Support.eq(askedAfter(NOW + 1510), NOW);
        // Another reading comes first: the ask still starts before the ones missed.
        reading(131, NOW + 1800, NOW + 1805);
        Support.eq(askedAfter(NOW + 1810), NOW);
        chartAfter([NOW + 300, NOW + 600, NOW + 900, NOW + 1200, NOW + 1502], NOW, NOW + 1811);
        Support.eq(History.times(), [NOW - 600, NOW - 300, NOW, NOW + 300, NOW + 600, NOW + 900, NOW + 1200, NOW + 1500,
                                     NOW + 1800]);
        Support.eq(History.values(), [100, 101, 102, 100, 101, 102, 103, 130, 131]);
        Test.assert(!asksForHistory(NOW + 1825));
        return true;
    }

    // The phone has none to send yet, as it reads them from the pump first: the watch asks again with the next reading,
    // from what is still missing, until they come.
    (:test)
    function aHoleIsAskedForUntilItIsFilled(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        chart([NOW - 300, NOW], NOW + 5);
        reading(130, NOW + 1500, NOW + 1505);
        Support.eq(askedAfter(NOW + 1510), NOW);
        chartAfter([], NOW, NOW + 1511);
        Support.eq(History.times().size(), 3);
        Test.assert(!asksForHistory(NOW + 1525));
        reading(131, NOW + 1800, NOW + 1805);
        Support.eq(askedAfter(NOW + 1810), NOW);
        chartAfter([NOW + 300, NOW + 600], NOW, NOW + 1811);
        reading(132, NOW + 2100, NOW + 2105);
        Support.eq(askedAfter(NOW + 2110), NOW + 600);
        chartAfter([NOW + 900, NOW + 1200], NOW + 600, NOW + 2111);
        Support.eq(History.times().size(), 9);
        reading(133, NOW + 2400, NOW + 2405);
        Test.assert(!asksForHistory(NOW + 2410));
        return true;
    }

    // Readings the sensor never took never come: the asking ends after half an hour.
    (:test)
    function aHoleThatStaysIsGivenUpOn(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        chart([NOW - 300, NOW], NOW + 5);
        for (var t = 1500; t <= 3000; t += 300) {
            reading(130, NOW + t, NOW + t + 5);
            Support.eq(askedAfter(NOW + t + 10), NOW);
            chartAfter([], NOW, NOW + t + 11);
        }
        reading(130, NOW + 3300, NOW + 3305);
        Test.assert(!asksForHistory(NOW + 3310));
        Test.assert(!History.stale(NOW + 3310));
        return true;
    }

    // The whole chart is asked for with none held, and again once the last whole one is hours old.
    (:test)
    function theWholeChartIsAskedForNowAndThen(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        Link.wantHistory();
        Test.assert(askedAfter(NOW) == null);
        chart([NOW - 300, NOW], NOW + 5);
        Link.wantHistory();
        Support.eq(askedAfter(NOW + 20), NOW);
        reading(130, NOW + 7 * 3600, NOW + 7 * 3600);
        Test.assert(askedAfter(NOW + 7 * 3600 + 5) == null);
        return true;
    }

    // A part that follows on from points the watch no longer holds is no use: the whole chart is asked for.
    (:test)
    function aPartWithNothingToJoinAsksForTheWhole(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        chart([NOW, NOW + 300], NOW + 305);
        chartAfter([NOW - 300], NOW - 600, NOW + 310);
        Test.assert(askedAfter(NOW + 320) == null);
        return true;
    }

    // Readings missed and not yet sent are still asked for after the app closes and opens.
    (:test)
    function aGapIsRememberedAcrossALaunch(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        chart([NOW - 300, NOW], NOW + 5);
        reading(130, NOW + 1500, NOW + 1505);
        History.reset();
        History.load();
        Test.assert(History.stale(NOW + 1510));
        Support.eq(History.askAfter(), NOW);
        return true;
    }

    // The app stays open while the phone is away for half an hour. The first reading after it asks for the ones
    // missed, though the chart's newest point is current again, and asks until they come. Until then the chart is stale.
    (:test)
    function whatWasMissedIsAskedFor(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        reading(120, NOW, NOW + 10);
        reading(121, NOW + 300, NOW + 310);
        Test.assert(!asksForHistory(NOW + 315));
        reading(130, NOW + 2100, NOW + 2110);
        Test.assert(History.stale(NOW + 2110));
        Test.assert(asksForHistory(NOW + 2115));
        reading(130, NOW + 2100, NOW + 2125);
        Test.assert(asksForHistory(NOW + 2130));
        chart([NOW, NOW + 300, NOW + 600, NOW + 900, NOW + 1200, NOW + 1500, NOW + 1800, NOW + 2100], NOW + 2132);
        Support.eq(History.times().size(), 8);
        Test.assert(!History.stale(NOW + 2132));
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
