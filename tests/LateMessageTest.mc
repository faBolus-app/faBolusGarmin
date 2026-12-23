using Toybox.Application.Storage;
using Toybox.Communications as Comm;
using Toybox.Background;
using Toybox.Lang;
using Toybox.System;
using Toybox.Test;

// Messages that arrive late, clocks that step, and alerts announced by one process and then the other.
(:typecheck([disableBackgroundCheck, disableGlanceCheck]))
module LateMessageTest {
    const NOW = Support.NOW;

    // A status Connect IQ held for 50 minutes, handed to a process with nothing saved before it (as after a
    // fresh install), is shown and used as 50 minutes old, in that process and in one that loads it, and
    // doesn't count as hearing from the phone: the bolus button stays closed.
    (:test)
    function aHeldStatusIsAsOldAsItIs(logger as Test.Logger) as Lang.Boolean {
        Support.fresh();
        Test.assert(Prefs.accept(Support.payloadOf(Rez.JsonData.fixture_config), NOW));
        var held = Support.status({ "sentAt" => NOW - 3000,
            "glucose" => { "mgdl" => 150, "at" => NOW - 3060, "backup" => false, "trend" => "up" } });
        Controller.phoneDataAt(Support.message("status", held), NOW);
        Support.eq(Status.glucose(), 150);
        Test.assert((Status.ageOf("glucose", NOW) as Lang.Number) >= 3060);
        Test.assert(Glucose.stale(NOW));
        Support.eq(Glucose.trend(NOW), null);
        Support.eq(BolusFlow.correctionGlucose(NOW), null);
        Support.eq(BgComplication.glucoseEntry(NOW)[1] as Lang.Object?, "--");
        Test.assert(!Link.phoneLive(NOW));
        Test.assert(!BolusFlow.canStart(NOW));
        Test.assert(!BolusFlow.statusRecent(NOW));
        // Placed on the chart when it was measured, and the chart asks for fresh history.
        Test.assert(Status.clockOffset() <= Status.CLOCK_SEC);
        Test.assert(History.stale(NOW));
        // The glance, another process, loads it as just as old.
        Status.clear();
        Test.assert(FaBolusGlanceView.line(NOW)[2] as Lang.Boolean);
        Test.assert((Status.ageOf("glucose", NOW) as Lang.Number) >= 3060);
        // A held bolus outcome doesn't count either.
        Controller.phoneDataAt(Support.message("bolusOutcome",
            { "requestId" => "r1", "outcome" => "delivered", "sentAt" => NOW - 3000 }), NOW);
        Test.assert(!Link.phoneLive(NOW));
        // Nor does a config, which carries no send time.
        Controller.phoneDataAt(Support.message("config", Support.payloadOf(Rez.JsonData.fixture_config)), NOW);
        Test.assert(!Link.phoneLive(NOW));
        // One sent just now does.
        Controller.phoneDataAt(Support.message("status", Support.status({ "sentAt" => NOW - 2 })), NOW);
        Test.assert(Link.phoneLive(NOW));
        return true;
    }

    // Each message reaches a fresh background process, so whether a status replaces the one held is decided
    // from what's stored: a held or reordered copy never does, however late; a current one does when the
    // one held was sent ahead of the watch's clock (the phone's clock has been put right).
    (:test)
    function aLateStatusDoesntRollAFreshProcessBack(logger as Test.Logger) as Lang.Boolean {
        Support.fresh();
        Test.assert(Status.accept(Support.status({ "sentAt" => NOW - 20 }), NOW - 20));
        Status.save(Store.BG_STATUS);
        var late = [NOW - 25, NOW - 300, NOW - 3600] as Lang.Array<Lang.Number>;
        for (var i = 0; i < late.size(); i += 1) {
            Status.clear();
            Status.load();
            Test.assert(!Status.accept(Support.status({ "sentAt" => late[i] }), NOW + i * 60));
            Support.eq(Status.sentAt(), NOW - 20);
        }
        // A backlog, each later than the last, all sent before the one held, over minutes: none is taken.
        for (var t = NOW - 200; t < NOW - 20; t += 30) {
            Status.clear();
            Status.load();
            Test.assert(!Status.accept(Support.status({ "sentAt" => t }), t + 600));
        }
        // The phone's clock was 10 minutes ahead and has been put right.
        Test.assert(Status.accept(Support.status({ "sentAt" => NOW + 600 }), NOW));
        Status.save(Store.BG_STATUS);
        Status.clear();
        Status.load();
        Test.assert(Status.accept(Support.status({ "sentAt" => NOW + 10 }), NOW + 15));
        Support.eq(Status.sentAt(), NOW + 10);
        // Of two stored copies, the one the phone sent last is loaded, whatever order they arrived in.
        Support.fresh();
        Test.assert(Status.accept(Support.status({ "sentAt" => NOW }), NOW));
        Status.save(Store.STATUS);
        Status.clear();
        Test.assert(Status.accept(Support.status({ "sentAt" => NOW - 3000 }), NOW + 5));
        Status.save(Store.BG_STATUS);
        Status.clear();
        Status.load();
        Support.eq(Status.sentAt(), NOW);
        // The service's copy, sent later but received in the same second as the one held, is loaded.
        Support.fresh();
        Test.assert(Status.accept(Support.status({ "sentAt" => NOW + 95 }), NOW + 100));
        Status.save(Store.BG_STATUS);
        Status.clear();
        Test.assert(Status.accept(Support.status({ "sentAt" => NOW + 90 }), NOW + 100));
        Status.load();
        Support.eq(Status.sentAt(), NOW + 95);
        return true;
    }

    // A status loaded from storage ages by uptime while the watch hasn't restarted, so a wall clock stepped
    // back doesn't make it current; saved before a restart, with the clock behind its arrival, its age can't
    // be told and it isn't shown.
    (:test)
    function aStoredStatusAgesByUptime(logger as Test.Logger) as Lang.Boolean {
        Support.fresh();
        Test.assert(Prefs.accept(Support.payloadOf(Rez.JsonData.fixture_config), NOW));
        Test.assert(Status.accept(Support.payloadOf(Rez.JsonData.fixture_status), NOW));
        Status.save(Store.BG_STATUS);
        var rec = Store.record(Store.BG_STATUS) as Lang.Dictionary;
        // It arrived an hour ago by uptime; the wall clock reads the moment it arrived.
        rec["t"] = System.getTimer() - 3600000;
        Storage.setValue(Store.BG_STATUS, rec as Storage.ValueType);
        Status.clear();
        Status.load();
        Test.assert((Status.ageOf("glucose", NOW) as Lang.Number) >= 3600 + 80);
        Test.assert(Glucose.stale(NOW));
        // With the clock behind its arrival, a stored stamp isn't the only clock: it may be from before a
        // restart, with uptime since passing it, and would say too little time has passed.
        rec["t"] = System.getTimer() - 10000;
        Storage.setValue(Store.BG_STATUS, rec as Storage.ValueType);
        Status.clear();
        Status.load();
        Support.eq(Status.ageOf("glucose", NOW - 600), null);
        // Saved before the watch restarted (uptime is below it now), and the clock stepped back since.
        rec["t"] = System.getTimer() + 100000000;
        Storage.setValue(Store.BG_STATUS, rec as Storage.ValueType);
        Status.clear();
        Status.load();
        Support.eq(Status.ageOf("glucose", NOW - 600), null);
        // Shown as old wherever it's shown, never as current, and never corrected from.
        Support.eq(Glucose.text(NOW - 600), "142");
        Test.assert(Glucose.stale(NOW - 600));
        Support.eq(Glucose.ageText(NOW - 600), "old");
        Support.eq(Glucose.trend(NOW - 600), null);
        Test.assert((DetailsView.row("cgm", NOW - 600) as Lang.String).find("(old)") != null);
        Test.assert((DetailsView.row("iob", NOW - 600) as Lang.String).find("(old)") != null);
        Support.eq(FaBolusGlanceView.line(NOW - 600), ["142", "old", true, null]);
        Support.eq(BgComplication.glucoseEntry(NOW - 600)[1] as Lang.Object?, "--");
        BolusFlow.mode = "carbs";
        BolusFlow.carbs = 45;
        BolusFlow.includeStale = true;
        Support.eq(BolusFlow.correctionGlucose(NOW - 600), null);
        Support.eq(BolusFlow.estimate(NOW - 600), -1);
        return true;
    }

    // A wall clock stepped back neither makes a silent phone count as answering nor a talking one silent:
    // uptime decides then, and uptime that says it has been longer than a minute wins over the wall clock.
    (:test)
    function aClockSteppedBackDoesntKeepThePhoneLive(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        Test.assert(Link.phoneLive(NOW));
        // Heard just now by uptime: still live on a clock stepped back.
        Test.assert(Link.phoneLive(NOW - 10));
        // Heard two minutes ago by uptime: silent, whatever the stepped-back clock says.
        Link._heardMs = System.getTimer() - 120000;
        Test.assert(!Link.phoneLive(NOW - 10));
        Support.eq(BolusFlow.startBlock(NOW - 10), "No reply from faBolus");
        Test.assert(Link.recent(10, 9000));
        Test.assert(!Link.recent(10, 61000));
        Test.assert(Link.recent(-1, 0));
        Test.assert(!Link.recent(-1, 61000));
        // A wrapped timer is ignored, unless it's all there is.
        Test.assert(Link.recent(10, -5));
        Test.assert(!Link.recent(-1, -5));
        // The clock is set back ten minutes (from the phone) while the phone keeps talking: its statuses,
        // sent by that clock, count as hearing from it, and the poll waiting on them is answered.
        Link.poll(NOW - 600);
        var back = NOW - 597;
        Controller.phoneDataAt(Support.message("status", Support.status({ "sentAt" => back - 1 })), back);
        Test.assert(Link.phoneLive(back));
        Test.assert(!Link.outstanding());
        Support.eq(BolusFlow.startBlock(back), null);
        // A time heard that's older than the last, or in the future, changes nothing.
        Link.heardAt(NOW - 5, NOW + 5);
        Test.assert(Link.phoneLive(NOW));
        Link.reset();
        Link.heardAt(NOW + 5, NOW);
        Test.assert(!Link.phoneLive(NOW + 5));
        return true;
    }

    // The background service doesn't post an alert the open app has already shown (and buzzed for); one the
    // app showed that clears and comes back while the app is closed is posted again, each time.
    (:test)
    function anAlertTheAppShowedIsntPostedUntilItComesBack(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        Storage.setValue(Store.ALERTS_SEEN, ["pump.alert.2"]);
        var bg = new PostRecorder();
        bg.notifyNew();
        Support.eq(bg.posts, ["app.pumpDisconnected"]);
        // Its notification names the alert already shown too: it dismisses every earlier one.
        Support.eq(bg.shown, [["app.pumpDisconnected", "Low insulin"]]);
        for (var i = 0; i < 2; i += 1) {
            Test.assert(Status.accept(Support.status({ "alerts" => [] }), NOW + 1));
            bg.notifyNew();
            Test.assert(Status.accept(Support.payloadOf(Rez.JsonData.fixture_status), NOW + 2));
            bg.posts = [];
            bg.notifyNew();
            Support.eq(bg.posts, ["pump.alert.2", "app.pumpDisconnected"]);
        }
        // While it stays up, it isn't posted again.
        bg.posts = [];
        bg.notifyNew();
        Support.eq(bg.posts.size(), 0);
        return true;
    }

    // An alert the service notified, which clears and comes back while the app is open, buzzes again when
    // the app shows it; the service doesn't then post it a second time, and an alert it posts after that
    // isn't buzzed for by the app again.
    (:test)
    function anAlertThatComesBackWhileTheAppIsOpenBuzzes(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        Storage.setValue(Store.BG_NOTIFIED, ["pump.alert.2"]);
        Support.eq(Alerts.toVibrate(Alerts.list()).size(), 1);
        // The app sees it leave the list, and come back.
        Test.assert(Status.accept(Support.status({ "alerts" => [] }), NOW + 1));
        Controller.announce();
        Test.assert(Status.accept(Support.payloadOf(Rez.JsonData.fixture_status), NOW + 2));
        Controller.announce();
        Support.eq(Alerts.toVibrate(Alerts.list()).size(), 2);
        // The app showed both; the service, run now, posts neither.
        Storage.setValue(Store.ALERTS_SEEN, ["pump.alert.2", "app.pumpDisconnected"]);
        var bg = new PostRecorder();
        bg.notifyNew();
        Support.eq(bg.posts.size(), 0);
        // It clears and comes back while the app is closed: the service posts it, and the app doesn't buzz
        // for it again.
        Test.assert(Status.accept(Support.status({ "alerts" => [] }), NOW + 3));
        bg.notifyNew();
        Test.assert(Status.accept(Support.payloadOf(Rez.JsonData.fixture_status), NOW + 4));
        bg.notifyNew();
        Support.eq(bg.posts, ["pump.alert.2", "app.pumpDisconnected"]);
        Support.eq(Alerts.toVibrate(Alerts.list()).size(), 0);
        Controller.announce();
        Support.eq(Alerts.toVibrate(Alerts.list()).size(), 0);
        return true;
    }

    // The five-minute run puts back a lost registration for the phone's messages, which wake the service for an
    // alert while the app is closed.
    (:test)
    function theServiceKeepsThePhonesMessagesWakingIt(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        Background.deletePhoneAppMessageEvent();
        Test.assert(!Background.getPhoneAppMessageEventRegistered());
        new BgServiceDelegate().keepPhoneEvent();
        Test.assert(Background.getPhoneAppMessageEventRegistered());
        return true;
    }

    // The app re-registers for phone messages with every poll: a background service the system ended without
    // exiting may have taken the registration, and would never tell the app.
    (:test)
    function theAppRegistersAgainWithEachPoll(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        var before = Controller.registrations;
        Controller.tickAt(NOW);
        Support.eq(Support.sentKinds(), ["poll"]);
        Support.eq(Controller.registrations, before + 1);
        return true;
    }

    const X = "pump.alert.2";
    var _t as Lang.Number = 0;

    function up() as Void { _t += 1; Test.assert(Status.accept(Support.payloadOf(Rez.JsonData.fixture_status), NOW + _t)); }
    function down() as Void { _t += 1; Test.assert(Status.accept(Support.status({ "alerts" => [] }), NOW + _t)); }

    // The open app takes the status as Controller.announce does: 1 when it buzzes for X.
    function appRun() as Lang.Number {
        _t += 1;
        var list = Alerts.list();
        Alerts.noteGone(list);
        var fresh = Alerts.toAnnounce(list);
        var buzz = Alerts.ids(Alerts.toVibrate(fresh));
        Alerts.recordShown(list, Alerts.ids(fresh), NOW + _t);
        return Wire.contains(buzz, X) ? 1 : 0;
    }

    // The service takes the status: 1 when it posts X.
    function bgRun(bg as PostRecorder) as Lang.Number {
        bg.posts = [];
        bg.notifyNew();
        return Wire.contains(bg.posts, X) ? 1 : 0;
    }

    // An alert that leaves the list and comes back buzzes exactly once, whichever process sees it leave and
    // whichever sees it return, and however often each runs after.
    (:test)
    function aReturningAlertBuzzesOnceInEveryOrder(logger as Test.Logger) as Lang.Boolean {
        // 0: the service sees both; 1: the app sees both; 2: the service the leaving, the app the return;
        // 3: the app the leaving, the service the return.
        for (var order = 0; order < 4; order += 1) {
            Support.connected();
            _t = 0;
            var bg = new PostRecorder();
            Support.eqm(appRun(), 1, "first showing");
            Support.eqm(bgRun(bg), 0, "shown by the app");
            down();
            if (order == 0 || order == 2) { bgRun(bg); } else { appRun(); }
            up();
            var n = (order == 0 || order == 3) ? bgRun(bg) + appRun() : appRun() + bgRun(bg);
            n += bgRun(bg) + appRun() + bgRun(bg) + appRun();
            Support.eqm(n, 1, "order " + order.toString());
        }
        // The service posted it with the app closed; the app opens and shows it, then sees it leave and come
        // back and buzzes; the service doesn't post it again once the app closes.
        Support.connected();
        _t = 0;
        var bg = new PostRecorder();
        Support.eq(bgRun(bg), 1);
        Support.eq(appRun(), 0);
        down();
        appRun();
        up();
        Support.eq(appRun() + bgRun(bg) + bgRun(bg) + appRun(), 1);
        return true;
    }

    // The system can hand over a message with nothing in it, or no message at all, as a Venu 3S did: neither ends
    // the service, or the open app, and both ask the phone again.
    (:test)
    function anEmptyMessageIsAskedForAgain(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        var bg = new PostRecorder();
        bg.onPhoneAppMessage(null as Comm.PhoneAppMessage);
        Support.eq(bg.asks, 1);
        bg.onPhoneMessage(null as Comm.PhoneAppMessage);
        Support.eq(bg.asks, 1);
        Support.eq(bg.posts.size(), 0);
        Link.testSent = [];
        Controller.phoneMessage(null as Comm.PhoneAppMessage);
        Support.eq(Support.sentKinds(), ["poll"]);
        return true;
    }
}

// The background service with its notification posts, and its asks for a status, recorded.
(:typecheck([disableBackgroundCheck, disableGlanceCheck]))
class PostRecorder extends BgServiceDelegate {
    var posts as Lang.Array = [];

    function initialize() { BgServiceDelegate.initialize(); }

    var asks as Lang.Number = 0;
    function ask() as Void { asks += 1; }

    // Each post's subtitle alert and body, as posted.
    var shown as Lang.Array = [];

    function post(due as Lang.Array, list as Lang.Array) as Void {
        for (var i = 0; i < due.size(); i += 1) { posts.add(Alerts.idOf(due[i] as Lang.Dictionary)); }
        var first = due[0] as Lang.Dictionary;
        shown.add([Alerts.idOf(first), Alerts.otherTitles(list, Alerts.idOf(first))]);
    }
}
