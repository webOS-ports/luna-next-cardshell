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

    FullLauncher {
        id: launcher
        width: 800
    }

    TestCase {
        name: "LauncherFirstOpen"
        when: windowShown

        function test_hidden_launcher_is_full_height() {
            compare(launcher.state, "hidden");
            verify(!launcher.visible);
            compare(launcher.height, root.height);
        }

        function test_opens_and_closes_at_full_height() {
            launcher.state = "visible";
            tryVerify(function() { return launcher.mapToItem(root, 0, 0).y === 0; }, 2000);
            compare(launcher.height, root.height);
            launcher.state = "hidden";
            tryVerify(function() { return !launcher.visible; }, 2000);
            compare(launcher.height, root.height);
        }
    }
}
