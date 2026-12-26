import QtQuick 2.0
import QtTest 1.0

import "../qml/LaunchBar"

/*
 * The launcher's pages move as webOS's did (LunaCE dimensionslauncher.cpp):
 * a tap on a tab gets to its page in 250 ms InQuad, a drag let go of slowly
 * settles on the nearest page in the same, and a flick goes exactly one
 * page from where the drag started, however hard it is - not wherever Qt's
 * flick physics would have carried it.
 */
Item {
    id: root
    width: 800; height: 600

    FullLauncher {
        id: launcher
        width: 800; height: 600
    }

    TestCase {
        name: "LauncherPaging"
        when: windowShown

        property var pages: null

        function find(item, name) {
            if (item.objectName === name)
                return item;
            for (var i = 0; i < item.children.length; ++i) {
                var found = find(item.children[i], name);
                if (found)
                    return found;
            }
            return null;
        }

        // until the pages rest on a page, whichever
        function settle() {
            tryVerify(function() {
                var p = (pages.contentX - pages.originX) / pages.width;
                return !pages.dragging && Math.abs(p - Math.round(p)) < 0.001;
            }, 3000);
            wait(100);
        }

        function initTestCase() {
            launcher.state = "visible";
            tryVerify(function() { return launcher.mapToItem(root, 0, 0).y === 0 && launcher.visible; }, 2000);
            pages = find(launcher, "tabContentList");
            verify(pages, "the launcher's page list");
            verify(pages.count >= 3, "at least three tabs, has " + pages.count);
        }

        function init() {
            pages.goToPage(0, 0, Easing.Linear);
            compare(pages.contentX, pages.pageX(0));
        }

        function test_tab_tap_eases_in() {
            pages.currentIndex = 2;
            // InQuad: a quarter of the way at half time, nowhere near half
            wait(110);
            var part = (pages.contentX - pages.pageX(0)) / (pages.pageX(2) - pages.pageX(0));
            verify(part > 0 && part < 0.45, "eased in, at " + part + " after 110 ms");
            tryCompare(pages, "contentX", pages.pageX(2), 400);
        }

        function slowDrag(dx) {
            var y = pages.height / 2, x = dx < 0 ? pages.width * 0.9 : pages.width * 0.1;
            mousePress(pages, x, y);
            var steps = 20;
            for (var i = 1; i <= steps; ++i) {
                mouseMove(pages, x + dx * i / steps, y, 30);
            }
            // come to rest before letting go: no flick. QtTest's event times
            // only advance by the delays given to its mouse calls.
            mouseMove(pages, x + dx, y, 250);
            mouseMove(pages, x + dx, y, 250);
            mouseRelease(pages, x + dx, y, Qt.LeftButton, Qt.NoModifier, 50);
        }

        function test_short_slow_drag_goes_back() {
            slowDrag(-pages.width * 0.3);
            settle();
            compare(pages.currentIndex, 0);
            compare(pages.contentX, pages.pageX(0));
        }

        function test_long_slow_drag_goes_on() {
            slowDrag(-pages.width * 0.6);
            settle();
            compare(pages.currentIndex, 1);
            compare(pages.contentX, pages.pageX(1));
        }

        function test_hard_flick_goes_one_page() {
            var y = pages.height / 2;
            mousePress(pages, pages.width * 0.95, y);
            for (var i = 1; i <= 6; ++i) {
                mouseMove(pages, pages.width * (0.95 - 0.15 * i), y, 8);
                wait(8);
            }
            mouseRelease(pages, pages.width * 0.05, y, Qt.LeftButton, Qt.NoModifier, 8);
            settle();
            compare(pages.currentIndex, 1);
            compare(pages.contentX, pages.pageX(1));
        }

        // A swipe at an ordinary speed, short of half a page, is a flick on
        // webOS (over 500 TouchPad px a second); it used to need three times
        // that and bounced back
        function test_moderate_swipe_goes_one_page() {
            var y = pages.height / 2;
            mousePress(pages, pages.width * 0.6, y);
            for (var i = 1; i <= 5; ++i) {
                mouseMove(pages, pages.width * (0.6 - 0.05 * i), y, 30);
                wait(30);
            }
            mouseRelease(pages, pages.width * 0.35, y, Qt.LeftButton, Qt.NoModifier, 30);
            settle();
            compare(pages.currentIndex, 1);
            compare(pages.contentX, pages.pageX(1));
        }

        function test_short_flick_still_goes_one_page() {
            var y = pages.height / 2;
            mousePress(pages, pages.width * 0.6, y);
            for (var i = 1; i <= 4; ++i) {
                mouseMove(pages, pages.width * (0.6 - 0.04 * i), y, 8);
                wait(8);
            }
            mouseRelease(pages, pages.width * 0.44, y, Qt.LeftButton, Qt.NoModifier, 8);
            settle();
            compare(pages.currentIndex, 1);
        }
    }
}
