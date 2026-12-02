import QtQuick 2.0
import QtTest 1.0

import "../qml/WindowManager"

/*
 * The legacy gesture area's swipe down started on the screen: a finger put
 * down there and lifted in the gesture area, more than 10 px lower and
 * having moved more down than sideways (CheckDownGesture in hidd's
 * libhidtouchpanel). The card shell only saw one that started in its strip.
 */
TestCase {
    id: testCase
    name: "SwipeDownIntoGestureArea"
    width: 480
    height: 800
    visible: true
    when: windowShown

    // Drags reach a Flickable only under an Item root, not the TestCase.
    Item {
        id: root
        width: 480
        height: 800

        // What a card is: something the finger drags around meanwhile.
        Flickable {
            id: flickable
            width: 480
            height: 760
            contentHeight: 760
            flickableDirection: Flickable.VerticalFlick
            boundsBehavior: Flickable.DragOverBounds
            property int lifts: 0
            property bool comingInAtLift: false
            onDraggingChanged: {
                if (!dragging) {
                    lifts++;
                    comingInAtLift = watcher.comingIn;
                }
            }
            MouseArea {
                id: mouseArea
                width: 480
                height: 760
                property int presses: 0
                property int clicks: 0
                onPressed: presses++
                onClicked: clicks++
            }
        }

        Item {
            id: gestureArea
            y: 760
            width: 480
            height: 40
        }

        SwipeDownIntoGestureArea {
            id: watcher
            anchors.fill: parent
            gestureArea: gestureArea
        }
    }

    SignalSpy { id: swipes; target: watcher; signalName: "swipeDown" }

    function init() {
        swipes.clear();
        flickable.lifts = 0;
        flickable.comingInAtLift = false;
        mouseArea.presses = 0;
        mouseArea.clicks = 0;
        gestureArea.visible = true;
        tryCompare(watcher, "comingIn", false);
    }

    function swipe(x0, y0, x1, y1) {
        mousePress(root, x0, y0);
        for (var i = 1; i <= 8; ++i) {
            mouseMove(root, x0 + (x1 - x0) * i / 8, y0 + (y1 - y0) * i / 8);
            wait(20);
        }
        mouseRelease(root, x1, y1, Qt.LeftButton, Qt.NoModifier, 300);
    }

    function test_from_the_screen_into_the_area_is_a_swipe_down() {
        swipe(240, 400, 240, 780);
        compare(swipes.count, 1);
    }

    function test_the_finger_still_does_what_it_did_on_the_screen() {
        swipe(240, 400, 240, 780);
        compare(mouseArea.presses, 1, "the press did not reach what is under the watcher");
        compare(flickable.lifts, 1, "the drag did not reach what is under the watcher");
    }

    function test_what_is_under_it_sees_the_swipe_down_coming_at_the_lift() {
        swipe(240, 400, 240, 780);
        verify(flickable.comingInAtLift, "comingIn was over before the drag under it ended");
        tryCompare(watcher, "comingIn", false);
    }

    function test_coming_in_only_while_the_finger_is_in_the_area() {
        mousePress(root, 240, 400);
        mouseMove(root, 240, 600);
        wait(20);
        compare(watcher.comingIn, false);
        mouseMove(root, 240, 780);
        wait(20);
        compare(watcher.comingIn, true);
        mouseMove(root, 240, 700);
        wait(20);
        compare(watcher.comingIn, false);
        mouseRelease(root, 240, 700, Qt.LeftButton, Qt.NoModifier, 300);
        compare(swipes.count, 0);
    }

    function test_a_tap_still_reaches_what_is_under_it() {
        mouseClick(root, 240, 400);
        compare(mouseArea.clicks, 1);
        compare(swipes.count, 0);
    }

    function test_lifted_above_the_area_is_not_one() {
        swipe(240, 400, 240, 750);
        compare(swipes.count, 0);
    }

    function test_started_in_the_area_is_the_area_s_own() {
        swipe(240, 765, 240, 795);
        compare(swipes.count, 0);
    }

    function test_more_sideways_than_down_is_not_one() {
        swipe(40, 600, 400, 780);
        compare(swipes.count, 0);
    }

    function test_no_more_than_10_px_of_a_pre3_is_not_one() {
        var d = watcher.minDistance;
        swipe(240, 760 - d / 2, 240, 760 + d / 2);
        compare(swipes.count, 0);
        swipe(240, 755 - d, 240, 765);
        compare(swipes.count, 1);
    }

    function test_nothing_while_the_area_is_hidden() {
        gestureArea.visible = false;
        swipe(240, 400, 240, 780);
        compare(swipes.count, 0);
    }
}
