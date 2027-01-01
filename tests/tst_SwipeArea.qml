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
    width: 600; height: 400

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

    // Another, with room above it for a quick launch
    LunaGestureArea {
        id: qlGestureArea
        x: 0; y: 300
        width: 600; height: 100
    }

    Component {
        id: freshGestureArea
        LunaGestureArea { width: 600; height: 100 }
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
        SignalSpy { id: qlStarts; target: area; signalName: "quickLaunchStarted" }
        SignalSpy { id: qlMoves; target: area; signalName: "quickLaunchMoved" }
        SignalSpy { id: qlEnds; target: area; signalName: "quickLaunchEnded" }
        SignalSpy { id: areaHolds; target: area; signalName: "pressAndHoldGesture" }
        SignalSpy { id: gestureHolds; target: gestureArea; signalName: "pressAndHoldGesture" }
        SignalSpy { id: gestureTaps; target: gestureArea; signalName: "tapGesture" }
        SignalSpy { id: gestureRights; target: gestureArea; signalName: "swipeRightGesture" }
        SignalSpy { id: gaStarts; target: qlGestureArea; signalName: "quickLaunchStarted" }
        SignalSpy { id: gaMoves; target: qlGestureArea; signalName: "quickLaunchMoved" }
        SignalSpy { id: gaEnds; target: qlGestureArea; signalName: "quickLaunchEnded" }
        SignalSpy { id: gaUps; target: qlGestureArea; signalName: "swipeUpGesture" }

        function init() {
            taps.clear();
            rights.clear();
            lefts.clear();
            gestureTaps.clear();
            gestureRights.clear();
            ups.clear();
            downs.clear();
            cancels.clear();
            qlStarts.clear();
            qlMoves.clear();
            qlEnds.clear();
            area.quickLaunchEnabled = true;
            gaStarts.clear();
            gaMoves.clear();
            gaEnds.clear();
            gaUps.clear();
        }

        // A test that failed half way leaves no finger down for the next
        function cleanup() {
            if (area.pressed)
                mouseRelease(area, 300, 50);
            if (qlGestureArea.quickLaunching)
                mouseRelease(qlGestureArea, 300, 50);
            qlGestureArea.quickLaunchEnabled = false;
        }

        // Up 40 Pre3 px past the gesture area's top, held still for holdMs
        function gestureAreaUpAndHold(holdMs) {
            var x = 300, y = 50, dy = -50 - 40 * px;
            mousePress(qlGestureArea, x, y);
            for (var i = 1; i <= 10; ++i)
                mouseMove(qlGestureArea, x, y + dy * i / 10, 15, Qt.LeftButton);
            wait(holdMs);
            return Qt.point(x, y + dy);
        }

        // The shell's gesture area hands the quick launch on, in the scene's
        // coordinates, when the shell switches it on
        function test_the_gesture_area_hands_the_quick_launch_on() {
            qlGestureArea.quickLaunchEnabled = true;
            var at = gestureAreaUpAndHold(400);
            tryCompare(gaStarts, "count", 1, 400);
            compare(qlGestureArea.quickLaunching, true);
            var scene = qlGestureArea.mapToItem(null, at.x, at.y);
            fuzzyCompare(gaStarts.signalArguments[0][1], scene.y, 1);
            mouseMove(qlGestureArea, at.x - 100, at.y, 16, Qt.LeftButton);
            compare(gaMoves.count, 1);
            fuzzyCompare(gaMoves.signalArguments[0][0], scene.x - 100, 1);
            mouseRelease(qlGestureArea, at.x - 100, at.y, Qt.LeftButton, Qt.NoModifier, 16);
            compare(gaEnds.count, 1);
            compare(gaUps.count, 0, "and no swipe up");
        }

        // Off unless the shell says: the same hold is then the swipe up
        function test_the_gesture_area_has_it_off_by_default() {
            compare(createTemporaryObject(freshGestureArea, root).quickLaunchEnabled, false);
            var at = gestureAreaUpAndHold(700);
            compare(gaStarts.count, 0);
            mouseRelease(qlGestureArea, at.x, at.y, Qt.LeftButton, Qt.NoModifier, 16);
            compare(gaUps.count, 1);
        }

        // ---- a long press ----

        // Letting go of it is a tap as well, unless something takes the hold:
        // under Circle Search that would minimise the app it froze.
        function test_a_long_press_that_is_taken_is_no_tap_data() {
            return [{ tag: "taken", taken: true, taps: 0 }, { tag: "not taken", taken: false, taps: 1 }];
        }
        function test_a_long_press_that_is_taken_is_no_tap(data) {
            gestureArea.holdTaken = data.taken;
            gestureTaps.clear();
            gestureHolds.clear();
            mousePress(gestureArea, 300, 40);
            tryCompare(gestureHolds, "count", 1);
            mouseRelease(gestureArea, 300, 40);
            gestureArea.holdTaken = false;
            compare(gestureTaps.count, data.taps);
        }

        // Nor the quick launch, when the finger then goes up onto the screen
        // and rests there: under Circle Search that is the start of a circle.
        function test_a_long_press_that_is_taken_is_no_quick_launch_data() {
            return [{ tag: "taken", taken: true, starts: 0 }, { tag: "not taken", taken: false, starts: 1 }];
        }
        function test_a_long_press_that_is_taken_is_no_quick_launch(data) {
            area.holdTaken = data.taken;
            areaHolds.clear();
            var x = 300, y = 50, up = (topFromPress() - 40) * px;
            mousePress(area, x, y);
            tryCompare(areaHolds, "count", 1);
            for (var i = 1; i <= 10; ++i)
                mouseMove(area, x, y + up * i / 10, 15, Qt.LeftButton);
            wait(300);
            area.holdTaken = false;
            compare(qlStarts.count, data.starts);
            mouseRelease(area, x, y + up, Qt.LeftButton, Qt.NoModifier, 16);
            compare(qlEnds.count, data.starts);
            compare(counts(), "tap 0 up 0 down 0 left 0 right 0 none 0");
            // and the next touch is its own
            init();
            var at = upAndHold(topFromPress() - 40, 150, 200);
            tryCompare(qlStarts, "count", 1, 400);
            mouseRelease(area, at.x, at.y, Qt.LeftButton, Qt.NoModifier, 16);
        }

        // ---- swipe up and hold: the quick launch wave ----

        // The area's top is 50 px above the press, in Pre3 pixels
        function topFromPress() { return -50 / px; }

        // Up to `dy` Pre3 px from the press in `ms`, then still for `holdMs`
        function upAndHold(dy, ms, holdMs) {
            var x = 300, y = 50, steps = Math.max(1, Math.round(ms / 16));
            mousePress(area, x, y);
            for (var i = 1; i <= steps; ++i)
                mouseMove(area, x, y + dy * px * i / steps, ms / steps, Qt.LeftButton);
            wait(holdMs);
            return Qt.point(x, y + dy * px);
        }

        function test_up_and_held_is_the_quick_launch() {
            var at = upAndHold(topFromPress() - 40, 150, 200);
            // 350 ms since the press: not yet
            compare(qlStarts.count, 0, "before 450 ms");
            tryCompare(qlStarts, "count", 1, 400);
            var scene = area.mapToItem(null, at.x, at.y);
            fuzzyCompare(qlStarts.signalArguments[0][0], scene.x, 1);
            fuzzyCompare(qlStarts.signalArguments[0][1], scene.y, 1);
            // the finger goes on along it, and lifts: the wave's, nothing else
            mouseMove(area, at.x - 100, at.y, 16, Qt.LeftButton);
            compare(qlMoves.count, 1);
            fuzzyCompare(qlMoves.signalArguments[0][0], scene.x - 100, 1);
            mouseRelease(area, at.x - 100, at.y, Qt.LeftButton, Qt.NoModifier, 16);
            compare(qlEnds.count, 1);
            compare(counts(), "tap 0 up 0 down 0 left 0 right 0 none 0");
        }

        function test_not_while_it_still_moves() {
            var x = 300, y = 50, top = topFromPress() - 40;
            mousePress(area, x, y);
            // up past the line, then on up at 400 px/s for 600 ms
            mouseMove(area, x, y + top * px, 100, Qt.LeftButton);
            for (var i = 1; i <= 30; ++i)
                mouseMove(area, x, y + (top - i * 8) * px, 20, Qt.LeftButton);
            compare(qlStarts.count, 0, "it moved on up");
            // stopped: now it is the wave
            tryCompare(qlStarts, "count", 1, 300);
            mouseRelease(area, x, y + (top - 240) * px, Qt.LeftButton, Qt.NoModifier, 16);
        }

        function test_not_short_of_the_line() {
            var at = upAndHold(topFromPress() - 23, 150, 700);
            compare(qlStarts.count, 0, "23 px above the area");
            mouseRelease(area, at.x, at.y, Qt.LeftButton, Qt.NoModifier, 16);
            compare(qlEnds.count, 0);
        }

        function test_a_quick_swipe_up_is_still_up() {
            stroke(0, topFromPress() - 40, 120);
            compare(qlStarts.count, 0);
            compare(counts(), "tap 0 up 1 down 0 left 0 right 0 none 0");
        }

        function test_not_unless_enabled() {
            area.quickLaunchEnabled = false;
            var at = upAndHold(topFromPress() - 40, 150, 700);
            compare(qlStarts.count, 0);
            mouseRelease(area, at.x, at.y, Qt.LeftButton, Qt.NoModifier, 16);
            compare(counts(), "tap 0 up 1 down 0 left 0 right 0 none 0");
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
            // the distance alone: slow and held up there, it is the wave
            area.quickLaunchEnabled = false;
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
