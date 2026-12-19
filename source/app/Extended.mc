using Toybox.Lang;

// An extended bolus's rules, as the phone has them (faBolusCore ExtendedBolus, after Tandem's Mobi app): part of
// the food's insulin now with the whole correction, the rest spread over a duration. Offered only where the
// status says the pump takes one from the watch (Status.extendedOffer), which also gives the longest duration
// and the pump's step. In whole milliunits and seconds: the phone refuses any split but its own, and every row of
// contract/extended_oracle_fixtures.jsonl gives the same here.
module Extended {
    // The shortest duration, and the step the screen offers it in.
    const MIN_SEC = 900;
    const DURATION_STEP_SEC = 900;
    // The now share's step, percent.
    const PERCENT_STEP = 10;
    // The later part's rate: no slower than 0.1 U/h, no faster than 15 U/h.
    const MIN_RATE_MU_PER_H = 100;
    const MAX_RATE_MU_PER_H = 15000;
    // The smallest part, now or later; with nothing now, the least the later part may be.
    const SMALLEST_PART_MU = 50;
    const SMALLEST_ALL_LATER_MU = 400;

    // Whether an extended bolus is offered for this food: half of it at least the smallest part, and that half
    // over 2 hours inside the later rate.
    function offered(foodMU as Lang.Number) as Lang.Boolean {
        if (foodMU <= 0) { return false; }
        // Half the food over 2 hours, in mU/h, is a quarter of it; both compared without dividing.
        return foodMU >= 2 * SMALLEST_PART_MU && foodMU >= 4 * MIN_RATE_MU_PER_H && foodMU <= 4 * MAX_RATE_MU_PER_H;
    }

    // [now, later] in milliunits for `percent` now, or null when the pump wouldn't take the parts: the food's
    // share less the now share goes later, rounded down to the step, and the rest of the dose now.
    function split(totalMU as Lang.Number, foodMU as Lang.Number, percent as Lang.Number, stepMU as Lang.Number)
        as Lang.Array<Lang.Number>? {
        if (totalMU <= 0 || stepMU <= 0 || percent < 0 || percent >= 100 || percent % PERCENT_STEP != 0) { return null; }
        // The parts must add up to the dose: one off the pump's step would lose the rest.
        if (totalMU % stepMU != 0) { return null; }
        var food = foodMU < 0 ? 0 : (foodMU > totalMU ? totalMU : foodMU);
        var later = (food.toLong() * (100 - percent) / 100).toNumber();
        later = later / stepMU * stepMU;
        var now = totalMU - later;
        if (later < SMALLEST_PART_MU) { return null; }
        if (now != 0 && now < SMALLEST_PART_MU) { return null; }
        if (now == 0 && later < SMALLEST_ALL_LATER_MU) { return null; }
        return [now, later];
    }

    // [shortest, longest] duration in seconds for a later part, or null when none fits: no faster than 15 U/h
    // and no slower than 0.1 U/h, from 15 minutes to `longestSec`.
    function durationRange(laterMU as Lang.Number, longestSec as Lang.Number) as Lang.Array<Lang.Number>? {
        if (laterMU <= 0) { return null; }
        var fastest = (laterMU.toLong() * 3600 / MAX_RATE_MU_PER_H).toNumber();
        var slowest = (laterMU.toLong() * 3600 / MIN_RATE_MU_PER_H).toNumber();
        var low = fastest > MIN_SEC ? fastest : MIN_SEC;
        var high = slowest < longestSec ? slowest : longestSec;
        return low <= high ? [low, high] : null;
    }

    // The durations the screen offers for a later part: the range in DURATION_STEP_SEC steps.
    function durations(laterMU as Lang.Number, longestSec as Lang.Number) as Lang.Array<Lang.Number> {
        var out = [] as Lang.Array<Lang.Number>;
        var r = durationRange(laterMU, longestSec);
        if (r == null) { return out; }
        var first = (r[0] + DURATION_STEP_SEC - 1) / DURATION_STEP_SEC * DURATION_STEP_SEC;
        for (var d = first; d <= r[1]; d += DURATION_STEP_SEC) { out.add(d); }
        return out;
    }

    // The split for this choice when the pump takes it, the duration inside its range; null otherwise.
    function plan(totalMU as Lang.Number, foodMU as Lang.Number, percent as Lang.Number, durationSec as Lang.Number,
                  stepMU as Lang.Number, longestSec as Lang.Number) as Lang.Array<Lang.Number>? {
        if (!offered(foodMU < totalMU ? foodMU : totalMU)) { return null; }
        var s = split(totalMU, foodMU, percent, stepMU);
        if (s == null) { return null; }
        var r = durationRange(s[1], longestSec);
        if (r == null || durationSec < r[0] || durationSec > r[1]) { return null; }
        return s;
    }

    // The now shares that fit at `durationSec`.
    function percents(totalMU as Lang.Number, foodMU as Lang.Number, durationSec as Lang.Number, stepMU as Lang.Number,
                      longestSec as Lang.Number) as Lang.Array<Lang.Number> {
        var out = [] as Lang.Array<Lang.Number>;
        for (var p = 0; p < 100; p += PERCENT_STEP) {
            if (plan(totalMU, foodMU, p, durationSec, stepMU, longestSec) != null) { out.add(p); }
        }
        return out;
    }

    // The choice to start from, [percent, durationSec]: half now over 2 hours when it fits, else the nearest
    // share that does, at the duration nearest 2 hours; null when none fits.
    function initial(totalMU as Lang.Number, foodMU as Lang.Number, stepMU as Lang.Number, longestSec as Lang.Number)
        as Lang.Array<Lang.Number>? {
        var order = [50, 40, 60, 30, 70, 20, 80, 10, 90, 0];
        for (var i = 0; i < order.size(); i += 1) {
            var p = order[i];
            var s = split(totalMU, foodMU, p, stepMU);
            if (s == null) { continue; }
            var ds = durations(s[1], longestSec);
            var best = null as Lang.Number?;
            for (var j = 0; j < ds.size(); j += 1) {
                var d = ds[j];
                if (best == null || (d - 7200).abs() < (best - 7200).abs()) { best = d; }
            }
            if (best != null && plan(totalMU, foodMU, p, best, stepMU, longestSec) != null) { return [p, best]; }
        }
        return null;
    }
}
