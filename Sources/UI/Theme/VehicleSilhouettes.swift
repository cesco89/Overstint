import SwiftUI

// MARK: - Normalized Aspect-Fitted Canvas

private struct SilhouetteCanvas: Sendable {
    let originX: CGFloat
    let originY: CGFloat
    let width: CGFloat
    let height: CGFloat

    init(fitting rect: CGRect, aspectRatio: CGFloat = 2.2) {
        let safeWidth = max(1, rect.width)
        let safeHeight = max(1, rect.height)
        if safeWidth / safeHeight > aspectRatio {
            self.height = safeHeight
            self.width = safeHeight * aspectRatio
        } else {
            self.width = safeWidth
            self.height = safeWidth / aspectRatio
        }
        self.originX = rect.midX - self.width * 0.5
        self.originY = rect.midY - self.height * 0.5
    }

    func pt(_ nx: CGFloat, _ ny: CGFloat) -> CGPoint {
        CGPoint(x: originX + nx * width, y: originY + ny * height)
    }

    func radius(_ nr: CGFloat) -> CGFloat {
        nr * height
    }

    func circleRect(cx: CGFloat, cy: CGFloat, radiusNr: CGFloat) -> CGRect {
        let center = pt(cx, cy)
        let r = radius(radiusNr)
        return CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
    }

    func ellipseRect(_ nx: CGFloat, _ ny: CGFloat, _ nw: CGFloat, _ nh: CGFloat) -> CGRect {
        CGRect(
            x: originX + nx * width,
            y: originY + ny * height,
            width: nw * width,
            height: nh * height
        )
    }
}

private struct WheelSpec: Sendable {
    let cx: CGFloat
    let cy: CGFloat
    let radius: CGFloat
    let rimRadius: CGFloat
}

private extension SilhouetteCategory {
    var wheels: [WheelSpec] {
        switch self {
        case .sedan:
            [
                WheelSpec(cx: 0.24, cy: 0.745, radius: 0.135, rimRadius: 0.080),
                WheelSpec(cx: 0.76, cy: 0.745, radius: 0.135, rimRadius: 0.080)
            ]
        case .hatchback:
            [
                WheelSpec(cx: 0.245, cy: 0.745, radius: 0.135, rimRadius: 0.080),
                WheelSpec(cx: 0.745, cy: 0.745, radius: 0.135, rimRadius: 0.080)
            ]
        case .suv:
            [
                WheelSpec(cx: 0.24, cy: 0.728, radius: 0.152, rimRadius: 0.090),
                WheelSpec(cx: 0.76, cy: 0.728, radius: 0.152, rimRadius: 0.090)
            ]
        case .wagon:
            [
                WheelSpec(cx: 0.25, cy: 0.745, radius: 0.135, rimRadius: 0.080),
                WheelSpec(cx: 0.77, cy: 0.745, radius: 0.135, rimRadius: 0.080)
            ]
        case .sportCar:
            [
                WheelSpec(cx: 0.25, cy: 0.738, radius: 0.142, rimRadius: 0.092),
                WheelSpec(cx: 0.76, cy: 0.738, radius: 0.142, rimRadius: 0.092)
            ]
        case .nakedMoto:
            [
                WheelSpec(cx: 0.25, cy: 0.655, radius: 0.225, rimRadius: 0.152),
                WheelSpec(cx: 0.75, cy: 0.655, radius: 0.225, rimRadius: 0.152)
            ]
        case .touringMoto:
            [
                WheelSpec(cx: 0.25, cy: 0.665, radius: 0.215, rimRadius: 0.142),
                WheelSpec(cx: 0.76, cy: 0.665, radius: 0.215, rimRadius: 0.142)
            ]
        case .sportMoto:
            [
                WheelSpec(cx: 0.25, cy: 0.655, radius: 0.225, rimRadius: 0.155),
                WheelSpec(cx: 0.75, cy: 0.655, radius: 0.225, rimRadius: 0.155)
            ]
        case .scooter:
            [
                WheelSpec(cx: 0.255, cy: 0.715, radius: 0.165, rimRadius: 0.105),
                WheelSpec(cx: 0.735, cy: 0.715, radius: 0.165, rimRadius: 0.105)
            ]
        case .generic:
            [
                WheelSpec(cx: 0.24, cy: 0.74, radius: 0.140, rimRadius: 0.084),
                WheelSpec(cx: 0.76, cy: 0.74, radius: 0.140, rimRadius: 0.084)
            ]
        }
    }
}

// MARK: - Ground Shadow Shape

/// Normalized elliptical shadow anchored directly beneath the vehicle's contact patch.
struct VehicleGroundShadowShape: Shape, Sendable {
    func path(in rect: CGRect) -> Path {
        let c = SilhouetteCanvas(fitting: rect)
        var path = Path()
        path.addEllipse(in: c.ellipseRect(0.08, 0.855, 0.84, 0.075))
        return path
    }
}

// MARK: - Vehicle Body Shape (All 10 Categories)

/// Custom vector body silhouette shape covering all 10 `SilhouetteCategory` cases.
struct VehicleBodyShape: Shape, Sendable {
    let category: SilhouetteCategory

    func path(in rect: CGRect) -> Path {
        let c = SilhouetteCanvas(fitting: rect)
        switch category {
        case .sedan:
            return sedanBody(c)
        case .hatchback:
            return hatchbackBody(c)
        case .suv:
            return suvBody(c)
        case .wagon:
            return wagonBody(c)
        case .sportCar:
            return sportCarBody(c)
        case .nakedMoto:
            return nakedMotoBody(c)
        case .touringMoto:
            return touringMotoBody(c)
        case .sportMoto:
            return sportMotoBody(c)
        case .scooter:
            return scooterBody(c)
        case .generic:
            return genericBody(c)
        }
    }

    private func sedanBody(_ c: SilhouetteCanvas) -> Path {
        buildCarBody(
            c,
            rearStart: CGPoint(x: 0.065, y: 0.745),
            topOutline: { path in
                path.addQuadCurve(to: c.pt(0.062, 0.54), control: c.pt(0.048, 0.65))
                path.addQuadCurve(to: c.pt(0.085, 0.455), control: c.pt(0.064, 0.47))
                path.addLine(to: c.pt(0.175, 0.445))
                path.addQuadCurve(to: c.pt(0.305, 0.245), control: c.pt(0.23, 0.33))
                path.addQuadCurve(to: c.pt(0.555, 0.245), control: c.pt(0.43, 0.23))
                path.addLine(to: c.pt(0.70, 0.435))
                path.addQuadCurve(to: c.pt(0.925, 0.50), control: c.pt(0.83, 0.44))
                path.addQuadCurve(to: c.pt(0.942, 0.67), control: c.pt(0.955, 0.57))
                path.addQuadCurve(to: c.pt(0.92, 0.755), control: c.pt(0.945, 0.75))
            },
            rearWheel: (0.24, 0.745, 0.165),
            frontWheel: (0.76, 0.745, 0.165),
            rockerY: 0.755
        )
    }

    private func buildCarBody(
        _ c: SilhouetteCanvas,
        rearStart: CGPoint,
        topOutline: (inout Path) -> Void,
        rearWheel: (cx: CGFloat, cy: CGFloat, archR: CGFloat),
        frontWheel: (cx: CGFloat, cy: CGFloat, archR: CGFloat),
        rockerY: CGFloat
    ) -> Path {
        var p = Path()
        p.move(to: c.pt(rearStart.x, rearStart.y))
        topOutline(&p)
        // Return right-to-left along rocker with properly reversed wheel arches
        addWheelArchRightToLeft(
            to: &p,
            c: c,
            cx: frontWheel.cx,
            cy: frontWheel.cy,
            archRadiusNr: frontWheel.archR,
            rockerY: rockerY
        )
        addWheelArchRightToLeft(
            to: &p,
            c: c,
            cx: rearWheel.cx,
            cy: rearWheel.cy,
            archRadiusNr: rearWheel.archR,
            rockerY: rockerY
        )
        p.addLine(to: c.pt(rearStart.x, rearStart.y))
        p.closeSubpath()
        return p
    }

    private func addWheelArchRightToLeft(
        to path: inout Path,
        c: SilhouetteCanvas,
        cx: CGFloat,
        cy: CGFloat,
        archRadiusNr: CGFloat,
        rockerY: CGFloat
    ) {
        let kappa: CGFloat = 0.5522847498
        let rx = archRadiusNr / 2.2
        let ry = archRadiusNr

        path.addLine(to: c.pt(cx + rx, rockerY))
        path.addCurve(
            to: c.pt(cx, cy - ry),
            control1: c.pt(cx + rx, cy - kappa * ry),
            control2: c.pt(cx + kappa * rx, cy - ry)
        )
        path.addCurve(
            to: c.pt(cx - rx, rockerY),
            control1: c.pt(cx - kappa * rx, cy - ry),
            control2: c.pt(cx - rx, cy - kappa * ry)
        )
    }

    private func hatchbackBody(_ c: SilhouetteCanvas) -> Path {
        buildCarBody(
            c,
            rearStart: CGPoint(x: 0.10, y: 0.745),
            topOutline: { p in
                p.addQuadCurve(to: c.pt(0.095, 0.53), control: c.pt(0.085, 0.65))
                p.addQuadCurve(to: c.pt(0.13, 0.42), control: c.pt(0.10, 0.45))
                p.addQuadCurve(to: c.pt(0.205, 0.225), control: c.pt(0.16, 0.30))
                p.addQuadCurve(to: c.pt(0.53, 0.225), control: c.pt(0.36, 0.21))
                p.addLine(to: c.pt(0.685, 0.435))
                p.addQuadCurve(to: c.pt(0.895, 0.505), control: c.pt(0.80, 0.44))
                p.addQuadCurve(to: c.pt(0.908, 0.67), control: c.pt(0.92, 0.57))
                p.addQuadCurve(to: c.pt(0.885, 0.755), control: c.pt(0.91, 0.75))
            },
            rearWheel: (0.245, 0.745, 0.165),
            frontWheel: (0.745, 0.745, 0.165),
            rockerY: 0.755
        )
    }

    private func suvBody(_ c: SilhouetteCanvas) -> Path {
        buildCarBody(
            c,
            rearStart: CGPoint(x: 0.085, y: 0.695),
            topOutline: { p in
                p.addQuadCurve(to: c.pt(0.078, 0.44), control: c.pt(0.068, 0.58))
                p.addLine(to: c.pt(0.135, 0.185))
                p.addQuadCurve(to: c.pt(0.17, 0.165), control: c.pt(0.145, 0.165))
                p.addLine(to: c.pt(0.57, 0.165))
                p.addLine(to: c.pt(0.695, 0.405))
                p.addQuadCurve(to: c.pt(0.915, 0.445), control: c.pt(0.82, 0.405))
                p.addQuadCurve(to: c.pt(0.932, 0.635), control: c.pt(0.942, 0.53))
                p.addQuadCurve(to: c.pt(0.905, 0.695), control: c.pt(0.932, 0.695))
            },
            rearWheel: (0.24, 0.728, 0.185),
            frontWheel: (0.76, 0.728, 0.185),
            rockerY: 0.695
        )
    }

    private func wagonBody(_ c: SilhouetteCanvas) -> Path {
        buildCarBody(
            c,
            rearStart: CGPoint(x: 0.062, y: 0.745),
            topOutline: { p in
                p.addQuadCurve(to: c.pt(0.060, 0.52), control: c.pt(0.048, 0.64))
                p.addQuadCurve(to: c.pt(0.082, 0.445), control: c.pt(0.062, 0.46))
                p.addLine(to: c.pt(0.16, 0.235))
                p.addQuadCurve(to: c.pt(0.565, 0.235), control: c.pt(0.36, 0.22))
                p.addLine(to: c.pt(0.705, 0.435))
                p.addQuadCurve(to: c.pt(0.93, 0.50), control: c.pt(0.835, 0.44))
                p.addQuadCurve(to: c.pt(0.945, 0.675), control: c.pt(0.955, 0.57))
                p.addQuadCurve(to: c.pt(0.922, 0.755), control: c.pt(0.945, 0.75))
            },
            rearWheel: (0.25, 0.745, 0.165),
            frontWheel: (0.77, 0.745, 0.165),
            rockerY: 0.755
        )
    }

    private func sportCarBody(_ c: SilhouetteCanvas) -> Path {
        buildCarBody(
            c,
            rearStart: CGPoint(x: 0.065, y: 0.755),
            topOutline: { p in
                p.addQuadCurve(to: c.pt(0.068, 0.51), control: c.pt(0.052, 0.64))
                p.addLine(to: c.pt(0.062, 0.415))
                p.addLine(to: c.pt(0.092, 0.415))
                p.addLine(to: c.pt(0.125, 0.455))
                p.addCurve(
                    to: c.pt(0.49, 0.28),
                    control1: c.pt(0.24, 0.37),
                    control2: c.pt(0.37, 0.28)
                )
                p.addLine(to: c.pt(0.665, 0.46))
                p.addCurve(
                    to: c.pt(0.945, 0.58),
                    control1: c.pt(0.79, 0.475),
                    control2: c.pt(0.90, 0.52)
                )
                p.addQuadCurve(to: c.pt(0.938, 0.755), control: c.pt(0.96, 0.70))
            },
            rearWheel: (0.25, 0.738, 0.172),
            frontWheel: (0.76, 0.738, 0.172),
            rockerY: 0.765
        )
    }

    private func genericBody(_ c: SilhouetteCanvas) -> Path {
        buildCarBody(
            c,
            rearStart: CGPoint(x: 0.072, y: 0.735),
            topOutline: { p in
                p.addQuadCurve(to: c.pt(0.072, 0.52), control: c.pt(0.056, 0.63))
                p.addQuadCurve(to: c.pt(0.11, 0.435), control: c.pt(0.08, 0.45))
                p.addQuadCurve(to: c.pt(0.235, 0.235), control: c.pt(0.165, 0.31))
                p.addQuadCurve(to: c.pt(0.55, 0.235), control: c.pt(0.39, 0.215))
                p.addLine(to: c.pt(0.69, 0.435))
                p.addQuadCurve(to: c.pt(0.922, 0.505), control: c.pt(0.82, 0.44))
                p.addQuadCurve(to: c.pt(0.935, 0.67), control: c.pt(0.948, 0.57))
                p.addQuadCurve(to: c.pt(0.912, 0.735), control: c.pt(0.935, 0.735))
            },
            rearWheel: (0.24, 0.74, 0.170),
            frontWheel: (0.76, 0.74, 0.170),
            rockerY: 0.735
        )
    }

    private func nakedMotoBody(_ c: SilhouetteCanvas) -> Path {
        var p = Path()
        p.move(to: c.pt(0.20, 0.375))
        p.addLine(to: c.pt(0.31, 0.435))
        p.addQuadCurve(to: c.pt(0.43, 0.455), control: c.pt(0.37, 0.475))
        p.addCurve(
            to: c.pt(0.625, 0.335),
            control1: c.pt(0.475, 0.32),
            control2: c.pt(0.56, 0.285)
        )
        p.addLine(to: c.pt(0.685, 0.365))
        p.addQuadCurve(to: c.pt(0.65, 0.465), control: c.pt(0.69, 0.42))
        p.addLine(to: c.pt(0.59, 0.685))
        p.addLine(to: c.pt(0.425, 0.685))
        p.addLine(to: c.pt(0.36, 0.525))
        p.addLine(to: c.pt(0.21, 0.43))
        p.closeSubpath()
        return p
    }

    private func touringMotoBody(_ c: SilhouetteCanvas) -> Path {
        var p = Path()
        p.move(to: c.pt(0.11, 0.31))
        p.addQuadCurve(to: c.pt(0.275, 0.31), control: c.pt(0.19, 0.285))
        p.addLine(to: c.pt(0.305, 0.435))
        p.addQuadCurve(to: c.pt(0.44, 0.455), control: c.pt(0.375, 0.48))
        p.addCurve(
            to: c.pt(0.63, 0.305),
            control1: c.pt(0.485, 0.32),
            control2: c.pt(0.57, 0.285)
        )
        p.addLine(to: c.pt(0.715, 0.355))
        p.addQuadCurve(to: c.pt(0.67, 0.555), control: c.pt(0.74, 0.45))
        p.addLine(to: c.pt(0.615, 0.695))
        p.addLine(to: c.pt(0.40, 0.695))
        p.addLine(to: c.pt(0.34, 0.575))
        p.addLine(to: c.pt(0.145, 0.575))
        p.addQuadCurve(to: c.pt(0.11, 0.31), control: c.pt(0.10, 0.45))
        p.closeSubpath()
        return p
    }

    private func sportMotoBody(_ c: SilhouetteCanvas) -> Path {
        var p = Path()
        p.move(to: c.pt(0.17, 0.30))
        p.addLine(to: c.pt(0.35, 0.46))
        p.addQuadCurve(to: c.pt(0.42, 0.47), control: c.pt(0.385, 0.485))
        p.addCurve(
            to: c.pt(0.625, 0.335),
            control1: c.pt(0.465, 0.33),
            control2: c.pt(0.555, 0.30)
        )
        p.addQuadCurve(to: c.pt(0.76, 0.405), control: c.pt(0.70, 0.345))
        p.addQuadCurve(to: c.pt(0.69, 0.56), control: c.pt(0.76, 0.49))
        p.addLine(to: c.pt(0.64, 0.705))
        p.addLine(to: c.pt(0.39, 0.705))
        p.addLine(to: c.pt(0.345, 0.53))
        p.addLine(to: c.pt(0.175, 0.355))
        p.closeSubpath()
        return p
    }

    private func scooterBody(_ c: SilhouetteCanvas) -> Path {
        var p = Path()
        p.move(to: c.pt(0.15, 0.415))
        p.addQuadCurve(to: c.pt(0.24, 0.39), control: c.pt(0.185, 0.385))
        p.addQuadCurve(to: c.pt(0.43, 0.42), control: c.pt(0.335, 0.39))
        p.addQuadCurve(to: c.pt(0.455, 0.685), control: c.pt(0.455, 0.54))
        // Step-through floorboard
        p.addLine(to: c.pt(0.615, 0.685))
        p.addQuadCurve(to: c.pt(0.645, 0.27), control: c.pt(0.625, 0.48))
        p.addQuadCurve(to: c.pt(0.68, 0.205), control: c.pt(0.645, 0.21))
        p.addQuadCurve(to: c.pt(0.71, 0.275), control: c.pt(0.71, 0.21))
        p.addQuadCurve(to: c.pt(0.755, 0.565), control: c.pt(0.755, 0.41))
        p.addQuadCurve(to: c.pt(0.665, 0.62), control: c.pt(0.71, 0.625))
        p.addLine(to: c.pt(0.62, 0.735))
        p.addLine(to: c.pt(0.42, 0.735))
        p.addQuadCurve(to: c.pt(0.345, 0.575), control: c.pt(0.395, 0.63))
        p.addQuadCurve(to: c.pt(0.145, 0.595), control: c.pt(0.24, 0.51))
        p.addQuadCurve(to: c.pt(0.15, 0.415), control: c.pt(0.135, 0.50))
        p.closeSubpath()
        return p
    }
}

// MARK: - Greenhouse Window Cutouts (Cars)

/// Side greenhouse window shapes for four-wheeled silhouettes.
struct VehicleGreenhouseShape: Shape, Sendable {
    let category: SilhouetteCategory

    func path(in rect: CGRect) -> Path {
        let c = SilhouetteCanvas(fitting: rect)
        var p = Path()

        switch category {
        case .sedan:
            p.move(to: c.pt(0.225, 0.43))
            p.addQuadCurve(to: c.pt(0.32, 0.285), control: c.pt(0.265, 0.34))
            p.addLine(to: c.pt(0.54, 0.285))
            p.addLine(to: c.pt(0.665, 0.43))
            p.closeSubpath()

        case .hatchback:
            p.move(to: c.pt(0.16, 0.425))
            p.addQuadCurve(to: c.pt(0.22, 0.265), control: c.pt(0.185, 0.33))
            p.addLine(to: c.pt(0.515, 0.265))
            p.addLine(to: c.pt(0.645, 0.425))
            p.closeSubpath()

        case .suv:
            p.move(to: c.pt(0.135, 0.405))
            p.addLine(to: c.pt(0.175, 0.215))
            p.addLine(to: c.pt(0.555, 0.215))
            p.addLine(to: c.pt(0.665, 0.405))
            p.closeSubpath()

        case .wagon:
            p.move(to: c.pt(0.14, 0.43))
            p.addLine(to: c.pt(0.185, 0.275))
            p.addLine(to: c.pt(0.55, 0.275))
            p.addLine(to: c.pt(0.665, 0.43))
            p.closeSubpath()

        case .sportCar:
            p.move(to: c.pt(0.275, 0.455))
            p.addCurve(
                to: c.pt(0.485, 0.315),
                control1: c.pt(0.35, 0.385),
                control2: c.pt(0.415, 0.315)
            )
            p.addLine(to: c.pt(0.625, 0.455))
            p.closeSubpath()

        case .generic:
            p.move(to: c.pt(0.20, 0.425))
            p.addQuadCurve(to: c.pt(0.26, 0.275), control: c.pt(0.22, 0.33))
            p.addLine(to: c.pt(0.535, 0.275))
            p.addLine(to: c.pt(0.655, 0.425))
            p.closeSubpath()

        case .nakedMoto, .touringMoto, .sportMoto, .scooter:
            break
        }

        return p
    }
}

// MARK: - Detail Linework (Pillars, Forks, Windscreens, Exhausts)

/// Crisp structural linework adding pillars, motorcycle forks, swingarms, windscreens, and exhaust accents.
struct VehicleDetailShape: Shape, Sendable {
    let category: SilhouetteCategory

    func path(in rect: CGRect) -> Path {
        let c = SilhouetteCanvas(fitting: rect)
        var p = Path()

        switch category {
        case .sedan:
            p.move(to: c.pt(0.445, 0.285))
            p.addLine(to: c.pt(0.445, 0.43))
            p.move(to: c.pt(0.18, 0.48))
            p.addLine(to: c.pt(0.84, 0.495))

        case .hatchback:
            p.move(to: c.pt(0.42, 0.265))
            p.addLine(to: c.pt(0.42, 0.425))
            p.move(to: c.pt(0.17, 0.47))
            p.addLine(to: c.pt(0.82, 0.49))

        case .suv:
            p.move(to: c.pt(0.34, 0.215))
            p.addLine(to: c.pt(0.34, 0.405))
            p.move(to: c.pt(0.485, 0.215))
            p.addLine(to: c.pt(0.485, 0.405))
            // Roof rail
            p.move(to: c.pt(0.18, 0.145))
            p.addLine(to: c.pt(0.54, 0.145))

        case .wagon:
            p.move(to: c.pt(0.30, 0.275))
            p.addLine(to: c.pt(0.30, 0.43))
            p.move(to: c.pt(0.455, 0.275))
            p.addLine(to: c.pt(0.455, 0.43))
            p.move(to: c.pt(0.185, 0.215))
            p.addLine(to: c.pt(0.535, 0.215))

        case .sportCar:
            p.move(to: c.pt(0.455, 0.325))
            p.addLine(to: c.pt(0.445, 0.455))
            // Side intake crease
            p.move(to: c.pt(0.35, 0.625))
            p.addQuadCurve(to: c.pt(0.58, 0.61), control: c.pt(0.46, 0.635))

        case .generic:
            p.move(to: c.pt(0.435, 0.275))
            p.addLine(to: c.pt(0.435, 0.425))

        case .nakedMoto:
            // Handlebar & riser
            p.move(to: c.pt(0.60, 0.305))
            p.addLine(to: c.pt(0.565, 0.205))
            p.addLine(to: c.pt(0.535, 0.205))
            // Inverted fork
            p.move(to: c.pt(0.625, 0.305))
            p.addLine(to: c.pt(0.75, 0.655))
            // Rear swingarm
            p.move(to: c.pt(0.415, 0.615))
            p.addLine(to: c.pt(0.25, 0.655))
            // Upswept muffler
            p.move(to: c.pt(0.45, 0.695))
            p.addLine(to: c.pt(0.255, 0.565))

        case .touringMoto:
            // Tall touring windscreen
            p.move(to: c.pt(0.685, 0.34))
            p.addQuadCurve(to: c.pt(0.615, 0.145), control: c.pt(0.665, 0.215))
            // Handlebar
            p.move(to: c.pt(0.61, 0.31))
            p.addLine(to: c.pt(0.57, 0.245))
            // Fork
            p.move(to: c.pt(0.64, 0.335))
            p.addLine(to: c.pt(0.76, 0.665))
            // Pannier lid seam
            p.move(to: c.pt(0.135, 0.435))
            p.addLine(to: c.pt(0.295, 0.435))
            // Swingarm
            p.move(to: c.pt(0.41, 0.62))
            p.addLine(to: c.pt(0.25, 0.665))

        case .sportMoto:
            // Tucked racing windscreen
            p.move(to: c.pt(0.73, 0.355))
            p.addQuadCurve(to: c.pt(0.605, 0.255), control: c.pt(0.67, 0.265))
            // Clip-on handlebar
            p.move(to: c.pt(0.625, 0.34))
            p.addLine(to: c.pt(0.585, 0.355))
            // Steep USD fork
            p.move(to: c.pt(0.64, 0.34))
            p.addLine(to: c.pt(0.75, 0.655))
            // Swingarm
            p.move(to: c.pt(0.40, 0.625))
            p.addLine(to: c.pt(0.25, 0.655))
            // Racing exhaust
            p.move(to: c.pt(0.44, 0.705))
            p.addLine(to: c.pt(0.23, 0.53))

        case .scooter:
            // Mirror & flyscreen stalk
            p.move(to: c.pt(0.665, 0.21))
            p.addLine(to: c.pt(0.64, 0.13))
            p.addLine(to: c.pt(0.618, 0.13))
            // Front fork
            p.move(to: c.pt(0.70, 0.46))
            p.addLine(to: c.pt(0.735, 0.715))
            // CVT & exhaust arm
            p.move(to: c.pt(0.44, 0.695))
            p.addLine(to: c.pt(0.255, 0.715))
        }

        return p
    }
}

// MARK: - Circular Tires & Rims

/// Outer circular tire shapes scaled with exact 1:1 aspect ratio so wheels never stretch.
struct VehicleWheelTireShape: Shape, Sendable {
    let category: SilhouetteCategory

    func path(in rect: CGRect) -> Path {
        let c = SilhouetteCanvas(fitting: rect)
        var p = Path()
        for wheel in category.wheels {
            p.addEllipse(in: c.circleRect(cx: wheel.cx, cy: wheel.cy, radiusNr: wheel.radius))
        }
        return p
    }
}

/// Contrasting inner alloy rim circles and center hubs.
struct VehicleWheelRimShape: Shape, Sendable {
    let category: SilhouetteCategory

    func path(in rect: CGRect) -> Path {
        let c = SilhouetteCanvas(fitting: rect)
        var p = Path()
        for wheel in category.wheels {
            p.addEllipse(in: c.circleRect(cx: wheel.cx, cy: wheel.cy, radiusNr: wheel.rimRadius))
            p.addEllipse(in: c.circleRect(cx: wheel.cx, cy: wheel.cy, radiusNr: wheel.rimRadius * 0.28))
        }
        return p
    }
}

// MARK: - Composite Silhouette View

/// Dynamic-color Apple-style studio silhouette view supporting all 10 `SilhouetteCategory` cases
/// in both Light and Dark mode without `GeometryReader`.
struct VehicleSilhouetteView: View {
    let category: SilhouetteCategory
    let accentColor: Color
    var size: CGSize? = nil
    var showShadow: Bool = true

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let content = ZStack {
            if showShadow {
                VehicleGroundShadowShape()
                    .fill(Color.black.opacity(colorScheme == .dark ? 0.45 : 0.14))
                    .blur(radius: 3)
            }

            VehicleBodyShape(category: category)
                .fill(accentColor.gradient)
                .opacity(colorScheme == .dark ? 0.28 : 0.22)

            VehicleBodyShape(category: category)
                .stroke(
                    accentColor,
                    style: StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round)
                )

            VehicleGreenhouseShape(category: category)
                .fill(Color.primary.opacity(colorScheme == .dark ? 0.18 : 0.09))

            VehicleGreenhouseShape(category: category)
                .stroke(
                    accentColor.opacity(0.65),
                    style: StrokeStyle(lineWidth: 1.0, lineCap: .round, lineJoin: .round)
                )

            VehicleDetailShape(category: category)
                .stroke(
                    Color.primary.opacity(colorScheme == .dark ? 0.58 : 0.44),
                    style: StrokeStyle(lineWidth: 1.25, lineCap: .round, lineJoin: .round)
                )

            VehicleWheelTireShape(category: category)
                .fill(Color(white: colorScheme == .dark ? 0.14 : 0.20))

            VehicleWheelTireShape(category: category)
                .stroke(
                    Color.primary.opacity(colorScheme == .dark ? 0.45 : 0.35),
                    style: StrokeStyle(lineWidth: 1.25)
                )

            VehicleWheelRimShape(category: category)
                .fill(Color(uiColor: .systemBackground).opacity(0.88))

            VehicleWheelRimShape(category: category)
                .stroke(
                    accentColor.opacity(0.85),
                    style: StrokeStyle(lineWidth: 1.25)
                )
        }
        .aspectRatio(2.2, contentMode: .fit)

        if let size {
            content
                .frame(width: size.width, height: size.height)
        } else {
            content
        }
    }
}
