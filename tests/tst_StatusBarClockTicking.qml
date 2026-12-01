import QtQuick 2.0
import QtTest 1.0

import "../qml/StatusBar"
import "../qml/StatusBar/SystemMenu"
import "../qml/AppTweaks"

/*
 * The status bar clock updates once a minute, just after the minute changes,
 * and not while the display is off, when the device may suspend under it.
 * Back on, it is brought up to date at once. The system menu's date updates
 * when the menu opens, and at midnight while it stays open, not every 30 s
 * whether open or not. Run against luneos-components' mocks.
 */
Item {
    width: 720
    height: 720

    TweaksClock {
        id: clock
        width: 200; height: 40
        property int triggers: 0
        onTriggered: triggers++
    }

    Item {
        id: menu
        visible: false
        DateElement { id: date; width: 300 }
    }

    TestCase {
        name: "StatusBarClockTicking"
        when: windowShown

        function msLeftInMinute() {
            var now = new Date();
            return 60000 - (now.getSeconds() * 1000 + now.getMilliseconds());
        }
        function init() {
            clock.ticking = true;
            clock.timeFormat = "HH24";
        }

        function test_waits_for_the_next_minute() {
            var t = clock._clockTimer;
            verify(t.running);
            verify(!t.repeat);
            verify(Math.abs(t.interval - msLeftInMinute()) < 1000,
                   "interval " + t.interval + ", " + msLeftInMinute() + " ms left");
        }

        function test_stops_with_the_display_off() {
            clock.ticking = false;
            verify(!clock._clockTimer.running);
        }

        function test_catches_up_and_tells_the_lock_screen_when_back_on() {
            clock.ticking = false;
            var before = clock.triggers;
            clock.ticking = true;
            verify(clock._clockTimer.running);
            compare(clock.triggers, before + 1);
        }

        function test_shows_the_time_before_any_tick() {
            clock.timeFormat = "HH12";
            var shown = Qt.formatTime(new Date(), "h:mm AP");
            var found = false;
            for (var i = 0; i < clock.children.length; i++)
                if (clock.children[i].text === shown)
                    found = true;
            verify(found, "the clock does not read " + shown);
        }

        function test_menu_date_sleeps_while_the_menu_is_closed() {
            verify(!date.visible);
            verify(!date._updateTimer.running);
        }

        function test_menu_date_waits_for_midnight_while_open() {
            menu.visible = true;
            var t = date._updateTimer;
            verify(t.running);
            var now = new Date();
            var midnight = new Date(now.getFullYear(), now.getMonth(), now.getDate() + 1);
            verify(Math.abs(t.interval - (midnight - now)) < 1000, "interval " + t.interval);
            menu.visible = false;
            verify(!t.running);
        }
    }
}
