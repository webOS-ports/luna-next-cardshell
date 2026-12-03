import QtQuick 2.0
import QtTest 1.0
import LunaNext.Common 0.1

import "../qml/CardView"

/*
 * On a tablet the splash is the TouchPad's: loading-bg.png, and no splash
 * backgrounds, which were drawn for phone screens (EnableSplashBackgrounds
 * was false in luna-topaz.conf).
 *
 * Its own file because the profile is process-wide (see run-tests.sh), and
 * set before the item is made.
 */
Item {
    id: root
    width: 1024
    height: 768

    Component {
        id: splashComponent
        CardWindowSplash {
            anchors.fill: parent
            splashBackground: "/usr/palm/applications/x/splash.png"
        }
    }

    TestCase {
        name: "CardWindowSplashTablet"
        when: windowShown

        function initTestCase() {
            verify(Settings.setProfile("tp"));
        }

        function test_tablet_uses_loading_bg() {
            var splash = createTemporaryObject(splashComponent, root);
            verify(splash.tablet);
            var background = findChild(splash, "splashBackground");
            verify(background.source.toString().indexOf("images/loading-bg.png") >= 0);
            tryCompare(background, "status", Image.Ready);
        }
    }
}
