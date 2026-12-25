import CoreText
import Foundation
import Testing
@testable import CoupleUI

struct FontTests {
    @Test(arguments: B612.allCases)
    func bundledFacesAreRegistered(face: B612) {
        #expect(B612.register())
        // Core Text answers with a different font if it does not know the name.
        let font = CTFontCreateWithName(face.rawValue as CFString, 12, nil)
        #expect(CTFontCopyPostScriptName(font) as String == face.rawValue)
    }

    @Test func licenceIsPartOfTheBundle() throws {
        let url = try #require(L10n.bundle.url(forResource: "OFL", withExtension: "txt"))
        #expect(try String(contentsOf: url, encoding: .utf8).contains("SIL OPEN FONT LICENSE Version 1.1"))
    }
}

struct StringCatalogTests {
    /// The texts work without the catalog, because the key is the text. This makes sure that it is really there.
    @Test func catalogIsCompiledForTaiwan() throws {
        #expect(L10n.bundle.localizations.contains("zh-Hant"))
        #expect(L10n.bundle.localizedString(forKey: "今早", value: "missing", table: nil) == "今早")
        #expect(L10n.bundle.localizedString(forKey: "%lld 分鐘前", value: "missing", table: nil) == "%lld 分鐘前")
        #expect(L10n.bundle.localizedString(forKey: "not in the catalog", value: "missing", table: nil) == "missing")
    }

    @Test func namesAreInserted() {
        #expect(L10n.today("小滿") == "小滿今天")
        #expect(L10n.sleep("7:12", isShort: false) == "睡眠 7:12")
        #expect(L10n.sleep("7:12", isShort: true) == "睡 7:12")
    }
}

struct ScreenMetricsTests {
    @Test func referenceDevicesGetTheValuesOfTheDesign() {
        #expect(ScreenMetrics.watch42.dialRadius == 79)
        #expect(ScreenMetrics.watch46.dialRadius == 88)
        #expect(ScreenMetrics.watch42.watchDialCenter == CGPoint(x: 93.5, y: 117))
        #expect(ScreenMetrics.watch46.watchDialCenter == CGPoint(x: 104, y: 131))
        #expect(ScreenMetrics.phoneMini.dialRadius == 150)
        #expect(ScreenMetrics.phoneMax.dialRadius == 188)
    }

    /// 40, 41, 44, 45 and 49 mm.
    @Test(arguments: [CGSize(width: 162, height: 197), CGSize(width: 176, height: 215), CGSize(width: 184, height: 224),
                      CGSize(width: 198, height: 242), CGSize(width: 205, height: 251)])
    func theDialFitsOnOtherWatches(size: CGSize) {
        let metrics = ScreenMetrics(size: size)
        #expect(metrics.family == .watch)
        #expect(DialGeometry.side(forRadius: metrics.dialRadius) <= size.width)
        #expect(metrics.watchDialCenter.y + metrics.dialRadius < size.height)
    }

    @Test(arguments: TypeStyle.allCases)
    func textNeverGetsSmallerThanAllowed(style: TypeStyle) {
        for width in stride(from: 162.0, through: 211, by: 1) {
            #expect(style.size(on: ScreenMetrics(size: CGSize(width: width, height: width * 1.2))) >= 11)
        }
        for width in stride(from: 375.0, through: 440, by: 5) {
            #expect(style.size(on: ScreenMetrics(size: CGSize(width: width, height: width * 2.17))) >= 12)
        }
    }

    @Test func lowButtonsStillHaveALargeTapArea() {
        #expect(CapsuleButtonStyle.tapOutset(height: 32, minimum: 38) == 3)
        #expect(CapsuleButtonStyle.tapOutset(height: 50, minimum: 44) == 0)
    }
}
