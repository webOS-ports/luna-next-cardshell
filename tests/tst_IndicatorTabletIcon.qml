import QtQuick 2.5
import QtTest 1.0
import LunaNext.Common 0.1

import "../qml/StatusBar/Indicators"

/*
 * A tablet draws a status bar icon at webOS's own size, a quarter of the
 * artwork's, which for most icons is taller than the 18 px row of indicators
 * (the aeroplane: 24). Clipped to the row it lost its top and bottom; it
 * reaches into the bar's margins instead. Its own file because the profile is
 * process-wide (see run-tests.sh).
 */
Item {
    id: root
    width: 200; height: 28

    Component {
        id: indicatorComponent
        BaseIndicator {
            y: 5
            height: 18
            imageSource: "../../images/statusbar/icon-airplane.png"
        }
    }

    TestCase {
        name: "IndicatorTabletIcon"
        when: windowShown

        property Item indicator: null

        function initTestCase() {
            verify(Settings.setProfile("tp"));
            compare(Units.gu(1), 10);
            indicator = indicatorComponent.createObject(root);
            verify(indicator);
        }

        function image() {
            for (var i = 0; i < indicator.children.length; ++i)
                if (indicator.children[i].fillMode !== undefined)
                    return indicator.children[i];
            return null;
        }

        function test_1_an_icon_taller_than_the_row_is_drawn_whole() {
            var icon = image();
            tryCompare(icon, "height", 24);
            compare(icon.y, -3, "centred on the row");
            verify(!indicator.clip, "clipped to the row");
            // within the 28 px bar the row sits 5 px into
            verify(indicator.y + icon.y >= 0 && indicator.y + icon.y + icon.height <= root.height);
        }

        // beside a reading the icon is turned and drawn from the indicator's
        // width, and clipped to it as before
        function test_2_an_icon_beside_a_reading_is_still_clipped() {
            indicator.textValue = "50%";
            indicator.textVisible = true;
            verify(indicator.clip);
            var icon = image();
            compare(icon.y + icon.height, indicator.height, "at the bottom of the indicator");
        }

        // and is its own size again once the reading goes: it stayed the
        // row's height
        function test_3_the_icon_is_whole_again_without_the_reading() {
            indicator.textVisible = false;
            var icon = image();
            tryCompare(icon, "height", 24);
            compare(icon.y, -3);
            verify(!indicator.clip);
        }
    }
}
