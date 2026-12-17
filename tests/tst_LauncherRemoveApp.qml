import QtQuick 2.0
import QtTest 1.0

import "../qml/LaunchBar"

/*
 * Deleting an app from the launcher asks appinstalld to remove it, and says so
 * in the log when that is refused. The bus refuses a call with a reply, not
 * through the error callback, so a shell without the right to remove apps did
 * nothing at all when the delete icon was tapped.
 */
Item {
    width: 800; height: 600

    QtObject {
        id: bus
        property var calls: []
        function call(uri, args, onReply, onError) {
            calls.push({ uri: uri, args: JSON.parse(args), onReply: onReply, onError: onError });
        }
    }

    FullLauncher {
        id: launcher
        width: 800; height: 600
        lunaNextLS2Service: bus
    }

    TestCase {
        name: "LauncherRemoveApp"

        function init() {
            bus.calls = [];
            failOnWarning(/Could not remove application|TypeError|ReferenceError/);
        }

        function remove() {
            launcher.removeApplication("org.webosports.app.test");
            compare(bus.calls.length, 1);
            compare(bus.calls[0].uri, "luna://com.webos.appInstallService/remove");
            compare(bus.calls[0].args.id, "org.webosports.app.test");
            return bus.calls[0];
        }

        function test_accepted_is_quiet() {
            remove().onReply({ payload: JSON.stringify({ returnValue: true }) });
        }

        function test_refused_is_logged() {
            var call = remove();
            ignoreWarning(/Could not remove application: .*Denied method call/);
            call.onReply({ payload: JSON.stringify({ returnValue: false, errorCode: -1,
                errorText: "Denied method call \"remove\" for category \"/\"" }) });
        }

        function test_not_sent_is_logged() {
            var call = remove();
            ignoreWarning(/Could not remove application: Failed to call/);
            call.onError("Failed to call remote service");
        }
    }
}
