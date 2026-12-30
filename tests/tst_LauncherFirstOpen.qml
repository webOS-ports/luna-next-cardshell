import QtQuick 2.0
import QtTest 1.0

import "../qml/LaunchBar"

/*
 * The launcher has its size before it is first opened. Without a height the
 * tabs' grids had no room for icons, and made them in the middle of the
 * launcher's first slide, which stood still for as long as that took.
 */
Item {
    id: root
    width: 800; height: 600

    Item {
        id: windowManager
        function switchToCardView() {}
        function switchToLauncherView() {}
    }

    Launcher {
        id: launcher
        windowManagerInstance: windowManager
        anchors.fill: parent
    }

    TestCase {
        name: "LauncherFirstOpen"
        when: windowShown

        function fullLauncher() {
            for (var i = 0; i < launcher.children.length; ++i) {
                if (launcher.children[i].commonAppsModel !== undefined)
                    return launcher.children[i];
            }
            return null;
        }

        function test_hidden_launcher_is_full_height() {
            var full = fullLauncher();
            verify(full !== null);
            compare(full.state, "hidden");
            verify(!full.visible);
            compare(full.height, launcher.height);
        }

        function test_opens_and_closes_at_full_height() {
            var full = fullLauncher();
            launcher.state = "fullLauncher";
            tryVerify(function() { return full.mapToItem(root, 0, 0).y === 0; }, 2000);
            compare(full.height, launcher.height);
            launcher.state = "launchbar";
            tryVerify(function() { return !full.visible; }, 2000);
            compare(full.height, launcher.height);
        }
    }
}
