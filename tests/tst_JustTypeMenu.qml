import QtQuick 2.0
import QtTest 1.0
import LunaNext.Common 0.1
import LuneOS.Service 1.0
import Utils 1.0

import "../qml/StatusBar"

/*!
 * Just Type is an application with a menu of its own (Preferences, Help), so the
 * status bar names it and opens that menu, as it does for a card. The launcher
 * has no menu and is only named.
 */
Item {
    id: root
    width: 720
    height: 1612

    // What CardShell and CardsArea give the status bar by name.
    // Items, not QtObjects: StatusBar declares both as Item.
    Item {
        id: windowManagerStandIn
        property string state: "normal"
        property bool gesturesEnabled: true
        height: 1612
        property Item gestureAreaInstance: null
        function addTapAction(id, fct, data) {}
        function removeTapAction(id) {}
        signal switchToLockscreen()
        signal switchToDockMode()
        signal switchToMaximize(var window)
        signal switchToFullscreen(var window)
        signal switchToCardView()
        signal switchToLauncherView()
    }
    property Item windowManagerInstance: windowManagerStandIn
    property QtObject orientationHelper: QtObject {
        property int orientationAngle: 0
        property bool displayOn: true
        property real height: 1612
    }
    property QtObject lockScreen: QtObject {
        property bool locked: false
        property bool visible: false
    }
    property QtObject dockMode: QtObject { property bool visible: false }
    Item {
        id: gestureHandlerStandIn
        signal screenEdgeFlickEdgeTop(bool timeout, point pos)
    }
    property Item gestureHandlerInstance: gestureHandlerStandIn
    property QtObject compositor: null
    property QtObject airplaneModeService: QtObject {
        property bool active: false
        property bool inProgress: false
        property string modeText: "Turn on Airplane Mode"
        function toggle() {}
    }
    // CardShell.qml's, for the Caps Lock indicator. Without it the indicator
    // shows, and on brax3 it pushes the indicators into the camera.
    property QtObject hardwareKeyboardStatus: QtObject {
        property bool hardwareCapsLock: false
    }
    property QtObject preferences: QtObject {
        property bool rotationLock: false
        property bool rotationInvalid: false
        property int rotationLockAngle: 0
        property string locale: "en_us"
        property bool muteSound: false
    }
    property QtObject launcherInstance: QtObject {
        property string state: "hidden"
        property bool fullLauncherVisible: false
        property bool justTypeLauncherActive: false
        function launchApplication(id, params) {}
    }

    property QtObject cardViewInstance: QtObject {
        function currentActiveWindow() { return null; }
        function getAppIdForFocusApplication() { return ""; }
    }

    // Stands in for the ServiceStatus of com.palm.telephony.
    QtObject {
        id: telephonyStandIn
        property bool available: true
    }

    Component {
        id: statusBarComponent
        StatusBar {
            width: root.width
            height: barHeight
            windowManagerInstance: root.windowManagerInstance
            gestureHandlerInstance: root.gestureHandlerInstance
            telephony: telephonyStandIn
        }
    }

    TestCase {
        name: "JustTypeMenu"
        when: windowShown

        property Item bar: null
        property Item menu: null

        function init() {
            bar = statusBarComponent.createObject(root);
            verify(bar !== null);
            menu = find(function(item) { return item.activeWindowAppId !== undefined; });
        }

        function cleanup() {
            bar.destroy();
            launcherInstance.state = "hidden";
        }

        function find(wanted) {
            var queue = [bar];
            while (queue.length > 0) {
                var item = queue.shift();
                if (wanted(item))
                    return item;
                for (var i = 0; i < item.children.length; i++)
                    queue.push(item.children[i]);
            }
            fail("not found in the status bar");
        }

        function carrier() {
            return find(function(item) { return item.objectName === "carrierText"; });
        }

        function test_justType() {
            launcherInstance.state = "justTypeLauncher";
            bar.justTypeLauncherActive = true;
            windowManagerStandIn.switchToLauncherView();
            tryCompare(menu, "visible", true);
            compare(menu.activeWindowAppId, "com.palm.launcher");
            compare(carrier().visible, false);

            bar.justTypeLauncherActive = false;
            windowManagerStandIn.switchToCardView();
            tryCompare(menu, "visible", false);
        }

        function test_launcher() {
            launcherInstance.state = "fullLauncher";
            windowManagerStandIn.switchToLauncherView();
            wait(50);
            compare(menu.visible, false);
            compare(carrier().text, "Launcher");
        }

        function test_fromLauncherToJustType() {
            launcherInstance.state = "fullLauncher";
            windowManagerStandIn.switchToLauncherView();
            launcherInstance.state = "justTypeLauncher";
            bar.justTypeLauncherActive = true;
            windowManagerStandIn.switchToLauncherView();
            tryCompare(menu, "visible", true);
            compare(menu.activeWindowAppId, "com.palm.launcher");
        }
    }
}
