import QtQuick
import qs

// The voice assistant's face in its card: the rig's cat (the one on the terminals and in Kitty Cam), wearing a
// tracking pose made up from what the assistant does, so its head is the real 3D one: it turns and nods.
//   - the expression is the one the model tagged (Voice.emotion), else what the state shows (thinking, muted, …),
//   - the mouth follows the voice itself (Voice.mouth, from the synthesised samples, not from the speakers),
//   - motions the model tagged (hop, jolt) play as they come.
// It is not connected to the terminal cats (Pet).
Item {
    id: root

    property int size: 130

    readonly property string expression: Voice.emotion || stateExpression
    readonly property string stateExpression: {
        if (!Voice.connected || Voice.state === "error")
            return Voice.connected ? "startled" : "sleepy";
        if (Voice.muted || Voice.state === "loading")
            return "sleepy";
        if (Voice.state === "thinking" || Voice.state === "compacting")
            return "thinking";
        return "neutral";
    }

    // Where the head points and how the brows sit for an expression: yaw (+ is to the screen's right), pitch
    // (+ is down), roll, brow (+ perks the ears), smile (blushes).
    readonly property var looks: ({
            thinking: {
                yaw: -0.5,
                pitch: -0.35,
                brow: 0.4
            },
            sad: {
                pitch: 0.5,
                brow: -0.6
            },
            confused: {
                yaw: 0.3,
                roll: 0.25,
                brow: 0.5
            },
            happy: {
                pitch: -0.1,
                brow: 0.3,
                smile: 0.6
            },
            laugh: {
                pitch: -0.2,
                brow: 0.4,
                smile: 0.8
            },
            purr: {
                roll: 0.1,
                smile: 0.6
            },
            startled: {
                pitch: -0.2,
                brow: 1
            },
            impressed: {
                pitch: -0.2,
                brow: 1,
                smile: 0.4
            },
            cool: {
                yaw: 0.25,
                pitch: -0.1
            },
            sleepy: {
                pitch: 0.35,
                brow: -0.5
            }
        })

    implicitWidth: size
    implicitHeight: cat.implicitHeight

    property var cur: ({
            yaw: 0,
            pitch: 0,
            roll: 0,
            brow: 0,
            smile: 0
        })

    Cat {
        id: cat

        implicitWidth: root.size
        expression: root.expression
        restMouth: true // the expression's own mouth shows between words
        trackBlink: false // the cat blinks by itself,
        blinkLength: 0.4 // slowly: at 30 fps the default 0.16 s was a flicker
        curveRenderer: false
        backing: Theme.surface // behind the cat only, like the terminals' background (matugen's, 90 % opaque)
        backingOpacity: 0.9
        blinkClosed: true // and not squashed: the eyes broke up on the turned head
        fps: 30
    }

    Connections {
        target: Voice
        function onMotionSeqChanged() {
            if (Voice.motion !== "")
                cat.act(Voice.motion, 1);
        }
    }

    // A new pose 30 times a second: eased towards the expression's look, plus a slow sway (more while it
    // speaks) and a nod with the mouth's opening.
    Timer {
        property double last: Date.now()

        interval: 1000 / 30
        repeat: true
        running: root.visible
        onTriggered: {
            const now = Date.now(), dt = Math.min((now - last) / 1000, 0.1), t = now / 1000;
            last = now;
            const goal = root.looks[root.expression] ?? {}, k = 1 - Math.exp(-dt / 0.25), cur = root.cur;
            for (const key in cur)
                cur[key] += ((goal[key] ?? 0) - cur[key]) * k;
            const m = Voice.mouth, talking = m[0] > 0 ? 1 : 0.4;
            const yaw = 0.02 + cur.yaw + 0.14 * talking * Math.sin(t * 0.8), pitch = cur.pitch + 0.08 * Math.sin(t * 1.1 + 1) + 0.16 * m[1];
            cat.pose = {
                yaw: yaw,
                pitch: pitch,
                roll: cur.roll,
                x: 0,
                y: 0,
                blinkL: 0,
                blinkR: 0,
                gazeX: yaw * 0.6,
                gazeY: pitch * 0.6,
                brow: cur.brow,
                smile: cur.smile,
                open: m[1],
                wide: m[2],
                round: m[3]
            };
        }
    }
}
