import SwiftUI

/// Sizes that depend on the device. docs/design.md gives them for two watches (42 and 46 mm) and two phones (375 and
/// 440 points wide); all other devices are interpolated.
public struct ScreenMetrics: Sendable, Equatable {
    public enum Family: Sendable {
        case watch, phone
    }

    public static let watch42 = ScreenMetrics(size: CGSize(width: 187, height: 223))
    public static let watch46 = ScreenMetrics(size: CGSize(width: 208, height: 248))
    public static let phoneMini = ScreenMetrics(size: CGSize(width: 375, height: 812))
    public static let phoneMax = ScreenMetrics(size: CGSize(width: 440, height: 956))

    /// Size of the whole display in points, safe areas included.
    public let size: CGSize

    public init(size: CGSize) {
        self.size = size
    }

    public var family: Family { size.width < 280 ? .watch : .phone }

    /// The value for this device, given the values for the small and the large reference device of its family.
    public func value(_ small: CGFloat, _ large: CGFloat) -> CGFloat {
        let reference: (small: CGFloat, large: CGFloat) = family == .watch ? (187, 208) : (375, 440)
        let position = (size.width - reference.small) / (reference.large - reference.small)
        // The smallest supported watch (40 mm) is at -1.2. Wider than a large phone nothing grows any more.
        return small + (large - small) * min(max(position, -1.25), 1.25)
    }

    /// `R` of the 24-hour dial.
    public var dialRadius: CGFloat {
        switch family {
        case .watch: value(79, 88)
        case .phone: value(150, 188)
        }
    }

    /// Centre of the 24-hour dial on the watch. On the phone the dial is part of a scrolling page instead.
    public var watchDialCenter: CGPoint {
        CGPoint(x: size.width / 2, y: value(117, 131))
    }

    /// Height of the middle of the line with the page title and the system clock on the watch.
    public var watchClockCenter: CGFloat { value(20, 22) }

    /// Smallest height of anything that can be tapped (docs/design.md, section 8).
    public var minimumTapHeight: CGFloat {
        switch family {
        case .watch: 38
        case .phone: 44
        }
    }

    static var platformDefault: ScreenMetrics {
        #if os(iOS)
        .phoneMini
        #else
        .watch42
        #endif
    }
}

extension EnvironmentValues {
    /// Set by `CoupleScreen`. Without one, for example in a widget, it is the small reference device of the platform.
    @Entry public var screenMetrics: ScreenMetrics = .platformDefault
}

/// Root of every screen: paints the background, keeps the single dark look and tells its content how large the display is.
/// On the watch the content covers the whole display, because the design places things next to the system clock.
public struct CoupleScreen<Content: View>: View {
    private let background: Color
    private let content: (ScreenMetrics) -> Content

    public init(background: Color = Palette.dial, @ViewBuilder content: @escaping (ScreenMetrics) -> Content) {
        self.background = background
        self.content = content
    }

    public var body: some View {
        GeometryReader { proxy in
            let metrics = ScreenMetrics(size: displaySize(proxy))
            content(metrics)
                .frame(width: proxy.size.width, height: proxy.size.height)
                .environment(\.screenMetrics, metrics)
        }
        #if os(watchOS)
        .ignoresSafeArea()
        #endif
        .background(background, ignoresSafeAreaEdges: .all)
        .foregroundStyle(Palette.cream)
        .environment(\.colorScheme, .dark)
        .taiwaneseGlyphs()
    }

    private func displaySize(_ proxy: GeometryProxy) -> CGSize {
        #if os(watchOS)
        // The reader ignores the safe area, so it already covers the whole display.
        return proxy.size
        #else
        let insets = proxy.safeAreaInsets
        return CGSize(
            width: proxy.size.width + insets.leading + insets.trailing,
            height: proxy.size.height + insets.top + insets.bottom
        )
        #endif
    }
}

extension View {
    /// Picks the Taiwanese shapes of Chinese characters even if the device uses another language.
    public func taiwaneseGlyphs() -> some View {
        typesettingLanguage(Locale.Language(identifier: "zh-Hant-TW"))
    }
}
