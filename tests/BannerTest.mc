using Toybox.Lang;
using Toybox.System;
using Toybox.Test;

// A delegate whose own handlers count what reaches them, so a test can tell what a warning took.
class CountingDelegate extends FaDelegate {
    var presses as Lang.Number = 0;
    function initialize() { FaDelegate.initialize(); }
    function select() as Lang.Boolean { presses += 1; return true; }
    function nextPage() as Lang.Boolean { presses += 1; return true; }
}

// The app's own banner: how long each kind shows, which wins, what a press does to it, and which kind each
// message is.
(:typecheck([disableBackgroundCheck, disableGlanceCheck]))
module BannerTest {
    const NOW = Support.NOW;

    // A note goes by itself after NOTE_MS and never takes a press.
    (:test)
    function aNoteGoesByItself(logger as Test.Logger) as Lang.Boolean {
        Support.fresh();
        Banner.noteAt("Clearing on pump…", 1000);
        Support.eq(Banner.showing(1000), ["Clearing on pump…", false]);
        Support.eq(Banner.textAt(1000 + Banner.NOTE_MS - 1), "Clearing on pump…");
        Test.assert(!Banner.takesPressAt(1500));
        Support.eq(Banner.textAt(1000 + Banner.NOTE_MS), null);
        // A newer note replaces it, from its own start.
        Banner.noteAt("one", 0);
        Banner.noteAt("two", 2000);
        Support.eq(Banner.textAt(2000 + Banner.NOTE_MS - 1), "two");
        return true;
    }

    // A note drawn on screen asks for one redraw once it has run out, so it doesn't linger to the next.
    (:test)
    function aNoteThatRanOutIsDrawnAway(logger as Test.Logger) as Lang.Boolean {
        Support.fresh();
        Banner.noteAt("note", 0);
        Test.assert(!Banner.expired(Banner.NOTE_MS));
        Banner._noteDrawn = true;
        Test.assert(!Banner.expired(Banner.NOTE_MS - 1));
        Test.assert(Banner.expired(Banner.NOTE_MS));
        Test.assert(!Banner.expired(Banner.NOTE_MS + 1000));
        return true;
    }

    // A warning stays however long it's left, until a press closes it. A press in its first SETTLE_MS was
    // on its way before it showed: it goes to nothing and leaves the warning up.
    (:test)
    function aWarningStaysUntilClosed(logger as Test.Logger) as Lang.Boolean {
        Support.fresh();
        Banner.warnAt("Stop it on the pump", 0);
        Support.eq(Banner.showing(3600000), ["Stop it on the pump", true]);
        Test.assert(Banner.takesPressAt(Banner.SETTLE_MS - 1));
        Test.assert(Banner.warningShown());
        Test.assert(Banner.takesPressAt(Banner.SETTLE_MS));
        Test.assert(!Banner.warningShown());
        Support.eq(Banner.showing(Banner.SETTLE_MS), null);
        // The same press arriving again (a tap is also a select) still goes to nothing; the next one doesn't.
        Test.assert(Banner.takesPressAt(Banner.SETTLE_MS + Banner.AFTER_MS - 1));
        Test.assert(!Banner.takesPressAt(Banner.SETTLE_MS + Banner.AFTER_MS));
        return true;
    }

    // A note never covers a warning: under one it isn't shown at all, and a warning replaces a note.
    (:test)
    function aNoteNeverCoversAWarning(logger as Test.Logger) as Lang.Boolean {
        Support.fresh();
        Banner.warnAt("warning", 0);
        Banner.noteAt("note", 10);
        Support.eq(Banner.showing(20), ["warning", true]);
        Test.assert(Banner.takesPressAt(Banner.SETTLE_MS));
        Support.eq(Banner.showing(Banner.SETTLE_MS), null);
        Banner.noteAt("note", 5000);
        Banner.warnAt("warning", 5010);
        Support.eq(Banner.showing(5020), ["warning", true]);
        Test.assert(Banner.takesPressAt(5010 + Banner.SETTLE_MS));
        Support.eq(Banner.showing(5010 + Banner.SETTLE_MS), null);
        return true;
    }

    // A newer warning shows over an older one, which shows again once it's closed, settling from then, so
    // one press never closes two. The same warning again moves to the top rather than show twice.
    (:test)
    function warningsShowNewestFirst(logger as Test.Logger) as Lang.Boolean {
        Support.fresh();
        Banner.warnAt("a", 0);
        Banner.warnAt("b", 100);
        Banner.warnAt("a", 200);
        Support.eq(Banner.textAt(300), "a");
        var t = 200 + Banner.SETTLE_MS;
        Test.assert(Banner.takesPressAt(t));
        Support.eq(Banner.textAt(t), "b");
        Test.assert(Banner.takesPressAt(t + Banner.SETTLE_MS - 1));
        Support.eq(Banner.textAt(t + Banner.SETTLE_MS - 1), "b");
        Test.assert(Banner.takesPressAt(t + Banner.SETTLE_MS));
        Support.eq(Banner.showing(t + Banner.SETTLE_MS), null);
        // At most MAX_WARNINGS wait; the oldest goes.
        for (var i = 0; i < Banner.MAX_WARNINGS + 1; i += 1) { Banner.warnAt("w" + i.toString(), 10000 + i); }
        Support.eq(Banner._warnings.size(), Banner.MAX_WARNINGS);
        Support.eq(Banner._warnings[0][0], "w1");
        return true;
    }

    // Every screen's input goes through FaDelegate: under a warning a press closes it and reaches nothing
    // under it, BACK included (it doesn't leave the screen); with none, the screen's own handlers run.
    (:test)
    function aWarningTakesThePressFromTheScreen(logger as Test.Logger) as Lang.Boolean {
        Support.fresh();
        var d = new CountingDelegate();
        Test.assert(d.onSelect());
        Support.eq(d.presses, 1);
        Banner.warnAt("warning", System.getTimer() - Banner.SETTLE_MS - 1);
        Test.assert(d.onSelect());
        Test.assert(!Banner.warningShown());
        // The tap's second half, and a swipe straight after, reach nothing.
        Test.assert(d.onNextPage());
        Support.eq(d.presses, 1);
        Banner._closedAt = System.getTimer() - Banner.AFTER_MS - 1;
        Test.assert(d.onSelect());
        Support.eq(d.presses, 2);
        Banner.warnAt("warning", System.getTimer() - Banner.SETTLE_MS - 1);
        Test.assert(d.onBack());
        Test.assert(!Banner.warningShown());
        // A note takes nothing.
        Banner._closedAt = null;
        Banner.note("note");
        Test.assert(d.onSelect());
        Support.eq(d.presses, 3);
        Test.assert(!d.onBack());
        return true;
    }

    // A tap on a note closes it and reaches nothing under it, not even as the select that follows; a tap
    // elsewhere goes to the screen.
    (:test)
    function aTapOnANoteOnlyClosesIt(logger as Test.Logger) as Lang.Boolean {
        Support.fresh();
        Banner.noteAt("Cancel sent", 0);
        Banner._noteBox = [100, 200, 190, 40];
        Test.assert(!Banner.takesTapAt(195, 100, 10));
        Support.eq(Banner.textAt(10), "Cancel sent");
        Test.assert(Banner.takesTapAt(195, 220, 20));
        Support.eq(Banner.textAt(20), null);
        Test.assert(Banner.takesPressAt(20 + Banner.AFTER_MS - 1));
        Test.assert(!Banner.takesPressAt(20 + Banner.AFTER_MS));
        // A note that has run out takes no tap where it was.
        Banner.noteAt("Cancel sent", 10000);
        Test.assert(!Banner.takesTapAt(195, 220, 10000 + Banner.NOTE_MS));
        return true;
    }

    // MARK: Which kind each message is.

    // A cancel that went to an answering phone: of this watch's own request it says nothing (the button
    // says "Cancelling"), of a bolus started elsewhere it says so in a note (the button stays "Cancel"). One
    // that may not reach the phone, or didn't go, is a warning to use the pump.
    (:test)
    function aCancelWarnsOnlyWhenItMayNotStopTheBolus(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        BolusFlow.mode = "units";
        BolusFlow.unitsMU = 2000;
        Test.assert(BolusFlow.arm(NOW));
        Test.assert(BolusFlow.send(NOW));
        Nav.pressCancel(NOW + 1);
        Test.assert(BolusFlow.cancelling(NOW + 1));
        Support.eq(Banner.showing(System.getTimer()), null);
        Support.connected();
        Test.assert(Status.accept(Support.payloadOf(Rez.JsonData.fixture_status_delivering), NOW));
        Nav.pressCancel(NOW);
        Test.assert(!BolusFlow.cancelling(NOW));
        Support.eq(Banner.showing(System.getTimer()), ["Cancel sent", false]);
        Link.testTransmitFails = true;
        Nav.pressCancel(NOW + 1);
        Support.eq(Banner.showing(System.getTimer()), [BolusFlow.CANCEL_NOT_SENT, true]);
        return true;
    }

    // A cancel that fails after it was handed over warns, over whatever screen shows.
    (:test)
    function aCancelThatFailsLaterWarns(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        Test.assert(Status.accept(Support.payloadOf(Rez.JsonData.fixture_status_delivering), NOW));
        Test.assert(BolusFlow.cancel(NOW));
        Banner.noteAt("note", System.getTimer());
        BolusFlow.cancelFailed(NOW);
        Support.eq(Banner.showing(System.getTimer()), [BolusFlow.CANCEL_NOT_SENT, true]);
        return true;
    }

    // The blocked bolus button's ask shows on the button, not in a banner: "Checking phone…" until the phone
    // answers, then what the button says; an ask that couldn't go says so for a few seconds.
    (:test)
    function theButtonSaysWhatItsAskDid(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        var t = NOW + Link.LIVE_SEC + 1;
        Nav.pressBolusAt(t);
        Support.eq(Nav.askText(t), "Checking phone…");
        Support.eq(Banner.showing(System.getTimer()), null);
        Test.assert(!Nav.askEnded(t + 1));
        Controller.phoneDataAt(Support.message("status", Support.status({ "sentAt" => t + 2 })), t + 2);
        Support.eq(Nav.askText(t + 2), null);
        Test.assert(Nav.askEnded(t + 2));
        Test.assert(!Nav.askEnded(t + 3));
        // An ask the phone never answers runs out with the poll's wait.
        Support.connected();
        Nav.pressBolusAt(t);
        Support.eq(Nav.askText(t + Link.REPLY_SEC - 1), "Checking phone…");
        Support.eq(Nav.askText(t + Link.REPLY_SEC), null);
        // One that couldn't go.
        Support.connected();
        Link.testTransmitFails = true;
        Nav.pressBolusAt(t);
        Support.eq(Nav.askText(t), "Not sent — try again");
        Support.eq(Nav.askText(t + Nav.NOT_SENT_SEC), null);
        Support.eq(Banner.showing(System.getTimer()), null);
        return true;
    }

    // The phone can't hear the watch: the button already says to restart it, so a press only asks again and
    // shows it's checking. No banner.
    (:test)
    function aOneWayPressShowsOnTheButton(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        Link.wantHistory();
        for (var i = 0; i < 4; i += 1) {
            Link.poll(NOW + i * 15);
            Controller.phoneDataAt(Support.message("status", Support.status({ "sentAt" => NOW + i * 15 + 5 })),
                                   NOW + i * 15 + 5);
        }
        Test.assert(Link.sayOneWay(NOW + 55));
        Support.eq(BolusFlow.startBlock(NOW + 55), BolusFlow.ONE_WAY_BLOCK);
        Nav.pressBolusAt(NOW + 55);
        Support.eq(Nav.askText(NOW + 55), "Checking phone…");
        Support.eq(Banner.showing(System.getTimer()), null);
        return true;
    }

    // What the phone asked can't be confirmed: the request screen says to start over where Go on was. No
    // banner.
    (:test)
    function aConfirmThatCantGoShowsOnTheScreen(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        BolusFlow.mode = "units";
        BolusFlow.unitsMU = 4000;
        Test.assert(BolusFlow.arm(NOW));
        var v = new HoldView();
        Test.assert(BolusFlow.send(NOW));
        v.sent = true;
        var p = Support.payloadOf(Rez.JsonData.fixture_bolusOutcome_confirm);
        p["requestId"] = BolusFlow.requestId() as Lang.String;
        Test.assert(BolusFlow.onOutcome(p, NOW + 2));
        Test.assert(v.offersGoOn(NOW + 3));
        // The dial moved to carbs since: the request's dose can't be confirmed from it.
        BolusFlow.mode = "carbs";
        v.reconfirmAt(NOW + 3);
        Test.assert(v.sent);
        Test.assert(v.cantConfirm);
        Test.assert(!v.offersGoOn(NOW + 3));
        Support.eq(Banner.showing(System.getTimer()), null);
        return true;
    }

    // Clearing an alert from the Alerts screen says nothing more: the screen shows "Clearing…" itself. A card
    // that came up over another screen closes back to it, so it says what happened in a note.
    (:test)
    function aClearSaysWhatHappenedWhereItCanBeSeen(logger as Test.Logger) as Lang.Boolean {
        Support.eq(AlertCardDelegate.clearNote(true, true), null);
        Support.eq(AlertCardDelegate.clearNote(false, true), null);
        Support.eq(AlertCardDelegate.clearNote(true, false), "Clearing on pump…");
        Support.eq(AlertCardDelegate.clearNote(false, false), "Phone not connected — not cleared");
        return true;
    }
}
