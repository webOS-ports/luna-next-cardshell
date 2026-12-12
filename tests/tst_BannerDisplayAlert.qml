import QtQuick 2.0
import QtTest 1.0
import WebOSCompositorBase 1.0
import WebOSCoreCompositor 1.0

import "../qml/Notifications"

/*
 * What the display is told about banners: "banner-activated" lights it from
 * off, "banner-deactivated" hands it back the state it had. Only a
 * notification is such a banner. A dashboard window is not - an application
 * that shows its dashboard while the device is locked (the music player)
 * otherwise lights the display by locking, and on a device without a
 * passcode that unlocks, removes the dashboard and turns the display off
 * again, for ever.
 */
Item {
    id: root
    width: 320
    height: 480

    property int dashboardCardFixedHeight: 50
    Item { id: notificationArea }

    Compositor { id: compositor }

    NotificationsMergedModel {
        id: mergedModel
        compositorInstance: compositor
    }

    Component {
        id: dashboardWindow
        Item {
            property string type: "_WEBOS_WINDOW_TYPE_FLOATING"
            property string appId: "com.example.dash"
            property var windowProperties: ({})
            function changeSize(size) {}
        }
    }

    SignalSpy {
        id: changes
        target: mergedModel
        signalName: "bannerShowingChanged"
    }

    TestCase {
        name: "BannerDisplayAlert"
        when: windowShown

        property int serial: 0

        function addDashboard() {
            var window = dashboardWindow.createObject(compositor);
            compositor.surfaceModel.append({ obj: window });
            return window;
        }

        function addToast() {
            serial++;
            ModelSingletons.toastModel.append({
                "message": "message " + serial,
                "title": "title " + serial,
                "type": "standard",
                "sourceId": "com.example.app" + serial,
                "ownerId": "com.example.app" + serial,
                "groupId": "group " + serial,
                "iconPath": "",
                "timestamp": String(1000 + serial),
                "schedule": { "expire": Date.now() / 1000 + 3600 },
                "action": { "launchParams": { "id": "com.example.app" } }
            });
        }

        function cleanup() {
            while (compositor.surfaceModel.count > 0)
                compositor.closeWindow(compositor.surfaceModel.get(0).obj);
            ModelSingletons.toastModel.clear();
            tryCompare(mergedModel, "count", 0);
            compare(mergedModel.bannerShowing, false);
            changes.clear();
        }

        // The loop on the Q25: the only entry is a dashboard that comes on
        // lock and goes on unlock.
        function test_dashboardAloneIsNoBanner() {
            var window = addDashboard();
            tryCompare(mergedModel, "count", 1);
            compare(mergedModel.get(0).notifType, "dashboard");
            compare(mergedModel.bannerShowing, false);
            compositor.closeWindow(window);
            tryCompare(mergedModel, "count", 0);
            compare(changes.count, 0);
        }

        function test_notificationIsABanner() {
            addToast();
            tryCompare(mergedModel, "count", 1);
            compare(mergedModel.bannerShowing, true);
            ModelSingletons.toastModel.clear();
            tryCompare(mergedModel, "count", 0);
            compare(mergedModel.bannerShowing, false);
            compare(changes.count, 2);
        }

        // A dashboard that stays does not keep the banner up once the
        // notification has gone, and one that comes in between adds nothing.
        function test_notificationBesideADashboard() {
            addDashboard();
            tryCompare(mergedModel, "count", 1);
            addToast();
            tryCompare(mergedModel, "count", 2);
            compare(mergedModel.bannerShowing, true);
            addDashboard();
            tryCompare(mergedModel, "count", 3);
            compare(changes.count, 1);
            ModelSingletons.toastModel.clear();
            tryCompare(mergedModel, "count", 2);
            compare(mergedModel.bannerShowing, false);
            compare(changes.count, 2);
        }
    }
}
