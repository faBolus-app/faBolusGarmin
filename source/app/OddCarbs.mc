using Toybox.Lang;

// Tia mode, set on the phone: carbs are dialed only in odd numbers of grams, or none. An even amount moves a
// gram the way the phone's setting says, so a 5 g step dials 5, 9, 15, 19 rounding down, or 5, 11, 15, 21
// rounding up. The phone refuses an even amount whatever the watch sends.
//
// A hand port of faBolusCore's OddCarbs (apply and step).
module OddCarbs {
    // `grams` as Tia mode takes them: zero and odd amounts unchanged, an even one a gram down or up. Never
    // below 1, and never above `max`: an even amount at `max` rounds down whatever the setting.
    function apply(grams as Lang.Number, up as Lang.Boolean, max as Lang.Number) as Lang.Number {
        if (grams <= 0 || grams % 2 != 0) { return grams; }
        if (up && grams < max) { return grams + 1; }
        return grams - 1;
    }

    // The amount a step of `size` grams up or down from `grams` comes to: the step's multiples, each made odd
    // by `apply`, so stepping never drifts off them. Down from the smallest reaches zero; up stops at the
    // largest odd amount within `max`.
    function step(grams as Lang.Number, size as Lang.Number, upward as Lang.Boolean, roundUp as Lang.Boolean,
                  max as Lang.Number) as Lang.Number {
        if (size < 1) { size = 1; }
        var top = max % 2 == 0 ? max - 1 : max;
        if (upward) {
            var k = grams > 0 ? grams / size : 0;
            while (k * size <= max) {
                var candidate = apply(k * size, roundUp, max);
                if (candidate > grams) { return candidate; }
                k += 1;
            }
            return grams > top ? grams : top;
        }
        var j = (grams > 0 ? grams / size : 0) + 1;
        while (j > 0) {
            j -= 1;
            var at = j * size;
            if (at > max) { at = max; }
            var lower = apply(at, roundUp, max);
            if (lower < grams) { return lower; }
        }
        return 0;
    }
}
