import QtQuick 2.0
import QtTest 1.0

import "../qml/LaunchBar"

/*
 * The launch bar goes in 350 ms, sliding down as it fades (webOS's
 * quickLaunchDuration), and is only hidden once it has gone. It was hidden as
 * the slide began: a Transition runs the animations it is given side by side,
 * and the one that sets "visible" stood beside the slide instead of after it.
 */
Item {
    width: 600; height: 800

    ListModel {
        id: apps
        signal appsModelRefreshed
        Component.onCompleted: append({ id: "org.webosports.tests.dummyWindow", icon: "" })
    }

    LaunchBar {
        id: bar
        width: 600; height: 95
        appsModel: apps
    }

    TestCase {
        name: "LaunchBarHide"
        when: windowShown

        function test_the_bar_is_seen_going() {
            wait(300);
            var y = bar.y;
            verify(bar.visible);
            bar.state = "hidden";
            wait(100);
            verify(bar.visible, "hidden before it had gone");
            verify(bar.y > y, "not sliding down");
            verify(bar.opacity < 1, "not fading");
            tryVerify(function() { return !bar.visible; }, 2000);
            bar.state = "visible";
            tryVerify(function() { return bar.visible && bar.opacity === 1 && bar.y === y; }, 2000);
        }
    }
}
