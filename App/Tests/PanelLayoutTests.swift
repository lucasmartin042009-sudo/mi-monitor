// Hauteur du défilement du panneau : calcul pur, sans interface.
import CoreGraphics
import Testing
@testable import XiaomiDisplay

struct PanelLayoutTests {
    @Test func shortContentKeepsItsHeight() {
        let h = PanelLayout.visibleScrollHeight(fixedHeight: 150, contentHeight: 300, maxPanelHeight: 540)
        #expect(h == 300)
    }

    @Test func tallContentIsCappedSoPanelStaysUnderMax() {
        let h = PanelLayout.visibleScrollHeight(fixedHeight: 150, contentHeight: 800, maxPanelHeight: 540)
        #expect(h == 390)
        #expect(h + 150 <= 540)
    }

    @Test func unmeasuredContentStartsAtTheCap() {
        let h = PanelLayout.visibleScrollHeight(fixedHeight: 150, contentHeight: 0, maxPanelHeight: 540)
        #expect(h == 390)
    }

    @Test func hugeFixedPartsNeverCrushTheScroll() {
        let h = PanelLayout.visibleScrollHeight(fixedHeight: 600, contentHeight: 800, maxPanelHeight: 540)
        #expect(h == PanelLayout.minScrollHeight)
    }
}
