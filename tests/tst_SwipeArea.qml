import QtQuick 2.0
import QtTest 1.0
import LunaNext.Common 0.1

import "../qml/Utils"
import "../qml/WindowManager"

/*
 * The gesture area's input (SwipeArea): a quick swipe is a swipe and nothing
 * else, and a tap is a tap. LunaGestureArea turns tapped() into tapGesture(),
 * which flips the current card between maximized and carded, so a swipe that
 * also counted as a tap would do both.
 *
 * An Item is the root, not the TestCase: with the TestCase as the root, no
 * mouse event reaches the area.
 */
Item {
    id: root
    width: 600; height: 200

    SwipeArea {
        id: area
        x: 0; y: 100
        width: 600; height: 100
    }

    // The shell's gesture area, which hands the tap on as tapGesture().
    LunaGestureArea {
        id: gestureArea
        x: 0; y: 0
        width: 600; height: 90
    }

    TestCase {
        name: "SwipeArea"
        when: windowShown

        SignalSpy { id: taps; target: area; signalName: "tapped" }
        SignalSpy { id: rights; target: area; signalName: "swipeRightGesture" }
        SignalSpy { id: lefts; target: area; signalName: "swipeLeftGesture" }
        SignalSpy { id: ups; target: area; signalName: "swipeUpGesture" }
        SignalSpy { id: downs; target: area; signalName: "swipeDownGesture" }
        SignalSpy { id: cancels; target: area; signalName: "swipeCanceled" }
        SignalSpy { id: gestureTaps; target: gestureArea; signalName: "tapGesture" }
        SignalSpy { id: gestureRights; target: gestureArea; signalName: "swipeRightGesture" }

        function init() {
            taps.clear();
            rights.clear();
            lefts.clear();
            gestureTaps.clear();
            gestureRights.clear();
            ups.clear();
            downs.clear();
            cancels.clear();
        }

        // webOS 2.2.4's gesture area, in Pre3 pixels
        readonly property real px: Units.gu(1) / 10

        // From the middle of the area by (dx, dy) Pre3 pixels, in `ms`
        function stroke(dx, dy, ms) {
            var x = 300, y = 50, steps = 6;
            mousePress(area, x, y);
            for (var i = 1; i <= steps; ++i)
                mouseMove(area, x + dx * px * i / steps, y + dy * px * i / steps, ms / steps, Qt.LeftButton);
            mouseRelease(area, x + dx * px, y + dy * px, Qt.LeftButton, Qt.NoModifier, 10);
        }

        function counts() {
            return "tap " + taps.count + " up " + ups.count + " down " + downs.count + " left " + lefts.count
                    + " right " + rights.count + " none " + cancels.count;
        }

        // The distance counts, not the speed: a slow 37 px with a pause at
        // the end is a swipe, a quick 33 px none.
        function test_a_swipe_is_35_px_across_at_any_speed_data() {
            return [
                { tag: "slow left", dx: -37, ms: 1200, gives: "tap 0 up 0 down 0 left 1 right 0 none 0" },
                { tag: "slow right", dx: 37, ms: 1200, gives: "tap 0 up 0 down 0 left 0 right 1 none 0" },
                { tag: "quick short left", dx: -33, ms: 30, gives: "tap 0 up 0 down 0 left 0 right 0 none 1" },
                { tag: "quick short right", dx: 33, ms: 30, gives: "tap 0 up 0 down 0 left 0 right 0 none 1" }
            ];
        }

        function test_a_swipe_is_35_px_across_at_any_speed(data) {
            stroke(data.dx, 0, data.ms);
            if (data.ms > 300)
                wait(300);
            compare(counts(), data.gives);
        }

        // Up is the finger lifted 27 px above the area, however it got there
        function test_up_is_leaving_the_area_by_27_px_data() {
            var top = -50 / (Units.gu(1) / 10);  // the area's top, from the press
            return [
                { tag: "past", dy: top - 29, gives: "tap 0 up 1 down 0 left 0 right 0 none 0" },
                { tag: "short", dy: top - 25, gives: "tap 0 up 0 down 0 left 0 right 0 none 1" },
                { tag: "slow", dy: top - 29, ms: 1200, gives: "tap 0 up 1 down 0 left 0 right 0 none 0" }
            ];
        }

        function test_up_is_leaving_the_area_by_27_px(data) {
            stroke(0, data.dy, data.ms || 60);
            compare(counts(), data.gives);
        }

        function test_down_is_10_px_data() {
            return [
                { tag: "down", dx: 0, dy: 13, gives: "tap 0 up 0 down 1 left 0 right 0 none 0" },
                { tag: "more across than down", dx: 15, dy: 13, gives: "tap 0 up 0 down 0 left 0 right 0 none 1" }
            ];
        }

        function test_down_is_10_px(data) {
            stroke(data.dx, data.dy, 60);
            compare(counts(), data.gives);
        }

        // A finger that stays within 12 px taps; one that goes further does
        // not, even if it comes back
        function test_a_tap_stays_within_12_px() {
            stroke(10, 0, 60);
            compare(counts(), "tap 1 up 0 down 0 left 0 right 0 none 0");
            init();
            var x = 300, y = 50;
            mousePress(area, x, y);
            mouseMove(area, x + 14 * px, y, 20, Qt.LeftButton);
            mouseMove(area, x, y, 20, Qt.LeftButton);
            mouseRelease(area, x, y, Qt.LeftButton, Qt.NoModifier, 10);
            compare(counts(), "tap 0 up 0 down 0 left 0 right 0 none 1");
        }

        function quickSwipe(dx) {
            var x = 300, y = 50, steps = 6;
            mousePress(area, x, y);
            for (var i = 1; i <= steps; ++i)
                mouseMove(area, x + dx * i / steps, y, 10, Qt.LeftButton);
            mouseRelease(area, x + dx, y, Qt.LeftButton, Qt.NoModifier, 10);
        }

        function test_swipeRightIsNotATap() {
            quickSwipe(200);
            compare(rights.count, 1);
            compare(taps.count, 0);
        }

        function test_swipeLeftIsNotATap() {
            quickSwipe(-200);
            compare(lefts.count, 1);
            compare(taps.count, 0);
        }

        function test_gestureAreaTap() {
            mouseClick(gestureArea, 300, 45);
            compare(gestureTaps.count, 1);
        }

        function test_gestureAreaSwipeIsNoTap() {
            var x = 300, y = 45;
            mousePress(gestureArea, x, y);
            for (var i = 1; i <= 6; ++i)
                mouseMove(gestureArea, x + 200 * i / 6, y, 10, Qt.LeftButton);
            mouseRelease(gestureArea, x + 200, y, Qt.LeftButton, Qt.NoModifier, 10);
            compare(gestureRights.count, 1);
            compare(gestureTaps.count, 0);
        }

        function test_tapIsATap() {
            mouseClick(area, 300, 50);
            compare(taps.count, 1);
            compare(rights.count + lefts.count, 0);
        }
    }
}
