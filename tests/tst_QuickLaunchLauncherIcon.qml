import QtQuick 2.0
import QtTest 1.0

import "../qml/LaunchBar"

/*
 * The launcher button in both quick launches is the launch bar's own: the
 * top half of webOS's sprite (the bottom half is the button pressed), not
 * the whole sprite squeezed into the button, nor the shell's older icon.
 */
Item {
    id: root
    width: 1024; height: 768

    QuickLaunchWave {
        id: wave
        anchors.fill: parent
        barHeight: 100
        barCentreY: 718
        apps: [ { appId: "browser", icon: "" } ]
    }

    QuickLaunchStache {
        id: stache
        width: 480; height: 768
        topLimit: 42
        apps: [ { appId: "phone", icon: "", title: "Phone" } ]
    }

    TestCase {
        name: "QuickLaunchLauncherIcon"
        when: windowShown

        function named(item, name, out) {
            out = out || [];
            for (var i = 0; i < item.children.length; ++i) {
                var c = item.children[i];
                if (c.objectName === name) out.push(c);
                named(c, name, out);
            }
            return out;
        }
        function isButtonAtRest(image) {
            tryCompare(image, "status", Image.Ready);
            verify(String(image.source).indexOf("launcher/quicklaunch-button-launcher.png") > 0, String(image.source));
            compare(image.sourceClipRect, Qt.rect(0, 0, 64, 64));
            // half the 64x128 sprite: a square, which fills the button
            compare(image.implicitWidth, 64);
            compare(image.implicitHeight, 64);
            compare(image.paintedWidth, image.width);
            compare(image.paintedHeight, image.height);
        }

        function test_the_wave() {
            wave.start(512, 500);
            wait(400);
            wave.move(512, 500);
            isButtonAtRest(named(wave, "quickLaunchWaveLauncher")[0]);
            wave.cancel();
        }

        function test_the_stache() {
            stache.start(240, 500);
            wait(400);
            stache.move(240, 500);
            var icons = named(stache, "quickLaunchIcon").sort(function(a, b) { return a.x - b.x; });
            compare(icons.length, 2);
            isButtonAtRest(icons[1].children[0]);
            // an app's icon is drawn whole
            compare(icons[0].children[0].sourceClipRect, Qt.rect(0, 0, 0, 0));
            stache.cancel();
        }
    }
}
