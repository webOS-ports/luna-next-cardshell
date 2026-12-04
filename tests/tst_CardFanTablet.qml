import QtQuick 2.0

/*
 * A tablet: the fan of LunaCE's TouchPad. Its own file because the profile is
 * process-wide (see run-tests.sh). The test body is CardFanCase.qml.
 * Positions in card widths, angles in degrees, worked out by hand: 0.35/3 of
 * a card a step, around the middle, 1024/90 degrees per card width.
 */
CardFanCase {
    name: "CardFanTablet"
    profile: "tp"
    scrolls: false
    ownStep: 0.35 / 3
    fans: [
        { tag: "one card", n: 1, active: 0, x: [0], angle: [0] },
        { tag: "three cards", n: 3, active: 2, x: [-0.11667, 0, 0.11667], angle: [-1.3274, 0.0, 1.3274] },
        { tag: "four cards", n: 4, active: 0, x: [-0.175, -0.05833, 0.05833, 0.175], angle: [-1.9911, -0.6637, 0.6637, 1.9911] },
        // no squeeze, and always around the middle
        { tag: "six cards", n: 6, active: 5, x: [-0.29167, -0.175, -0.05833, 0.05833, 0.175, 0.29167], angle: [-3.3186, -1.9911, -0.6637, 0.6637, 1.9911, 3.3186] }
    ]
}
