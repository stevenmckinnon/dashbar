import SwiftUI

/// Each tool's own mark, drawn in one colour (the tool's, from the view's foreground style) so colour keeps its meaning.
/// Paths were converted from SVG once, ahead of time (nothing parses SVG at run time), and kept in their source's
/// coordinates; `ToolMarkView` fits the mark's own outline into its frame (source files differ in their padding).
///
/// Sources: Claude and GitHub Copilot from Simple Icons 16.41.0 (simpleicons.org, CC0); Google's agents share
/// Antigravity's one-colour icon from antigravity.google/press (the Gemini CLI moved to Antigravity CLI); the OpenAI Blossom
/// for Codex as T3 Code ships it; OpenCode from opencode.ai/brand (its two-tone logo, the inner block faint as theirs
/// is). The marks are their owners' trademarks, shown only to say which tool a row is about.
enum ToolMark: String, CaseIterable {
    case claude, codex, google, opencode, copilot

    /// Passed where an SF Symbol name goes, so a view that takes a symbol name can draw a mark instead.
    var symbolName: String { "mark." + rawValue }

    init?(symbolName: String) {
        guard symbolName.hasPrefix("mark.") else { return nil }
        self.init(rawValue: String(symbolName.dropFirst("mark.".count)))
    }

    struct Layer {
        let path: Path
        var opacity: Double = 1
        var evenOdd = false
    }

    var layers: [Layer] {
        switch self {
        case .claude: return [Layer(path: Self.claudePath0)]
        case .codex: return [Layer(path: Self.codexPath0, evenOdd: true)]
        case .google: return [Layer(path: Self.googlePath0)]
        case .opencode: return [Layer(path: Self.opencodePath0, opacity: 0.28), Layer(path: Self.opencodePath1)]
        case .copilot: return [Layer(path: Self.copilotPath0)]
        }
    }

    private static let claudePath0: Path = {
        var p = Path()
        p.move(to: .init(x: 4.714, y: 15.956))
        p.addLine(to: .init(x: 9.432, y: 13.308))
        p.addLine(to: .init(x: 9.511, y: 13.078))
        p.addLine(to: .init(x: 9.432, y: 12.95))
        p.addLine(to: .init(x: 9.201, y: 12.95))
        p.addLine(to: .init(x: 8.412, y: 12.902))
        p.addLine(to: .init(x: 5.716, y: 12.829))
        p.addLine(to: .init(x: 3.379, y: 12.732))
        p.addLine(to: .init(x: 1.114, y: 12.61))
        p.addLine(to: .init(x: 0.543, y: 12.489))
        p.addLine(to: .init(x: 0.009, y: 11.785))
        p.addLine(to: .init(x: 0.064, y: 11.432))
        p.addLine(to: .init(x: 0.543, y: 11.111))
        p.addLine(to: .init(x: 1.229, y: 11.171))
        p.addLine(to: .init(x: 2.747, y: 11.275))
        p.addLine(to: .init(x: 5.024, y: 11.432))
        p.addLine(to: .init(x: 6.675, y: 11.53))
        p.addLine(to: .init(x: 9.122, y: 11.785))
        p.addLine(to: .init(x: 9.511, y: 11.785))
        p.addLine(to: .init(x: 9.565, y: 11.627))
        p.addLine(to: .init(x: 9.432, y: 11.53))
        p.addLine(to: .init(x: 9.329, y: 11.432))
        p.addLine(to: .init(x: 6.973, y: 9.836))
        p.addLine(to: .init(x: 4.423, y: 8.148))
        p.addLine(to: .init(x: 3.087, y: 7.176))
        p.addLine(to: .init(x: 2.365, y: 6.684))
        p.addLine(to: .init(x: 2.001, y: 6.223))
        p.addLine(to: .init(x: 1.843, y: 5.215))
        p.addLine(to: .init(x: 2.498, y: 4.493))
        p.addLine(to: .init(x: 3.379, y: 4.553))
        p.addLine(to: .init(x: 3.603, y: 4.614))
        p.addLine(to: .init(x: 4.496, y: 5.3))
        p.addLine(to: .init(x: 6.402, y: 6.776))
        p.addLine(to: .init(x: 8.892, y: 8.609))
        p.addLine(to: .init(x: 9.256, y: 8.913))
        p.addLine(to: .init(x: 9.402, y: 8.809))
        p.addLine(to: .init(x: 9.42, y: 8.737))
        p.addLine(to: .init(x: 9.256, y: 8.463))
        p.addLine(to: .init(x: 7.902, y: 6.017))
        p.addLine(to: .init(x: 6.457, y: 3.527))
        p.addLine(to: .init(x: 5.813, y: 2.495))
        p.addLine(to: .init(x: 5.643, y: 1.876))
        p.addCurve(to: .init(x: 5.54, y: 1.147), control1: .init(x: 5.583, y: 1.621), control2: .init(x: 5.54, y: 1.409))
        p.addLine(to: .init(x: 6.287, y: 0.134))
        p.addLine(to: .init(x: 6.7, y: 0))
        p.addLine(to: .init(x: 7.695, y: 0.134))
        p.addLine(to: .init(x: 8.114, y: 0.498))
        p.addLine(to: .init(x: 8.734, y: 1.913))
        p.addLine(to: .init(x: 9.735, y: 4.141))
        p.addLine(to: .init(x: 11.29, y: 7.17))
        p.addLine(to: .init(x: 11.745, y: 8.069))
        p.addLine(to: .init(x: 11.988, y: 8.901))
        p.addLine(to: .init(x: 12.079, y: 9.156))
        p.addLine(to: .init(x: 12.237, y: 9.156))
        p.addLine(to: .init(x: 12.237, y: 9.01))
        p.addLine(to: .init(x: 12.364, y: 7.304))
        p.addLine(to: .init(x: 12.601, y: 5.209))
        p.addLine(to: .init(x: 12.832, y: 2.514))
        p.addLine(to: .init(x: 12.911, y: 1.755))
        p.addLine(to: .init(x: 13.287, y: 0.844))
        p.addLine(to: .init(x: 14.034, y: 0.352))
        p.addLine(to: .init(x: 14.617, y: 0.631))
        p.addLine(to: .init(x: 15.096, y: 1.317))
        p.addLine(to: .init(x: 15.03, y: 1.761))
        p.addLine(to: .init(x: 14.744, y: 3.612))
        p.addLine(to: .init(x: 14.186, y: 6.515))
        p.addLine(to: .init(x: 13.821, y: 8.457))
        p.addLine(to: .init(x: 14.034, y: 8.457))
        p.addLine(to: .init(x: 14.277, y: 8.215))
        p.addLine(to: .init(x: 15.26, y: 6.909))
        p.addLine(to: .init(x: 16.912, y: 4.845))
        p.addLine(to: .init(x: 17.64, y: 4.025))
        p.addLine(to: .init(x: 18.49, y: 3.121))
        p.addLine(to: .init(x: 19.037, y: 2.69))
        p.addLine(to: .init(x: 20.069, y: 2.69))
        p.addLine(to: .init(x: 20.828, y: 3.819))
        p.addLine(to: .init(x: 20.488, y: 4.985))
        p.addLine(to: .init(x: 19.425, y: 6.332))
        p.addLine(to: .init(x: 18.545, y: 7.474))
        p.addLine(to: .init(x: 17.282, y: 9.174))
        p.addLine(to: .init(x: 16.493, y: 10.534))
        p.addLine(to: .init(x: 16.566, y: 10.643))
        p.addLine(to: .init(x: 16.754, y: 10.625))
        p.addLine(to: .init(x: 19.607, y: 10.018))
        p.addLine(to: .init(x: 21.149, y: 9.738))
        p.addLine(to: .init(x: 22.989, y: 9.423))
        p.addLine(to: .init(x: 23.821, y: 9.811))
        p.addLine(to: .init(x: 23.912, y: 10.206))
        p.addLine(to: .init(x: 23.584, y: 11.013))
        p.addLine(to: .init(x: 21.617, y: 11.499))
        p.addLine(to: .init(x: 19.31, y: 11.961))
        p.addLine(to: .init(x: 15.874, y: 12.774))
        p.addLine(to: .init(x: 15.831, y: 12.805))
        p.addLine(to: .init(x: 15.88, y: 12.865))
        p.addLine(to: .init(x: 17.428, y: 13.011))
        p.addLine(to: .init(x: 18.09, y: 13.047))
        p.addLine(to: .init(x: 19.711, y: 13.047))
        p.addLine(to: .init(x: 22.728, y: 13.272))
        p.addLine(to: .init(x: 23.517, y: 13.794))
        p.addLine(to: .init(x: 23.991, y: 14.432))
        p.addLine(to: .init(x: 23.912, y: 14.917))
        p.addLine(to: .init(x: 22.698, y: 15.537))
        p.addLine(to: .init(x: 21.058, y: 15.148))
        p.addLine(to: .init(x: 17.233, y: 14.237))
        p.addLine(to: .init(x: 15.922, y: 13.909))
        p.addLine(to: .init(x: 15.74, y: 13.909))
        p.addLine(to: .init(x: 15.74, y: 14.019))
        p.addLine(to: .init(x: 16.833, y: 15.087))
        p.addLine(to: .init(x: 18.836, y: 16.897))
        p.addLine(to: .init(x: 21.344, y: 19.228))
        p.addLine(to: .init(x: 21.471, y: 19.805))
        p.addLine(to: .init(x: 21.15, y: 20.26))
        p.addLine(to: .init(x: 20.81, y: 20.212))
        p.addLine(to: .init(x: 18.606, y: 18.554))
        p.addLine(to: .init(x: 17.756, y: 17.807))
        p.addLine(to: .init(x: 15.831, y: 16.186))
        p.addLine(to: .init(x: 15.704, y: 16.186))
        p.addLine(to: .init(x: 15.704, y: 16.356))
        p.addLine(to: .init(x: 16.147, y: 17.006))
        p.addLine(to: .init(x: 18.49, y: 20.527))
        p.addLine(to: .init(x: 18.612, y: 21.608))
        p.addLine(to: .init(x: 18.442, y: 21.96))
        p.addLine(to: .init(x: 17.835, y: 22.173))
        p.addLine(to: .init(x: 17.167, y: 22.051))
        p.addLine(to: .init(x: 15.795, y: 20.127))
        p.addLine(to: .init(x: 14.38, y: 17.959))
        p.addLine(to: .init(x: 13.239, y: 16.016))
        p.addLine(to: .init(x: 13.099, y: 16.095))
        p.addLine(to: .init(x: 12.425, y: 23.35))
        p.addLine(to: .init(x: 12.109, y: 23.721))
        p.addLine(to: .init(x: 11.381, y: 24))
        p.addLine(to: .init(x: 10.774, y: 23.539))
        p.addLine(to: .init(x: 10.452, y: 22.792))
        p.addLine(to: .init(x: 10.774, y: 21.316))
        p.addLine(to: .init(x: 11.162, y: 19.392))
        p.addLine(to: .init(x: 11.478, y: 17.862))
        p.addLine(to: .init(x: 11.763, y: 15.961))
        p.addLine(to: .init(x: 11.933, y: 15.33))
        p.addLine(to: .init(x: 11.921, y: 15.288))
        p.addLine(to: .init(x: 11.781, y: 15.306))
        p.addLine(to: .init(x: 10.349, y: 17.273))
        p.addLine(to: .init(x: 8.169, y: 20.218))
        p.addLine(to: .init(x: 6.445, y: 22.063))
        p.addLine(to: .init(x: 6.032, y: 22.227))
        p.addLine(to: .init(x: 5.316, y: 21.857))
        p.addLine(to: .init(x: 5.382, y: 21.195))
        p.addLine(to: .init(x: 5.783, y: 20.606))
        p.addLine(to: .init(x: 8.169, y: 17.57))
        p.addLine(to: .init(x: 9.608, y: 15.688))
        p.addLine(to: .init(x: 10.537, y: 14.602))
        p.addLine(to: .init(x: 10.531, y: 14.444))
        p.addLine(to: .init(x: 10.476, y: 14.444))
        p.addLine(to: .init(x: 4.138, y: 18.56))
        p.addLine(to: .init(x: 3.008, y: 18.706))
        p.addLine(to: .init(x: 2.523, y: 18.25))
        p.addLine(to: .init(x: 2.583, y: 17.504))
        p.addLine(to: .init(x: 2.814, y: 17.261))
        p.addLine(to: .init(x: 4.721, y: 15.949))
        p.closeSubpath()
        return p
    }()

    private static let codexPath0: Path = {
        var p = Path()
        p.move(to: .init(x: 252.794, y: 108.802))
        p.addCurve(to: .init(x: 351.148, y: 135.135), control1: .init(x: 289.191, y: 99.048), control2: .init(x: 326.265, y: 110.305))
        p.addCurve(to: .init(x: 449.492, y: 161.505), control1: .init(x: 385.113, y: 126.072), control2: .init(x: 422.85, y: 134.862))
        p.addCurve(to: .init(x: 475.862, y: 259.85), control1: .init(x: 476.136, y: 188.149), control2: .init(x: 484.925, y: 225.888))
        p.addLine(to: .init(x: 475.862, y: 259.854))
        p.addCurve(to: .init(x: 502.198, y: 358.207), control1: .init(x: 500.696, y: 284.735), control2: .init(x: 511.95, y: 321.81))
        p.addCurve(to: .init(x: 430.215, y: 430.217), control1: .init(x: 492.447, y: 394.602), control2: .init(x: 464.161, y: 421.084))
        p.addCurve(to: .init(x: 358.206, y: 502.199), control1: .init(x: 421.083, y: 464.162), control2: .init(x: 394.603, y: 492.448))
        p.addCurve(to: .init(x: 259.852, y: 475.864), control1: .init(x: 321.812, y: 511.951), control2: .init(x: 284.734, y: 500.693))
        p.addCurve(to: .init(x: 161.507, y: 449.495), control1: .init(x: 225.887, y: 484.927), control2: .init(x: 188.15, y: 476.137))
        p.addCurve(to: .init(x: 135.136, y: 351.149), control1: .init(x: 134.864, y: 422.851), control2: .init(x: 126.073, y: 385.111))
        p.addCurve(to: .init(x: 108.801, y: 252.795), control1: .init(x: 110.304, y: 326.266), control2: .init(x: 99.05, y: 289.192))
        p.addCurve(to: .init(x: 180.784, y: 180.785), control1: .init(x: 118.552, y: 216.4), control2: .init(x: 146.84, y: 189.918))
        p.addCurve(to: .init(x: 252.794, y: 108.802), control1: .init(x: 189.917, y: 146.841), control2: .init(x: 216.396, y: 118.553))
        p.closeSubpath()
        p.move(to: .init(x: 374.292, y: 407.145))
        p.addCurve(to: .init(x: 368.517, y: 417.148), control1: .init(x: 374.292, y: 411.271), control2: .init(x: 372.092, y: 415.086))
        p.addLine(to: .init(x: 283.723, y: 466.102))
        p.addCurve(to: .init(x: 352.217, y: 479.852), control1: .init(x: 302.487, y: 480.585), control2: .init(x: 327.555, y: 486.459))
        p.addCurve(to: .init(x: 410.555, y: 405.006), control1: .init(x: 386.997, y: 470.532), control2: .init(x: 410.068, y: 439.312))
        p.addLine(to: .init(x: 410.555, y: 317.717))
        p.addCurve(to: .init(x: 406.843, y: 311.303), control1: .init(x: 410.555, y: 315.08), control2: .init(x: 409.125, y: 312.621))
        p.addLine(to: .init(x: 374.292, y: 292.509))
        p.addLine(to: .init(x: 374.292, y: 407.145))
        p.closeSubpath()
        p.move(to: .init(x: 251.868, y: 415.897))
        p.addCurve(to: .init(x: 240.317, y: 415.897), control1: .init(x: 248.296, y: 417.959), control2: .init(x: 243.893, y: 417.959))
        p.addLine(to: .init(x: 155.526, y: 366.942))
        p.addCurve(to: .init(x: 177.866, y: 433.136), control1: .init(x: 152.366, y: 390.436), control2: .init(x: 159.811, y: 415.08))
        p.addLine(to: .init(x: 177.863, y: 433.136))
        p.addCurve(to: .init(x: 271.85, y: 446.232), control1: .init(x: 203.325, y: 458.594), control2: .init(x: 241.896, y: 462.962))
        p.addLine(to: .init(x: 347.449, y: 402.586))
        p.addCurve(to: .init(x: 351.148, y: 396.163), control1: .init(x: 349.735, y: 401.268), control2: .init(x: 351.148, y: 398.8))
        p.addLine(to: .init(x: 351.148, y: 358.579))
        p.addLine(to: .init(x: 251.868, y: 415.897))
        p.closeSubpath()
        p.move(to: .init(x: 368.602, y: 220.628))
        p.addCurve(to: .init(x: 361.191, y: 220.637), control1: .init(x: 366.319, y: 219.309), control2: .init(x: 363.474, y: 219.318))
        p.addLine(to: .init(x: 328.641, y: 239.431))
        p.addLine(to: .init(x: 427.921, y: 296.749))
        p.addCurve(to: .init(x: 433.697, y: 306.752), control1: .init(x: 431.496, y: 298.811), control2: .init(x: 433.697, y: 302.627))
        p.addLine(to: .init(x: 433.697, y: 404.661))
        p.addCurve(to: .init(x: 479.851, y: 352.218), control1: .init(x: 455.622, y: 395.654), control2: .init(x: 473.244, y: 376.881))
        p.addCurve(to: .init(x: 444.201, y: 264.274), control1: .init(x: 489.169, y: 317.442), control2: .init(x: 473.668, y: 281.85))
        p.addLine(to: .init(x: 368.602, y: 220.628))
        p.closeSubpath()
        p.move(to: .init(x: 177.303, y: 206.34))
        p.addCurve(to: .init(x: 131.148, y: 258.783), control1: .init(x: 155.377, y: 215.348), control2: .init(x: 137.756, y: 234.122))
        p.addCurve(to: .init(x: 166.799, y: 346.727), control1: .init(x: 121.832, y: 293.561), control2: .init(x: 137.331, y: 329.153))
        p.addLine(to: .init(x: 242.398, y: 390.373))
        p.addCurve(to: .init(x: 249.807, y: 390.366), control1: .init(x: 244.68, y: 391.692), control2: .init(x: 247.525, y: 391.684))
        p.addLine(to: .init(x: 282.357, y: 371.572))
        p.addLine(to: .init(x: 183.078, y: 314.253))
        p.addCurve(to: .init(x: 177.303, y: 304.251), control1: .init(x: 179.504, y: 312.189), control2: .init(x: 177.303, y: 308.375))
        p.addLine(to: .init(x: 177.303, y: 206.34))
        p.closeSubpath()
        p.move(to: .init(x: 259.849, y: 279.145))
        p.addLine(to: .init(x: 259.849, y: 331.858))
        p.addLine(to: .init(x: 305.5, y: 358.213))
        p.addLine(to: .init(x: 351.15, y: 331.858))
        p.addLine(to: .init(x: 351.15, y: 279.145))
        p.addLine(to: .init(x: 305.5, y: 252.789))
        p.addLine(to: .init(x: 259.849, y: 279.145))
        p.closeSubpath()
        p.move(to: .init(x: 327.276, y: 144.9))
        p.addCurve(to: .init(x: 258.782, y: 131.15), control1: .init(x: 308.512, y: 130.418), control2: .init(x: 283.445, y: 124.543))
        p.addCurve(to: .init(x: 200.445, y: 205.995), control1: .init(x: 224.002, y: 140.471), control2: .init(x: 200.931, y: 171.691))
        p.addLine(to: .init(x: 200.445, y: 293.286))
        p.addCurve(to: .init(x: 204.158, y: 299.7), control1: .init(x: 200.445, y: 295.923), control2: .init(x: 201.875, y: 298.381))
        p.addLine(to: .init(x: 236.707, y: 318.493))
        p.addLine(to: .init(x: 236.707, y: 203.856))
        p.addCurve(to: .init(x: 242.483, y: 193.853), control1: .init(x: 236.707, y: 199.731), control2: .init(x: 238.909, y: 195.916))
        p.addLine(to: .init(x: 327.276, y: 144.9))
        p.closeSubpath()
        p.move(to: .init(x: 433.137, y: 177.867))
        p.addCurve(to: .init(x: 339.149, y: 164.769), control1: .init(x: 407.675, y: 152.407), control2: .init(x: 369.103, y: 148.038))
        p.addLine(to: .init(x: 263.55, y: 208.415))
        p.addCurve(to: .init(x: 259.852, y: 214.838), control1: .init(x: 261.265, y: 209.734), control2: .init(x: 259.852, y: 212.202))
        p.addLine(to: .init(x: 259.852, y: 252.423))
        p.addLine(to: .init(x: 359.132, y: 195.105))
        p.addCurve(to: .init(x: 370.682, y: 195.105), control1: .init(x: 362.703, y: 193.041), control2: .init(x: 367.108, y: 193.041))
        p.addLine(to: .init(x: 455.473, y: 244.06))
        p.addCurve(to: .init(x: 433.135, y: 177.867), control1: .init(x: 458.635, y: 220.567), control2: .init(x: 451.189, y: 195.922))
        p.addLine(to: .init(x: 433.137, y: 177.867))
        p.closeSubpath()
        return p
    }()

    private static let googlePath0: Path = {
        var p = Path()
        p.move(to: .init(x: 144.248, y: 149.062))
        p.addCurve(to: .init(x: 152.685, y: 140.625), control1: .init(x: 151.748, y: 154.688), control2: .init(x: 162.998, y: 150.938))
        p.addCurve(to: .init(x: 89.873, y: 28.125), control1: .init(x: 121.748, y: 110.625), control2: .init(x: 128.31, y: 28.125))
        p.addCurve(to: .init(x: 27.06, y: 140.625), control1: .init(x: 51.435, y: 28.125), control2: .init(x: 57.998, y: 110.625))
        p.addCurve(to: .init(x: 35.498, y: 149.062), control1: .init(x: 15.81, y: 151.875), control2: .init(x: 27.998, y: 154.688))
        p.addCurve(to: .init(x: 89.873, y: 94.688), control1: .init(x: 64.56, y: 129.375), control2: .init(x: 62.685, y: 94.688))
        p.addCurve(to: .init(x: 144.248, y: 149.062), control1: .init(x: 117.06, y: 94.688), control2: .init(x: 115.185, y: 129.375))
        p.closeSubpath()
        return p
    }()

    private static let opencodePath0: Path = {
        var p = Path()
        p.move(to: .init(x: 180, y: 240))
        p.addLine(to: .init(x: 60, y: 240))
        p.addLine(to: .init(x: 60, y: 120))
        p.addLine(to: .init(x: 180, y: 120))
        p.addLine(to: .init(x: 180, y: 240))
        p.closeSubpath()
        return p
    }()

    private static let opencodePath1: Path = {
        var p = Path()
        p.move(to: .init(x: 180, y: 60))
        p.addLine(to: .init(x: 60, y: 60))
        p.addLine(to: .init(x: 60, y: 240))
        p.addLine(to: .init(x: 180, y: 240))
        p.addLine(to: .init(x: 180, y: 60))
        p.closeSubpath()
        p.move(to: .init(x: 240, y: 300))
        p.addLine(to: .init(x: 0, y: 300))
        p.addLine(to: .init(x: 0, y: 0))
        p.addLine(to: .init(x: 240, y: 0))
        p.addLine(to: .init(x: 240, y: 300))
        p.closeSubpath()
        return p
    }()

    private static let copilotPath0: Path = {
        var p = Path()
        p.move(to: .init(x: 23.922, y: 16.997))
        p.addCurve(to: .init(x: 12, y: 22.02), control1: .init(x: 23.061, y: 18.492), control2: .init(x: 18.063, y: 22.02))
        p.addCurve(to: .init(x: 0.078, y: 16.997), control1: .init(x: 5.937, y: 22.02), control2: .init(x: 0.939, y: 18.492))
        p.addCurve(to: .init(x: 0, y: 16.741), control1: .init(x: 0.034, y: 16.918), control2: .init(x: 0.008, y: 16.831))
        p.addLine(to: .init(x: 0, y: 13.872))
        p.addCurve(to: .init(x: 0.053, y: 13.652), control1: .init(x: 0.008, y: 13.797), control2: .init(x: 0.026, y: 13.723))
        p.addCurve(to: .init(x: 2.658, y: 10.996), control1: .init(x: 0.425, y: 12.717), control2: .init(x: 1.4, y: 11.36))
        p.addCurve(to: .init(x: 3.302, y: 9.479), control1: .init(x: 2.825, y: 10.567), control2: .init(x: 3.072, y: 9.941))
        p.addCurve(to: .init(x: 3.25, y: 8.393), control1: .init(x: 3.265, y: 9.118), control2: .init(x: 3.248, y: 8.756))
        p.addCurve(to: .init(x: 4.382, y: 5.025), control1: .init(x: 3.25, y: 7.062), control2: .init(x: 3.532, y: 5.894))
        p.addCurve(to: .init(x: 5.856, y: 4.073), control1: .init(x: 4.779, y: 4.619), control2: .init(x: 5.272, y: 4.308))
        p.addCurve(to: .init(x: 11.978, y: 1.98), control1: .init(x: 7.255, y: 2.937), control2: .init(x: 9.248, y: 1.98))
        p.addCurve(to: .init(x: 18.144, y: 4.073), control1: .init(x: 14.709, y: 1.98), control2: .init(x: 16.745, y: 2.937))
        p.addCurve(to: .init(x: 19.618, y: 5.025), control1: .init(x: 18.728, y: 4.308), control2: .init(x: 19.221, y: 4.619))
        p.addCurve(to: .init(x: 20.75, y: 8.393), control1: .init(x: 20.468, y: 5.894), control2: .init(x: 20.75, y: 7.062))
        p.addCurve(to: .init(x: 20.698, y: 9.479), control1: .init(x: 20.75, y: 8.761), control2: .init(x: 20.736, y: 9.126))
        p.addCurve(to: .init(x: 21.342, y: 10.996), control1: .init(x: 20.928, y: 9.941), control2: .init(x: 21.175, y: 10.567))
        p.addCurve(to: .init(x: 23.947, y: 13.652), control1: .init(x: 22.6, y: 11.36), control2: .init(x: 23.575, y: 12.717))
        p.addCurve(to: .init(x: 24, y: 13.872), control1: .init(x: 23.974, y: 13.723), control2: .init(x: 23.992, y: 13.797))
        p.addLine(to: .init(x: 24, y: 16.741))
        p.addCurve(to: .init(x: 23.922, y: 16.997), control1: .init(x: 23.992, y: 16.831), control2: .init(x: 23.966, y: 16.918))
        p.closeSubpath()
        p.move(to: .init(x: 12.172, y: 11.005))
        p.addLine(to: .init(x: 11.828, y: 11.005))
        p.addCurve(to: .init(x: 11.473, y: 11.513), control1: .init(x: 11.722, y: 11.183), control2: .init(x: 11.603, y: 11.352))
        p.addCurve(to: .init(x: 7.965, y: 13.005), control1: .init(x: 10.703, y: 12.46), control2: .init(x: 9.555, y: 13.005))
        p.addCurve(to: .init(x: 4.183, y: 11.746), control1: .init(x: 6.24, y: 13.005), control2: .init(x: 4.976, y: 12.646))
        p.addCurve(to: .init(x: 4.098, y: 11.642), control1: .init(x: 4.154, y: 11.712), control2: .init(x: 4.125, y: 11.678))
        p.addLine(to: .init(x: 4, y: 11.746))
        p.addLine(to: .init(x: 4, y: 18.331))
        p.addCurve(to: .init(x: 12, y: 20.51), control1: .init(x: 5.435, y: 19.11), control2: .init(x: 8.514, y: 20.51))
        p.addCurve(to: .init(x: 20, y: 18.331), control1: .init(x: 15.486, y: 20.51), control2: .init(x: 18.565, y: 19.11))
        p.addLine(to: .init(x: 20, y: 11.746))
        p.addLine(to: .init(x: 19.902, y: 11.642))
        p.addCurve(to: .init(x: 19.817, y: 11.746), control1: .init(x: 19.902, y: 11.642), control2: .init(x: 19.869, y: 11.687))
        p.addCurve(to: .init(x: 16.035, y: 13.005), control1: .init(x: 19.024, y: 12.646), control2: .init(x: 17.76, y: 13.005))
        p.addCurve(to: .init(x: 12.527, y: 11.513), control1: .init(x: 14.445, y: 13.005), control2: .init(x: 13.297, y: 12.46))
        p.addCurve(to: .init(x: 12.172, y: 11.005), control1: .init(x: 12.397, y: 11.352), control2: .init(x: 12.278, y: 11.183))
        p.closeSubpath()
        p.move(to: .init(x: 14.5, y: 14.255))
        p.addCurve(to: .init(x: 15.5, y: 15.255), control1: .init(x: 15.049, y: 14.255), control2: .init(x: 15.5, y: 14.706))
        p.addLine(to: .init(x: 15.5, y: 17.255))
        p.addCurve(to: .init(x: 14.5, y: 18.255), control1: .init(x: 15.5, y: 17.804), control2: .init(x: 15.049, y: 18.255))
        p.addCurve(to: .init(x: 13.5, y: 17.255), control1: .init(x: 13.951, y: 18.255), control2: .init(x: 13.5, y: 17.804))
        p.addLine(to: .init(x: 13.5, y: 15.255))
        p.addCurve(to: .init(x: 14.5, y: 14.255), control1: .init(x: 13.5, y: 14.706), control2: .init(x: 13.951, y: 14.255))
        p.closeSubpath()
        p.move(to: .init(x: 9.5, y: 14.255))
        p.addCurve(to: .init(x: 10.5, y: 15.255), control1: .init(x: 10.049, y: 14.255), control2: .init(x: 10.5, y: 14.706))
        p.addLine(to: .init(x: 10.5, y: 17.255))
        p.addCurve(to: .init(x: 9.5, y: 18.255), control1: .init(x: 10.5, y: 17.804), control2: .init(x: 10.049, y: 18.255))
        p.addCurve(to: .init(x: 8.5, y: 17.255), control1: .init(x: 8.951, y: 18.255), control2: .init(x: 8.5, y: 17.804))
        p.addLine(to: .init(x: 8.5, y: 15.255))
        p.addCurve(to: .init(x: 9.5, y: 14.255), control1: .init(x: 8.5, y: 14.706), control2: .init(x: 8.951, y: 14.255))
        p.closeSubpath()
        p.move(to: .init(x: 12.813, y: 8.07))
        p.addCurve(to: .init(x: 13.691, y: 10.567), control1: .init(x: 12.949, y: 9.127), control2: .init(x: 13.216, y: 9.983))
        p.addCurve(to: .init(x: 16.035, y: 11.505), control1: .init(x: 14.133, y: 11.111), control2: .init(x: 14.825, y: 11.505))
        p.addCurve(to: .init(x: 18.692, y: 10.754), control1: .init(x: 17.608, y: 11.505), control2: .init(x: 18.327, y: 11.168))
        p.addCurve(to: .init(x: 19.25, y: 8.393), control1: .init(x: 19.076, y: 10.319), control2: .init(x: 19.25, y: 9.604))
        p.addCurve(to: .init(x: 18.545, y: 6.074), control1: .init(x: 19.25, y: 7.253), control2: .init(x: 19.007, y: 6.546))
        p.addCurve(to: .init(x: 15.721, y: 5.049), control1: .init(x: 18.068, y: 5.586), control2: .init(x: 17.226, y: 5.212))
        p.addCurve(to: .init(x: 13.188, y: 5.578), control1: .init(x: 14.234, y: 4.888), control2: .init(x: 13.529, y: 5.187))
        p.addCurve(to: .init(x: 12.75, y: 7.156), control1: .init(x: 12.919, y: 5.885), control2: .init(x: 12.751, y: 6.386))
        p.addLine(to: .init(x: 12.75, y: 7.177))
        p.addCurve(to: .init(x: 12.813, y: 8.07), control1: .init(x: 12.75, y: 7.442), control2: .init(x: 12.771, y: 7.739))
        p.closeSubpath()
        p.move(to: .init(x: 11.187, y: 8.07))
        p.addCurve(to: .init(x: 11.25, y: 7.176), control1: .init(x: 11.229, y: 7.739), control2: .init(x: 11.25, y: 7.442))
        p.addLine(to: .init(x: 11.25, y: 7.156))
        p.addCurve(to: .init(x: 10.812, y: 5.578), control1: .init(x: 11.249, y: 6.386), control2: .init(x: 11.081, y: 5.885))
        p.addCurve(to: .init(x: 8.279, y: 5.049), control1: .init(x: 10.471, y: 5.187), control2: .init(x: 9.766, y: 4.888))
        p.addCurve(to: .init(x: 5.455, y: 6.074), control1: .init(x: 6.774, y: 5.212), control2: .init(x: 5.932, y: 5.586))
        p.addCurve(to: .init(x: 4.75, y: 8.393), control1: .init(x: 4.993, y: 6.546), control2: .init(x: 4.75, y: 7.253))
        p.addCurve(to: .init(x: 5.308, y: 10.754), control1: .init(x: 4.75, y: 9.604), control2: .init(x: 4.925, y: 10.319))
        p.addCurve(to: .init(x: 7.965, y: 11.505), control1: .init(x: 5.673, y: 11.168), control2: .init(x: 6.392, y: 11.505))
        p.addCurve(to: .init(x: 10.309, y: 10.567), control1: .init(x: 9.175, y: 11.505), control2: .init(x: 9.867, y: 11.111))
        p.addCurve(to: .init(x: 11.187, y: 8.07), control1: .init(x: 10.784, y: 9.983), control2: .init(x: 11.051, y: 9.127))
        p.closeSubpath()
        return p
    }()

}

/// A tool's mark fitted into a square of `size` points, in the foreground style.
struct ToolMarkView: View {
    let mark: ToolMark
    var size: CGFloat

    var body: some View {
        let layers = mark.layers
        let box = layers.dropFirst().reduce(layers[0].path.boundingRect) { $0.union($1.path.boundingRect) }
        ZStack {
            ForEach(Array(layers.enumerated()), id: \.offset) { _, layer in
                FittedPath(path: layer.path, box: box)
                    .fill(style: FillStyle(eoFill: layer.evenOdd))
                    .opacity(layer.opacity)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// A path in `box` coordinates scaled to fit the rect, keeping its proportions and centred.
private struct FittedPath: Shape {
    let path: Path
    let box: CGRect

    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width / box.width, rect.height / box.height)
        let dx = rect.midX - box.midX * scale, dy = rect.midY - box.midY * scale
        return path.applying(CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: dx, ty: dy))
    }
}

/// An SF Symbol, or a tool's mark when `name` is one (`ToolMark.symbolName`). `size` is the symbol's point size;
/// a mark fills a square of that size, which reads at the same weight as a symbol at that size.
struct SymbolOrMark: View {
    let name: String
    let size: CGFloat
    var weight: Font.Weight = .regular

    var body: some View {
        if let mark = ToolMark(symbolName: name) {
            ToolMarkView(mark: mark, size: size)
        } else {
            Image(systemName: name).font(.system(size: size, weight: weight))
        }
    }
}
