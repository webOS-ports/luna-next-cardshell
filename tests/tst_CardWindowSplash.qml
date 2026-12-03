import QtQuick 2.0
import QtTest 1.0
import LunaNext.Common 0.1

import "../qml/CardView"

/*
 * The splash on its own, as DockMode's exhibition pages use it too: it has
 * to come back after it was hidden, fade on the way out, and leave its own
 * visible property to the page (ExhibitionWindowWrapper binds it).
 */
Item {
    id: root
    width: 320
    height: 480

    SignalSpy { id: hiddenSpy; target: splash; signalName: "hidden" }

    CardWindowSplash {
        id: splash
        anchors.fill: parent
        state: "hidden"
    }

    TestCase {
        name: "CardWindowSplash"
        when: windowShown

        function content() { return findChild(splash, "splashContent"); }

        function cleanup() {
            splash.visible = true;
            splash.hideNow();
            splash.splashIcon = "";
            splash.appIcon = "";
        }

        // Before: a transition holding nothing but a ScriptAction never ran,
        // so a splash once hidden stayed hidden.
        function test_comes_back_after_hiding() {
            verify(!splash.showing);
            splash.state = "visible";
            verify(splash.showing);
            compare(content().opacity, 1);

            splash.state = "hidden";
            tryVerify(function() { return !splash.showing; }, 1000);

            splash.state = "visible";
            verify(splash.showing);
            compare(content().opacity, 1);
        }

        function test_hiding_fades() {
            splash.state = "visible";
            splash.state = "hidden";
            verify(splash.showing);
            tryVerify(function() { return content().opacity > 0 && content().opacity < 1; }, 300);
            tryVerify(function() { return !splash.showing; }, 1000);
        }

        function test_hide_now_does_not_fade() {
            hiddenSpy.clear();
            splash.state = "visible";
            splash.hideNow();
            verify(!splash.showing);
            compare(hiddenSpy.count, 1);
        }

        // hidden() once the fade is over, not before, and not for a hidden
        // parent: showing goes false with that too.
        function test_hidden_comes_after_the_fade() {
            splash.state = "visible";
            hiddenSpy.clear();
            splash.parent.visible = false;
            verify(!splash.showing);
            splash.parent.visible = true;
            compare(hiddenSpy.count, 0);
            splash.state = "hidden";
            wait(150);
            compare(hiddenSpy.count, 0);
            tryCompare(hiddenSpy, "count", 1, 1000);
        }

        function test_own_visible_is_left_alone() {
            splash.visible = false;
            splash.state = "visible";
            verify(!splash.visible);
            splash.state = "hidden";
            tryVerify(function() { return !splash.showing; }, 1000);
            verify(!splash.visible);
        }

        // A splashicon is drawn at SplashIconSize; one that does not load
        // falls back to the launcher icon.
        function test_splash_icon_and_fallback() {
            var icon = findChild(splash, "splashIcon");
            var path = Qt.resolvedUrl("../qml/images/default-app-icon.png").toString().replace("file://", "");
            splash.state = "visible";

            splash.splashIcon = path;
            tryVerify(function() { return icon.status === Image.Ready; }, 2000);
            compare(icon.width, Settings.splashIconSize);
            compare(icon.height, Settings.splashIconSize);

            splash.appIcon = path;
            splash.splashIcon = "/nonexistent/splash-icon.png";
            tryVerify(function() { return icon.status === Image.Ready; }, 2000);
            verify(icon.source.toString().indexOf("default-app-icon.png") >= 0);
            verify(icon.width <= Settings.splashIconSize);
        }
    }
}
