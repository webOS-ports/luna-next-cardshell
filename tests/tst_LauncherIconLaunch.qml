import QtQuick 2.0
import QtTest 1.0

import "../qml/LaunchBar"

/*
 * A tap on a launcher icon asks for its app, with the app's id and
 * parameters, through DraggableAppIcon's own startLaunchApplication. Its
 * handler took them as parameters injected into it, which Qt 6 warns about
 * on every launch ("Parameter "appId" is not declared"); it declares them.
 */
Item {
    width: 400; height: 400

    DraggableAppIcon {
        id: icon
        width: 200; height: 200
        iconWidth: 150
        iconSize: 96
        modelId: "org.webosports.app.test"
        modelTitle: "Test"
        modelParams: ({ "target": "page" })
    }

    SignalSpy { id: launches; target: icon; signalName: "startLaunchApplication" }

    TestCase {
        name: "LauncherIconLaunch"
        when: windowShown

        function init() {
            failOnWarning(/is not declared|TypeError|ReferenceError/);
            launches.clear();
        }

        function test_a_tap_asks_for_the_app() {
            mouseClick(icon, icon.width / 2, icon.height / 2);
            compare(launches.count, 1, "no launch asked for");
            compare(launches.signalArguments[0][0], "org.webosports.app.test");
            compare(launches.signalArguments[0][1].target, "page");
        }
    }
}
