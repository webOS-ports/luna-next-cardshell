import QtQuick 2.0
import QtTest 1.0
import LunaNext.Common 0.1
import LuneOS.Service 1.0
import Utils 1.0

import "../qml/StatusBar"

/*
 * The carrier name follows networkStatusQuery, including when service is lost.
 *
 * It used to ignore a "noservice" update, so the last operator's name stayed
 * up: on the Pixel 3a, switching from the simyo eSIM to the Odido SIM showed
 * "simyo" for the 30 s the modem took to read the new card, and any coverage
 * loss kept the old name the same way. A reply with no "extended" threw.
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
        property bool fullLauncherVisible: false
        property bool justTypeLauncherActive: false
        function launchApplication(id, params) {}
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
        name: "CarrierNoService"
        when: windowShown

        property Item bar: null

        function initTestCase() {
            verify(DualSim.setSimCount(1));
            bar = statusBarComponent.createObject(root);
            verify(bar !== null);
        }

        function cleanupTestCase() {
            DualSim.setSimCount(2);
        }

        function carrier() {
            var queue = [bar];
            while (queue.length > 0) {
                var item = queue.shift();
                if (item.objectName === "carrierText")
                    return item.text;
                for (var i = 0; i < item.children.length; i++)
                    queue.push(item.children[i]);
            }
            fail("no carrierText");
        }

        function status(extended) {
            bar.onNetworkStatusChanged({ "payload": JSON.stringify(
                { "returnValue": true, "extended": extended }) });
        }

        function test_lostAndRegained() {
            status({ "state": "service", "registration": "home", "networkName": "simyo" });
            compare(carrier(), "simyo");
            status({ "state": "noservice", "registration": "noservice" });
            compare(carrier(), "No service");
            status({ "state": "service", "registration": "home", "networkName": "Odido" });
            compare(carrier(), "Odido");
        }

        function test_errorKeepsName() {
            status({ "state": "service", "registration": "home", "networkName": "Odido" });
            bar.onNetworkStatusChanged({ "payload": JSON.stringify(
                { "returnValue": false, "errorCode": -1, "errorText": "Something else" }) });
            compare(carrier(), "Odido");
            bar.onNetworkStatusChanged({ "payload": JSON.stringify({ "returnValue": true }) });
            compare(carrier(), "Odido");
        }

        // A telephonyd that restarts drops the subscription without a word.
        // Its last word before going was "No service", and the name stayed so
        // while the new telephonyd was on the network.
        function test_aRestartedTelephonydIsAskedAgain() {
            status({ "state": "noservice", "registration": "noservice" });
            compare(carrier(), "No service");

            telephonyStandIn.available = false;
            compare(carrier(), "No service", "nothing to ask while it is away");

            telephonyStandIn.available = true;
            compare(carrier(), "Test Carrier");
        }
    }
}
