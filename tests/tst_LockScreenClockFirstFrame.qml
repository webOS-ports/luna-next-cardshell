import QtQuick 2.0
import QtTest 1.0

import "../qml/LockScreen"

/*
 * What the lock screen draws while the shell believes the display is off.
 * The panel can show a frame before the shell hears that the display is on
 * again; the clock stopped updating when it went off, so that frame must
 * not show the digits it stopped at. Once the shell hears it is on, the
 * digits are back and show the time of that moment. A dimmed screen keeps
 * them. Run against luneos-components' mocks.
 */
Item {
    id: top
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

    // Grabs come back black where nothing is drawn, and the digits are
    // light: a coloured backdrop keeps "not drawn" apart from both.
    Rectangle { anchors.fill: parent; color: "#204080" }

    LockScreen {
        id: lockScreen
        anchors.fill: parent
        windowManagerInstance: windowManager
    }

    TestCase {
        name: "LockScreenClockFirstFrame"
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
        // The digits the clock stopped at, as if the display went off at d:dd.
        function stopAt(d) {
            var c = clock();
            var url = c.screenLockImagePrefix + d + c.screenLockImageSuffix;
            c.firstDigit = "" + d;
            c.firstImageUrl = url;
            c.secondImageUrl = url;
            c.fourthImageUrl = url;
            c.fifthImageUrl = url;
        }
        // The frame the panel would show right now.
        function frame() {
            waitForRendering(top, 500);
            return grabImage(top);
        }

        function init() {
            lockScreen.locked = true;
            lockScreen.state = "pad";
            displayStatus({ returnValue: true, state: "on" });
        }

        // The grab does tell two times apart, or the tests below prove nothing.
        function test_a_lit_screen_shows_the_digits() {
            stopAt(1);
            var one = frame();
            stopAt(8);
            var eight = frame();
            verify(!one.equals(eight), "the grab does not show the digits at all");
        }

        function test_no_stale_time_in_a_frame_drawn_before_display_on() {
            displayStatus({ returnValue: true, event: "displayOff" });
            stopAt(1);
            var one = frame();
            stopAt(8);
            var eight = frame();
            verify(one.equals(eight), "the time the screen went off at is drawn");
        }

        function test_the_digits_are_back_with_the_display() {
            displayStatus({ returnValue: true, event: "displayOff" });
            stopAt(8);
            var off = frame();
            displayStatus({ returnValue: true, event: "displayOn" });
            var on = frame();
            verify(!off.equals(on), "no digits once the display is on");
            compare(clock().firstDigit, Qt.formatTime(new Date(),
                    clock().timeFormat === "HH24" ? "hh:mm" : "hh:mm AP").substring(0, 1));
        }

        function test_a_dimmed_screen_keeps_the_digits() {
            displayStatus({ returnValue: true, event: "displayDimmed" });
            stopAt(1);
            var one = frame();
            stopAt(8);
            var eight = frame();
            verify(!one.equals(eight), "a dimmed screen lost its digits");
        }

        // Nothing may run to hide or show them: the clock is hidden to save
        // wakeups, and an animation would be frames drawn for no one.
        function test_hiding_them_starts_no_timer() {
            displayStatus({ returnValue: true, event: "displayOff" });
            verify(!clock()._minuteTimer.running);
            var one = frame();
            wait(300);
            verify(one.equals(frame()), "the lock screen still changes with the display off");
        }
    }
}
