using Toybox.Lang;
using Toybox.Test;

// Tia mode from the phone's config: the carb dial takes only odd amounts (or none), an even one rounded the
// way the config says, and the pre-fill starts odd.
(:typecheck([disableBackgroundCheck, disableGlanceCheck]))
module TiaModeTest {
    const NOW = Support.NOW;

    // Connected under the golden config in Tia mode (rounding up, 5 g step), dialing carbs from zero.
    function inTiaMode() as Void {
        Support.connected();
        Test.assert(Prefs.accept(Support.payloadOf(Rez.JsonData.fixture_config_odd_carbs), NOW));
        BolusFlow.mode = "carbs";
        BolusFlow.carbs = 0;
        BolusFlow.foodMU = 0;
    }

    // Absent is off; "down" and "up" read; a rounding the watch doesn't know refuses the whole config.
    (:test)
    function theConfigTurnsTiaModeOnOrOff(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        Support.eq(Prefs.oddCarbs(), null);
        Test.assert(Prefs.accept(Support.payloadOf(Rez.JsonData.fixture_config_odd_carbs), NOW));
        Support.eq(Prefs.oddCarbs(), "up");
        var p = Support.payloadOf(Rez.JsonData.fixture_config_odd_carbs);
        var bolus = p["bolus"] as Lang.Dictionary;
        bolus["oddCarbs"] = "nearest";
        Test.assert(!Prefs.accept(p, NOW));
        Support.eq(Prefs.oddCarbs(), "up");
        return true;
    }

    (:test)
    function theRuleMatchesThePhones(logger as Test.Logger) as Lang.Boolean {
        Support.eq(OddCarbs.apply(10, false, 200), 9);
        Support.eq(OddCarbs.apply(10, true, 200), 11);
        Support.eq(OddCarbs.apply(0, false, 200), 0);
        Support.eq(OddCarbs.apply(2, false, 200), 1);
        Support.eq(OddCarbs.apply(200, true, 200), 199);
        // Rounding down, a 5 g step: 5, 9, 15, 19; back down to zero.
        var dialed = [] as Lang.Array;
        var g = 0;
        for (var i = 0; i < 4; i += 1) {
            g = OddCarbs.step(g, 5, true, false, 200);
            dialed.add(g);
        }
        Support.eq(dialed.toString(), [5, 9, 15, 19].toString());
        var back = [] as Lang.Array;
        for (var i = 0; i < 5; i += 1) {
            g = OddCarbs.step(g, 5, false, false, 200);
            back.add(g);
        }
        Support.eq(back.toString(), [15, 9, 5, 0, 0].toString());
        // A 1 g step dials every odd amount; the top stops at the largest odd one within the max.
        Support.eq(OddCarbs.step(1, 1, true, false, 200), 3);
        Support.eq(OddCarbs.step(195, 15, true, false, 200), 199);
        Support.eq(OddCarbs.step(199, 15, true, false, 200), 199);
        return true;
    }

    // The dial in Tia mode, rounding up: 5, 11, 15, 21, and back to 15.
    (:test)
    function theDialTakesOnlyOddAmounts(logger as Test.Logger) as Lang.Boolean {
        inTiaMode();
        var dialed = [] as Lang.Array;
        for (var i = 0; i < 4; i += 1) {
            BolusFlow.adjust(1);
            dialed.add(BolusFlow.carbs);
        }
        Support.eq(dialed.toString(), [5, 11, 15, 21].toString());
        BolusFlow.adjust(-1);
        Support.eq(BolusFlow.carbs, 15);
        // Off, the dial steps as before.
        Test.assert(Prefs.accept(Support.payloadOf(Rez.JsonData.fixture_config), NOW));
        BolusFlow.adjust(-1);
        Support.eq(BolusFlow.carbs, 10);
        return true;
    }

    // A pre-fill from before the setting changed is made odd, so the entry starts as one the phone takes.
    (:test)
    function anEvenPrefillStartsOdd(logger as Test.Logger) as Lang.Boolean {
        inTiaMode();
        Test.assert(BolusFlow.prefill(40, null));
        Support.eq(BolusFlow.carbs, 41);
        return true;
    }
}
