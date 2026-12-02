import QtQuick 2.0

/*
 * A tablet: 30 px between groups, as on LunaCE's TouchPad, no shadows under
 * the launcher. Its own file because
 * the profile is process-wide (see run-tests.sh). The test body is
 * CardLookCase.qml.
 */
CardLookCase {
    name: "CardLookTablet"
    profile: "tp"
    gap: 30
}
