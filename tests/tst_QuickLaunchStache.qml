import QtQuick 2.0
import QtTest 1.0

import "../qml/LaunchBar"

/*
 * webOS 2.2.4's quick launch, the "moustache dock" (QuickLaunchStache), on
 * the Pre3's 480x800 so that its numbers are 2.2.4's as they are: the V of
 * the icons, the band over the finger, following and then locking to it,
 * which item is under the finger, and what lifting does.
 */
Item {
    id: root
    width: 480; height: 800

    QuickLaunchStache {
        id: stache
        anchors.fill: parent
        topLimit: 42
        launcherIcon: ""
    }

    TestCase {
        name: "QuickLaunchStache"
        when: windowShown

        SignalSpy { id: launches; target: stache; signalName: "launchApp" }
        SignalSpy { id: toggles; target: stache; signalName: "toggleLauncher" }

        readonly property var apps: [
            { appId: "phone", icon: "", title: "Phone" },
            { appId: "contacts", icon: "", title: "Contacts" },
            { appId: "email", icon: "", title: "Email" },
            { appId: "calendar", icon: "", title: "Calendar" } ]

        function init() {
            stache.cancel();
            tryCompare(stache, "active", false, 1000);
            stache.apps = apps;
            stache.dockWasShown = false;
            launches.clear();
            toggles.clear();
        }

        function named(item, name, out) {
            out = out || [];
            for (var i = 0; i < item.children.length; ++i) {
                var c = item.children[i];
                if (c.objectName === name) out.push(c);
                named(c, name, out);
            }
            return out;
        }
        function icons() { return named(stache, "quickLaunchIcon").sort(function(a, b) { return a.x - b.x; }); }
        function one(name) { return named(stache, name)[0]; }

        // Up at (x, y), followed until the dock has caught the finger: locked
        function lockedAt(x, y) {
            stache.start(x, y);
            for (var i = 0; i < 20 && stache.mode !== 2; ++i) {
                wait(50);
                stache.move(x, y);
            }
            compare(stache.mode, 2, "locked to the finger");
        }

        // ---- what is drawn ----

        // DockWindow::drawDragged: each icon on its own slot, lower by 0.35
        // and smaller (3/4 of 76.8 less 0.128, by 1.5) per px from the band's
        // middle. Over the first slot, d is 0, 89, 178, 267 and 356.
        function test_the_icons_in_a_v() {
            lockedAt(62, 600);
            var top = stache.dockTop, list = icons();
            compare(list.length, 5, "four apps and the launcher");
            var sizes = [85, 72, 60, 46, 34], tops = [52, 83, 114, 145, 176], lefts = [26, 115, 204, 293, 382];
            for (var i = 0; i < 5; ++i) {
                fuzzyCompare(list[i].width, sizes[i], 0.01, "size " + i);
                fuzzyCompare(list[i].y - top, tops[i], 0.01, "top " + i);
                fuzzyCompare(list[i].x, lefts[i], 0.01, "left " + i);
            }
        }

        // The V's point is under the finger, between the end slots' middles
        function test_the_point_follows_the_finger_between_the_ends() {
            lockedAt(240, 600);
            var list = icons();
            fuzzyCompare(list[2].width, 85, 0.01, "the middle one, under the finger");
            fuzzyCompare(list[0].width, 60, 0.01);
            stache.move(5, 600);
            compare(stache.curveX, 62);
            stache.move(475, 600);
            compare(stache.curveX, 418);
            fuzzyCompare(icons()[4].width, 85, 0.01, "the launcher, at the right end");
        }

        // The band: 924x248, at the dock's top + 32, its middle 12 px right of
        // the V's point
        function test_the_band_over_the_finger() {
            lockedAt(300, 600);
            var band = one("quickLaunchBand");
            fuzzyCompare(band.x, 300 + 12 - 462, 0.01);
            fuzzyCompare(band.y, stache.dockTop + 32, 0.01);
            compare(band.width * band.scale, 924);
        }

        // ---- following the finger ----

        // It slides after the finger (150 ms OutCubic) until within 9 px,
        // then is held to it: 54 px above the finger, the dock's middle
        function test_it_follows_then_locks() {
            stache.start(240, 700);
            compare(stache.mode, 1, "not yet caught up");
            verify(stache.dockCentreY > 700 - 54 + 9);
            tryVerify(function() { stache.move(240, 700); return stache.mode === 2; }, 1000);
            stache.move(240, 500);
            compare(stache.dockCentreY, 500 - 54, "held to it at once");
        }

        // No higher than the top of the space below the status bar
        function test_not_above_the_status_bar() {
            lockedAt(240, 600);
            stache.move(240, 50);
            compare(stache.dockCentreY, 42 + 140);
        }

        // Within 50 px of the bottom it does not lock
        function test_no_lock_near_the_bottom() {
            stache.start(240, 760);
            wait(400);
            stache.move(240, 760);
            compare(stache.mode, 1);
        }

        // ---- the item under the finger ----

        // Equal columns, 96 px for five, and only once locked
        function test_the_highlight_by_column() {
            stache.start(100, 600);
            compare(stache.highlight, -1, "not before it has caught up");
            lockedAt(100, 600);
            compare(stache.highlight, 1);
            stache.move(0, 600);
            compare(stache.highlight, 0);
            stache.move(479, 600);
            compare(stache.highlight, 4);
            stache.move(479, 760);
            compare(stache.highlight, -1, "within 50 px of the bottom");
        }

        // The glow over it, at its size, and its name at the dock's top, kept
        // on the screen
        function test_the_glow_and_the_name() {
            lockedAt(150, 600);
            var glow = one("quickLaunchGlow"), label = one("quickLaunchLabel"), icon = icons()[1];
            verify(glow.visible);
            compare(Qt.rect(glow.x, glow.y, glow.width, glow.height), Qt.rect(icon.x, icon.y, icon.width, icon.height));
            verify(label.visible);
            compare(label.children[0].text, "Contacts");
            compare(label.y, stache.dockTop);
            stache.move(5, 600);
            compare(label.children[0].text, "Phone");
            fuzzyCompare(label.x, glow.x + glow.width / 2 - label.width / 2, 0.01, "centred over it");

            // A long name at an end stays on the screen
            var longApps = apps.slice();
            longApps[0] = { appId: "phone", icon: "", title: "Phone, voicemail and call log" };
            stache.apps = longApps;
            verify(label.width / 2 > glow.x + glow.width / 2, "wider than the room left of it");
            compare(label.x, 1);
        }

        // ---- lifting ----

        function test_lifted_over_an_app_launches_it() {
            lockedAt(200, 600);
            stache.end(200, 600);
            compare(launches.count, 1);
            compare(launches.signalArguments[0][0], "email");
            compare(toggles.count, 0);
            compare(stache.mode, 0);
        }

        function test_lifted_over_the_launcher_toggles_it() {
            lockedAt(450, 600);
            stache.end(450, 600);
            compare(toggles.count, 1);
            compare(launches.count, 0);
        }

        function test_nothing_before_it_has_caught_up() {
            stache.start(200, 600);
            stache.end(200, 600);
            compare(launches.count + toggles.count, 0);
        }

        function test_nothing_lifted_near_the_bottom() {
            lockedAt(200, 600);
            stache.end(200, 770);
            compare(launches.count + toggles.count, 0);
        }

        function test_nothing_when_canceled() {
            lockedAt(200, 600);
            stache.cancel();
            compare(launches.count + toggles.count, 0);
            compare(stache.mode, 0);
        }

        // Away below the screen when there was no launch bar, back down to it
        // when there was; and gone after either
        function test_away_or_back_to_the_bar() {
            lockedAt(200, 600);
            stache.end(200, 770);
            tryCompare(stache, "active", false, 1000);
            fuzzyCompare(stache.dockCentreY, 800 + 63, 0.5);

            stache.dockWasShown = true;
            lockedAt(200, 600);
            stache.end(200, 770);
            tryCompare(stache, "active", false, 1000);
            fuzzyCompare(stache.dockCentreY, 800 - 63, 0.5);
            compare(stache.opacity, 0);
        }

        // A launch is a card coming up, not the bar again
        function test_away_after_a_launch() {
            stache.dockWasShown = true;
            lockedAt(200, 600);
            stache.end(200, 600);
            tryCompare(stache, "active", false, 1000);
            fuzzyCompare(stache.dockCentreY, 800 + 63, 0.5);
        }

        // The launch bar makes way only while it is up
        function test_up_only_while_the_finger_is() {
            compare(stache.up, false);
            stache.start(200, 600);
            compare(stache.up, true);
            stache.cancel();
            compare(stache.up, false);
            compare(stache.active, true, "still fading out");
        }
    }
}
