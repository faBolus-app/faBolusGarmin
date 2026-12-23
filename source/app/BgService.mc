using Toybox.Background;
using Toybox.Communications as Comm;
using Toybox.Lang;
using Toybox.Notifications;
using Toybox.System;

// The background service, while the app is closed. It runs in its own process with a small memory limit
// and writes only its own keys (BG_STATUS, BG_CONFIG, BG_NOTIFIED, BG_NOTIFIED_AT, BG_SHOWN_GONE).
//
// Every five minutes it republishes the complication, so staleness shows as time passes, and asks the
// phone for a status. When the phone sends a message while the app is closed, the system wakes it with
// that message. Either way it publishes, posts a notification for each new alert the phone says to
// announce, and exits; the system ends it after 30 s regardless.
(:background, :typecheck(disableGlanceCheck))
class BgServiceDelegate extends System.ServiceDelegate {
    function initialize() { ServiceDelegate.initialize(); }

    function onTemporalEvent() as Void {
        var now = Status.now();
        Status.load();
        Prefs.load(Status.revision());
        keepPhoneEvent();
        BgComplication.publish(now);
        ask();
    }

    // Asks the phone for a status, which onPhoneMessage takes. Separate so tests can record it.
    function ask() as Void {
        // Whatever the watch's Bluetooth flag says: it can say no phone while the phone's messages arrive.
        // With no phone, the listener's onError ends the service.
        Comm.registerForPhoneAppMessages(method(:onPhoneMessage));
        try {
            var poll = Wire.withNoScreenPump(Wire.poll(Prefs.revision(), null, false, false, false));
            Comm.transmit(poll as Comm.TransmitType, null, new BgListener());
        } catch (e) {
            Background.exit(null);
        }
    }

    // The app registers for the phone's messages at launch (Controller.registerBackground). Should that
    // registration be gone, every alert would wait for this five-minute run until the app is next opened, so
    // each run puts it back.
    function keepPhoneEvent() as Void {
        if (!(Background has :registerForPhoneAppMessageEvent)) { return; }
        try {
            if (!Background.getPhoneAppMessageEventRegistered()) { Background.registerForPhoneAppMessageEvent(); }
        } catch (e) {
            // This run's poll still asks for the alerts.
        }
    }

    // The answers to the poll: a config (when the poll named another revision) is saved, and the service
    // keeps waiting for the status, which ends it. Anything else is ignored.
    function onPhoneMessage(msg as Comm.PhoneAppMessage) as Void {
        var data = dataOf(msg);
        if (apply(data) && Wire.kindOf(data) == Wire.STATUS) { finish(); }
    }

    // What a message holds, or null. The system can wake the service for a message and hand it none, which a real
    // Venu 3S did: reading `data` of that ends the process, and the alert it brought with it.
    static function dataOf(msg as Comm.PhoneAppMessage?) as Lang.Object? { return (msg != null) ? msg.data : null; }

    // A message that woke the service. There's nothing to wait for after it, unless it came empty: whatever the
    // phone sent is then asked for again, now rather than at the next five-minute run.
    function onPhoneAppMessage(msg as Comm.PhoneAppMessage) as Void {
        Status.load();
        Prefs.load(Status.revision());
        var data = dataOf(msg);
        if (data == null) {
            ask();
            return;
        }
        if (apply(data)) {
            finish();
        } else {
            Background.exit(null);
        }
    }

    // True when it was a status or config and it read.
    function apply(data as Lang.Object?) as Lang.Boolean {
        if (!(data instanceof Lang.Dictionary)) { return false; }
        return Inbound.applyState(Wire.kindOf(data), data, Status.now(), Store.BG_STATUS, Store.BG_CONFIG);
    }

    function finish() as Void {
        // The alert first: nothing the complication does may delay or lose it.
        notifyNew();
        BgComplication.publish(Status.now());
        // Tells the app, if it's running, to load what was saved.
        try {
            Background.exit(true);
        } catch (e) {
            Background.exit(null);
        }
    }

    // A notification for the new alerts the phone says should vibrate; a quiet one waits for the app. Not
    // one the open app has already shown (it buzzed then), unless that one left the list and came back
    // while the app was closed. If it couldn't be posted they stay new and are tried again next time.
    //
    // Connect IQ can't take back a notification: the only way one goes is a later post dismissing every
    // earlier one (`:dismissPrevious`, on by default). So each post names every alert the phone lists now,
    // the new one first: an earlier notification it dismisses loses nothing still active, and one for an
    // alert that has cleared is gone with the next post. One left standing after its alert cleared, with
    // no new alert to post, stays until the user dismisses it; the open app shows the truth.
    function notifyNew() as Void {
        if (!(Toybox has :Notifications) || !(Notifications has :showNotification)) { return; }
        var list = Alerts.list();
        var seen = Alerts.notifiedStanding();
        Alerts.noteShownGone(list);
        var due = Alerts.toPost(list, seen, Alerts.appShown());
        var gone = Store.map(Store.ALERTS_GONE);
        var at = Store.map(Store.BG_NOTIFIED_AT);
        var posted = [] as Lang.Array;
        if (due.size() > 0) {
            try {
                post(due, list);
                for (var i = 0; i < due.size(); i += 1) {
                    var id = Alerts.idOf(due[i] as Lang.Dictionary);
                    posted.add(id);
                    // Counted as standing until the app sees the alert leave the list again.
                    at[id] = Alerts.goneCount(gone, id);
                }
            } catch (e) {
                // Left new; tried again next time.
            }
        }
        var kept = Alerts.reconciled(list, seen, posted);
        var keptAt = {} as Lang.Dictionary;
        for (var i = 0; i < kept.size(); i += 1) { keptAt[kept[i]] = Alerts.goneCount(at, kept[i] as Lang.String); }
        // Written only when changed: this runs every few minutes.
        if (!Alerts.sameSet(kept, Alerts.loadSet(Store.BG_NOTIFIED)) || !Alerts.sameMap(keptAt, Store.map(Store.BG_NOTIFIED_AT))) {
            Store.save(Store.BG_NOTIFIED, kept);
            Store.save(Store.BG_NOTIFIED_AT, keptAt);
        }
    }

    // One notification: the most severe new alert's title, and every other alert listed now in the body.
    // Separate so tests can record the posts.
    function post(due as Lang.Array, list as Lang.Array) as Void {
        var first = due[0] as Lang.Dictionary;
        var others = Alerts.otherTitles(list, Alerts.idOf(first));
        var options = { :dismissPrevious => true } as Notifications.ShowNotificationOptions;
        if (others.length() > 0) { options[:body] = others; }
        Notifications.showNotification("faBolus", Wire.text(first, "title", "Alert"), options);
    }
}

(:background)
class BgListener extends Comm.ConnectionListener {
    function initialize() { ConnectionListener.initialize(); }
    function onComplete() as Void {}
    function onError() as Void { Background.exit(null); }
}
