import SwiftUI
import Testing
@testable import ShinyScreenshot

/// Background mode: canvas maths, every backdrop and ratio, style extremes, and where the preview and toolbar land.
struct BackgroundTests {
    /// Half the toolbar's rendered width (708 pt, measured by ViewTests.toolbarFitsTheWidthItIsLaidOutFor).
    static let toolbarHalfHeight: CGFloat = 30

    static let screens: [CGSize] = [CGSize(width: 800, height: 600), CGSize(width: 1024, height: 640), CGSize(width: 1280, height: 800),
                                    CGSize(width: 1440, height: 900), CGSize(width: 1512, height: 982), CGSize(width: 1920, height: 1080),
                                    CGSize(width: 2560, height: 1440), CGSize(width: 3008, height: 1692), CGSize(width: 6016, height: 3384)]

    static func selections(on size: CGSize) -> [CGRect] {
        let w = size.width, h = size.height
        return [CGRect(origin: .zero, size: size),                                      // full screen
                CGRect(x: w / 2 - 20, y: h / 2 - 15, width: 40, height: 30),             // small, centred
                CGRect(x: 0, y: 0, width: 10, height: 10),                               // top-left corner
                CGRect(x: w - 10, y: h - 10, width: 10, height: 10),                     // bottom-right corner
                CGRect(x: 0, y: 0, width: w, height: 50),                                // strip along the top
                CGRect(x: w - 50, y: 0, width: 50, height: h),                           // strip down the right
                CGRect(x: 100, y: 100, width: w * 0.6, height: h * 0.6)]                 // typical
    }

    func styled(_ size: CGSize, _ selection: CGRect) -> Session {
        let s = Fixture.screen(size.width, size.height)
        s.selection = selection
        s.phase = .editing
        s.style.enabled = true
        return s
    }

    @Test func drawingOnThePreviewLandsOnTheShot() {
        let s = styled(CGSize(width: 1440, height: 900), CGRect(x: 100, y: 100, width: 600, height: 400))
        s.style.padding = 64
        s.tool = .arrow
        // Preview and frozen-screen coordinates round-trip.
        let q = pt(300, 250)
        let (p, k) = s.onPreview(q)
        #expect(k > 0 && k <= 1)
        #expect(s.fromPreview(p).distance(to: q) < 0.001)
        // A drag on the preview draws an arrow at the matching screen points.
        let a = s.onPreview(pt(200, 200)).point, b = s.onPreview(pt(400, 300)).point
        s.dragChanged(from: s.fromPreview(a), to: s.fromPreview(b))
        s.dragEnded(from: s.fromPreview(a), to: s.fromPreview(b))
        #expect(s.annotations.count == 1)
        #expect(s.annotations[0].points[0].distance(to: pt(200, 200)) < 0.001)
        #expect(s.annotations[0].points[1].distance(to: pt(400, 300)) < 0.001)
        // Off the shot, or with no tool, nothing moves or reselects.
        s.tool = nil
        let off = s.onPreview(pt(50, 50)).point
        s.dragChanged(from: s.fromPreview(off), to: s.fromPreview(b))
        s.dragEnded(from: s.fromPreview(off), to: s.fromPreview(b))
        #expect(s.selection == CGRect(x: 100, y: 100, width: 600, height: 400))
        #expect(s.annotations.count == 1)
    }

    @Test func narrowerBackgroundsShowTheShotBigger() {
        let s = styled(CGSize(width: 1440, height: 900), CGRect(x: 0, y: 0, width: 1200, height: 800))
        s.style.padding = 80
        s.style.ratio = .portrait
        var scales: [CGFloat] = []
        for w in BackgroundWidth.allCases {
            s.backgroundWidth = w
            scales.append(s.onPreview(.zero).scale)
        }
        #expect(scales == scales.sorted() && Set(scales).count == scales.count)
        // A platform size still holds.
        s.style.platform = .instagram
        #expect(abs(s.canvas.width / s.canvas.height - 1080 / 1350) < 0.01)
    }

    @Test func canvasAddsPaddingThenWidensToTheRatio() {
        let s = styled(CGSize(width: 1440, height: 900), CGRect(x: 100, y: 100, width: 600, height: 400))
        for ratio in Ratio.allCases {
            for padding: CGFloat in [0, 48, 160] {
                s.style.ratio = ratio
                s.style.padding = padding
                let c = s.canvas, inner = CGSize(width: 600 + 2 * padding, height: 400 + 2 * padding)
                #expect(c.width >= inner.width && c.height >= inner.height, "\(ratio) \(padding)")
                if let r = ratio.value {
                    // Within one device pixel: the canvas is rounded to whole pixels.
                    #expect(abs(c.width - c.height * r) <= r / s.scale + 1e-9, "\(ratio) \(padding)")
                    #expect(c.width == inner.width || c.height == inner.height, "only one side grows")
                } else {
                    #expect(c == inner)
                }
            }
        }
        s.style.enabled = false
        #expect(s.canvas == CGSize(width: 600, height: 400))
    }

    @Test func everyBackdropFillsThePaddingAndTransparentStaysClear() throws {
        let gray = RGBA(r: 128, g: 128, b: 128, a: 255)
        let s = Fixture.session(Fixture.solid(400, 300, CGColor(srgbRed: 128 / 255, green: 128 / 255, blue: 128 / 255, alpha: 1)), scale: 1)
        s.selection = CGRect(x: 50, y: 50, width: 200, height: 100)
        s.phase = .editing
        s.style.enabled = true
        s.style.shadow = 0
        for b in Backdrop.allCases {
            s.style.backdrop = b
            let px = Pixels(try #require(s.render(), "\(b)"))
            #expect(px.width == 296 && px.height == 196, "\(b)")
            #expect(px[3, 3].a == (b == .clear ? 0 : 255), "\(b) corner \(px[3, 3])")
            #expect(px[290, 190].a == (b == .clear ? 0 : 255), "\(b) corner \(px[290, 190])")
            #expect(px[148, 98].near(gray), "\(b) shot \(px[148, 98])")
        }
    }

    @Test func transparentBackgroundExportsRealAlpha() throws {
        let s = Fixture.session(Fixture.solid(800, 600, CGColor(srgbRed: 0, green: 0.5, blue: 1, alpha: 1)), scale: 2)
        s.selection = CGRect(x: 50, y: 50, width: 200, height: 100)
        s.phase = .editing
        s.style = Style()
        s.style.enabled = true; s.style.backdrop = .clear; s.style.padding = 0; s.style.radius = 32; s.style.shadow = 0
        let rounded = try #require(Shot(s))
        let px = Pixels(rounded.cgImage)
        #expect(px.width == 400 && px.height == 200)
        #expect(px[0, 0].a == 0, "rounded corner should be see-through")
        #expect(px[200, 100].a == 255)

        let png = try #require(rounded.png)
        let source = try #require(CGImageSourceCreateWithData(png as CFData, nil))
        let decoded = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(![.none, .noneSkipFirst, .noneSkipLast].contains(decoded.alphaInfo), "PNG must carry alpha")
        #expect(Pixels(decoded)[0, 0].a == 0)

        s.style.padding = 48
        s.style.shadow = 0.8
        let shadowed = Pixels(try #require(s.render()))
        #expect(shadowed[2, 2].a < 8, "far corner \(shadowed[2, 2])")
        let underShot = shadowed[296, (48 + 100 + 12) * 2]
        #expect(underShot.a > 0 && underShot.a < 255, "shadow below the shot \(underShot)")
    }

    @Test func extremeStyleValuesStillRender() throws {
        let s = Fixture.session(Fixture.coded(400, 300), scale: 1)
        s.selection = CGRect(x: 10, y: 10, width: 100, height: 60)
        s.phase = .editing
        s.style.enabled = true
        for (padding, radius, shadow): (CGFloat, CGFloat, CGFloat) in [(0, 0, 0), (160, 32, 0.8), (0, 500, 1), (1000, 0, 0.8), (0.5, 0.5, 0.01)] {
            for ratio in Ratio.allCases {
                s.style.padding = padding
                s.style.radius = radius
                s.style.shadow = shadow
                s.style.ratio = ratio
                let image = try #require(s.render(), "\(padding) \(radius) \(shadow) \(ratio)")
                #expect(image.width == Int((s.canvas.width - 1e-6).rounded(.up)) && image.height == Int((s.canvas.height - 1e-6).rounded(.up)),
                        "\(padding) \(radius) \(shadow) \(ratio): \(image.width)×\(image.height) for \(s.canvas)")
            }
        }
    }

    @Test func previewFrameStaysOnScreenAndClearOfThePanel() {
        for size in Self.screens {
            for sel in Self.selections(on: size) {
                let s = styled(size, sel)
                for ratio in Ratio.allCases {
                    for padding: CGFloat in [0, 48, 160] {
                        s.style.ratio = ratio
                        s.style.padding = padding
                        let f = s.previewFrame, c = s.canvas, eps = 1e-6
                        let label = "\(size) \(sel) \(ratio) p\(padding): \(f)"
                        #expect(f.width > 0 && f.height > 0 && f.minX.isFinite && f.minY.isFinite, "\(label)")
                        #expect(f.minX >= 20 - eps && f.maxX <= size.width - s.panelRoom - 20 + eps, "\(label)")
                        #expect(f.minY >= 50 - eps && f.maxY <= size.height - 100 + eps, "\(label)")
                        #expect(abs(f.width / f.height - c.width / c.height) < 1e-6, "aspect \(label)")
                        #expect(f.width <= c.width + eps, "never scaled up \(label)")
                    }
                }
            }
        }
    }

    @Test func toolbarStaysOnScreen() {
        var offScreen: [(width: CGFloat, what: String)] = []
        for size in Self.screens {
            for sel in Self.selections(on: size) {
                for enabled in [false, true] {
                    let s = styled(size, sel)
                    s.style.enabled = enabled
                    let c = s.toolbarCenter(around: enabled ? s.previewFrame : sel)
                    // With Background on, the toolbar sits left of the panel (which starts at width − panelRoom + 10),
                    // or on screens too narrow for that, docks at the bottom below the vertically centred panel.
                    let onScreen = c.x - s.toolbarHalfWidth >= 0 && c.x + s.toolbarHalfWidth <= size.width
                        && c.y - Self.toolbarHalfHeight >= 0 && c.y + Self.toolbarHalfHeight <= size.height
                    let clearOfPanel = !enabled || c.x + s.toolbarHalfWidth <= size.width - s.panelRoom + 10 || c.y >= size.height - 84
                    let fits = onScreen && clearOfPanel
                    if !fits { offScreen.append((size.width, "\(size) background=\(enabled) sel=\(sel) centre=\(c)")) }
                }
            }
        }
        #expect(offScreen.isEmpty, "\(offScreen.map(\.what))")
    }
}

/// Title and description: they grow the canvas, sit above (or below for captions) without overlapping the shot.
struct HeadingTests {
    @Test func textMakesRoomAndNeverOverlapsTheShot() throws {
        let s = Fixture.screen(1440, 900)
        s.selection = CGRect(x: 100, y: 100, width: 600, height: 400)
        s.phase = .editing
        s.style.enabled = true
        let bare = s.canvas
        #expect(s.heading == nil)
        s.style.title = "Ship faster"
        s.style.subtitle = "Everything you need to share a screenshot, in one place."
        for preset in Heading.allCases {
            s.style.apply(preset)
            let h = try #require(s.heading), shot = s.shotOrigin, text = s.textOrigin
            #expect(s.canvas.height > bare.height, "\(preset)")
            if s.style.below {
                #expect(text.y >= shot.y + 400, "\(preset)")
            } else {
                #expect(text.y + h.height <= shot.y, "\(preset)")
            }
            #expect(text.x >= 0 && text.x + h.width <= s.canvas.width, "\(preset)")
            #expect(text.y >= 0 && shot.y + 400 <= s.canvas.height, "\(preset)")
        }
        s.style.apply(.poster)
        #expect(s.heading?.lines.map(\.text) == ["SHIP FASTER", s.style.subtitle])
        s.style.eyebrow = "new"
        let withEyebrow = try #require(s.heading)
        #expect(withEyebrow.lines.first?.text == "NEW")
        s.style.textScale = 1.8
        #expect(try #require(s.heading).height > withEyebrow.height)
        // Every font, alignment and side keeps the text inside the canvas and off the shot.
        for font in TextFont.allCases {
            for align in TextAlign.allCases {
                for below in [false, true] {
                    s.style.font = font; s.style.align = align; s.style.below = below
                    let h = try #require(s.heading), shot = s.shotOrigin, text = s.textOrigin
                    #expect(below ? text.y >= shot.y + 400 : text.y + h.height <= shot.y, "\(font) \(align) \(below)")
                    #expect(text.x >= 0 && text.x + h.width <= s.canvas.width)
                }
            }
        }
        s.style.title = "  "
        s.style.eyebrow = "only a label"
        s.style.subtitle = ""
        #expect(s.heading == nil && s.canvas == bare)
        _ = try #require(s.render())
    }

    /// The named families ship with macOS: each one resolves to itself, at every weight, not to the system font.
    @Test func everyFontAndWeightResolves() {
        for font in TextFont.allCases {
            for weight in TextWeight.allCases {
                let f = font.font(size: 40, weight: weight.value)
                #expect(f.pointSize == 40)
                if font.rawValue.contains(" ") || ![.sans, .rounded, .serif, .mono].contains(font) {
                    #expect(f.familyName == font.rawValue, "\(font) \(weight): \(f.familyName ?? "nil")")
                }
            }
        }
        let light = TextFont.avenir.font(size: 40, weight: .light), black = TextFont.avenir.font(size: 40, weight: .black)
        #expect(light.fontName != black.fontName, "weights pick different faces")
    }

    /// The Settings background turns on with the selection, and the shot stays resizable from its handles on the preview.
    @Test func startingBackgroundShowsAndStaysResizable() {
        let s = Fixture.screen(1440, 900)
        s.style.padding = 64
        s.pendingBackground = true
        s.dragEnded(from: pt(100, 100), to: pt(400, 300))
        #expect(s.style.enabled && !s.pendingBackground)
        // Dragging the bottom-right handle on the preview by 50 screen points grows the area by 50 / preview scale.
        let (corner, k) = s.onPreview(pt(400, 300))
        let to = pt(corner.x + 50, corner.y + 50)
        s.previewDragChanged(from: corner, to: pt(corner.x + 25, corner.y + 25))
        s.previewDragChanged(from: corner, to: to)
        s.previewDragEnded(from: corner, to: to)
        #expect(abs(s.selection.width - (300 + 50 / k)) <= 1 && abs(s.selection.height - (200 + 50 / k)) <= 1)
        #expect(s.selection.origin == pt(100, 100))
    }
}
