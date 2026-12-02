import QtQuick 2.0

/*
 * A phone: the fan of webOS 2.2.4. The test body is CardFanCase.qml.
 * Positions in card widths, angles in degrees, worked out from 2.2.4's
 * numbers by hand: a third of a card a step, 100/480 and 50/480 the squeeze
 * limits, 16 degrees per card width.
 */
CardFanCase {
    name: "CardFan"
    // -0.3 is past -100/480 and squeezed: (-0.3 - 4 * 100/480) / 5 = -0.22667
    pinched: 0.52667
    fans: [
        { tag: "one card", n: 1, active: 0, x: [0], angle: [0] },
        { tag: "two cards", n: 2, active: 1, x: [-0.16667, 0.16667], angle: [-2.6667, 2.6667] },
        // -1/3 squeezed: (-1/3 - 4 * 100/480) / 5
        { tag: "three cards", n: 3, active: 2, x: [-0.23333, 0, 0.33333], angle: [-3.7333, 0, 5.3333] },
        { tag: "four cards", n: 4, active: 3, x: [-0.23333, 0, 0.33333, 0.66667],
          angle: [-3.7333, 0, 5.3333, 10.6667] },
        // anchored on the second card, as it is the current one or before it;
        // 4/3 squeezed: (4/3 + 4 * 530/480) / 5
        { tag: "six cards, the first current", n: 6, active: 0,
          x: [-0.23333, 0, 0.33333, 0.66667, 1, 1.15000],
          angle: [-3.7333, 0, 5.3333, 10.6667, 16, 18.4] },
        // anchored on the fourth from the end, at most: -1 and -2/3 squeezed
        { tag: "six cards, the last current", n: 6, active: 5,
          x: [-0.36667, -0.3, -0.23333, 0, 0.33333, 0.66667],
          angle: [-5.8667, -4.8, -3.7333, 0, 5.3333, 10.6667] }
    ]
}
