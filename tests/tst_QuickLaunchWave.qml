import QtQuick 2.0
import QtTest 1.0

import "../qml/LaunchBar"

/*
 * LunaCE's wave launcher (QuickLaunchWave), on the TouchPad's 1024x768 with
 * its 100 px launch bar, so that the numbers are LunaCE's as they are: the
 * icons along the sine, the hump over the finger, following it, which icon
 * is picked, and what lifting does.
 */
Item {
    id: root
    width: 1024; height: 768

    QuickLaunchWave {
        id: wave
        anchors.fill: parent
        barHeight: 100
        barCentreY: 718
        launcherIcon: ""
    }

    TestCase {
        name: "QuickLaunchWave"
        when: windowShown

        SignalSpy { id: launches; target: wave; signalName: "launchApp" }
        SignalSpy { id: toggles; target: wave; signalName: "toggleLauncher" }

        // The TouchPad's default dock
        readonly property var apps: [
            { appId: "browser", icon: "" },
            { appId: "email", icon: "" },
            { appId: "calendar", icon: "" },
            { appId: "messaging", icon: "" },
            { appId: "photos", icon: "" } ]

        function init() {
            wave.cancel();
            tryCompare(wave, "active", false, 1000);
            wave.apps = apps;
            wave.dockWasShown = false;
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
        function icons() { return named(wave, "quickLaunchWaveIcon").sort(function(a, b) { return a.x - b.x; }); }
        function one(name) { return named(wave, name)[0]; }

        // Up at (x, y), and on with it once the dock has come up
        function upAt(x, y) {
            wave.start(x, y);
            wait(400);
            wave.move(x, y);
        }

        // ---- what is drawn ----

        // rearrangeIcons with the finger in the middle (wavePos 0): across at
        // -420, -235, -50, 135 and 320 from the bar's middle; down 37 plus 96
        // times the sine; 0.75 to 1.25 by the same sine
        function test_the_icons_on_the_wave() {
            upAt(512, 500);
            var list = icons();
            compare(list.length, 5);
            var xs = [-420, -235, -50, 135, 320], ys = [19, -30, -57, -51, -14];
            var scales = [1.045, 1.176, 1.245, 1.230, 1.135];
            for (var i = 0; i < 5; ++i) {
                fuzzyCompare(list[i].x + list[i].width / 2, xs[i], 0.01, "across " + i);
                fuzzyCompare(list[i].y + list[i].height / 2, ys[i], 0.01, "down " + i);
                fuzzyCompare(list[i].scale, scales[i], 0.001, "scale " + i);
                compare(list[i].width, 64);
            }
        }

        // The hump's crest and the shading's middle under the finger
        function test_the_hump_over_the_finger() {
            upAt(300, 500);
            compare(one("quickLaunchWaveHump").x, 300 - 512);
            compare(one("quickLaunchWaveHump").parent.y, wave.dockCentreY);
        }

        // The launcher button rides it unscaled, 64 px in from the right
        function test_the_launcher_button() {
            upAt(512, 500);
            var button = one("quickLaunchWaveLauncher");
            fuzzyCompare(button.x + button.width / 2, 448, 0.01);
            fuzzyCompare(button.y + button.height / 2, 22 + Math.sin((448 - 464) / (464 / 1.5)) * 96, 0.01);
            compare(button.scale, 1);
        }

        // ---- following the finger ----

        // Up from below the screen, or from the launch bar when it showed,
        // then 16 px above the finger, no higher than a third of the screen
        function test_it_follows_the_finger() {
            wave.start(512, 600);
            verify(wave.dockCentreY > 768, "from below the screen");
            tryCompare(wave, "dockCentreY", 600 - 16, 1000);
            wave.move(512, 400);
            compare(wave.dockCentreY, 400 - 16);
            wave.move(512, 50);
            compare(wave.dockCentreY, 256 - 16, "a third of the screen");
        }

        function test_from_the_launch_bar() {
            wave.dockWasShown = true;
            wave.start(512, 600);
            verify(wave.dockCentreY <= 718 && wave.dockCentreY > 600 - 16);
        }

        // ---- the icon under the finger ----

        // Within 92 px across of an icon's middle (185 apart: a half pixel
        // between two is no one's); none past the ends
        function test_the_icon_under_the_finger() {
            upAt(512, 500);
            compare(wave.selected, 2);
            wave.move(512 - 50 + 92, 500);
            compare(wave.selected, 2);
            wave.move(512 - 50 + 92.5, 500);
            compare(wave.selected, -1, "between two");
            wave.move(512 - 50 + 93, 500);
            compare(wave.selected, 3);
            wave.move(1, 500);
            compare(wave.selected, 0);
            wave.move(1020, 500);
            compare(wave.selected, -1, "past the last");
        }

        // With four icons, 232 px apart, 115 px either side: the 2 px
        // between the first two are no one's
        function test_the_reach_with_four() {
            wave.apps = apps.slice(0, 4);
            upAt(512 - 396 + 115, 500);
            compare(wave.selected, 0);
            wave.move(512 - 280, 500);
            compare(wave.selected, -1);
            wave.move(512 - 164 - 115, 500);
            compare(wave.selected, 1);
        }

        // The touch feedback behind it, and only it
        function test_the_feedback_behind_it() {
            upAt(512 + 135, 500);
            var shown = named(wave, "quickLaunchWaveFeedback").filter(function(f) { return f.visible; });
            compare(shown.length, 1);
            compare(shown[0].parent, icons()[3]);
        }

        // ---- lifting ----

        function test_lifted_over_an_icon_launches_it() {
            upAt(512 - 235, 500);
            wave.end(512 - 235, 500);
            compare(launches.count, 1);
            compare(launches.signalArguments[0][0], "email");
            compare(toggles.count, 0);
        }

        // The right 128 px open or close the launcher
        function test_lifted_at_the_right_edge_toggles_the_launcher() {
            upAt(1023 - 127, 500);
            wave.end(1023 - 127, 500);
            compare(toggles.count, 1);
            compare(launches.count, 0);
        }

        function test_nothing_between_icons() {
            upAt(512 - 50 + 92.5, 500);
            wave.end(512 - 50 + 92.5, 500);
            compare(launches.count + toggles.count, 0);
        }

        // Within 15 px of the bottom: nothing
        function test_nothing_at_the_bottom() {
            upAt(512, 500);
            wave.end(512, 767 - 15);
            compare(launches.count + toggles.count, 0);
        }

        function test_nothing_when_canceled() {
            upAt(512, 500);
            wave.cancel();
            compare(launches.count + toggles.count, 0);
        }

        // Always down and away after (signalHideDock)
        function test_hidden_after() {
            wave.dockWasShown = true;
            upAt(512, 500);
            compare(wave.up, true);
            wave.end(512, 500);
            compare(wave.up, false);
            tryCompare(wave, "active", false, 1000);
            fuzzyCompare(wave.dockCentreY, 768 + 50, 0.5);
            compare(wave.opacity, 0);
        }
    }
}
