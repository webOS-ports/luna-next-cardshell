import QtQuick 2.0
import QtTest 1.0

import "../qml/Utils"

/*
 * The wave launcher's trigger (EdgeSwipeUp): a finger down at the left or
 * right edge, 30 px up from there, at most 60 degrees from straight up. Until then the touch stays with what is under it -
 * here a MouseArea standing in for an application - which gets a cancel only
 * once it has counted.
 */
Item {
    id: root
    width: 600; height: 400

    MouseArea {
        id: app
        anchors.fill: parent
        property int presses: 0
        property int drags: 0
        property int releases: 0
        property int aborts: 0
        onPressed: presses++
        onPositionChanged: drags++
        onReleased: releases++
        onCanceled: aborts++
    }

    // The launcher's grid: takes the touch on its own way up, at its own
    // drag threshold, before the edge has counted
    GridView {
        id: grid
        anchors.fill: parent
        visible: false
        model: 40
        cellWidth: 150; cellHeight: 100
        delegate: Rectangle { width: 140; height: 90; color: "grey" }
    }

    EdgeSwipeUp {
        id: edges
        anchors.fill: parent
        border: 30
        distance: 30
    }

    TestCase {
        name: "EdgeSwipeUp"
        when: windowShown

        SignalSpy { id: starts; target: edges; signalName: "started" }
        SignalSpy { id: moves; target: edges; signalName: "moved" }
        SignalSpy { id: ends; target: edges; signalName: "ended" }
        SignalSpy { id: cancels; target: edges; signalName: "canceled" }

        // A finger a failed test left down, lifted for the next
        property var held: null
        function cleanup() {
            if (held) {
                held.release(0, root, 300, 200).commit();
                held = null;
            }
        }

        function init() {
            grid.visible = false;
            grid.contentY = 0;
            edges.enabled = true;
            edges.border = 30;
            starts.clear(); moves.clear(); ends.clear(); cancels.clear();
            app.presses = 0; app.drags = 0; app.releases = 0; app.aborts = 0;
        }

        // A finger from (x0, y0) to (x1, y1) in `steps` moves; lifted unless `hold`
        function stroke(x0, y0, x1, y1, steps, hold) {
            var t = touchEvent(root);
            t.press(0, root, x0, y0).commit();
            for (var i = 1; i <= steps; ++i) {
                wait(10);
                t.move(0, root, x0 + (x1 - x0) * i / steps, y0 + (y1 - y0) * i / steps).commit();
            }
            if (!hold)
                t.release(0, root, x1, y1).commit();
            return t;
        }

        function test_up_the_left_edge() {
            var t = stroke(10, 350, 12, 300, 10, true);
            held = t;
            compare(starts.count, 1, "50 px up at the edge");
            compare(app.aborts, 1, "the touch is taken from what had it");
            wait(10);
            t.move(0, root, 200, 250).commit();
            // it follows the finger away from the edge (a move can be held
            // for the next frame)
            var scene = root.mapToItem(null, 200, 250);
            tryVerify(function() { return moves.count >= 1 && Math.abs(moves.signalArguments[moves.count - 1][0] - scene.x) <= 1; }, 500);
            var last = moves.signalArguments[moves.count - 1];
            fuzzyCompare(last[0], scene.x, 1);
            fuzzyCompare(last[1], scene.y, 1);
            wait(10);
            t.release(0, root, 200, 250).commit();
            held = null;
            compare(ends.count, 1);
            fuzzyCompare(ends.signalArguments[0][0], scene.x, 1);
            compare(app.releases, 0);
        }

        // Over a Flickable of the shell's own that took the touch first, it
        // still follows the finger to the end
        function test_up_the_edge_over_the_launcher() {
            grid.visible = true;
            var t = stroke(10, 350, 10, 200, 15, true);
            held = t;
            verify(grid.dragging, "the grid had it first");
            compare(starts.count, 1);
            wait(10);
            t.move(0, root, 150, 220).commit();
            var scene = root.mapToItem(null, 150, 220);
            tryVerify(function() { return moves.count >= 1 && Math.abs(moves.signalArguments[moves.count - 1][0] - scene.x) <= 1; }, 500);
            wait(10);
            t.release(0, root, 150, 220).commit();
            held = null;
            compare(ends.count, 1);
            fuzzyCompare(ends.signalArguments[0][0], scene.x, 1);
        }

        function test_up_the_right_edge() {
            stroke(590, 350, 588, 300, 10);
            compare(starts.count, 1);
            compare(ends.count, 1);
        }

        // Until it has counted, the application has the touch, all of it
        function test_short_of_it_the_application_keeps_the_touch() {
            stroke(10, 350, 10, 325, 5);
            compare(starts.count, 0, "25 px is short of 30");
            compare(app.presses, 1);
            verify(app.drags >= 1);
            compare(app.releases, 1);
            compare(app.aborts, 0);
        }

        // Across, not up
        function test_not_sideways() {
            stroke(10, 350, 200, 340, 10);
            compare(starts.count, 0);
            compare(app.releases, 1);
        }

        // Far more across than up: the application's
        function test_not_too_far_across() {
            stroke(5, 350, 60, 330, 5);
            compare(starts.count, 0, "20 up, 55 across");
            compare(app.releases, 1);
            compare(app.aborts, 0);
        }

        // 60 degrees from straight up from where it went down
        function test_up_to_sixty_degrees() {
            stroke(10, 350, 10 + 69, 310, 1);
            compare(starts.count, 1, "40 up, 69 across: 59.9 degrees");
            stroke(10, 350, 10 + 71, 310, 1);
            compare(starts.count, 1, "40 up, 71 across: 60.6 degrees, not it");
            stroke(590, 350, 590 - 69, 310, 1);
            compare(starts.count, 2, "the same in from the right edge");
        }

        // Not before 30 px up, whatever the angle
        function test_thirty_up() {
            stroke(10, 350, 10, 321, 1);
            compare(starts.count, 0, "29 up");
            stroke(10, 350, 10, 319, 1);
            compare(starts.count, 1, "31 up");
        }

        // Up and in, away from the edge, as a thumb from the corner does
        // (LunaCE wanted it still at the edge): it counts and follows
        function test_up_and_in_as_a_thumb() {
            var t = stroke(15, 380, 250, 130, 12, true);
            held = t;
            compare(starts.count, 1);
            compare(app.aborts, 1);
            var scene = root.mapToItem(null, 250, 130);
            tryVerify(function() { return moves.count >= 1 && Math.abs(moves.signalArguments[moves.count - 1][0] - scene.x) <= 1; }, 500);
            wait(10);
            t.release(0, root, 250, 130).commit();
            held = null;
            compare(ends.count, 1);
        }

        // A thumb from the corner: across first, then curving up. It counts
        // once the whole of it is steep enough, and the application, which
        // had the touch so far, gets a cancel
        function test_across_first_then_up() {
            var t = touchEvent(root);
            held = t;
            t.press(0, root, 10, 350).commit();
            for (var i = 1; i <= 5; ++i) { wait(10); t.move(0, root, 10 + i * 10, 350 - i * 2).commit(); }
            compare(starts.count, 0, "50 across, 10 up: not yet");
            for (i = 1; i <= 10; ++i) { wait(10); t.move(0, root, 60, 340 - i * 10).commit(); }
            wait(10);
            t.release(0, root, 60, 240).commit();
            held = null;
            compare(starts.count, 1, "50 across, 110 up");
            compare(app.aborts, 1);
            compare(ends.count, 1);
        }

        // Across all the way, up a little: the application's to the end
        function test_across_with_a_little_up() {
            stroke(10, 350, 300, 250, 20);
            compare(starts.count, 0, "100 up, 290 across");
            compare(app.aborts, 0);
            compare(app.releases, 1);
        }

        // Pressed further in than the border is not at the edge
        function test_not_pressed_off_the_edge() {
            stroke(40, 350, 40, 250, 10);
            compare(starts.count, 0);
            compare(app.releases, 1);
        }

        // Started away from the edge
        function test_not_from_the_middle() {
            stroke(300, 350, 300, 200, 10);
            compare(starts.count, 0);
        }

        // Down the edge is not it either
        function test_not_down() {
            stroke(10, 100, 10, 200, 10);
            compare(starts.count, 0);
            compare(app.releases, 1);
        }

        // A mouse is left alone, at the edge too
        function test_not_a_mouse() {
            mousePress(root, 10, 350);
            for (var i = 1; i <= 10; ++i)
                mouseMove(root, 10, 350 - i * 10, 10, Qt.LeftButton);
            mouseRelease(root, 10, 250);
            compare(starts.count, 0);
            compare(app.presses, 1);
            compare(app.releases, 1);
        }

        function test_not_when_off() {
            edges.enabled = false;
            stroke(10, 350, 10, 250, 10);
            compare(starts.count, 0);
            compare(app.releases, 1);
        }

        // One that counted on its last move and lifted leaves nothing armed:
        // the next touch at the edge, across, stays the application's
        function test_nothing_left_armed() {
            stroke(10, 350, 10, 315, 1);
            compare(starts.count, 1, "it counted");
            compare(ends.count, 1);
            var aborts = app.aborts, releases = app.releases;
            stroke(10, 350, 200, 350, 10);
            compare(starts.count, 1, "the sideways one is not it");
            compare(app.aborts, aborts, "nor taken");
            compare(app.releases, releases + 1);
        }

        // A second stroke after one that did not count still can
        function test_again_after_one_that_did_not() {
            stroke(10, 350, 10, 340, 3);
            stroke(10, 350, 10, 290, 10);
            compare(starts.count, 1);
        }
    }
}
