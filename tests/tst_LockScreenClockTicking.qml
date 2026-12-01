import QtQuick 2.0
import QtTest 1.0

import "../qml/LockScreen"

/*
 * The lock screen clock updates once a minute, just after the minute
 * changes, and only while it can be seen: not while the display is off,
 * when the device may suspend under it, and not once the lock screen is
 * gone. Seen again, it is brought up to date at once. A dimmed screen
 * still shows it. Run against luneos-components' mocks.
 */
Item {
    width: 720
    height: 720

    Item {
        id: windowManager
        signal switchToDockMode()
        signal switchToMaximize(var window)
        signal switchToFullscreen(var window)
        signal switchToCardView()
        signal switchToLauncherView()
        function switchToLockscreen() {}
    }

    LockScreen {
        id: lockScreen
        anchors.fill: parent
        windowManagerInstance: windowManager
    }

    Clock { id: plainClock; visible: false }

    TestCase {
        name: "LockScreenClockTicking"
        when: windowShown

        function find(item, test) {
            if (test(item))
                return item;
            var lists = [item.children || [], item.resources || []];
            for (var l = 0; l < lists.length; l++)
                for (var i = 0; i < lists[l].length; i++) {
                    var found = find(lists[l][i], test);
                    if (found)
                        return found;
                }
            return null;
        }
        function clock() {
            return find(lockScreen, o => o !== lockScreen && o.hasOwnProperty("ticking")
                                         && o.hasOwnProperty("_minuteTimer"));
        }
        function displayStatus(r) {
            var service = find(lockScreen, o => typeof o.handleDisplayStatus === "function");
            service.handleDisplayStatus({ payload: JSON.stringify(r) });
        }

        function init() {
            lockScreen.locked = true;
            lockScreen.state = "pad";
            displayStatus({ returnValue: true, state: "on" });
        }

        function test_ticks_at_the_padlock() {
            verify(clock().ticking);
            verify(clock()._minuteTimer.running);
        }

        function test_waits_for_the_next_minute() {
            var t = clock()._minuteTimer;
            verify(!t.repeat);
            verify(t.interval > 0 && t.interval <= 60050, "interval " + t.interval);
            var now = new Date();
            var left = 60000 - (now.getSeconds() * 1000 + now.getMilliseconds());
            verify(Math.abs(t.interval - left) < 1000, "interval " + t.interval + ", " + left + " ms left");
        }

        function test_stops_with_the_display_off() {
            displayStatus({ returnValue: true, event: "displayOff" });
            verify(!clock().ticking);
            verify(!clock()._minuteTimer.running);
        }

        function test_keeps_ticking_dimmed() {
            displayStatus({ returnValue: true, event: "displayDimmed" });
            verify(clock().ticking);
            verify(clock()._minuteTimer.running);
            displayStatus({ returnValue: true, state: "dimmed" });
            verify(clock().ticking);
        }

        function test_catches_up_when_the_display_comes_back() {
            displayStatus({ returnValue: true, event: "displayOff" });
            clock().firstDigit = "x";
            displayStatus({ returnValue: true, event: "displayOn" });
            verify(clock()._minuteTimer.running);
            compare(clock().firstDigit, Qt.formatTime(new Date(), "hh:mm").substring(0, 1));
        }

        function test_stops_once_unlocked() {
            lockScreen.state = "none";
            verify(!clock().ticking);
            verify(!clock()._minuteTimer.running);
        }

        function test_stops_for_the_passcode() {
            lockScreen.state = "pin-password";
            verify(!clock()._minuteTimer.running);
        }

        function test_a_hidden_clock_does_not_tick() {
            verify(!plainClock.ticking);
            verify(!plainClock._minuteTimer.running);
            plainClock.visible = true;
            verify(plainClock._minuteTimer.running);
            plainClock.visible = false;
            verify(!plainClock._minuteTimer.running);
        }

        function test_follows_a_new_time_format_at_once() {
            displayStatus({ returnValue: true, event: "displayOff" });
            var c = clock();
            c.timeFormat = "HH24";
            c.firstDigit = "x";
            c.timeFormat = "HH12";
            compare(c.firstDigit, Qt.formatTime(new Date(), "hh:mm AP").substring(0, 1));
            c.timeFormat = "HH24";
        }
    }
}
