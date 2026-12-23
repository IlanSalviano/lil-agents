import AppKit

/// Positions are in screen points. Moving a borderless window changes the
/// event's local coordinates, so never accumulate deltas in view space.
struct CharacterDrag {
    let start: CGPoint
    let originalCenter: CGPoint
    let pressedAt: CFTimeInterval
    private(set) var pointer: CGPoint
    private(set) var liftedAt: CFTimeInterval?
    private var lastMove: CFTimeInterval
    private(set) var angrySince: CFTimeInterval = 0
    private var angryUntil: CFTimeInterval = 0
    private var lateralSpeed: CGFloat = 0
    private var lastFrame: CFTimeInterval
    private var angularSpeed: CGFloat = 0
    private(set) var angle: CGFloat = 0

    init(pointer: CGPoint, center: CGPoint, time: CFTimeInterval) {
        start = pointer
        self.pointer = pointer
        originalCenter = center
        pressedAt = time
        lastMove = time
        lastFrame = time
    }

    var center: CGPoint {
        CGPoint(x: originalCenter.x + pointer.x - start.x,
                y: originalCenter.y + pointer.y - start.y)
    }

    mutating func track(_ point: CGPoint, at time: CFTimeInterval) {
        if liftedAt == nil && (time - pressedAt >= 0.25 || hypot(point.x - start.x, point.y - start.y) >= 4) {
            liftedAt = time
        }
        guard point != pointer else { return }
        let dx = point.x - pointer.x
        // A flick after a stationary hold starts a fresh velocity sample.
        if time - lastMove > 0.1 { lateralSpeed = 0 }
        let dt = min(0.1, max(time - lastMove, 1.0 / 240))
        lateralSpeed += (dx / dt - lateralSpeed) * (1 - exp(-dt * 24))
        if abs(lateralSpeed) > 220 && abs(dx) > abs(point.y - pointer.y) * 0.6 {
            if !isAngry(at: time) { angrySince = time }
            angryUntil = time + 0.65
        }
        lastMove = time
        pointer = point
    }

    func isAngry(at time: CFTimeInterval) -> Bool { time < angryUntil }

    /// A damped pendulum. The feet trail the pointer, then swing past center.
    mutating func swing(at time: CFTimeInterval) {
        let dt = min(max(time - lastFrame, 0), 1.0 / 30)
        lastFrame = time
        let speed = lateralSpeed * exp(-max(0, time - lastMove) * 22)
        let target = -min(0.32, max(-0.32, speed / 2600))
        angularSpeed += (230 * (target - angle) - 15 * angularSpeed) * dt
        angle += angularSpeed * dt
    }

    static func clampedCenter(_ center: CGPoint, size: CGSize, padding: CGFloat, in frame: CGRect) -> CGPoint {
        let x = min(frame.maxX - size.width / 2, max(frame.minX + size.width / 2, center.x))
        // Allow the transparent area below the shoes to overlap the Dock.
        let y = min(frame.maxY - size.height / 2, max(frame.minY + size.height / 2 - padding, center.y))
        return CGPoint(x: x, y: y)
    }
}

/// Distances are measured above the Dock, independent of screen origin.
/// Sample the trajectory by elapsed time so a missed display tick can't skip the ground.
struct CharacterFall {
    let releasedAt: CFTimeInterval
    let x: CGFloat
    let distance: CGFloat
    let brakeHeight: CGFloat
    let freeFallTime: Double
    let brakeTime: Double
    private static let gravity: CGFloat = 6400

    init?(center: CGPoint, ground: CGFloat, height: CGFloat, parachute: Bool, time: CFTimeInterval) {
        distance = center.y - ground
        guard distance >= max(130, height) else { return nil }
        x = center.x
        releasedAt = time
        brakeHeight = min(distance * 0.42, height * 0.81)
        freeFallTime = sqrt(2 * (distance - brakeHeight) / Self.gravity)
        brakeTime = parachute ? 0.88 : 0.38
    }

    func braking(at time: CFTimeInterval) -> Double {
        (time - releasedAt - freeFallTime) / brakeTime
    }

    func remaining(at time: CFTimeInterval) -> CGFloat {
        let elapsed = max(0, time - releasedAt)
        if elapsed < freeFallTime { return distance - 0.5 * Self.gravity * elapsed * elapsed }
        // Match the incoming speed, absorb the initial shock, then glide down.
        let progress = min(1, max(0, braking(at: time)))
        let speed = Self.gravity * freeFallTime
        let drag = max(0, (speed * brakeTime / brakeHeight - 1) / 0.45)
        return brakeHeight * (1 - progress) * (0.55 + 0.45 * exp(-drag * progress))
    }
}

/// A held Zenitsu keeps his legs down. Only the gaze changes during the long
/// pauses between blinks. A small shiver subsides after the initial lift.
struct ZenitsuHold {
    let cel: Int
    let tilt: CGFloat
    let lift: CGFloat

    init(elapsed t: Double, reduced: Bool) {
        guard !reduced else {
            (cel, tilt, lift) = (1, 0, 0)
            return
        }
        let phase = t.truncatingRemainder(dividingBy: 3.8)
        switch phase {
        case 0..<0.55: cel = 0
        case 1.85..<1.92, 2.03..<2.10: cel = 2
        case 1.92..<2.03: cel = 3
        default: cel = 1
        }
        let shiver = (0.005 + 0.011 * exp(-3 * t)) * sin(39 * t)
        tilt = 0.012 * sin(3 * t) + shiver
        lift = 9 * (1 - exp(-18 * t)) + 0.9 * sin(3.6 * t)
    }
}

/// Each character owns two four-cel strips: suspended and shaken.
/// Numbers in the timing tracks are cel indices, repeated to hold a key pose.
private struct Reaction {
    let sheet: String
    let row: Int
    let landingRow: Int?
    let held: [Int]
    let shaken: [Int]
    let fps: Double
    let sway: Double

    static func forName(_ name: String) -> Reaction {
        switch name {
        case "Bruce": // Slumps by the collar, then grabs his cap.
            return Reaction(sheet: "bruce-jazz", row: 0, landingRow: nil,
                            held: [0,1,2,3,3,3,3,2,1], shaken: [0,1,2,3,3,2], fps: 5, sway: 0.14)
        case "Jazz": // Catches the bag and swings it out.
            return Reaction(sheet: "bruce-jazz", row: 2, landingRow: nil,
                            held: [0,1,1,2,3,3,3,2], shaken: [0,1,2,3,3,2,1], fps: 8, sway: 0.11)
        case "Zenitsu": // Glances down and blinks. Flails only on a sideways flick.
            return Reaction(sheet: "zenitsu-inosuke", row: 0, landingRow: 0,
                            held: [0,1,2,3], shaken: [0,1,2,3,2,1], fps: 12, sway: 0.055)
        case "Inosuke": // Crossed guard and double slash.
            return Reaction(sheet: "zenitsu-inosuke", row: 2, landingRow: 1,
                            held: [0,1,2,3,3,2,3,3,1], shaken: [0,0,1,2,3,3,2,1], fps: 9, sway: 0.065)
        case "Tanjiro": // Breath control and a high parry.
            return Reaction(sheet: "tanjiro-nezuko", row: 0, landingRow: 2,
                            held: [0,1,2,3,3,3,3,2,1], shaken: [0,1,2,3,3,3,2,1], fps: 5.5, sway: 0.035)
        case "Nezuko": // Hides in her sleeves, winds up and kicks.
            return Reaction(sheet: "tanjiro-nezuko", row: 2, landingRow: 3,
                            held: [0,1,2,3,3,3,2,3,2,1], shaken: [0,1,2,2,3,3,2,1], fps: 8, sway: 0.085)
        case "Bill": // Catches his glasses, pumps his fist.
            return Reaction(sheet: "bill-amit", row: 0, landingRow: nil,
                            held: [0,1,2,2,3,3,3,2,1], shaken: [0,1,2,3,3,2], fps: 6.5, sway: 0.055)
        default: // Amit balances with open arms, signals stop, then folds them.
            return Reaction(sheet: "bill-amit", row: 2, landingRow: nil,
                            held: [0,1,2,3,3,3,2,1], shaken: [0,1,1,2,3,3,3,3], fps: 7, sway: 0.15)
        }
    }
}

final class PickupAnimation {
    private let name: String
    private let reaction: Reaction
    private let sprite = CALayer()
    private let canopy = CALayer()
    private let frames: [CGImage]
    private let scale: CGFloat
    private let direction: CGFloat
    private let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    private var currentFrame = -1
    var usesParachute: Bool { reaction.landingRow == nil }
    var canFall: Bool { !reduced }

    private static func strip(_ sheet: String, row: Int, columns: Int = 4) -> [CGImage] {
        guard let atlas = NSImage(named: "pickup-" + sheet)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        else { return [] }
        // Divide at integral pixel boundaries even for 1254px @1x atlases.
        return (0..<4).compactMap { i in
            let r = row + i / columns
            let c = i % columns
            let x = c * atlas.width / columns
            let y = r * atlas.height / columns
            return atlas.cropping(to: CGRect(x: x, y: y, width: (c + 1) * atlas.width / columns - x,
                                              height: (r + 1) * atlas.height / columns - y))
        }
    }

    init?(name: String, host: CALayer, height: CGFloat, facingRight: Bool, color: NSColor) {
        self.name = name
        reaction = Reaction.forName(name)
        scale = height / 200
        direction = facingRight != (name == "Bruce") ? 1 : -1
        let lift = name == "Zenitsu" ? Self.strip("zenitsu-hold", row: 0, columns: 2)
                                     : Self.strip(reaction.sheet, row: reaction.row)
        let shake = Self.strip(reaction.sheet, row: reaction.row + 1)
        let land = reaction.landingRow.map { Self.strip("landing", row: $0) } ?? []
        guard lift.count == 4, shake.count == 4, reaction.landingRow == nil || land.count == 4 else { return nil }
        frames = lift + shake + land
        sprite.minificationFilter = .trilinear
        canopy.isHidden = true
        if usesParachute { makeParachute(color) }
        host.addSublayer(canopy)
        host.addSublayer(sprite)
    }

    private func pose(_ index: Int, center: CGPoint, angle: CGFloat, lift: CGFloat) {
        if currentFrame != index {
            currentFrame = index
            sprite.contents = frames[index]
            let side = (name == "Nezuko" ? 102.0 : 144.0) * scale
            sprite.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        }
        let pivot = sprite.bounds.height * 0.29
        sprite.position = CGPoint(x: center.x, y: center.y + lift * scale + pivot)
        sprite.setAffineTransform(CGAffineTransform(rotationAngle: angle)
            .translatedBy(x: 0, y: -pivot).scaledBy(x: direction, y: 1))
    }

    func draw(_ drag: CharacterDrag, at time: CFTimeInterval, center: CGPoint) {
        guard let liftedAt = drag.liftedAt else { return }
        let angry = drag.isAngry(at: time)
        let elapsed = max(0, time - (angry ? drag.angrySince : liftedAt))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if name == "Zenitsu" && !angry {
            let hold = ZenitsuHold(elapsed: elapsed, reduced: reduced)
            // The two columns place the center of the ankles at x=321 and 284 of 627.
            let offset = (hold.cel.isMultiple(of: 2) ? -7.5 : 29.5) * 144 / 627
            let anchor = CGPoint(x: center.x + direction * offset * scale, y: center.y)
            pose(hold.cel, center: anchor, angle: reduced ? 0 : drag.angle + hold.tilt, lift: hold.lift)
            return
        }
        let track = angry ? reaction.shaken : reaction.held
        let fps = angry ? max(10, reaction.fps * 1.3) : reaction.fps
        let cel = reduced ? 3 : track[Int(elapsed * fps) % track.count]
        let beat = elapsed * fps * 2 * .pi / Double(track.count)
        var tilt = reaction.sway * sin(beat) + drag.angle
        var lift = 9 + 3 * sin(beat * 2)
        if name == "Zenitsu" { tilt += 0.06 * sin(elapsed * 59) }
        if name == "Nezuko" && angry && cel == 3 { tilt -= direction * 0.25 }
        if name == "Inosuke" && angry { lift += CGFloat(cel) * 3 }
        pose((angry ? 4 : 0) + cel, center: center, angle: reduced ? 0 : tilt, lift: reduced ? 0 : lift)
    }

    func drawFall(_ fall: CharacterFall, at time: CFTimeInterval, center: CGPoint) {
        let p = fall.braking(at: time)
        let t = time - fall.releasedAt
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if usesParachute {
            let open = min(1, max(0, p * 6))
            let collapse = min(1, max(0, (p - 1) * 5))
            let spread = (1 - pow(1 - open, 3)) * (1 - collapse)
            canopy.isHidden = spread < 0.01
            canopy.position = CGPoint(x: center.x, y: center.y + 17 * scale)
            canopy.setAffineTransform(CGAffineTransform(rotationAngle: 0.06 * sin(t * 8))
                .scaledBy(x: spread * scale, y: sqrt(spread) * scale))
            let cel = p < 0 ? 0 : min(3, Int(p * 5) + 1)
            pose(cel, center: center, angle: sin(8 * t) * reaction.sway * (1 - collapse),
                 lift: 10 * sin(.pi * open) - 4 * collapse)
        } else {
            let phase = p < 0 ? 0 : min(3, 1 + Int(p * 2.35))
            // The last cel is a crouch. Lower its soles to the Dock.
            let offsets: [CGFloat] = [6, 4, 0, name == "Nezuko" ? -5 : -8]
            let tilt = phase == 2 ? sin(p * .pi * 2) * 0.22 * direction : 0
            pose(8 + phase, center: center, angle: tilt, lift: offsets[phase])
        }
    }

    private func makeParachute(_ color: NSColor) {
        // Suspension lines converge on the two shoulders. Each fabric panel
        // has its own scalloped lower edge and shares the inflated crown.
        let cords = CGMutablePath()
        for i in 0...5 {
            cords.move(to: CGPoint(x: i < 3 ? -22 : 22, y: 0))
            cords.addLine(to: CGPoint(x: -100 + 40 * i, y: 82))
        }
        let lines = CAShapeLayer()
        lines.path = cords
        lines.strokeColor = NSColor.white.cgColor
        lines.lineWidth = 1.6
        lines.fillColor = nil
        lines.shadowColor = NSColor.black.cgColor
        lines.shadowOpacity = 0.65
        lines.shadowOffset = .zero
        lines.shadowRadius = 1
        canopy.addSublayer(lines)
        for i in 0..<5 {
            let left = CGFloat(-100 + 40 * i)
            let right = left + 40
            let path = CGMutablePath()
            path.move(to: CGPoint(x: left, y: 82))
            path.addQuadCurve(to: CGPoint(x: 0, y: 148), control: CGPoint(x: left * 0.97, y: 148))
            path.addQuadCurve(to: CGPoint(x: right, y: 82), control: CGPoint(x: right * 0.97, y: 148))
            path.addQuadCurve(to: CGPoint(x: left, y: 82), control: CGPoint(x: left + 20, y: 99))
            let panel = CAShapeLayer()
            panel.path = path
            panel.fillColor = (i.isMultiple(of: 2) ? color : NSColor.white).cgColor
            panel.strokeColor = NSColor.black.withAlphaComponent(0.4).cgColor
            panel.lineWidth = 1.25
            canopy.addSublayer(panel)
        }
    }

    func remove(from body: CALayer, landing: Bool) {
        canopy.removeFromSuperlayer()
        sprite.removeFromSuperlayer()
        body.isHidden = false
        guard landing, !reduced else { return }
        let bounce = CAKeyframeAnimation(keyPath: "transform")
        let rest = body.transform
        let squat = CATransform3DTranslate(rest, 0, -body.bounds.height * 0.032, 0)
        bounce.values = [CATransform3DScale(squat, 1.08, 0.90, 1),
                         CATransform3DScale(rest, 0.97, 1.04, 1), rest].map { NSValue(caTransform3D: $0) }
        bounce.keyTimes = [0, 0.55, 1]
        bounce.duration = 0.22
        body.add(bounce, forKey: "landing")
    }
}
