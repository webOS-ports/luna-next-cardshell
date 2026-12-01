import QtQuick 2.0
import QtQml 2.2
import QtTest 1.0

import "../qml/StatusBar/SystemMenu"
import "../qml/DockMode"

/*
 * The system menu's date and the glass Dock Mode clock show the long date
 * ("Tuesday, December 1, 2026") in the locale the user chose. Qt 6 dropped
 * Qt.DefaultLocaleLongDate, which left them on the short date ("12/1/26"),
 * and the shell runs with LANG=C, so Qt's own default locale is no guide.
 */
Item {
    width: 720
    height: 720

    // The shell's Preferences, as far as these read it
    QtObject {
        id: preferences
        property string locale: "en_us"
    }

    DateElement { id: date; width: 400 }
    AnalogClock { id: analog; glass: 1; width: 300; height: 300 }

    TestCase {
        name: "LongDate"
        when: windowShown

        function longDate(name) {
            return Qt.formatDate(new Date, Qt.locale(name), Locale.LongFormat);
        }
        function shown() {
            var t = findText(date);
            return t ? t.text : null;
        }
        function findText(item) {
            for (var i = 0; i < item.children.length; i++) {
                var c = item.children[i];
                if (c.hasOwnProperty("font") && c.hasOwnProperty("text"))
                    return c;
                var deeper = findText(c);
                if (deeper)
                    return deeper;
            }
            return null;
        }

        function cleanup() {
            preferences.locale = "en_us";
        }

        function test_menu_shows_the_long_date() {
            compare(shown(), longDate("en_US"));
            var weekday = Qt.locale("en_US").dayName(new Date().getDay(), Locale.LongFormat);
            verify(shown().indexOf(weekday) === 0, shown());
        }

        function test_menu_follows_the_locale_setting() {
            preferences.locale = "de_de";
            compare(shown(), longDate("de_DE"));
        }

        function test_glass_clock_shows_the_long_date() {
            compare(analog.day, longDate("en_US"));
            preferences.locale = "nl_nl";
            compare(analog.day, longDate("nl_NL"));
        }

        function test_matte_clock_shows_the_day_of_the_month() {
            analog.glass = 0;
            analog.timeChanged();
            compare(analog.day, String(new Date().getDate()));
            analog.glass = 1;
            analog.timeChanged();
        }
    }
}
