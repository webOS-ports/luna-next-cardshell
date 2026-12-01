import QtQuick 2.0
import QtTest 1.0

import "../qml/LockScreen"

/*
 * The lock screen clock hides a leading zero ("9:41", not "09:41"). Whether the
 * first digit shows has to follow the time as it changes: it used to be a
 * binding on new Date(), which QML evaluates once, so a shell started at 09:xx
 * still hid the digit in the afternoon and showed 15:xx as "5:xx" (Q25).
 */
Item {
    width: 720
    height: 720

    Clock { id: clock }

    TestCase {
        name: "LockScreenClockDigit"
        when: windowShown

        function firstImage() {
            for (var i = 0; i < clock.children.length; i++) {
                var row = clock.children[i];
                if (row.children.length === 5 && row.children[0].hasOwnProperty("fillMode"))
                    return row.children[0];
            }
            return null;
        }

        function test_follows_the_current_time() {
            clock.timeFormat = "HH24";
            clock.timeChanged();
            var digit = Qt.formatTime(new Date(), "hh:mm").substring(0, 1);
            compare(clock.firstDigit, digit);
            compare(firstImage().visible, digit !== "0");
        }

        function test_shows_the_digit_once_the_hour_passes_ten() {
            clock.firstDigit = "0";
            compare(firstImage().visible, false);
            clock.firstDigit = "1";
            compare(firstImage().visible, true);
        }

        function test_hides_the_digit_once_the_hour_drops_below_ten() {
            clock.firstDigit = "2";
            compare(firstImage().visible, true);
            clock.firstDigit = "0";
            compare(firstImage().visible, false);
        }
    }
}
