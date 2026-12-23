import Foundation

@main
struct CharacterDragTests {
    static func main() {
        let press = CGPoint(x: -530, y: 60)
        let center = CGPoint(x: -500, y: 100)
        var drag = CharacterDrag(pointer: press, center: center, time: 0)
        drag.track(CGPoint(x: -528, y: 61), at: 0.1)
        precondition(drag.liftedAt == nil, "Small mouse jitter must still allow a click")
        drag.track(press, at: 0.25)
        precondition(drag.liftedAt == 0.25, "Holding still should lift")
        drag.track(CGPoint(x: -530, y: 360), at: 0.35)
        precondition(drag.center == CGPoint(x: -500, y: 400), "Keep the grab offset")
        precondition(!drag.isAngry(at: 0.35), "Lifting vertically should only show fear")

        drag.track(CGPoint(x: -470, y: 360), at: 2)
        precondition(drag.isAngry(at: 2), "A flick after holding still must trigger anger")
        for sign: CGFloat in [-1, 1] {
            var flick = CharacterDrag(pointer: press, center: center, time: 0)
            flick.track(CGPoint(x: press.x + sign * 100, y: press.y), at: 0.05)
            flick.swing(at: 0.05)
            precondition(flick.liftedAt != nil && flick.isAngry(at: 0.4))
            precondition(sign * flick.angle < 0, "Feet should trail the pointer")
            for frame in 1...120 { flick.swing(at: 0.05 + Double(frame) / 60) }
            precondition(!flick.isAngry(at: 2) && abs(flick.angle) < 0.001)
            flick.track(press, at: 2.1)
            precondition(flick.liftedAt != nil, "Returning to the start must not open chat")
        }

        var gaze = Set<Int>()
        for tick in 0...1200 {
            let elapsed = Double(tick) / 120
            let hold = ZenitsuHold(elapsed: elapsed, reduced: false)
            gaze.insert(hold.cel)
            precondition(abs(hold.tilt) < 0.03, "A still hold should have only a small shiver")
            if elapsed > 0.3 { precondition(abs(hold.lift - 9) < 1, "No repeated vertical bouncing") }
            let still = ZenitsuHold(elapsed: elapsed, reduced: true)
            precondition(still.cel == 1 && still.lift == 0 && still.tilt == 0)
        }
        precondition(gaze == Set(0...3))
        print("PASS: Zenitsu's quiet hold, gaze, blink and Reduce Motion over ten seconds")

        let frame = CGRect(x: -1440, y: -100, width: 1440, height: 900)
        let size = CGSize(width: 100, height: 200)
        let low = CharacterDrag.clampedCenter(CGPoint(x: -2000, y: -200), size: size, padding: 30, in: frame)
        let high = CharacterDrag.clampedCenter(CGPoint(x: 200, y: 900), size: size, padding: 30, in: frame)
        precondition(low == CGPoint(x: -1390, y: -30) && high == CGPoint(x: -50, y: 700))
        for height: CGFloat in [100, 150, 200] {
            for parachute in [true, false] {
                let lowDrop = CharacterFall(center: .init(x: 10, y: 150), ground: 90,
                                            height: height, parachute: parachute, time: 10)
                precondition(lowDrop == nil)
                let highDrop = CharacterFall(center: .init(x: -450, y: 960), ground: 90,
                                             height: height, parachute: parachute, time: 10)!
                precondition(highDrop.x == -450 && highDrop.remaining(at: 10) == 870)
                let d1 = highDrop.remaining(at: 10.1)
                let d2 = highDrop.remaining(at: 10.2)
                precondition(d1 - d2 > 870 - d1, "Fall accelerates")
                let opening = 10 + highDrop.freeFallTime
                precondition(abs(highDrop.remaining(at: opening) - highDrop.brakeHeight) < 0.001)
                precondition(highDrop.brakeHeight < height)
                var previous: CGFloat = 870
                for tick in 1...240 {
                    let y = highDrop.remaining(at: 10 + Double(tick) / 120)
                    precondition(y <= previous && y >= 0, "No reversal or tunneling through the Dock")
                    previous = y
                }
                precondition(previous == 0 && highDrop.remaining(at: 500) == 0)
            }
        }
        print("PASS: gravity, braking and landing at all sizes")
        print("PASS: click, hold, vertical lift, lateral flicks, settling and screen limits")
    }
}
