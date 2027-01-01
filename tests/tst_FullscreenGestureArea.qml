import QtQuick 2.0
import QtTest 1.0

import "../qml/WindowManager"

/*
 * When the gesture area is there over a fullscreen card: CardsArea's own
 * conditions, on the real LunaGestureArea. CardsArea needs the whole shell.
 */
Item {
    id: root
    width: 400
    height: 600

    QtObject { id: lockScreen; property bool visible: false }
    QtObject { id: cardViewInstance; property string state: "fullscreenCard" }
    QtObject { id: launcherInstance; property bool launcherActive: false }
    QtObject { id: circleSearchOverlay; property string phase: "idle" }
    QtObject { id: windowStandIn; property var windowProperties: ({}) }
    QtObject { id: windowManager; property QtObject appForegroundWindow: windowStandIn }

    TestCase {
        name: "FullscreenGestureArea"
        when: windowShown

        property Item area: null

        function initTestCase() {
            var xhr = new XMLHttpRequest();
            xhr.open("GET", Qt.resolvedUrl("../qml/CardsArea.qml"), false);
            xhr.send();
            var found = /\n        visible: !lockScreen\.visible && gestureAreaInstance\.enableGestureArea\n[\s\S]*?\n        readonly property bool shownOverFullscreen: \{\n[\s\S]*?\n        \}\n/.exec(xhr.responseText);
            verify(found, "not in CardsArea.qml");
            area = Qt.createQmlObject("import QtQuick 2.0\nimport \"../qml/WindowManager\"\nLunaGestureArea { id: gestureAreaInstance\n"
                                      + "y: 560; width: 400; height: 40\n" + found[0] + "}", root, Qt.resolvedUrl("area.qml"));
        }

        function init() {
            failOnWarning(/TypeError|ReferenceError|Binding loop/);
            lockScreen.visible = false;
            cardViewInstance.state = "fullscreenCard";
            launcherInstance.launcherActive = false;
            circleSearchOverlay.phase = "idle";
            windowManager.appForegroundWindow = windowStandIn;
            windowStandIn.windowProperties = {};
            area.enableGestureArea = true;
        }

        function ask(value) { windowStandIn.windowProperties = { "LuneOS_gestureArea": value }; }

        function test_a_fullscreen_card_hides_it() {
            verify(!area.visible);
            cardViewInstance.state = "maximizedCard";
            verify(area.visible);
        }

        function test_the_launcher_over_a_fullscreen_card_has_it() {
            launcherInstance.launcherActive = true;
            windowManager.appForegroundWindow = null;
            verify(area.visible);
            launcherInstance.launcherActive = false;
            windowManager.appForegroundWindow = windowStandIn;
            verify(!area.visible);
        }

        function test_the_card_asks_for_it() {
            ask("true");
            verify(area.visible);
            ask("false");
            verify(!area.visible);
        }

        function test_not_while_locked_or_switched_off() {
            ask("true");
            lockScreen.visible = true;
            verify(!area.visible);
            lockScreen.visible = false;
            area.enableGestureArea = false;
            verify(!area.visible);
        }

        function test_it_stays_under_a_finger() {
            ask("true");
            mousePress(area, 200, 20);
            ask("false");
            verify(area.visible);
            mouseRelease(area, 200, 20);
            tryVerify(function() { return !area.visible; });
        }

        function test_it_stays_for_circle_search() {
            ask("true");
            circleSearchOverlay.phase = "selecting";
            ask("false");
            verify(area.visible);
            circleSearchOverlay.phase = "idle";
            verify(!area.visible);
        }
    }
}
