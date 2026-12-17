import QtQuick 2.0
import QtTest 1.0
import WebOSCoreCompositor 1.0

import "../qml"
import "../qml/CardView"
import "../qml/StatusBar"

/*
 * Each card asks for its application's appinfo.json once, and whoever needs
 * it reads it from the card (CardWindowWrapper.appInfo): the loading card's
 * splash (CardLoading), the app menu's title (AppMenu), and whether the
 * application in front is a PDK title, which holds the screen upright
 * (LuneOSViewRoot, OrientationHelper.appAngle): webOS never turned one.
 */
Item {
    id: root
    width: 480
    height: 800

    Compositor { id: compositor }

    QtObject {
        id: sam
        signal appLifeEventsChanged(string appId, string event, string title,
                                    bool showSpinner, bool showSplash, string splashBackground)
    }

    Item {
        id: windowManager
        property int nbRegisteredTapActionsBeforeTap: 0
        signal switchToMaximize(Item window)
        signal switchToFullscreen(Item window)
        signal switchToCardView()
        signal switchToLauncherView()
        signal backAction(int modifiers)
        signal switchToLockscreen()
        signal switchToDockMode()
        function isScreenLocked() { return false; }
    }

    Item {
        id: gestureArea
        signal tapGesture()
        signal swipeUpGesture(int modifiers)
        signal swipeLeftGesture(int modifiers)
        signal swipeDownGesture(int modifiers)
    }

    CardView {
        id: cardViewInstance
        anchors.fill: parent
        compositorInstance: compositor
        gestureAreaInstance: gestureArea
        windowManagerInstance: windowManager
        appLifeEvents: sam
    }

    // What AppMenu looks at besides the card view.
    Item { id: launcherInstance; property string state: "" }

    AppMenu { id: appMenu; height: 20 }

    Item {
        id: screen
        width: 400
        height: 800

        OrientationHelper { id: helper }
    }

    TestCase {
        name: "CardAppInfo"
        when: windowShown

        // appinfo.json as getAppInfo would give it; an id missing here could
        // not be found out (done(null)).
        property var infos: ({
            "com.jakyl.tilestorm": { "type": "pdk", "title": "TileStorm" },
            "com.palm.app.email": { "type": "web", "title": "Email", "appmenu": "Mail" },
            "org.test.loading": { "title": "Loading", "icon": "icon.png",
                                  "splashicon": "splash.png",
                                  "folderPath": "/usr/palm/applications/org.test.loading" }
        })
        property var asked: []
        // Answers that become available during a test; cleared in init().
        property var later: ({})
        // Answers held back, to answer later: [id, done] pairs.
        property bool holdAnswers: false
        property var held: []

        function fakeLookUp(id, done) {
            asked.push(id);
            if (holdAnswers) {
                held.push([id, done]);
                return;
            }
            done(later.hasOwnProperty(id) ? later[id]
                 : infos.hasOwnProperty(id) ? infos[id] : null);
        }

        function openCard(appId) {
            compositor.createFakeWindow("DummyWindow", { id: appId });
            var window = compositor.surfaceModel.get(compositor.surfaceModel.count - 1).obj;
            tryCompare(cardViewInstance, "state", "maximizedCard");
            tryVerify(function() { return cardViewInstance.currentActiveWindow() === window; });
            return window;
        }

        function loading() {
            for (var i = 0; i < cardViewInstance.children.length; i++) {
                var c = cardViewInstance.children[i];
                if (c.hasOwnProperty("loadingAppId") && c.hasOwnProperty("slideInInterval"))
                    return c;
            }
            return null;
        }

        function launch(appId) {
            loading().expectLaunch(appId);
            sam.appLifeEventsChanged(appId, "splash", "Test", false, true, "");
            sam.appLifeEventsChanged(appId, "launch", "Test", false, true, "");
            tryVerify(function() { return loading().loadingCard !== null; }, 1000);
            return loading().loadingCard;
        }

        function init() {
            asked = [];
            held = [];
            holdAnswers = false;
            later = {};
            cardViewInstance.lookUpAppInfo = fakeLookUp;
            helper.appAngle = -1;
            helper.setLocked(false);
        }

        function cleanup() {
            loading().cancel();
            loading().__expected = [];
            while (compositor.surfaceModel.count > 0)
                compositor.closeWindow(compositor.surfaceModel.get(0).obj);
            windowManager.switchToCardView();
            appMenu.state = "hidden";
        }

        // ---- the card asks, once ----

        function test_a_card_asks_once() {
            var window = openCard("com.jakyl.tilestorm");
            compare(asked, ["com.jakyl.tilestorm"]);
            compare(window.userData.appInfoFor, "com.jakyl.tilestorm");
            compare(window.userData.appInfo.type, "pdk");
            // Carded and maximized again: no more asking.
            windowManager.switchToCardView();
            windowManager.switchToMaximize(window);
            tryCompare(cardViewInstance, "state", "maximizedCard");
            compare(asked, ["com.jakyl.tilestorm"]);
        }

        function test_nothing_kept_when_it_could_not_be_had() {
            var window = openCard("com.example.gone");
            // Asked when wrapped, and once more when opened.
            compare(asked, ["com.example.gone", "com.example.gone"]);
            compare(window.userData.appInfoFor, "");
            compare(Object.keys(window.userData.appInfo).length, 0);
        }

        function test_asked_again_when_it_is_opened() {
            var window = openCard("com.example.gone");
            windowManager.switchToCardView();
            later = { "com.example.gone": { "title": "Back" } };
            var before = asked.length;
            windowManager.switchToMaximize(window);
            tryCompare(cardViewInstance, "state", "maximizedCard");
            compare(asked.length, before + 1);
            compare(window.userData.appInfo.title, "Back");
            // Had now: not asked again.
            windowManager.switchToCardView();
            windowManager.switchToMaximize(window);
            tryCompare(cardViewInstance, "state", "maximizedCard");
            compare(asked.length, before + 1);
        }

        function test_an_answer_comes_later() {
            holdAnswers = true;
            var window = openCard("com.palm.app.email");
            compare(window.userData.appInfoFor, "");
            held[0][1](infos["com.palm.app.email"]);
            compare(window.userData.appInfoFor, "com.palm.app.email");
            compare(window.userData.appInfo.title, "Email");
        }

        function test_asked_again_for_an_appid_found_later() {
            holdAnswers = true;
            var window = openCard("com.palm.app.email");
            window.appId = "com.jakyl.tilestorm";
            compare(asked, ["com.palm.app.email", "com.jakyl.tilestorm"]);
            // The answer for the id it had is not taken for the one it has.
            held[0][1](infos["com.palm.app.email"]);
            compare(window.userData.appInfoFor, "");
            held[1][1](infos["com.jakyl.tilestorm"]);
            compare(window.userData.appInfo.type, "pdk");
        }

        function test_the_window_takes_over_the_loading_cards_answer() {
            var card = launch("org.test.loading");
            // The splash from the loading card's answer.
            compare(card.splashIcon, "/usr/palm/applications/org.test.loading/splash.png");
            compare(card.appIcon, "/usr/palm/applications/org.test.loading/icon.png");
            var window = openCard("org.test.loading");
            compare(window.userData.appInfo.title, "Loading");
            compare(asked, ["org.test.loading"]);
        }

        function test_the_splash_once_the_answer_comes() {
            holdAnswers = true;
            var card = launch("org.test.loading");
            compare(card.splashIcon, "");
            held[0][1](infos["org.test.loading"]);
            compare(card.splashIcon, "/usr/palm/applications/org.test.loading/splash.png");
        }

        // ---- the app menu ----

        function test_the_app_menu_takes_its_title_from_the_card() {
            holdAnswers = true;
            openCard("com.palm.app.email");
            appMenu.state = "appmenu";
            compare(appMenu.activeWindowAppId, "com.palm.app.email");
            compare(appMenu.activeWindowTitle, appMenu.defaultAppMenuTitle);
            held[0][1](infos["com.palm.app.email"]);
            compare(appMenu.activeWindowTitle, "Mail");      // appmenu before title
            compare(asked, ["com.palm.app.email"]);
        }

        function test_the_app_menu_asks_again_when_the_card_could_not() {
            openCard("com.example.gone");
            later = { "com.example.gone": { "title": "Back" } };
            var before = asked.length;
            appMenu.state = "appmenu";
            compare(asked.length, before + 1);
            compare(appMenu.activeWindowTitle, "Back");
        }

        // ---- a PDK title in front ----

        function test_the_shell_wires_the_pdk_angle() {
            // LuneOSViewRoot reads the type off the card in front and hands
            // the angle to the helper; a quick look that both are there.
            var xhr = new XMLHttpRequest();
            xhr.open("GET", Qt.resolvedUrl("../qml/LuneOSViewRoot.qml"), false);
            xhr.send();
            var text = xhr.responseText;
            verify(/appInfo:\s*currentItem\s*&&\s*currentItem\.userData\s*\?\s*currentItem\.userData\.appInfo/.test(text));
            verify(/appAngle:\s*foregroundView\.appInfo\s*&&\s*foregroundView\.appInfo\.type\s*===\s*"pdk"\s*\?\s*0\s*:\s*-1/.test(text));
        }

        // OrientationHelper's DeviceOrientation, which has no id outside it.
        function sensor() {
            for (var i = 0; i < helper.data.length; ++i) {
                var child = helper.data[i];
                if (child && typeof child.sample === "function" && child.settleInterval !== undefined)
                    return child;
            }
            return null;
        }

        function hold(angle) {
            var g = 9.80665;
            var s = sensor();
            if (angle === 0) s.sample(0, g, 0);
            else if (angle === 90) s.sample(-g, 0, 0);
            else if (angle === 180) s.sample(0, -g, 0);
            else s.sample(g, 0, 0);
            tryCompare(s, "angle", angle);
        }

        function test_the_screen_stays_upright_while_held_sideways() {
            hold(0);
            helper.appAngle = 0;
            hold(90);
            compare(helper.orientationAngle, 0);
            hold(270);
            compare(helper.orientationAngle, 0);
            helper.appAngle = -1;               // the title left the front
            tryCompare(helper, "orientationAngle", 270);
            hold(0);
            tryCompare(helper, "orientationAngle", 0);
        }

        function test_it_goes_before_a_lock_and_a_key() {
            hold(90);
            tryCompare(helper, "orientationAngle", 90);
            helper.setLocked(true);             // a finger down, sideways
            helper.appAngle = 0;
            compare(helper.orientationAngle, 0);
            helper.setLocked(false);
            compare(helper.orientationAngle, 0);
            helper.setOrientation(180);         // F8
            compare(helper.orientationAngle, 0);
            helper.appAngle = -1;
            compare(helper.orientationAngle, 180);
            hold(0);
            tryCompare(helper, "orientationAngle", 0);
        }
    }
}
