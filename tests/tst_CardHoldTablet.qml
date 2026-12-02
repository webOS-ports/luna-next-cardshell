import QtQuick 2.0

/*
 * A tablet: a card lifts to be dragged after 700 ms, as on LunaCE.
 * Its own file because the profile is process-wide (see run-tests.sh).
 * The test body is CardHoldCase.qml.
 */
CardHoldCase {
    name: "CardHoldTablet"
    profile: "tp"
    holdTime: 700
}
