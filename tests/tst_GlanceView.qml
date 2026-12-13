import QtQuick 2.0
import QtQml 2.2
import QtTest 1.0

import "../qml/DockMode"

/*
 * The glance: shown while the display manager says the panel shows it
 * (displayOff with glance true, or a first reply saying so), hidden on
 * displayOff with glance false, displayOn and displayDimmed. A glanceTick
 * redraws it with the time of the tick and moves it a step. The clock is
 * exhibition's, in its low-power form: no seconds hand, no images. Nothing
 * is made on a device that never has a glance. Run against luneos-components'
 * mocks.
 */
Item {
    id: root
    width: 480
    height: 800

    // Stands in for CardsArea's NotificationsMergedModel: its roles, and the
    // one function the icons use.
    ListModel {
        id: notifications
        dynamicRoles: true
        function firstIndexOfIcon(iconKey) {
            for (var i = 0; i < count; ++i)
                if (get(i).iconKey === iconKey)
                    return i;
            return -1;
        }
    }

    // Never told anything: a device without a glance.
    GlanceView {
        id: untouched
        anchors.fill: parent
    }

    GlanceView {
        id: glance
        anchors.fill: parent
        notificationsModel: notifications
    }

    AnalogClock { id: analog; width: 300; height: 300; visible: false; lowPower: true }
    AnalogClock { id: exhibitionAnalog; width: 300; height: 300; visible: false; glass: 0 }
    DigitalClock { id: exhibitionDigital; width: 300; height: 300; visible: false }

    Clocks { id: clocks; width: 300; height: 300; y: 400 }

    TestCase {
        name: "GlanceView"
        when: windowShown

        property var fakeNow: new Date(2026, 11, 13, 10, 41, 30)

        function status(response) {
            response.returnValue = true;
            glance.handleDisplayStatus({ payload: JSON.stringify(response) });
        }
        function show() { status({ event: "displayOff", glance: true }); }
        function item(name) { return findChild(glance, name); }
        function shownText() { return item("lowPowerTime").text; }
        function timersIn(obj) {
            var found = [];
            var lists = [obj.children || [], obj.resources || [], obj.data || []];
            for (var l = 0; l < lists.length; l++)
                for (var i = 0; i < lists[l].length; i++) {
                    var o = lists[l][i];
                    if (o && o.hasOwnProperty("interval") && o.hasOwnProperty("repeat")
                            && o.hasOwnProperty("triggeredOnStart") && found.indexOf(o) < 0)
                        found.push(o);
                }
            return found;
        }

        function init() {
            status({ event: "displayOn" });
            ExhibitionState.lastClockFace = -1;
            fakeNow = new Date(2026, 11, 13, 10, 41, 30);
            glance.currentTime = function () { return fakeNow; };
            notifications.clear();
        }

        function test_nothing_without_a_glance() {
            verify(!untouched.visible);
            verify(!untouched.glanceUp);
            verify(!untouched.glanceSeen);
            compare(findChild(untouched, "glanceContent"), null);
        }

        function test_hidden_until_told() {
            verify(!glance.visible);
            status({ event: "displayOff", glance: false });
            verify(!glance.visible);
            // A display manager without the glance sends no "glance" at all.
            status({ event: "displayOff" });
            verify(!glance.visible);
        }

        function test_shown_on_display_off_with_glance() {
            show();
            verify(glance.visible);
            verify(glance.glanceUp);
            verify(item("glanceContent") !== null);
        }

        function test_hidden_on_glance_false() {
            show();
            status({ event: "displayOff", glance: false });
            verify(!glance.visible);
        }

        function test_hidden_on_display_on() {
            show();
            status({ event: "displayOn" });
            verify(!glance.visible);
            show();
            status({ event: "displayOn", dockMode: true });
            verify(!glance.visible);
        }

        function test_hidden_on_display_dimmed() {
            show();
            status({ event: "displayDimmed" });
            verify(!glance.visible);
        }

        function test_first_reply() {
            status({ event: "request", state: "off", glance: true, subscribed: true });
            verify(glance.visible);
            status({ event: "request", state: "off", glance: false, subscribed: true });
            verify(!glance.visible);
            status({ event: "request", state: "on", glance: false, subscribed: true });
            verify(!glance.visible);
        }

        function test_failed_reply_changes_nothing() {
            show();
            glance.handleDisplayStatus({ payload: JSON.stringify({ returnValue: false, errorText: "x" }) });
            verify(glance.visible);
        }

        function test_draws_the_time_and_date_when_shown() {
            show();
            compare(shownText(), "10:41");
            compare(item("glanceDate").text,
                    Qt.formatDate(fakeNow, Qt.locale(item("glanceContent").localeName), Locale.LongFormat));
        }

        function test_tick_redraws_the_time() {
            show();
            compare(shownText(), "10:41");
            fakeNow = new Date(2026, 11, 13, 10, 42, 0);
            // Not by itself: only the tick redraws.
            compare(shownText(), "10:41");
            status({ event: "glanceTick" });
            compare(shownText(), "10:42");
        }

        function test_tick_just_before_the_minute_draws_the_new_one() {
            show();
            fakeNow = new Date(2026, 11, 13, 10, 42, 59, 200);
            status({ event: "glanceTick" });
            compare(shownText(), "10:43");
        }

        function test_tick_redraws_the_date_at_midnight() {
            fakeNow = new Date(2026, 11, 13, 23, 59, 10);
            show();
            var before = item("glanceDate").text;
            fakeNow = new Date(2026, 11, 14, 0, 0, 0);
            status({ event: "glanceTick" });
            verify(item("glanceDate").text !== before);
            compare(shownText(), "0:00");
        }

        function test_tick_moves_the_content() {
            show();
            var column = item("glanceColumn");
            var bx = glance.burnInOffset.x, by = glance.burnInOffset.y;
            var x = column.x, y = column.y;
            status({ event: "glanceTick" });
            verify(glance.burnInOffset.x !== bx || glance.burnInOffset.y !== by);
            compare(column.x - x, glance.burnInOffset.x - bx);
            compare(column.y - y, glance.burnInOffset.y - by);
            // A few pixels, never more than a step either way.
            for (var i = 0; i < glance.burnInOffsets.length; i++) {
                status({ event: "glanceTick" });
                verify(Math.abs(glance.burnInOffset.x) <= glance.burnInStep);
                verify(Math.abs(glance.burnInOffset.y) <= glance.burnInStep);
            }
        }

        function test_tick_while_hidden_does_nothing() {
            show();
            status({ event: "displayOn" });
            var shown = glance.shownTime;
            fakeNow = new Date(2026, 11, 13, 11, 0, 0);
            status({ event: "glanceTick" });
            verify(!glance.visible);
            compare(glance.shownTime, shown);
        }

        function test_fallback_timer_only_while_shown() {
            show();
            verify(glance._fallbackTimer.running);
            // 30.0 s to 10:42, plus the grace.
            compare(glance._fallbackTimer.interval, 30000 + glance.fallbackGraceMs);
            status({ event: "displayOff", glance: false });
            verify(!glance._fallbackTimer.running);
        }

        function test_face_is_the_one_picked_in_exhibition() {
            show();
            var face = item("glanceFace");
            function analogShown() {
                verify(face.item !== null);
                return findChild(face.item, "lowPowerFace") !== null;
            }
            // None picked: digital.
            verify(!analogShown());
            compare(face.item.lowPower, true);
            ExhibitionState.lastClockFace = 0;
            verify(analogShown());
            compare(face.item.lowPower, true);
            ExhibitionState.lastClockFace = 1;
            verify(!analogShown());
            ExhibitionState.lastClockFace = 2;
            verify(analogShown());
        }

        function test_analog_face_follows_the_tick() {
            ExhibitionState.lastClockFace = 0;
            show();
            var hand = item("lowPowerMinuteHand");
            compare(hand.transform[0].angle, 41 * 6);
            fakeNow = new Date(2026, 11, 13, 10, 42, 0);
            status({ event: "glanceTick" });
            compare(hand.transform[0].angle, 42 * 6);
            compare(item("lowPowerHourHand").transform[0].angle, 10 * 30 + 42 * 0.5);
        }

        function test_low_power_analog_has_no_seconds_hand_and_no_images() {
            var secondHand = findChild(analog, "secondHand");
            verify(secondHand !== null);
            analog.visible = true;
            verify(!secondHand.visible);
            verify(findChild(analog, "lowPowerFace").visible);
            verify(findChild(analog, "lowPowerHourHand").visible);
            verify(findChild(analog, "lowPowerMinuteHand").visible);
            // No image is drawn: every Image in it is hidden.
            var images = 0;
            function walk(o) {
                if (o.hasOwnProperty("sourceSize") && o.hasOwnProperty("fillMode") && o.visible)
                    images++;
                for (var i = 0; i < o.children.length; i++)
                    walk(o.children[i]);
            }
            walk(analog);
            compare(images, 0);
            analog.visible = false;
        }

        function test_low_power_clocks_have_no_timer_running() {
            analog.timerRunning = true;
            var timers = timersIn(analog);
            verify(timers.length > 0);
            for (var i = 0; i < timers.length; i++)
                verify(!timers[i].running);
            analog.timerRunning = false;
        }

        function test_exhibition_faces_unchanged() {
            // Without lowPower the faces are what they were.
            compare(findChild(exhibitionAnalog, "lowPowerFace").visible, false);
            exhibitionAnalog.visible = true;
            verify(findChild(exhibitionAnalog, "secondHand").visible);
            exhibitionAnalog.visible = false;
            exhibitionDigital.visible = true;
            verify(!findChild(exhibitionDigital, "lowPowerTime").visible);
            exhibitionDigital.visible = false;
            exhibitionAnalog.timerRunning = true;
            var timers = timersIn(exhibitionAnalog);
            verify(timers[0].running);
            exhibitionAnalog.timerRunning = false;
        }

        function test_twelve_hour_digits() {
            show();
            var face = item("glanceFace").item;
            fakeNow = new Date(2026, 11, 13, 13, 5, 0);
            status({ event: "glanceTick" });
            compare(shownText(), "13:05");
            face.twelveHour = true;
            compare(shownText(), "1:05 PM");
            fakeNow = new Date(2026, 11, 13, 0, 7, 0);
            status({ event: "glanceTick" });
            compare(shownText(), "12:07 AM");
        }

        function test_an_icon_per_application() {
            show();
            notifications.append({ appKey: "a", iconKey: "a\n", window: null, notifObject: null });
            notifications.append({ appKey: "a", iconKey: "a\n", window: null, notifObject: null });
            notifications.append({ appKey: "b", iconKey: "b\n", window: null, notifObject: null });
            var row = item("glanceNotificationIcons");
            verify(row.visible);
            var shown = 0;
            for (var i = 0; i < row.children.length; i++)
                if (row.children[i].hasOwnProperty("fillMode") && row.children[i].visible)
                    shown++;
            compare(shown, 2);
        }

        function test_no_icons_when_alerts_are_hidden_when_locked() {
            show();
            notifications.append({ appKey: "a", iconKey: "a\n", window: null, notifObject: null });
            var content = item("glanceContent");
            content.showNotifications = false;
            verify(!item("glanceNotificationIcons").visible);
            content.showNotifications = true;
        }

        function test_battery() {
            show();
            var battery = item("glanceBattery");
            tryVerify(function () { return battery.visible; });
            verify(/^[0-9]+%$/.test(battery.text));
            // Silent: the status bar's plays the charged sound.
            compare(item("glanceBatteryService").playChargedSound, false);
            verify(item("glanceBatteryIcon").source.toString().indexOf("statusbar/battery/battery-") >= 0);
            compare(glance.batteryIconFor(5, false).slice(-13), "battery-5.png");
            compare(glance.batteryIconFor(5, true).slice(-22), "battery-charging-5.png");
            compare(glance.batteryIconFor(12, true).slice(-19), "battery-charged.png");
            compare(glance.batteryIconFor(-1, false).slice(-17), "battery-error.png");
        }

        function test_a_face_swiped_to_in_exhibition_is_remembered() {
            ExhibitionState.lastClockFace = -1;
            // Opening on the first face is not picking it.
            compare(ExhibitionState.lastClockFace, -1);
            var list = findChild(clocks, "clocksList");
            mouseDrag(clocks, 250, 150, -200, 0, Qt.LeftButton, Qt.NoModifier, 50);
            tryCompare(list, "moving", false);
            tryCompare(ExhibitionState, "lastClockFace", 1);
        }
    }
}
