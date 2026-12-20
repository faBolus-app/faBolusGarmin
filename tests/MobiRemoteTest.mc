using Toybox.Lang;
using Toybox.Test;
using Toybox.WatchUi as Ui;

// The watch on a pump with no screen of its own: its CGM caution, its words, the extended bolus (the phone's rules
// row for row, the split shown and sent), its later part shown going, and an unknown outcome reviewed and cleared
// from the watch.
(:typecheck([disableBackgroundCheck, disableGlanceCheck]))
module MobiRemoteTest {
    const NOW = Support.NOW;

    // The golden status with the extended bolus offered (2 hours at most, 0.05 U steps).
    function offering() as Void {
        Support.connected();
        var p = Support.status({});
        var bolus = p["bolus"] as Lang.Dictionary;
        bolus["extended"] = { "longestSec" => 7200, "stepMU" => 50 };
        Test.assert(Status.accept(p, NOW));
    }

    // Every row of contract/extended_oracle_fixtures.jsonl: offered, the split and the duration range, as the
    // phone's ExtendedBolus gives them.
    (:test)
    function theExtendedRulesAreThePhonesRowForRow(logger as Test.Logger) as Lang.Boolean {
        var rows = 0;
        // The chunks the generator wrote, each named below.
        Support.eq(OracleCount.EXTENDED_CHUNKS, 8);
        for (var c = 0; c < OracleCount.EXTENDED_CHUNKS; c += 1) {
            var chunk = Ui.loadResource(extendedChunk(c)) as Lang.Array;
            for (var i = 0; i < chunk.size(); i += 1) {
                var r = chunk[i] as Lang.Array<Lang.Number>;
                var total = r[0];
                var food = r[1];
                var longest = r[2];
                var percent = r[3];
                Support.eqm(Extended.offered(food < total ? food : total), r[4] == 1, "offered " + r.toString());
                var s = Extended.split(total, food, percent, 50);
                if (r[5] < 0) {
                    Support.eqm(s, null, "split " + r.toString());
                } else {
                    Support.eqm(s, [r[5], r[6]], "split " + r.toString());
                    var range = Extended.durationRange(r[6], longest);
                    Support.eqm(range, r[7] < 0 ? null : [r[7], r[8]], "range " + r.toString());
                }
                rows += 1;
            }
        }
        Support.eq(rows, OracleCount.EXTENDED_ROWS);
        return true;
    }

    function extendedChunk(c as Lang.Number) as Lang.ResourceId {
        var ids = [Rez.JsonData.extended_0, Rez.JsonData.extended_1, Rez.JsonData.extended_2, Rez.JsonData.extended_3,
                   Rez.JsonData.extended_4, Rez.JsonData.extended_5, Rez.JsonData.extended_6, Rez.JsonData.extended_7];
        return ids[c] as Lang.ResourceId;
    }

    // The phone's status for a pump with no screen reads: its reading cautioned as never reported, the offer, the
    // extended bolus going with its later part, and the pump named as having no screen.
    (:test)
    function aMobiStatusReads(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        Test.assert(Status.accept(Support.payloadOf(Rez.JsonData.fixture_status_mobi_extended), NOW));
        Support.eq(Status.glucoseCaution(), "notreported");
        Support.eq(BolusFlow.cautionTitle("notreported"), "CGM not checked");
        Support.eq(BolusFlow.cautionText("notreported"), "CGM not checked: carbs only");
        Support.eq(Status.extendedOffer(), { "longestSec" => 7200, "stepMU" => 50 });
        Test.assert(Status.noPumpScreen());
        // Started 30 minutes ago, over 2 hours: an hour and a half left, and its Cancel stays.
        Support.eq(BolusFlow.screenLine(NOW), ["Extended 4.00 U · 1h 30m left", "going"]);
        Test.assert(BolusFlow.canCancel());
        return true;
    }

    // A reading the pump never checked corrects nothing: the dose is carbs only, and the screen says why.
    (:test)
    function aMobiReadingNeverCorrects(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        var p = Support.status({});
        var g = p["glucose"] as Lang.Dictionary;
        g["caution"] = "notreported";
        Test.assert(Status.accept(p, NOW));
        BolusFlow.mode = "carbs";
        BolusFlow.carbs = 45;
        Support.eq(BolusFlow.offeredGlucose(NOW), null);
        Test.assert(!BolusFlow.correctionChoiceNeeded(NOW));
        Support.eq(BolusFlow.message(NOW), "CGM not checked: carbs only");
        return true;
    }

    (:test)
    function aPumpBolusedFromThePhoneOnlySaysSo(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        Test.assert(Status.accept(Support.payloadOf(Rez.JsonData.fixture_status_remote_bolus_not_offered), NOW));
        Support.eq(BolusFlow.startBlock(NOW), "Bolus on the phone");
        return true;
    }

    // What the watch sends for an extended bolus and a review is exactly the fixtures the phone's tests decode.
    (:test)
    function extendedAndReviewMessagesAreTheFixtures(logger as Test.Logger) as Lang.Boolean {
        var bolus = Wire.withNoScreenPump(
            Wire.withExtended(Wire.bolusCarbs("1793534390-17-121800", NOW - 10, 45, 6000, null, false, [], false),
                              [50, 7200, 3000, 3000]));
        Test.assert(Support.same(bolus, Support.fixture(Rez.JsonData.fixture_bolus_carbs_extended)));
        Test.assert(Support.same(Wire.withNoScreenPump(Wire.poll("81cee7f84ea2a9d1", null, false, false, false)),
                                 Support.fixture(Rez.JsonData.fixture_poll_no_screen_pump)));
        Test.assert(Support.same(Wire.reviewUnknown("1793534395-u1-119400"),
                                 Support.fixture(Rez.JsonData.fixture_reviewUnknown)));
        Test.assert(Support.same(Wire.clearUnknown("1793534395-c1-119500", "1793534395-u1-119400"),
                                 Support.fixture(Rez.JsonData.fixture_clearUnknown)));
        // One all now is sent as before.
        Test.assert(Support.same(Wire.withExtended(Wire.bolusUnits("1793534390-7-118220", NOW - 10, 4000, []), null),
                                 Support.fixture(Rez.JsonData.fixture_bolus_units)));
        return true;
    }

    // 45 g on the golden status: 6.00 U, all food. Extended half now over 2 hours, the confirm shows the split and
    // the request carries exactly it, the request the phone's fixture holds.
    (:test)
    function anExtendedBolusIsChosenShownAndSent(logger as Test.Logger) as Lang.Boolean {
        offering();
        BolusFlow.mode = "carbs";
        BolusFlow.carbs = 45;
        Test.assert(BolusFlow.arm(NOW));
        Test.assert(BolusFlow.canExtend());
        Support.eq(BolusFlow.extendStart(), [50, 7200]);
        Support.eq(BolusFlow.extendPercents(7200), [0, 10, 20, 30, 40, 50, 60, 70, 80, 90]);
        Support.eq(BolusFlow.extendDurations(50).size(), 8);
        // A confirm past its two minutes isn't brought back by choosing a split.
        Test.assert(!BolusFlow.extend(50, 7200, NOW + BolusFlow.ARM_SEC + 1));
        Test.assert(BolusFlow.extend(50, 7200, NOW + 5));
        Support.eq(BolusFlow.armedExtended(), [50, 7200, 3000, 3000]);
        Support.eq(HoldView.extendedText(), "3.00 now · 3.00 over 2h");
        // A choice the rules don't give isn't taken.
        Test.assert(!BolusFlow.extend(55, 7200, NOW + 5));
        Test.assert(!BolusFlow.extend(50, 3 * 3600, NOW + 5));
        Support.eq(BolusFlow.armBlock(NOW + 6), null);
        Test.assert(BolusFlow.send(NOW + 6));
        var p = Wire.payload(Support.lastSent() as Lang.Dictionary);
        Support.eq(p["extended"] as Lang.Object?,
                   Wire.payload(Support.fixture(Rez.JsonData.fixture_bolus_carbs_extended))["extended"] as Lang.Object?);
        Support.eq(BolusFlow.requestExtended(), [3000, 7200]);
        // Still asked about well past the half hour a bolus all now is: it goes for two hours more.
        Test.assert(BolusFlow.awaitingId(NOW + 6 + 1800 + 3600) != null);
        Test.assert(BolusFlow.awaitingId(NOW + 6 + 1800 + 7200 + 1) == null);
        return true;
    }

    // The split the user saw is sent, or nothing: when the offer goes, or the rules give another, it's "changed".
    (:test)
    function aSplitThatNoLongerFitsIsntSent(logger as Test.Logger) as Lang.Boolean {
        offering();
        BolusFlow.mode = "units";
        BolusFlow.unitsMU = 4000;
        Test.assert(BolusFlow.arm(NOW));
        Test.assert(BolusFlow.extend(50, 7200, NOW));
        Support.eq(BolusFlow.armedExtended(), [50, 7200, 2000, 2000]);
        Test.assert(Status.accept(Support.status({ "sentAt" => NOW + 1 }), NOW + 1));
        Support.eq(BolusFlow.armBlock(NOW + 1), "changed");
        Test.assert(!BolusFlow.send(NOW + 1));
        return true;
    }

    // A correction only is never spread: with no food entered, no extended bolus from the watch.
    (:test)
    function aCorrectionOnlyIsNotExtended(logger as Test.Logger) as Lang.Boolean {
        offering();
        var p = Support.status({ "sentAt" => NOW });
        var gate = p["bolus"] as Lang.Dictionary;
        gate["extended"] = { "longestSec" => 7200, "stepMU" => 50 };
        var g = p["glucose"] as Lang.Dictionary;
        g["mgdl"] = 260;
        Test.assert(Status.accept(p, NOW));
        BolusFlow.mode = "carbs";
        BolusFlow.carbs = 0;
        Test.assert(BolusFlow.arm(NOW));
        Test.assert(!BolusFlow.canExtend());
        return true;
    }

    // An unknown outcome on a pump with no screen: the bolus button opens the review, the phone's review shows,
    // and a clear names it while its read is fresh.
    (:test)
    function anUnknownOutcomeIsReviewedAndCleared(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        Test.assert(Status.accept(Support.payloadOf(Rez.JsonData.fixture_status_outcome_unknown_reviewable), NOW));
        Test.assert(Status.unknownReviewable());
        Support.eq(BolusFlow.startBlock(NOW), BolusFlow.REVIEW_LABEL);
        // Cancel beside the review: on a pump with no screen a bolus whose outcome is unknown may still be going.
        Test.assert(BolusFlow.canCancel());
        Test.assert(BolusFlow.splitButton(NOW));
        Nav.pressStartAt(NOW);
        Test.assert(Nav.testOpened != null && (Nav.testOpened as Lang.Array).size() == 1);
        var asked = Support.lastSent() as Lang.Dictionary;
        Support.eq(asked["kind"] as Lang.Object?, "reviewUnknown");
        var reviewId = Wire.payload(asked)["requestId"] as Lang.String;
        Support.eq(Review.state(), "reading");

        // Another request's review changes nothing.
        var other = Support.payloadOf(Rez.JsonData.fixture_unknownReview);
        Test.assert(!Review.onReview(other, NOW + 1));
        var p = Support.payloadOf(Rez.JsonData.fixture_unknownReview);
        p["requestId"] = reviewId;
        Test.assert(Review.onReview(p, NOW + 1));
        Support.eq(Review.state(), "shown");
        Test.assert(Review.canClear(NOW + 1));
        Support.eq(ReviewView.button(NOW + 1), ["Clear, allow bolus", true]);

        ReviewView.press(NOW + 2);
        var clear = Support.lastSent() as Lang.Dictionary;
        Support.eq(clear["kind"] as Lang.Object?, "clearUnknown");
        Support.eq(Wire.payload(clear)["reviewId"] as Lang.Object?, reviewId);
        var result = Support.payloadOf(Rez.JsonData.fixture_clearUnknownResult);
        result["requestId"] = Wire.payload(clear)["requestId"];
        Test.assert(Review.onClearResult(result, NOW + 3));
        Support.eq(Review.state(), "cleared");
        return true;
    }

    // A read older than two minutes isn't cleared from: the button reads again.
    (:test)
    function aReviewLeftOpenReadsAgain(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        Test.assert(Status.accept(Support.payloadOf(Rez.JsonData.fixture_status_outcome_unknown_reviewable), NOW));
        Test.assert(Review.start(NOW));
        var p = Support.payloadOf(Rez.JsonData.fixture_unknownReview_no_bolus);
        p["requestId"] = Wire.payload(Support.lastSent() as Lang.Dictionary)["requestId"];
        Test.assert(Review.onReview(p, NOW + 1));
        Test.assert(!Review.canClear(NOW + 200));
        Support.eq(ReviewView.button(NOW + 200), ["Read again", true]);
        Test.assert(!Review.clear(NOW + 200));
        Support.eq(Support.sentKinds(), ["reviewUnknown"]);
        // Why there's none, from the phone.
        Test.assert(Review.start(NOW + 201));
        var none = Support.payloadOf(Rez.JsonData.fixture_unknownReview_not_read);
        none["requestId"] = Wire.payload(Support.lastSent() as Lang.Dictionary)["requestId"];
        Test.assert(Review.onReview(none, NOW + 202));
        Support.eq(Review.state(), "none");
        Support.eq(ReviewView.button(NOW + 202), ["Try again", true]);
        return true;
    }

    // The pump still delivering it: nothing to clear, and the review offers its Cancel. An extended bolus's last
    // later part reads beside its last bolus.
    (:test)
    function aBolusStillRunningOffersCancel(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        Test.assert(Status.accept(Support.payloadOf(Rez.JsonData.fixture_status_outcome_unknown_reviewable), NOW));
        Test.assert(Review.start(NOW));
        var p = Support.payloadOf(Rez.JsonData.fixture_unknownReview_still_running);
        p["requestId"] = Wire.payload(Support.lastSent() as Lang.Dictionary)["requestId"];
        Test.assert(Review.onReview(p, NOW + 1));
        Support.eq(Review.state(), "none");
        Support.eq(ReviewView.button(NOW + 1), [ReviewView.CANCEL, true]);
        ReviewView.press(NOW + 2);
        Support.eq((Support.lastSent() as Lang.Dictionary)["kind"] as Lang.Object?, "cancel");

        Test.assert(Review.start(NOW + 3));
        var ext = Support.payloadOf(Rez.JsonData.fixture_unknownReview_extended);
        ext["requestId"] = Wire.payload(Support.lastSent() as Lang.Dictionary)["requestId"];
        Test.assert(Review.onReview(ext, NOW + 4));
        Support.eq((Review.review() as Lang.Dictionary)["lastExtended"] as Lang.Object?, [3000, 3000, NOW - 200]);
        return true;
    }

    // A later part beside a bolus all now: shown, and Cancel kept. When the phone allows a bolus meanwhile, the
    // button is Bolus beside Cancel, and this watch's own extended request doesn't hold it.
    (:test)
    function aLaterPartBesideABolusKeepsCancelAndMayAllowABolus(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        Test.assert(Status.accept(Support.payloadOf(Rez.JsonData.fixture_status_later_part_beside), NOW));
        Support.eq(Status.laterPart(), { "laterMU" => 2000, "durationSec" => 7200, "startedAt" => NOW - 1800 });
        Test.assert(BolusFlow.canCancel());
        Test.assert(!BolusFlow.splitButton(NOW));
        // The phone allows a bolus beside the later part.
        offering();
        BolusFlow.mode = "units";
        BolusFlow.unitsMU = 4000;
        Test.assert(BolusFlow.arm(NOW));
        Test.assert(BolusFlow.extend(50, 7200, NOW));
        Test.assert(BolusFlow.send(NOW));
        Test.assert(BolusFlow.onOutcome(Support.outcome(BolusFlow.requestId() as Lang.String, "delivering"), NOW + 1));
        var p = Support.status({ "sentAt" => NOW + 2 });
        var gate = p["bolus"] as Lang.Dictionary;
        gate["active"] = { "requestedMU" => 4000, "startedAt" => NOW, "extended" => { "laterMU" => 2000, "durationSec" => 7200 } };
        Test.assert(Status.accept(p, NOW + 2));
        Test.assert(BolusFlow.canStart(NOW + 2));
        Test.assert(BolusFlow.splitButton(NOW + 2));
        // And the bolus all now beside it is armed and sent: a new request, with no extended part.
        var first = BolusFlow.requestId();
        BolusFlow.unitsMU = 1000;
        Test.assert(BolusFlow.arm(NOW + 2));
        Test.assert(BolusFlow.armBlock(NOW + 2) == null);
        Test.assert(BolusFlow.send(NOW + 2));
        Test.assert(!(BolusFlow.requestId() as Lang.String).equals(first as Lang.String));
        Test.assert(BolusFlow.requestExtended() == null);
        // Every request says this app handles a pump with no screen, which the phone requires of one.
        Test.assert(Wire.bool(Wire.payload(Support.lastSent() as Lang.Dictionary), "noScreenPump") == true);
        // Blocked by the phone, it's Cancel alone.
        gate["canBolus"] = false;
        gate["blockReason"] = "bolusInProgress";
        p["sentAt"] = NOW + 3;
        Test.assert(Status.accept(p, NOW + 3));
        Test.assert(!BolusFlow.splitButton(NOW + 3));
        Test.assert(BolusFlow.canCancel());
        return true;
    }

    // A cancel names this watch's request only while the phone sends or delivers it: unknown or settled, the press
    // is for the bolus the user sees going (a later part beside it), which the phone finds when the cancel names
    // none.
    (:test)
    function aCancelNamesItsRequestOnlyWhileItMayBeGoing(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        BolusFlow.mode = "units";
        BolusFlow.unitsMU = 1000;
        Test.assert(BolusFlow.arm(NOW));
        Test.assert(BolusFlow.send(NOW));
        var id = BolusFlow.requestId() as Lang.String;
        Test.assert(BolusFlow.cancel(NOW + 1));
        Support.eq(Wire.payload(Support.lastSent() as Lang.Dictionary)["bolusRequestId"] as Lang.Object?, id);
        // Unknown: its bolus may have ended, so the press is for whatever runs.
        Test.assert(BolusFlow.onOutcome(Support.outcome(id, "unknown"), NOW + 2));
        Test.assert(BolusFlow.cancel(NOW + 3));
        Test.assert(!Wire.payload(Support.lastSent() as Lang.Dictionary).hasKey("bolusRequestId"));
        Test.assert(BolusFlow.onOutcome(Support.outcome(id, "delivered"), NOW + 4));
        Test.assert(BolusFlow.cancel(NOW + 5));
        Test.assert(!Wire.payload(Support.lastSent() as Lang.Dictionary).hasKey("bolusRequestId"));
        return true;
    }

    // No answer: asked again every 10 s, then said.
    (:test)
    function aReviewWithNoAnswerIsAskedAgainThenSaid(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        Test.assert(Status.accept(Support.payloadOf(Rez.JsonData.fixture_status_outcome_unknown_reviewable), NOW));
        Test.assert(Review.start(NOW));
        Test.assert(!Review.tick(NOW + Review.RESEND_SEC));
        Support.eq(Support.sentKinds(), ["reviewUnknown", "reviewUnknown"]);
        Test.assert(Review.tick(NOW + Review.NO_ANSWER_SEC + 1));
        Support.eq(Review.state(), "noAnswer");
        return true;
    }

    // On a pump with no screen the watch's own words never send the user to the pump.
    (:test)
    function aPumpWithNoScreenIsNeverPointedAt(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        Support.eq(BolusFlow.cancelNotSent(), "Cancel not sent. Stop it on the pump");
        Test.assert(Status.accept(Support.payloadOf(Rez.JsonData.fixture_status_mobi_extended), NOW));
        Support.eq(BolusFlow.cancelNotSent(), "Cancel not sent. Cancel in faBolus");
        Support.eq(BolusFlow.cancelHintShort(), "Not stopped yet. Still asking");
        Support.eq(BolusFlow.cancelHint(), "No answer yet. The phone is still asking it to stop.");
        Link._heardAt = 0;
        Support.eq(BolusFlow.cancelWarning(true, NOW + 600), "May not reach phone. Cancel in faBolus");
        return true;
    }

    // Clearing an alert on a pump with no screen is the phone's Dismiss, and one it can't clear is never sent to
    // the pump; a t:slim's words stay as they were.
    (:test)
    function aClearSaysDismissOnAPumpWithNoScreen(logger as Test.Logger) as Lang.Boolean {
        Support.connected();
        Support.eq(AlertCardDelegate.clearNote(true, false), "Clearing on pump");
        Test.assert(Alerts.dismiss("pump.alert.2", NOW));
        Support.eq(Alerts.note(), "Clearing");
        Test.assert(Alerts.onDismissResult({ "requestId" => Alerts._dismissId as Lang.String, "alertId" => "pump.alert.2",
                                             "result" => "unsupported" }, NOW + 1));
        Support.eq(Alerts.note(), "Clear it on the pump");

        Test.assert(Status.accept(Support.status({ "pumpScreen" => false }), NOW + 2));
        Support.eq(AlertCardDelegate.clearNote(true, false), "Dismissing");
        Support.eq(AlertCardDelegate.clearNote(false, false), "Phone not connected — not dismissed");
        Test.assert(Alerts.dismiss("pump.alert.2", NOW + 2));
        Support.eq(Alerts.note(), "Dismissing");
        Test.assert(Alerts.onDismissResult({ "requestId" => Alerts._dismissId as Lang.String, "alertId" => "pump.alert.2",
                                             "result" => "unsupported" }, NOW + 3));
        Support.eq(Alerts.note(), "Can't clear it yet");
        Test.assert(Alerts.dismiss("pump.alert.2", NOW + 4));
        Test.assert(Alerts.onDismissResult({ "requestId" => Alerts._dismissId as Lang.String, "alertId" => "pump.alert.2",
                                             "result" => "refused" }, NOW + 5));
        Support.eq(Alerts.note(), "Pump refused it");
        return true;
    }
}
