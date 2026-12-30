import QtQuick 2.5
import QtTest 1.0

import "../qml/LaunchBar"

/*
 * A launcher icon's title: a word too wide for it is cut short with an
 * ellipsis (elideLongWords), measured in the font the title is drawn in now,
 * not the one it had when it was first worked out. And its font is the
 * shell's own until one is given.
 */
Item {
    width: 400; height: 300

    Text { id: plain }

    LaunchableAppIcon {
        id: icon
        width: 80
        showTitle: true
        elideLongWords: true
        titlePixelSize: 13
        appTitle: "Supercalifragilistic Calendar"
        appIcon: ""
    }

    TestCase {
        name: "LauncherIconTitle"
        when: windowShown

        function title(item) {
            if (item.maximumLineCount === 2)
                return item;
            for (var i = 0; i < item.children.length; ++i) {
                var found = title(item.children[i]);
                if (found)
                    return found;
            }
            return null;
        }

        function test_1_the_font_is_the_shells_until_one_is_given() {
            var t = title(icon);
            compare(t.font.family, plain.font.family);
            icon.titleFontFamily = "Monospace";
            compare(t.font.family, "Monospace");
            icon.titleFontFamily = plain.font.family;
            compare(t.font.family, plain.font.family);
        }

        function test_2_a_long_word_is_cut_in_the_font_of_the_moment() {
            var t = title(icon);
            verify(t.text.indexOf("Supercalifragilistic") < 0, "the long word is whole: " + t.text);
            verify(t.text.indexOf("Calendar") >= 0, "the short word is cut at 13 px: " + t.text);
            icon.titlePixelSize = 30;
            tryVerify(function() { return t.text.indexOf("Calendar") < 0; }, 1000,
                      "Calendar is wider than the title at 30 px and still whole: " + t.text);
            icon.titlePixelSize = 13;
            tryVerify(function() { return t.text.indexOf("Calendar") >= 0; }, 1000);
        }
    }
}
