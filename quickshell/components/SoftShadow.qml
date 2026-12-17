import QtQuick
import QtQuick.Effects

// A subtle drop shadow for the voice card's floating pieces: `layer.enabled: true; layer.effect: SoftShadow {}`.
// The window needs a margin of at least ~16 px around the pieces, or it cuts the shadow off.
MultiEffect {
    shadowEnabled: true
    shadowColor: "black"
    shadowOpacity: 0.4
    shadowBlur: 0.55
    shadowVerticalOffset: 3
}
