//
//  OCRSevenSegment576Tests.swift
//  SixLayerFrameworkOCRImageTests
//
//  Seven-segment decode and label binding (#576).
//  Heavy image/decode suite — not part of SLF-*-UnitTests (#692).
//

import CoreGraphics
import Foundation
import Testing
@testable import SixLayerFramework

@Suite("Seven-segment OCR (#576)")
struct OCRSevenSegment576Tests {

    // MARK: - Mode

    @Test func ssocrModeIsNamedAndDoesNotSelectAVisionLevel() {
        #expect(OCRProcessingMode.ssocr.rawValue == "ssocr")
        #expect(OCRProcessingMode.ssocr.displayName == "Seven-segment")
        #expect(OCRProcessingMode.fast.serviceVisionRecognition == .fast)
        #expect(OCRProcessingMode.standard.serviceVisionRecognition == .accurate)
        #expect(OCRProcessingMode.accurate.serviceVisionRecognition == .accurate)
        #expect(OCRProcessingMode.neural.serviceVisionRecognition == .accurate)
        #expect(OCRProcessingMode.ssocr.serviceVisionRecognition == nil)
        #expect(OCRProcessingMode.neural.safetyVisionRecognition == .accurate)
        #expect(OCRProcessingMode.fast.safetyVisionRecognition == .fast)
        #expect(OCRProcessingMode.standard.safetyVisionRecognition == .fast)
        #expect(OCRProcessingMode.accurate.safetyVisionRecognition == .fast)
        #expect(OCRProcessingMode.ssocr.safetyVisionRecognition == nil)
        #expect(OCRProcessingMode.fast.labelPassVisionRecognition == .fast)
        #expect(OCRProcessingMode.accurate.labelPassVisionRecognition == .accurate)
        let context = OCRContext()
        #expect(context.processingMode == .accurate)
        #expect(context.labelProcessingMode == .accurate)
        #expect(context.segmentDeskewMaximumDegrees == 3)
        #expect(context.suppliedLabelFragments.isEmpty)
    }

    // MARK: - Glyphs

    @Test func glyphTableMapsExactPatternsAndHoldsAnUnknownCell() {
        #expect(SevenSegmentGlyph.character(for: []) == nil)
        #expect(SevenSegmentGlyph.character(for: digit(0)) == "0")
        #expect(SevenSegmentGlyph.character(for: digit(1)) == "1")
        #expect(SevenSegmentGlyph.character(for: digit(2)) == "2")
        #expect(SevenSegmentGlyph.character(for: digit(3)) == "3")
        #expect(SevenSegmentGlyph.character(for: digit(4)) == "4")
        #expect(SevenSegmentGlyph.character(for: digit(5)) == "5")
        #expect(SevenSegmentGlyph.character(for: digit(6)) == "6")
        #expect(SevenSegmentGlyph.character(for: digit(7)) == "7")
        #expect(SevenSegmentGlyph.character(for: digit(8)) == "8")
        #expect(SevenSegmentGlyph.character(for: digit(9)) == "9")
        #expect(SevenSegmentGlyph.character(for: [.g]) == "-")
        #expect(SevenSegmentGlyph.character(for: [.a]) == "_")
        let onlyA = SevenSegmentGlyph.interpreted([.a])
        #expect(onlyA?.character == "_")
        #expect(onlyA?.confidence == 0)

        var two = digit(2)
        two.remove(.a)
        let miss = SevenSegmentGlyph.interpreted(two)
        #expect(miss?.character == "2")
        #expect(miss.map { abs($0.confidence - (6.0 / 7.0)) < 0.001 } == true)
    }

    // MARK: - Rows and groups

    @Test func oneRowDecodesDigitsAndABaselineDot() async {
        let result = await decode(panel(["31.25"]))
        #expect(result.extractedText == "31.25")
        #expect(segmentTexts(result) == ["31.25"])
        #expect(result.confidence == 1)
        #expect(result.boundingBoxes == segmentBoxes(result))
    }

    /// Within-call strategies are exposed on ``OCRResult/attempts`` (#771).
    @Test func decodeExposesMaskFlatAndLatticeAttemptRows() async {
        let result = await decode(panel(["31.25"]), maximum: 0)
        #expect(result.extractedText == "31.25")
        let ids = result.attempts.map(\.id)
        #expect(ids.contains("mask"))
        #expect(ids.contains("flat"))
        #expect(ids.contains("lattice"))
        #expect(result.attempts.count >= 3)
        let lattice = result.attempts.first { $0.id == "lattice" }
        #expect(lattice?.text == "31.25" || lattice?.outcome == .success)
        #expect(result.attempts.allSatisfy { $0.duration != nil })
        #expect(ids.allSatisfy { !$0.hasPrefix("dualPass:") })
    }

    /// `.detailed` strategy rows carry boxes / recognized texts from the read (#771).
    @Test func decodeDetailedAttemptDetail_copiesStrategyBoxes() async throws {
        let image = panel(["31.25"])
        let result = await SevenSegmentOCR.decode(
            cgImage: image,
            deskewMaximumDegrees: 0,
            localizeDigitPanel: false,
            attemptDetail: .detailed
        )
        #expect(result.extractedText == "31.25")
        let lattice = try #require(result.attempts.first { $0.id == "lattice" })
        #expect(!lattice.boundingBoxes.isEmpty || !lattice.recognizedTexts.isEmpty)
        #expect(result.processingTime > 0)
        let dual = await SevenSegmentOCR.decode(
            cgImage: image,
            deskewMaximumDegrees: 3,
            localizeDigitPanel: false,
            attemptDetail: .summary
        )
        let parents = dual.attempts.filter { $0.id.hasPrefix("dualPass:") && !$0.id.contains("/") }
        #expect(parents.allSatisfy { ($0.duration ?? 0) > 0 })
    }

    /// Dual full-read (#721) emits both passes on the attempt ledger (#771).
    @Test func decodeExposesDualPassAttemptRowsWhenDeskewLimitPositive() async {
        let result = await decode(panel(["31.25"]), maximum: 3)
        #expect(result.extractedText == "31.25")
        let ids = result.attempts.map(\.id)
        #expect(ids.contains("dualPass:0"))
        #expect(ids.contains("dualPass:3"))
        #expect(result.attempts.filter { $0.id == "dualPass:0" || $0.id == "dualPass:3" }.filter(\.chosen).count == 1)
        #expect(ids.contains("dualPass:0/mask") || ids.contains("dualPass:0/lattice"))
        #expect(ids.contains("dualPass:3/mask") || ids.contains("dualPass:3/lattice"))
        #expect(!ids.contains(where: { $0.hasPrefix("dualPass:0/deskew:") }))
        let tiltedDeskew = ids.filter { $0.hasPrefix("dualPass:3/deskew:") }
        #expect(tiltedDeskew.count == 7)
        for angle in -3...3 {
            #expect(tiltedDeskew.contains("dualPass:3/deskew:\(angle)"))
        }
        #expect(result.attempts.filter { $0.id.hasPrefix("dualPass:3/deskew:") }.filter(\.chosen).count == 1)
    }

    /// Localization off → no locate attempt rows (#771; no pass = no row).
    @Test func decodeWithoutLocalization_emitsNoLocateAttemptRows() async {
        let result = await decode(panel(["31.25"]), maximum: 0)
        #expect(result.attempts.allSatisfy { !$0.id.hasPrefix("locate:") && !$0.id.contains("/locate:") })
    }

    /// Classical panel find on a sealed panel in a full frame emits locate:classical (#771).
    @Test func decodeWithLocalization_emitsClassicalLocateAttempt() async {
        let panelImage = sealedBothRowsPanel()
        let frame = embed(
            panelImage,
            canvasWidth: 1200,
            canvasHeight: 1600,
            originX: 180,
            originY: 420,
            fill: 180
        )
        let result = await SevenSegmentOCR.decode(
            cgImage: frame,
            deskewMaximumDegrees: 0,
            localizeDigitPanel: true
        )
        let locate = result.attempts.filter { $0.id == "locate:classical" }
        #expect(locate.count == 1)
        #expect(locate.first?.chosen == true)
        #expect(locate.first?.outcome == .success)
        #expect(result.attempts.contains { $0.id == "locate:trained" } == false)
    }

    /// mask / flat / lattice: at most one chosen at the strategy level (#771).
    @Test func decodeMarksOneChosenStrategyAmongMaskFlatLattice() async {
        let result = await decode(panel(["31.25"]), maximum: 0)
        let strategy = result.attempts.filter { ["mask", "flat", "lattice"].contains($0.id) }
        #expect(strategy.count >= 2)
        #expect(strategy.filter(\.chosen).count == 1)
    }

    /// Frame search that runs but loses still leaves a frameSearch attempt row (#771).
    @Test func shortConfidentRead_emitsFrameSearchAttemptWhenSearchRuns() async {
        let sealed = SegmentPanel.render(rows: [atoms("88")], bezelLevel: 40, bezelWidth: 8)
        let frame = embed(sealed, canvasWidth: 1200, canvasHeight: 1600, originX: 180, originY: 420, fill: 180)
        let result = await SevenSegmentOCR.decode(
            cgImage: frame,
            deskewMaximumDegrees: 0,
            localizeDigitPanel: true
        )
        #expect(result.extractedText == "88")
        #expect(result.attempts.contains { $0.id == "lattice:frameSearch" || $0.id.hasSuffix("/lattice:frameSearch") })
        let search = result.attempts.first { $0.id == "lattice:frameSearch" || $0.id.hasSuffix("/lattice:frameSearch") }
        #expect(search?.chosen == false)
    }

    @Test func twoThreeAndFourRowsComeBackInOrder() async {
        #expect(await decode(panel(["32.88", "8.022"])).extractedText == "32.88\n8.022")
        #expect(await decode(panel(["11", "22", "33"])).extractedText == "11\n22\n33")
        #expect(await decode(panel(["11", "22", "33", "44"])).extractedText == "11\n22\n33\n44")
    }

    @Test func midGrayVeilUsesTheStricterCore() async {
        // 100 sits under the halfway cut when the window still sees ink (22)
        // and glass (214), and over a quarter of that range. The loose mask
        // fills the frame. A stricter core still has the two rows (#604).
        // "12" / "34" is the wrong host: the second row is short enough for
        // the copied pitch to plant a decimal, so it already reads "3.4".
        let plain = panel(["32.88", "8.022"])
        #expect(await decode(plain, maximum: 0).extractedText == "32.88\n8.022")
        let veiled = await decode(midGrayVeil(plain), maximum: 0)
        #expect(veiled.extractedText == "32.88\n8.022")
    }

    /// The second row copies the first row's pitch. That path dropped a
    /// leading 1 with its decimal (15.556 read 5.556). 5.022 and 56.78 guard
    /// the a/d bar peel (bb4789618), which this fixture's bars do not reach.
    /// Not yet covered: a first row with only 7/3/1 under-measures the pitch
    /// and clips row-two left stems (7.73/1.840 reads 7.73/1.947).
    @Test func secondRowKeepsDigitsTheFirstRowDoesNotShare() async {
        #expect(await decode(panel(["32.88", "5.022"])).extractedText == "32.88\n5.022")
        #expect(await decode(panel(["56.92", "15.556"])).extractedText == "56.92\n15.556")
        #expect(await decode(panel(["12.34", "56.78"])).extractedText == "12.34\n56.78")
    }

    /// Live Photo frames: each row is voted across the reads (#600).
    @Test func liveFramesVoteEachRow() async {
        let good = panel(["31.25", "7.623"])
        let glared = panel(["37.25", "7.623"])
        let result = await SevenSegmentOCR.decode(
            frames: [good, glared, good],
            keyFrame: good,
            deskewMaximumDegrees: 0,
            localizeDigitPanel: false
        )
        #expect(result.extractedText == "31.25\n7.623")
        #expect(result.confidence >= 0.79 && result.confidence <= 0.81)
        // key + 3 frames → frame:0…3 parents with strategy children (#771).
        let frameParents = result.attempts.filter { $0.id.hasPrefix("frame:") && !$0.id.contains("/") }
        #expect(frameParents.map(\.id).sorted() == ["frame:0", "frame:1", "frame:2", "frame:3"])
        #expect(frameParents.filter(\.chosen).count == 1)
        #expect(result.attempts.contains { $0.id.hasPrefix("frame:0/") })
    }

    /// A tied row goes to the key photo, not to the smaller string.
    @Test func liveFramesTieGoesToTheKeyPhoto() async {
        let result = await SevenSegmentOCR.decode(
            frames: [panel(["31.25"]), panel(["31.25"])],
            keyFrame: panel(["37.25"]),
            localizeDigitPanel: false
        )
        #expect(result.extractedText == "37.25")
        #expect(result.confidence >= 0.49 && result.confidence <= 0.51)
    }

    /// No read matches every winning row; boxes still come back, one per row.
    @Test func liveFramesKeepBoxesWhenNoReadMatchesTheVote() async {
        let result = await SevenSegmentOCR.decode(
            frames: [
                panel(["31.25", "7.623"]),
                panel(["31.25", "7.625"]),
                panel(["37.25", "7.628"]),
                panel(["38.25", "7.628"])
            ],
            localizeDigitPanel: false
        )
        #expect(result.extractedText == "31.25\n7.628")
        #expect(segmentTexts(result) == ["31.25", "7.628"])
        #expect(result.boundingBoxes.count == 2)
        #expect(result.boundingBoxes.allSatisfy { $0.width > 0 && $0.height > 0 })
    }

    /// A row no read got well-formed is still voted, with its group spacing.
    @Test func liveFramesVoteARowWithAnUnknownCell() async {
        let held = panel(["8_2 17.740"])
        let result = await SevenSegmentOCR.decode(frames: [held, held], keyFrame: held, localizeDigitPanel: false)
        #expect(result.extractedText == "8_2  17.740")
    }

    /// A well-formed row keeps its group spacing through the vote; rows are
    /// compared without spaces but not returned without them.
    @Test func liveFramesKeepGroupSpacingOfAWellFormedRow() async {
        let spaced = panel(["1 234.56"])
        let single = await decode(spaced).extractedText
        #expect(single.contains(" "))
        let result = await SevenSegmentOCR.decode(frames: [spaced, spaced], keyFrame: spaced, localizeDigitPanel: false)
        #expect(result.extractedText == single)
    }

    /// A row no read got well-formed does not hand the whole result to the
    /// key photo: the other row still takes the frames' majority.
    @Test func liveFramesUnknownCellRowDoesNotOverrideTheOtherRow() async {
        let result = await SevenSegmentOCR.decode(
            frames: Array(repeating: panel(["8_2 17.740", "7.628"]), count: 3),
            keyFrame: panel(["8_2 17.740", "7.623"]),
            localizeDigitPanel: false
        )
        #expect(result.extractedText == "8_2  17.740\n7.628")
    }

    /// A row with group separators is well-formed, so it outvotes misreads
    /// of the same row: the separator differs from the one decimal mark and
    /// each group is three digits.
    @Test func wellFormedRowsAllowGroupSeparators() {
        for row in ["1234", "31.25", "8,022", "1,234.56", "1.234,56", "1,234,567", "12,345,678.9"] {
            #expect(SevenSegmentOCR.isWellFormedRow(row), "\(row)")
        }
        // Two decimals, a short or long group, a group after the decimal,
        // or a mark at either end.
        for row in ["1.234.56", "1,23.45", "1,2345.6", "1.23,456", "12.34,567", ",123", "123.", "8_2", ""] {
            #expect(!SevenSegmentOCR.isWellFormedRow(row), "\(row)")
        }
    }

    /// Two stray 1s from the legacy path do not replace a confident "11.11".
    @Test func strayOnesDoNotOutweighALatticeReadOfOnes() {
        let ones = [[
            fragment("1", x: 0.1, y: 0.4, w: 0.05, h: 0.2, role: .segment),
            fragment("1", x: 0.3, y: 0.4, w: 0.05, h: 0.2, role: .segment)
        ]]
        #expect(!SevenSegmentOCR.legacyOutweighsLattice(ones, latticeText: "11.11"))
        #expect(SevenSegmentOCR.legacyOutweighsLattice(ones, latticeText: "1.1"))
        // Digits other than 1 still decide when either side has them.
        let eights = [[fragment("88", x: 0.1, y: 0.4, w: 0.2, h: 0.2, role: .segment)]]
        #expect(SevenSegmentOCR.legacyOutweighsLattice(eights, latticeText: "1188"))
        #expect(!SevenSegmentOCR.legacyOutweighsLattice(ones, latticeText: "18"))
    }

    /// FrameSpace (#735) already remaps crop boxes to the whole photo, so a
    /// frame-search lattice update must not skip legacy arbitration (#724 /
    /// Greptile). A tied legacy read still keeps its boxes.
    @Test func frameSearchReplacementStillRunsLegacyArbitration() {
        let cropBox = CGRect(x: 0.5, y: 0.5, width: 0.4, height: 0.4)
        let frameBox = CGRect(x: 0.15, y: 0.6, width: 0.2, height: 0.06)
        let legacyFragment = OCRRecognizedText(text: "32.88", boundingBox: cropBox, confidence: 1, role: .segment)
        let legacy = OCRResult(
            extractedText: "32.88",
            confidence: 1,
            boundingBoxes: [cropBox],
            textTypes: [.number: "32.88"],
            recognizedTexts: [legacyFragment]
        )
        func cell(_ ch: Character, x: Double) -> SevenSegmentLatticeReader.Cell {
            SevenSegmentLatticeReader.Cell(character: ch, confidence: 1, minX: x, minY: 0, maxX: x + 10, maxY: 20)
        }
        let latticeRows: [[SevenSegmentLatticeReader.Cell]] = [
            [cell("3", x: 0), cell("2", x: 12), cell(".", x: 24), cell("8", x: 36), cell("8", x: 48)]
        ]
        let lattice = OCRResult(
            extractedText: "32.88",
            confidence: 1,
            boundingBoxes: [frameBox],
            textTypes: [.number: "32.88"],
            recognizedTexts: [OCRRecognizedText(text: "32.88", boundingBox: frameBox, confidence: 1, role: .segment)]
        )
        #expect(SevenSegmentLatticeReader.isConfident(latticeRows))
        // Same pick whether or not a frame search updated `lattice` first —
        // there is no short-circuit flag that drops legacy checks.
        let picked = SevenSegmentOCR.chooseLegacyOrLattice(
            fragments: [[legacyFragment]],
            legacy: legacy,
            lattice: lattice,
            latticeRows: latticeRows
        )
        #expect(picked.boundingBoxes == [cropBox], "boxes \(picked.boundingBoxes)")
    }

    /// A sealed panel that really holds two digits: the whole-frame search
    /// after the short read must not replace it.
    @Test func shortConfidentReadSurvivesTheFrameSearch() async {
        let sealed = SegmentPanel.render(rows: [atoms("88")], bezelLevel: 40, bezelWidth: 8)
        let frame = embed(sealed, canvasWidth: 1200, canvasHeight: 1600, originX: 180, originY: 420, fill: 180)
        let result = await SevenSegmentOCR.decode(cgImage: frame, localizeDigitPanel: true)
        #expect(result.extractedText == "88")
    }

    @Test func tallCropReadsEachRowAtItsOwnWindow() async {
        // Empty margin makes the threshold window wide enough to see a bright
        // line just above each row. The glass under that line is then darker
        // than the halfway point, so the digits join. A crop of the row's ink
        // does not include the line.
        let image = SegmentPanel.render(
            rows: [atoms("32.88"), atoms("8.022")],
            inkLevel: 30,
            backgroundLevel: 130,
            outerMargin: 200,
            gapGlare: true
        )
        #expect(await decode(image, maximum: 0).extractedText == "32.88\n8.022")
    }

    @Test func glareAboveDigitInkDoesNotLightUpperStems() async {
        // Dense ink just above the top bar stretches the digit box upward.
        // The upper stem scans then sit in that glare and light a/f (or b/c),
        // so a 3 and a 2 become Hamming ties. Trimming the box to the digit
        // ink band before sample keeps the scan on the glyph.
        let image = SegmentPanel.render(
            rows: [atoms("32.88"), atoms("8.022")],
            padding: 80,
            inkLevel: 40,
            backgroundLevel: 200,
            aboveDigitGlare: true
        )
        #expect(await decode(image, maximum: 0).extractedText == "32.88\n8.022")
    }

    @Test func edgeStripAcrossTheRowGapIsNotADigit() async {
        // A bezel strip sits in the gap between the rows, with a small mark
        // past it so the digit span would otherwise jump the strip. The strip
        // is not a stroke.
        let image = SegmentPanel.render(
            rows: [atoms("32.88"), atoms("8.022")],
            padding: 160,
            edgeStrip: true
        )
        #expect(await decode(image, maximum: 0).extractedText == "32.88\n8.022")
    }

    @Test func digitPitchCutsASolidWashBridge() async {
        // Approach D (#591): price row stays clean; volume gaps get a full-height
        // wash so column sums stay high and valley hunting has no dip. The
        // decoder copies measured digit widths from the price rowcrop and
        // force-cuts the volume blob at that pitch — not ink valleys.
        let image = SegmentPanel.render(
            rows: [atoms("32.88"), atoms("8.022")],
            solidGapWashVolumeOnly: true
        )
        // The wash paints the volume gaps at ink level, decimal gap included.
        // The row drawn is 8.022, so 8.022 is the correct read. Do not weaken
        // this to 8022 to match decoder output (#721).
        let knownIssueRead = await decode(image, maximum: 0).extractedText
        withKnownIssue("Solid gap wash still drops the volume decimal (#591 / #721)") {
            #expect(knownIssueRead == "32.88\n8.022")
        }
    }

    @Test func onePixelOnADarkSegmentDoesNotChangeTheDigit() async {
        // "3125" already decodes. One pixel on the 3's empty lower-left
        // stem lights `e` when any foreground pixel counts, and that 3
        // stops being a 3 (#599). A lone 4 is the wrong fixture: with no
        // top or bottom bar its ink box is short and already reads as 9.
        #expect(await decode(panel(["3125"])).extractedText == "3125")
        let speck = SegmentPanel.render(
            rows: [atoms("3125")],
            falseLowerLeftStemSpeck: true
        )
        #expect(await decode(speck).extractedText == "3125")
    }

    @Test func washedRowDigitCountFollowsStrideNotTheCleanRow() async {
        // Price is four digits at stride 58. Five wide glyphs span about
        // 282 pixels, so width/stride rounds to five. A leading 1 is only
        // a right-edge stem and does not add that stride (#599).
        let image = SegmentPanel.render(
            rows: [atoms("32.88"), atoms("28022")],
            solidGapWashVolumeOnly: true
        )
        let lines = await decode(image, maximum: 0).extractedText.split(separator: "\n").map(String.init)
        #expect(lines.count == 2)
        #expect(lines.first?.filter(\.isNumber) == "3288")
        #expect(lines.last?.filter(\.isNumber) == "28022")
        // No decimal is drawn on this row; none may be invented (#661).
        #expect(lines.last == "28022")
    }

    @Test func rescannedRowCropMatchesPriceBandGeometry() async {
        // Approach B (#591): a left scratch sits in the digit bands but not
        // through the row gap, and a tall haze above each row stretches the
        // band past the digit ink. The known-good price crop starts on digit
        // ink at ~radius 11. Each rescanned row crop must do the same — not
        // include the scratch from x0 or the haze that widens the window.
        let image = SegmentPanel.render(
            rows: [atoms("32.88"), atoms("8.022")],
            // Padding keeps the left scratch beyond the readingSpan join gap
            // so the digit span starts on digit ink, not the scratch.
            padding: 80,
            inkLevel: 30,
            backgroundLevel: 130,
            outerMargin: 200,
            gapGlare: true,
            leftScratch: true,
            tallHaze: true
        )
        let result = await decode(image, maximum: 0)
        withKnownIssue("Rescanned rowcrop still misreads tall-haze/left-scratch panel (#591 / #721)") {
            #expect(result.extractedText == "32.88\n8.022")
        }
    }

    @Test func valleyStreakDoesNotCollapseTheDigitFieldSpan() {
        // Two glyph runs with a valley streak between them. readingSpan
        // treats the streak as bezel and keeps only the inkiest run, so the
        // shared rowcrop window never covers the other glyphs (#612).
        let span = ReadingSpanProbe.span(
            width: 200,
            height: 200,
            digitColumns: [(10, 40), (80, 110)],
            valleyStreak: (50, 56),
            bands: [(20, 80), (120, 180)]
        )
        #expect(span?.0 == 10)
        #expect(span?.1 == 110)
    }

    @Test func valleyStreakDoesNotHideTheOtherGlyphs() async {
        // End-to-end regression: tall-haze / left-scratch rowcrops plus a
        // valley streak must still read both sides of the field (#612).
        let image = SegmentPanel.render(
            rows: [atoms("32.88"), atoms("8.022")],
            padding: 80,
            inkLevel: 30,
            backgroundLevel: 130,
            outerMargin: 200,
            gapGlare: true,
            leftScratch: true,
            tallHaze: true,
            valleyStreak: true
        )
        let knownIssueRead = await decode(image, maximum: 0).extractedText
        withKnownIssue("Valley streak plus tall-haze/left-scratch still hides glyphs (#612 / #721)") {
            #expect(knownIssueRead == "32.88\n8.022")
        }
    }

    @Test func wideGapSplitsGroupsAndAnEqualGapDoesNot() async {
        // Isolate fine deskew: untilted short rows must still read (#602).
        #expect(await decode(panel(["1234"]), maximum: 0).extractedText == "1234")
        #expect(await decode(panel(["12 34"]), maximum: 0).extractedText == "12  34")
        // Untilted five-group: forceOpen must not skip the inter-row gap bar
        // or digitColumnSpan keeps one group ("2.22") (#602 / #598).
        #expect(
            await decode(panel(["1.11 2.22 3.33 4.44 5.55"]), maximum: 0).extractedText
                == "1.11  2.22  3.33  4.44  5.55"
        )

        let split = await decode(panel(["12 34"]))
        #expect(split.extractedText == "12  34")
        #expect(segmentTexts(split) == ["12", "34"])

        let five = await decode(panel(["1.11 2.22 3.33 4.44 5.55"]))
        #expect(five.extractedText == "1.11  2.22  3.33  4.44  5.55")
        #expect(segmentTexts(five) == ["1.11", "2.22", "3.33", "4.44", "5.55"])

        let glued = await decode(panel(["1234"]))
        #expect(glued.extractedText == "1234")
        #expect(segmentTexts(glued) == ["1234"])
    }

    @Test func paddedCanvasKeepsTheSameGroupsAndRows() async {
        let rows = [atoms("1.11 2.22"), atoms("3.0")]
        let content = SegmentPanel.contentSize(rows: rows)
        let tight = SegmentPanel.render(rows: rows, padding: 2)
        let padded = SegmentPanel.render(rows: rows, padding: 4 * max(content.width, content.height))
        let tightResult = await decode(tight)
        let paddedResult = await decode(padded)
        #expect(paddedResult.extractedText == tightResult.extractedText)
        #expect(segmentTexts(paddedResult) == segmentTexts(tightResult))
        #expect(tightResult.extractedText == "1.11  2.22\n3.0")
    }

    @Test func commaTailStaysOnItsRow() async {
        let rows = [atoms("1,25"), atoms("30")]
        let result = await decode(SegmentPanel.render(rows: rows, padding: 8))
        #expect(result.extractedText == "1,25\n30")
        let content = SegmentPanel.contentSize(rows: rows)
        let padded = await decode(SegmentPanel.render(rows: rows, padding: 4 * max(content.width, content.height)))
        #expect(padded.extractedText == "1,25\n30")
    }

    // MARK: - Marks

    @Test func marksStayInsideTheFragment() async {
        #expect(await decode(panel(["3125"])).extractedText == "3125")
        #expect(!(await decode(panel(["3125"]))).extractedText.contains("."))
        // #661: comma must not become period; alone top-bar unknown must hold.
        let comma = await decode(panel(["1,234.56"]))
        #expect(comma.extractedText == "1,234.56")
        #expect(segmentTexts(comma) == ["1,234.56"])
        #expect(await decode(panel(["1,25"])).extractedText == "1,25")
        #expect(await decode(panel(["-12.5"])).extractedText == "-12.5")
        #expect(await decode(panel(["12:30"])).extractedText == "12:30")
        let held = await decode(panel(["8_2"]))
        #expect(held.extractedText == "8_2")
        #expect(segmentTexts(held) == ["8_2"])
    }

    @Test func paintedOppositePolarityMarksStayInTheFragment() async {
        let period = SegmentPanel.render(rows: [[.digit(digit(3)), .digit(digit(1)), .oppositePeriod, .digit(digit(2)), .digit(digit(5))]])
        #expect(await decode(period).extractedText == "31.25")
        let comma = SegmentPanel.render(rows: [[.digit(digit(1)), .oppositeComma, .digit(digit(2)), .digit(digit(5))]])
        #expect(await decode(comma).extractedText == "1,25")
    }

    @Test func leadingEmptyCellDoesNotBecomeZero() async {
        let result = await decode(panel([" 12"]))
        #expect(result.extractedText == "12")
        #expect(!result.extractedText.contains("0"))
    }

    @Test func drawnMissOfOneSegmentKeepsTheGlyphBelowAnExactRead() async {
        var two = digit(2)
        two.remove(.a)
        let result = await decode(SegmentPanel.render(rows: [[.digit(two)]]))
        #expect(result.extractedText == "2")
        #expect(result.confidence > 0)
        #expect(result.confidence < 1)
        #expect(abs(result.confidence - (6.0 / 7.0)) < 0.02)
    }

    // MARK: - Confidence and non-segment ink

    @Test func unknownCellZerosOnlyItsFragment() async {
        let result = await decode(panel(["8_2 17.740"]))
        #expect(result.extractedText == "8_2  17.740")
        #expect(result.confidence == 0)
        let broken = result.recognizedTexts.first { $0.text.contains("_") }
        let clean = result.recognizedTexts.first { $0.text == "17.740" }
        #expect(broken?.role == .segment)
        #expect(broken?.confidence == 0)
        #expect(clean?.role == .segment)
        #expect(clean?.confidence == 1)
        #expect(result.extractedText.contains("17.740"))
    }

    /// #667: when lattice is *confident* (exact digits, no `_`) but legacy
    /// still carries an unknown-cell placeholder with at least as many
    /// digits, keep the placeholder. The non-confident branch already does
    /// this (#661); the confident branch used to drop `_` via `isPlausible`.
    @Test func confidentLatticeDoesNotStripLegacyUnknownCell() {
        let box = CGRect(x: 0, y: 0, width: 0.2, height: 0.2)
        let unknown = OCRRecognizedText(text: "8_2", boundingBox: box, confidence: 0, role: .segment)
        let clean = OCRRecognizedText(text: "17.740", boundingBox: box, confidence: 1, role: .segment)
        let fragments = [[unknown, clean]]
        let legacy = OCRResult(
            extractedText: "8_2  17.740",
            confidence: 0,
            boundingBoxes: [box, box],
            textTypes: [.number: "8_2  17.740"],
            recognizedTexts: [unknown, clean]
        )
        func cell(_ ch: Character, x: Double) -> SevenSegmentLatticeReader.Cell {
            SevenSegmentLatticeReader.Cell(
                character: ch, confidence: 1,
                minX: x, minY: 0, maxX: x + 10, maxY: 20
            )
        }
        // Two exact digit rows → isConfident. Lattice invented `82` by
        // dropping the unknown cell that legacy kept.
        let latticeRows: [[SevenSegmentLatticeReader.Cell]] = [
            [cell("8", x: 0), cell("2", x: 12)],
            [cell("1", x: 0), cell("7", x: 12), cell(".", x: 24),
             cell("7", x: 36), cell("4", x: 48), cell("0", x: 60)]
        ]
        let latticeText = latticeRows.map { String($0.map(\.character)) }.joined(separator: "  ")
        let lattice = OCRResult(
            extractedText: latticeText,
            confidence: 1,
            boundingBoxes: [box],
            textTypes: [.number: latticeText],
            recognizedTexts: [
                OCRRecognizedText(text: latticeText, boundingBox: box, confidence: 1, role: .segment)
            ]
        )
        #expect(SevenSegmentLatticeReader.isConfident(latticeRows))
        let chosen = SevenSegmentOCR.chooseLegacyOrLattice(
            fragments: fragments,
            legacy: legacy,
            lattice: lattice,
            latticeRows: latticeRows
        )
        #expect(chosen.extractedText.contains("_"))
        #expect(chosen.extractedText == "8_2  17.740")
    }

    @Test func cleanPriceVolumeRowKeepsThePeriod() async {
        // Fill-free twin of the filledInk row: period must not become a comma (#658).
        var row = atoms("51.07")
        row.append(.gap(SegmentPanel.groupGap))
        row.append(contentsOf: atoms("17.740"))
        let result = await decode(SegmentPanel.render(rows: [row]))
        #expect(result.extractedText == "51.07  17.740")
        #expect(segmentTexts(result) == ["51.07", "17.740"])
    }

    @Test func filledInkBesideCleanRowsDoesNotCreateASegment() async {
        var clean = atoms("51.07")
        clean.append(.gap(SegmentPanel.groupGap))
        clean.append(contentsOf: atoms("17.740"))
        // Price glue without fills (#646). Full clean period is `cleanPriceVolumeRowKeepsThePeriod` (#658).
        #expect(segmentTexts(await decode(SegmentPanel.render(rows: [clean]))).first == "51.07")

        var row = clean
        row.append(.gap(SegmentPanel.groupGap))
        row.append(.fill(width: 70, height: 70))
        let result = await decode(SegmentPanel.render(rows: [row, [.fill(width: 160, height: 28)]]))
        #expect(result.extractedText == "51.07  17.740")
        #expect(segmentTexts(result) == ["51.07", "17.740"])
        #expect(result.confidence == 1)
        #expect(!result.extractedText.contains("_"))
        #expect(result.recognizedTexts.allSatisfy { $0.role == .segment })
    }

    @Test func lighterInkKeepsTheBaselineDot() async {
        let image = SegmentPanel.render(
            rows: [atoms("31.25")],
            inkLevel: 100,
            backgroundLevel: 240
        )
        #expect(await decode(image).extractedText == "31.25")
    }

    @Test func insetBezelStaysOutsideTheGlass() async {
        // The frame is inside the crop. It does not touch the image edge,
        // so a border clear leaves it wrapped around the digits.
        let image = SegmentPanel.render(
            rows: [atoms("32.88"), atoms("8.022")],
            inkLevel: 140,
            backgroundLevel: 200,
            bezelLevel: 123,
            bezelWidth: 8,
            outerMargin: 24
        )
        let result = await decode(image)
        #expect(result.extractedText == "32.88\n8.022")
        #expect(segmentTexts(result) == ["32.88", "8.022"])
    }

    @Test func strokeSizedWindowSeparatesAdjacentDigits() async {
        // A window of one eighth of this crop is wider than the gap between digits.
        // Lit strokes stay low-contrast vs glass, but must clear the masks
        // quarter-of-high floor ((high-low)*4 > high): ink 100 / glass 130
        // is range 30 and yields an empty mask (#648).
        let image = SegmentPanel.render(
            rows: [atoms("32.88"), atoms("8.022")],
            inkLevel: 95,
            backgroundLevel: 130,
            scale: 4
        )
        let result = await decode(image)
        #expect(result.extractedText == "32.88\n8.022")
        #expect(segmentTexts(result) == ["32.88", "8.022"])
    }

    @Test func bezelDarkerThanTheGlassKeepsWashedDigits() async {
        // Scenario 1 hand crop, 2026-10-22: corners 123, glass ~200, digit cores ~140.
        // The corner ceiling is 114, so this ink is dropped even though it is darker than the glass.
        let image = SegmentPanel.render(
            rows: [atoms("32.88"), atoms("8.022")],
            inkLevel: 140,
            backgroundLevel: 200,
            bezelLevel: 123,
            bezelWidth: 8
        )
        let result = await decode(image)
        #expect(result.extractedText == "32.88\n8.022")
        #expect(segmentTexts(result) == ["32.88", "8.022"])
    }

    @Test func inkCloserThanTheMarginIsNotADigit() async {
        // Six levels under the glass is below the margin. Guessing a digit here is worse than silence.
        let image = SegmentPanel.render(
            rows: [atoms("32.88"), atoms("8.022")],
            inkLevel: 194,
            backgroundLevel: 200
        )
        let result = await decode(image)
        #expect(result.extractedText == "")
        #expect(result.recognizedTexts.isEmpty)
    }

    @Test func thickStrokesDecodeWhenTheWindowWouldHaveCapped() async {
        // A 12-pixel stroke scaled by 4 is 48 pixels, wider than the 41-pixel window.
        let image = SegmentPanel.render(
            rows: [atoms("32.88"), atoms("8.022")],
            inkLevel: 140,
            backgroundLevel: 200,
            bezelLevel: 123,
            bezelWidth: 8,
            scale: 4
        )
        #expect(await decode(image).extractedText == "32.88\n8.022")
    }

    @Test func paleCommaDoesNotAskTheCorner() async {
        // Ink 140 on glass 200 is not half of a bezel corner at 123.
        let image = SegmentPanel.render(
            rows: [atoms("1,234.56")],
            inkLevel: 140,
            backgroundLevel: 200,
            bezelLevel: 123,
            bezelWidth: 8
        )
        #expect(await decode(image).extractedText == "1,234.56")
    }

    /// #684: a real stem flush with the crop edge and top must not be dropped
    /// as bezel chrome (#670 `isEdgeChromeStrip`).
    @Test func edgeFlushOneIsStillAOne() async {
        // padding 0 + crop to the stem's maxX: the trailing 1 is tall/narrow,
        // on the right edge, and on the top border — the geometry #670 uses
        // for bezel remnants. No deskew so that crop stays exact.
        let raw = SegmentPanel.render(rows: [atoms("21")], padding: 0)
        // Stem ink ends at x=100 on the padding-0 layout (see #684 diagnosis).
        let image = crop(raw, x: 0, y: 0, width: 100, height: raw.height)
        let result = await decode(image, maximum: 0)
        #expect(result.extractedText == "21", "got=\(result.extractedText)")
    }

    @Test func glareAndBothPolaritiesDecodeTheSameDigits() async {
        let rows = [atoms("31.25")]
        let glared = await decode(SegmentPanel.render(rows: rows, glare: true))
        #expect(glared.extractedText == "31.25")
        let dark = await decode(SegmentPanel.render(rows: rows, invert: false)).extractedText
        let light = await decode(SegmentPanel.render(rows: rows, invert: true)).extractedText
        #expect(light == dark)
        #expect(light == "31.25")
    }

    /// #645: real colon dots are stroke-tall; the glare-edge speck pair must
    /// not steal this path, and a painted colon must still read — clean and
    /// under the same mid-row glare wash that used to invent ':' on `31.25`.
    @Test func aColonBetweenDigitsStaysAColon() async {
        let rows = [atoms("12:30")]
        #expect(await decode(SegmentPanel.render(rows: rows)).extractedText == "12:30")
        #expect(await decode(SegmentPanel.render(rows: rows, glare: true)).extractedText == "12:30")
    }

    /// #664: wash the lower half of the digit band to 140 (≥80, but still
    /// contrasty enough for masks vs glass 214). The hard <80 peel then sees
    /// only the upper stub — tall enough that the #660 band-height guard
    /// still peels — and drops lower segments. Adaptive darkness must count
    /// the washed strokes so the densest band stays digit-tall.
    @Test func washedLowerHalfStillPeelsFullDigits() async {
        let rows = [atoms("31.25")]
        let base = SegmentPanel.render(rows: rows, padding: 20)
        let washed = washLowerDigitHalf(base, inkWash: 140)
        #expect(await decode(washed, maximum: 0).extractedText == "31.25")
    }

    @Test func deskewSearchesTheCallerMaximum() async {
        let rows = [atoms("31.25")]
        let tilted = SegmentPanel.render(rows: rows, tiltDegrees: 3)
        #expect(await decode(tilted).extractedText == "31.25")
        let steep = SegmentPanel.render(rows: rows, tiltDegrees: 6)
        #expect(await decode(steep, maximum: 6).extractedText == "31.25")
        #expect(await decode(tilted, maximum: 6).extractedText == "31.25")
    }

    /// #600: the chosen tilt is reported on the result. Deskew off means no tilt.
    @Test func decodeReportsNoTiltWhenDeskewIsOff() async {
        let image = SegmentPanel.render(rows: [atoms("31.25")])
        #expect(await decode(image, maximum: 0).deskewDegrees == 0)
    }

    /// #600: a tilted panel reports a whole-degree tilt inside the caller maximum.
    @Test func decodeReportsTheTiltItChoseWithinTheMaximum() async {
        let tilted = SegmentPanel.render(rows: [atoms("31.25")], tiltDegrees: 3)
        let degrees = await decode(tilted, maximum: 3).deskewDegrees
        #expect(degrees != nil)
        #expect((-3...3).contains(degrees ?? 99))
    }

    @Test func quarterTurnStillReadsTheDigits() async {
        // The scenario 1 crop stores the LCD on its side. A few degrees of
        // deskew cannot stand that up.
        let image = SegmentPanel.render(
            rows: [atoms("32.88"), atoms("8.022")],
            tiltDegrees: 90
        )
        let result = await decode(image)
        #expect(result.extractedText == "32.88\n8.022")
        #expect(segmentTexts(result) == ["32.88", "8.022"])
    }

    /// #625: a tight upright line must not lose to a half-turn. Symmetric
    /// digits (`0`, `2`, `8`) still look like numbers upside down, and a
    /// border-clipped upright sample can score fewer wide digits.
    @Test func aTightSingleLineCropStaysUpright() async {
        let image = sealedBothRowsPanel()
        let full = await decode(image, maximum: 0)
        #expect(full.extractedText == "32.88\n8.022")
        let segments = full.recognizedTexts.filter { $0.role == .segment }
        #expect(segments.map(\.text) == ["32.88", "8.022"])
        // Zero-margin glyph boxes previously returned the half-turn spoilers
        // 88.26 / 220.8. They must not. A taller crop of the lower line
        // (still one row) must stay upright as 8.022. Zero-margin correct
        // digits are #641; taller top-line (downward) is #649; isotropic
        // pad around the top box is #651.
        let spoilers = ["88.26", "220.8"]
        for segment in segments {
            let tight = lineCrop(image, visionBox: segment.boundingBox, pad: 0)
            #expect(spoilers.contains(await decode(tight, maximum: 0).extractedText) == false)
        }
        let taller = lineCrop(image, visionBox: segments[1].boundingBox, pad: 20)
        #expect(await decode(taller, maximum: 0).extractedText == "8.022")
    }

    /// #641: a zero-margin Vision glyph crop must read that line, not only
    /// avoid the known half-turn spoilers. Border clearing on a box tight to
    /// ink previously left `"8"` / `""` instead of `32.88` / `8.022`.
    /// #691: must finish promptly — short crops must not upscale into a
    /// multi-minute rotation search.
    @Test func aZeroMarginGlyphCropReadsThatLine() async {
        let image = sealedBothRowsPanel()
        let full = await decode(image, maximum: 0)
        let segments = full.recognizedTexts.filter { $0.role == .segment }
        #expect(segments.map(\.text) == ["32.88", "8.022"])
        for segment in segments {
            let tight = lineCrop(image, visionBox: segment.boundingBox, pad: 0)
            #expect(await decode(tight, maximum: 0).extractedText == segment.text)
        }
    }

    /// #691: lattice analysis must not upscale a short wide crop to
    /// `analysisHeight` (that exploded width into the rotation search and
    /// hung the release macOS unit gate for 25+ minutes).
    @Test func latticeAnalysisDoesNotUpscaleShortWideCrops() {
        let short = sevenSegmentLatticeAnalysisSize(sourceWidth: 400, sourceHeight: 30)
        #expect(short.height == 30)
        #expect(short.width == 400)
        #expect(short.scale == 1.0)

        let tall = sevenSegmentLatticeAnalysisSize(sourceWidth: 1200, sourceHeight: 900)
        #expect(tall.height == 360)
        #expect(tall.width == 480)
        #expect(abs(tall.scale - 0.4) < 0.0001)
    }

    /// #649: a modestly taller crop of the **top** sealed line must read
    /// `32.88`. Grow only downward into the row gap — isotropic pad (and
    /// any horizontal growth) garbles the top line (#651); lower taller is
    /// #625.
    @Test func aTallerTopLineCropReadsThatLine() async {
        let image = sealedBothRowsPanel()
        let full = await decode(image, maximum: 0)
        let segments = full.recognizedTexts.filter { $0.role == .segment }
        #expect(segments.map(\.text) == ["32.88", "8.022"])
        let taller = lineCrop(
            image,
            visionBox: segments[0].boundingBox,
            padX: 0,
            padTop: 0,
            padBottom: 20
        )
        #expect(await decode(taller, maximum: 0).extractedText == "32.88")
    }

    /// #651: isotropic or symmetric vertical pad around the top sealed line
    /// must still read `32.88`. Pad=2 isotropic previously returned `"_\n7"`;
    /// pad=20 emptied; padTop+padBottom=20 (no X) returned `"_"`.
    @Test func aPaddedTopLineCropStillReadsThatLine() async {
        let image = sealedBothRowsPanel()
        let full = await decode(image, maximum: 0)
        let segments = full.recognizedTexts.filter { $0.role == .segment }
        #expect(segments.map(\.text) == ["32.88", "8.022"])
        let box = segments[0].boundingBox
        let isotropic = lineCrop(image, visionBox: box, pad: 20)
        #expect(await decode(isotropic, maximum: 0).extractedText == "32.88")
        let bothVertical = lineCrop(
            image,
            visionBox: box,
            padX: 0,
            padTop: 20,
            padBottom: 20
        )
        #expect(await decode(bothVertical, maximum: 0).extractedText == "32.88")
    }

    @Test func decoderSourceDoesNotNameFields() throws {
        let source = try decoderSource()
        for word in ["This Sale", "Gallons", "FuelPurchase", "sale"] {
            #expect(!source.localizedCaseInsensitiveContains(word))
        }
        #expect(!source.localizedCaseInsensitiveContains("imlib"))
    }

    @Test func mismatchedRoiDoesNotTrapRangeInvariant() async throws {
        // #597: a bad / mismatched ROI must not fatalError with
        // "Range requires lowerBound <= upperBound". Fixture is a synthetic
        // 400x220 luminance field (not a production photo) that previously
        // trapped during standingUp's quarter-turn score.
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("BadROIRangeCrash597.png")
        let data = try Data(contentsOf: url)
        let image = try #require(PlatformImage.cgImage(opening: data))
        let result = await decode(image, maximum: 0)
        // Controlled empty or garbage is fine — only the trap is forbidden.
        #expect(result.confidence >= 0)
        #expect(result.extractedText.count >= 0)
    }

    // MARK: - Label binding

    @Test func overlapDropsOnlyALargeIntersection() {
        let segment = fragment("2.899", x: 0.2, y: 0.4, w: 0.2, h: 0.2, role: .segment)
        let heavy = fragment("87", x: 0.22, y: 0.42, w: 0.16, h: 0.16, role: .label)
        let light = fragment("87", x: 0.37, y: 0.4, w: 0.1, h: 0.2, role: .label)
        let dropped = OCRSegmentLabelBinding.merge(segments: [segment], labels: [heavy])
        #expect(dropped.map(\.text) == ["2.899"])
        let kept = OCRSegmentLabelBinding.merge(segments: [segment], labels: [light])
        #expect(kept.contains { $0.text == "87" && $0.role == .label })
        #expect(kept.contains { $0.role == .segment && $0.confidence == 1 })
    }

    @Test func fiveLeftLabelsBindIncludingTheRightmost() {
        let prices = ["1.11", "2.22", "3.33", "4.44", "5.55"]
        let names = ["A", "B", "C", "D", "E"]
        var fragments: [OCRRecognizedText] = []
        for index in 0..<5 {
            let x = CGFloat(index) * 0.18
            fragments.append(fragment(names[index], x: x, y: 0.4, w: 0.05, h: 0.12, role: .label))
            fragments.append(fragment(prices[index], x: x + 0.06, y: 0.4, w: 0.08, h: 0.12, role: .segment))
        }
        let fields = OCRSegmentLabelBinding.assign(fragments: fragments, patterns: Dictionary(uniqueKeysWithValues: names.enumerated().map { ("p\($0.offset)", $0.element) }))
        #expect(fields["p0"] == "1.11")
        #expect(fields["p4"] == "5.55")
        #expect(fields.values.sorted() == prices.sorted())
    }

    @Test func mirrorRunBindsLabelsOnTheRight() {
        var fragments: [OCRRecognizedText] = []
        for index in 0..<3 {
            let x = CGFloat(index) * 0.2
            fragments.append(fragment("\(index)", x: x, y: 0.5, w: 0.06, h: 0.1, role: .segment))
            fragments.append(fragment("L\(index)", x: x + 0.07, y: 0.5, w: 0.05, h: 0.1, role: .label))
        }
        let fields = OCRSegmentLabelBinding.assign(
            fragments: fragments,
            patterns: ["a": "L0", "b": "L1", "c": "L2"]
        )
        #expect(fields["a"] == "0")
        #expect(fields["c"] == "2")
    }

    @Test func verticalRunUsesAboveAndBelow() {
        let fragments = [
            fragment("Above", x: 0.2, y: 0.78, w: 0.16, h: 0.08, role: .label),
            fragment("10", x: 0.2, y: 0.60, w: 0.12, h: 0.1, role: .segment),
            fragment("Below", x: 0.2, y: 0.44, w: 0.16, h: 0.08, role: .label),
            fragment("20", x: 0.2, y: 0.26, w: 0.12, h: 0.1, role: .segment)
        ]
        let fields = OCRSegmentLabelBinding.assign(fragments: fragments, patterns: ["top": "Above", "bottom": "Below"])
        #expect(fields["top"] == "10")
        #expect(fields["bottom"] == "20")
    }

    @Test func parallelRowsPairByOrder() {
        let prices = ["1", "2", "3", "4", "5"]
        var fragments: [OCRRecognizedText] = []
        for index in 0..<5 {
            let x = CGFloat(index) * 0.15
            fragments.append(fragment("N\(index)", x: x, y: 0.7, w: 0.08, h: 0.08, role: .label))
            fragments.append(fragment(prices[index], x: x, y: 0.4, w: 0.08, h: 0.12, role: .segment))
        }
        let fields = OCRSegmentLabelBinding.assign(
            fragments: fragments,
            patterns: Dictionary(uniqueKeysWithValues: (0..<5).map { ("n\($0)", "N\($0)") })
        )
        #expect(fields["n0"] == "1")
        #expect(fields["n4"] == "5")
    }

    @Test func distantLabelAndStripHeadingDoNotFillAPrice() {
        let near = [
            fragment("1.00", x: 0.1, y: 0.4, w: 0.08, h: 0.1, role: .segment),
            fragment("2.00", x: 0.2, y: 0.4, w: 0.08, h: 0.1, role: .segment),
            fragment("Far", x: 0.7, y: 0.4, w: 0.1, h: 0.1, role: .label)
        ]
        #expect(OCRSegmentLabelBinding.assign(fragments: near, patterns: ["price": "Far"]).isEmpty)

        var strip: [OCRRecognizedText] = [
            fragment("Prices", x: 0.05, y: 0.7, w: 0.7, h: 0.08, role: .label)
        ]
        for index in 0..<5 {
            strip.append(fragment("9.\(index)", x: 0.05 + CGFloat(index) * 0.12, y: 0.4, w: 0.08, h: 0.12, role: .segment))
        }
        #expect(OCRSegmentLabelBinding.assign(fragments: strip, patterns: ["grade": "Prices"]).isEmpty)

        var withNeighbors = strip
        for index in 0..<5 {
            let x = 0.05 + CGFloat(index) * 0.12
            withNeighbors.append(fragment("G\(index)", x: x - 0.0, y: 0.55, w: 0.06, h: 0.06, role: .label))
        }
        let bound = OCRSegmentLabelBinding.assign(
            fragments: withNeighbors,
            patterns: ["grade": "Prices", "g0": "G0", "g4": "G4"]
        )
        #expect(bound["grade"] == nil)
        #expect(bound["g0"] == "9.0")
        #expect(bound["g4"] == "9.4")
    }

    @Test func unmatchedWordDoesNotFillAField() {
        let fragments = [
            fragment("Hello", x: 0.1, y: 0.6, w: 0.1, h: 0.08, role: .label),
            fragment("15", x: 0.1, y: 0.4, w: 0.08, h: 0.1, role: .segment)
        ]
        #expect(OCRSegmentLabelBinding.assign(fragments: fragments, patterns: ["sale": "This Sale"]).isEmpty)
    }

    // MARK: - Service

    #if os(iOS) || os(macOS)
    @Test func processImageDecodesWithoutVision() async throws {
        let service = OCRService()
        let before = service.visionTextRecognitionRequestCount
        let image = PlatformImage(cgImage: panel(["31.25"]))
        let strategy = OCRStrategy(supportedTextTypes: [], supportedLanguages: [.english], processingMode: .ssocr)
        let result = try await service.processImage(image, context: OCRContext(processingMode: .ssocr), strategy: strategy)
        #expect(service.visionTextRecognitionRequestCount == before)
        #expect(result.extractedText == "31.25")
        #expect(result.recognizedTexts.allSatisfy { $0.role == .segment })
    }

    @Test func structuredExtractionBindsSuppliedLabelsAndSkipsVision() async throws {
        // Structured ssocr always localizes the digit panel; unbezeled
        // two-row synthetics are not a sealed pocket (#648).
        let image = sealedBothRowsPanel()
        let preview = await decode(image)
        let segments = preview.recognizedTexts.filter { $0.role == .segment }
        #expect(segments.count == 2)
        let sale = segments[0]
        let volume = segments[1]
        let labels = [
            OCRRecognizedText(
                text: "This Sale",
                boundingBox: CGRect(
                    x: sale.boundingBox.minX - sale.boundingBox.width * 0.25,
                    y: sale.boundingBox.maxY + 0.008,
                    width: sale.boundingBox.width * 1.6,
                    height: 0.03
                ),
                confidence: 0.2,
                role: .label
            ),
            OCRRecognizedText(
                text: "Gallons",
                boundingBox: CGRect(
                    x: volume.boundingBox.minX,
                    y: volume.boundingBox.minY - 0.04,
                    width: volume.boundingBox.width,
                    height: 0.025
                ),
                confidence: 0.15,
                role: .label
            )
        ]
        let service = OCRService()
        let before = service.visionTextRecognitionRequestCount
        let context = OCRContext(
            extractionHints: ["sale": "This Sale", "volume": "Gallons"],
            extractionMode: .custom,
            processingMode: .ssocr,
            suppliedLabelFragments: labels
        )
        let result = try await service.processStructuredExtraction(PlatformImage(cgImage: image), context: context)
        #expect(service.visionTextRecognitionRequestCount == before)
        #expect(result.extractedText == "32.88\n8.022")
        #expect(!result.extractedText.contains("This Sale"))
        #expect(!result.extractedText.contains("Gallons"))
        #expect(result.structuredData["sale"] == "32.88")
        #expect(result.structuredData["volume"] == "8.022")
        #expect(result.fieldSegments["volume"]?.text == "8.022")
        #expect(result.fieldSegments["volume"]?.boundingBox == volume.boundingBox)
        #expect(result.fieldSegments["sale"]?.boundingBox == sale.boundingBox)
        #expect(result.confidence == 1)
        #expect(result.extractionConfidence == 1)
        let saleFragment = result.recognizedTexts.first { $0.text == "32.88" }
        #expect(saleFragment?.confidence == 1)
        #expect(result.recognizedTexts.contains { $0.text == "This Sale" && $0.role == .label })
    }

    @Test func structuredExtractionStillAsksVisionWhenLabelsAreNotSupplied() async throws {
        let service = OCRService()
        let before = service.visionTextRecognitionRequestCount
        let context = OCRContext(extractionMode: .custom, processingMode: .ssocr)
        let result = try await service.processStructuredExtraction(
            PlatformImage(cgImage: panel(["31.25"])),
            context: context
        )
        #expect(result.deskewDegrees != nil)
        #expect(service.visionTextRecognitionRequestCount > before)
        #expect(result.extractedText == "31.25")
        #expect(result.confidence == 1)
    }

    @Test func lowSegmentScoreStaysInTheTextAndOutOfExtractionConfidence() async throws {
        // Structured ssocr always localizes; unbezeled synthetics are not a
        // sealed pocket and collapse to a digit counter (`8.`) (#647 / #648).
        let image = SegmentPanel.render(
            rows: [atoms("8_2 17.740")],
            bezelLevel: 40,
            bezelWidth: 8
        )
        let preview = await decode(image)
        let clean = try #require(preview.recognizedTexts.first { $0.text == "17.740" })
        let label = OCRRecognizedText(
            text: "Total",
            boundingBox: CGRect(x: clean.boundingBox.minX, y: clean.boundingBox.maxY + 0.01, width: clean.boundingBox.width, height: 0.03),
            confidence: 0.1,
            role: .label
        )
        let context = OCRContext(
            extractionHints: ["amount": "Total"],
            extractionMode: .custom,
            processingMode: .ssocr,
            suppliedLabelFragments: [label]
        )
        let result = try await service().processStructuredExtraction(PlatformImage(cgImage: image), context: context)
        #expect(result.confidence == 0)
        #expect(result.extractedText.contains("8_2"))
        #expect(result.extractedText.contains("17.740"))
        #expect(result.structuredData["amount"] == "17.740")
        #expect(result.extractionConfidence == 1)
        #expect(result.recognizedTexts.contains { $0.text == "Total" && $0.role == .label && $0.confidence == 0.1 })
    }
    #endif

    // MARK: - LCD localization (#596)

    /// Production CM feeds a resized full pump frame with no hand crop. Absolute
    /// crop coords are per photo — this fixture embeds its own sealed panel
    /// rather than reusing another scenario's rectangle.
    ///
    /// Uses default ink with a dark bezel (sealed glass). The washed-ink
    /// bezel fixture (`bezelDarkerThanTheGlassKeepsWashedDigits`) is already
    /// red on `next` @ c3abcf9be on this SDK — tracked separately, not this
    /// localization slice's Done bar.
    @Test func digitPanelRegionFindsSealedPanelInFullFrame() {
        let panelImage = sealedBothRowsPanel()
        let originX = 180
        let originY = 420
        let frame = embed(
            panelImage,
            canvasWidth: 1200,
            canvasHeight: 1600,
            originX: originX,
            originY: originY,
            fill: 180
        )
        let region = SevenSegmentOCR.digitPanelRegion(in: frame)
        #expect(region != nil)
        guard let region else { return }
        let panelMidX = CGFloat(originX) + CGFloat(panelImage.width) / 2
        let panelMidY = CGFloat(originY) + CGFloat(panelImage.height) / 2
        #expect(region.minX < panelMidX && region.maxX > panelMidX)
        #expect(region.minY < panelMidY && region.maxY > panelMidY)
        #expect(region.width < CGFloat(frame.width) * 0.85)
        #expect(region.height < CGFloat(frame.height) * 0.85)
        // Region must track this panel's own box — not a near-full-frame pocket.
        #expect(abs(region.width - CGFloat(panelImage.width)) < 48)
        #expect(abs(region.height - CGFloat(panelImage.height)) < 48)
        #expect(abs(region.minX - CGFloat(originX)) < 24)
        #expect(abs(region.minY - CGFloat(originY)) < 24)
    }

    /// #718: when a dark band crosses the bottom of the gallons glyphs, the
    /// classical finder must not end the panel inside that band. On IMG_7641
    /// the auto panel stopped ~20 px above the glyph bottoms. This asserts
    /// panel geometry only — washing glass inside the cell to force the clip
    /// also damages decode, so sale/gallons text is checked on a clean panel
    /// in `localizedCleanSaleAndGallonsStillDecode`.
    @Test func localizedPanelCoversGallonsRowWhenDarkBandCrossesGlyphBottoms() {
        let padding = 16
        let panelImage = sealedPanelWithDarkBottomThroughLowerGallonsGlyphs()
        let originX = 180
        let originY = 420
        let frame = embed(
            panelImage,
            canvasWidth: 1200,
            canvasHeight: 1600,
            originX: originX,
            originY: originY,
            fill: 180
        )
        let row2Bottom = padding + SegmentPanel.cellH + SegmentPanel.rowGap + SegmentPanel.cellH
        let glyphBottomInFrame = originY + row2Bottom

        let region = SevenSegmentOCR.digitPanelRegion(in: frame)
        #expect(region != nil, "classical finder must locate the sealed panel")
        if let region {
            #expect(
                region.maxY >= CGFloat(glyphBottomInFrame),
                "panel bottom \(region.maxY) clips gallons glyphs that end at \(glyphBottomInFrame)"
            )
        }
    }

    /// #718: the lab pump LCD is washed. Gallons strokes sit near mid-gray,
    /// well above `glass / 4`, so a stroke test keyed to that ceiling never
    /// sees the bottoms the auto panel still has to cover.
    @Test func localizedPanelCoversWashedGallonsGlyphBottoms() {
        let padding = 16
        let panelImage = washedPanelWithDarkBottomThroughLowerGallonsGlyphs()
        let originX = 180
        let originY = 420
        let frame = embed(
            panelImage,
            canvasWidth: 1200,
            canvasHeight: 1600,
            originX: originX,
            originY: originY,
            fill: 180
        )
        let row2Bottom = padding + SegmentPanel.cellH + SegmentPanel.rowGap + SegmentPanel.cellH
        let glyphBottomInFrame = originY + row2Bottom

        let region = SevenSegmentOCR.digitPanelRegion(in: frame)
        #expect(region != nil, "classical finder must locate the washed panel")
        if let region {
            #expect(
                region.maxY >= CGFloat(glyphBottomInFrame),
                "panel bottom \(region.maxY) clips washed gallons glyphs that end at \(glyphBottomInFrame)"
            )
        }
    }

    /// #718: growing the panel to leftover stroke ink must stop at the glass.
    /// A dark casing under the bezel is not more of the gallons row.
    @Test func localizedPanelDoesNotFollowDarkCasingToTheFrameBottom() {
        let panelImage = sealedBothRowsPanel()
        let originX = 180
        let originY = 200
        let frame = embed(
            panelImage,
            canvasWidth: 1200,
            canvasHeight: 1600,
            originX: originX,
            originY: originY,
            fill: 180
        )
        let casing = paintRows(
            frame,
            from: originY + panelImage.height + 8,
            level: 30
        )
        let region = SevenSegmentOCR.digitPanelRegion(in: casing)
        #expect(region != nil, "classical finder must locate the sealed panel")
        if let region {
            let panelBottom = originY + panelImage.height
            #expect(
                region.maxY < CGFloat(panelBottom + 48),
                "panel bottom \(region.maxY) followed the casing past the glass ending at \(panelBottom)"
            )
            #expect(region.maxY < 1200, "panel bottom \(region.maxY) reached the frame edge")
        }
    }

    /// #718: once the sealed glass already covers the digit strokes, a dark
    /// band of leftover marks under the bezel is not more panel. Growing into
    /// that band is what pulled a lower label into the s1 crop.
    @Test func localizedPanelDoesNotFollowDarkMarksBelowTheGlass() {
        let panelImage = sealedBothRowsPanel()
        let originX = 180
        let originY = 200
        let frame = embed(
            panelImage,
            canvasWidth: 1200,
            canvasHeight: 1600,
            originX: originX,
            originY: originY,
            fill: 180
        )
        let panelBottom = originY + panelImage.height
        let marked = paintDarkMarks(
            frame,
            from: panelBottom + 1,
            through: panelBottom + 28,
            minX: originX,
            maxX: originX + panelImage.width - 1,
            glass: 100,
            mark: 190,
            step: 56
        )
        let glyphBottom = originY + 16 + SegmentPanel.cellH + SegmentPanel.rowGap + SegmentPanel.cellH
        let region = SevenSegmentOCR.digitPanelRegion(in: marked)
        #expect(region != nil, "classical finder must locate the sealed panel")
        if let region {
            #expect(
                region.maxY >= CGFloat(glyphBottom),
                "panel bottom \(region.maxY) clips glyphs that end at \(glyphBottom)"
            )
            #expect(
                region.maxY < CGFloat(panelBottom + 12),
                "panel bottom \(region.maxY) followed dark marks past the glass ending at \(panelBottom)"
            )
        }
    }

    /// #718: a row whose glyph box touches the crop edge must not keep full
    /// cell confidence. Clipped glyphs can still match templates at 1.0.
    @Test func cropEdgeTouchCapsRowConfidence() {
        let capped = SevenSegmentOCR.confidenceCappedForCropEdge(
            1.0,
            minX: 10,
            maxX: 80,
            minY: 90,
            maxY: 99,
            width: 100,
            height: 100
        )
        #expect(capped <= SevenSegmentOCR.cropEdgeConfidenceCap)
        #expect(capped < 1.0)

        let interior = SevenSegmentOCR.confidenceCappedForCropEdge(
            1.0,
            minX: 10,
            maxX: 80,
            minY: 20,
            maxY: 60,
            width: 100,
            height: 100
        )
        #expect(interior == 1.0)
    }

    /// Clean sealed two-row panel still localizes and decodes after the #718
    /// panel-expand change (decode is not asserted on the washed-band fixture).
    /// Uses the same digits as `sealedBothRowsPanel` — `7.740` alone reads
    /// `7747` on this tip even without the expand, so it is not the #718 gate.
    @Test func localizedCleanSaleAndGallonsStillDecode() async {
        let panelImage = sealedBothRowsPanel()
        let frame = embed(
            panelImage,
            canvasWidth: 1200,
            canvasHeight: 1600,
            originX: 180,
            originY: 420,
            fill: 180
        )
        let result = await SevenSegmentOCR.decode(cgImage: frame, localizeDigitPanel: true)
        let rows = result.extractedText
            .split(separator: "\n")
            .map { $0.replacingOccurrences(of: " ", with: "") }
        #expect(rows.contains("32.88"), "sale row missing; read [\(result.extractedText)]")
        #expect(rows.contains("8.022"), "gallons row missing; read [\(result.extractedText)]")
    }

    /// A dark skirt that climbs slowly stays non-ink, so the sealed pocket
    /// includes it. The sharp bezel in `sealedBothRowsPanel` is ink and is a
    /// different edge. The returned region has to sit on the bright glass
    /// (#600).
    @Test func digitPanelRegionDropsDarkNonInkSkirt() {
        let frame = darkSkirtAroundBrightGlass()
        let glass = CGRect(x: 56, y: 56, width: 98, height: 88)
        let region = SevenSegmentOCR.digitPanelRegion(in: frame)
        #expect(region != nil)
        guard let region else { return }
        let slop: CGFloat = 16
        #expect(region.contains(CGPoint(x: glass.midX, y: glass.midY)))
        #expect(region.minX <= glass.minX)
        #expect(region.minY <= glass.minY)
        #expect(region.maxX >= glass.maxX)
        #expect(region.maxY >= glass.maxY)
        #expect(region.minX >= glass.minX - slop)
        #expect(region.minY >= glass.minY - slop)
        #expect(region.maxX <= glass.maxX + slop)
        #expect(region.maxY <= glass.maxY + slop)
    }

    /// Find resolution follows the camera. The long side is capped; a landscape
    /// frame is not forced into a portrait box, and a frame already inside the
    /// cap is left alone. Each case is a different sensor, not one scale factor.
    @Test func findBufferSizeFollowsTheLongSideOfEachCamera() {
        let cap = 1600
        #expect(
            SevenSegmentOCR.findBufferSize(width: 1000, height: 800, maxSide: cap)
                == (width: 1000, height: 800)
        )
        #expect(
            SevenSegmentOCR.findBufferSize(width: 1600, height: 1200, maxSide: cap)
                == (width: 1600, height: 1200)
        )
        #expect(
            SevenSegmentOCR.findBufferSize(width: 3200, height: 2400, maxSide: cap)
                == (width: 1600, height: 1200)
        )
        #expect(
            SevenSegmentOCR.findBufferSize(width: 2400, height: 3200, maxSide: cap)
                == (width: 1200, height: 1600)
        )
        #expect(
            SevenSegmentOCR.findBufferSize(width: 1800, height: 1800, maxSide: cap)
                == (width: 1600, height: 1600)
        )
        #expect(
            SevenSegmentOCR.findBufferSize(width: 4032, height: 3024, maxSide: cap)
                == (width: 1600, height: 1200)
        )
        #expect(
            SevenSegmentOCR.findBufferSize(width: 3024, height: 4032, maxSide: cap)
                == (width: 1200, height: 1600)
        )
        #expect(
            SevenSegmentOCR.findBufferSize(width: 2000, height: 1000, maxSide: cap)
                == (width: 1600, height: 800)
        )
        #expect(
            SevenSegmentOCR.findBufferSize(width: 1000, height: 2000, maxSide: cap)
                == (width: 800, height: 1600)
        )
    }

    /// A larger sensor still reports the panel in the original bitmap. The
    /// finder may search a smaller buffer; the rect the caller crops is the
    /// full frame. Portrait, landscape, and square are separate cameras.
    @Test func localizedPanelStaysInFullImageCoordinatesOnLargerCameras() {
        let panel = sealedBothRowsPanel()
        let cameras: [(width: Int, height: Int, originX: Int, originY: Int)] = [
            (2200, 1500, 400, 280),
            (1500, 2200, 280, 500),
            (2000, 2000, 360, 420),
        ]
        for camera in cameras {
            let frame = embed(
                panel,
                canvasWidth: camera.width,
                canvasHeight: camera.height,
                originX: camera.originX,
                originY: camera.originY,
                fill: 180
            )
            let region = SevenSegmentOCR.digitPanelRegion(in: frame)
            #expect(region != nil, "\(camera.width)x\(camera.height)")
            guard let region else { continue }
            let find = SevenSegmentOCR.findBufferSize(width: camera.width, height: camera.height)
            let scaleX = CGFloat(camera.width) / CGFloat(find.width)
            let scaleY = CGFloat(camera.height) / CGFloat(find.height)
            let slopX = 24 * scaleX
            let slopY = 24 * scaleY
            let panelMidX = CGFloat(camera.originX) + CGFloat(panel.width) / 2
            let panelMidY = CGFloat(camera.originY) + CGFloat(panel.height) / 2
            #expect(region.contains(CGPoint(x: panelMidX, y: panelMidY)), "\(camera.width)x\(camera.height) \(region)")
            #expect(abs(region.minX - CGFloat(camera.originX)) < slopX, "\(camera.width)x\(camera.height) \(region)")
            #expect(abs(region.minY - CGFloat(camera.originY)) < slopY, "\(camera.width)x\(camera.height) \(region)")
            #expect(abs(region.width - CGFloat(panel.width)) < 48 * scaleX, "\(camera.width)x\(camera.height) \(region)")
            #expect(abs(region.height - CGFloat(panel.height)) < 48 * scaleY, "\(camera.width)x\(camera.height) \(region)")
            #expect(region.width < CGFloat(camera.width) * 0.85)
            #expect(region.height < CGFloat(camera.height) * 0.85)
        }
    }

    // MARK: - Path search (#600)

    /// Frame step offers more than the sealed pocket. The ink stack is the
    /// digit rows, whatever the count, and it has to sit on the panel rather
    /// than the canvas.
    @Test func frameFindersOfferSealedPocketAndInkStack() {
        let panel = sealedBothRowsPanel()
        let originX = 40
        let originY = 50
        let frame = embed(
            panel,
            canvasWidth: 700,
            canvasHeight: 600,
            originX: originX,
            originY: originY,
            fill: 180
        )
        let regions = SevenSegmentOCR.frameCandidates(in: frame)
        let whole = regions.first { $0.finder == .wholeFrame }
        let sealed = regions.first { $0.finder == .sealedPocket }
        let ink = regions.first { $0.finder == .inkStack }
        #expect(whole?.rect == CGRect(x: 0, y: 0, width: 700, height: 600))
        #expect(sealed != nil)
        #expect(ink != nil)
        // Ink is the digit rows inside the bezel, not a second copy of the pocket.
        #expect(sealed?.rect != ink?.rect)
        if let sealed, let ink {
            #expect(sealed.rect.contains(ink.rect))
        }
        for candidate in [sealed, ink].compactMap({ $0 }) {
            #expect(candidate.rect.width < CGFloat(frame.width) * 0.85)
            #expect(candidate.rect.height < CGFloat(frame.height) * 0.85)
            #expect(candidate.rect.minX < CGFloat(originX) + CGFloat(panel.width) / 2)
            #expect(candidate.rect.minY < CGFloat(originY) + CGFloat(panel.height) / 2)
            #expect(candidate.rect.maxX > CGFloat(originX) + 40)
            #expect(candidate.rect.maxY > CGFloat(originY) + 40)
        }
    }

    /// Row step. Three stacked digits stay three lines on the all-gaps finder.
    /// The pair finder keeps only the split nearest the middle.
    @Test func rowFindersKeepEveryGapOrOnlyTheDeepestPair() {
        let image = SegmentPanel.render(rows: [atoms("8"), atoms("8"), atoms("8")])
        let hits = SevenSegmentOCR.searchPaths(in: image, deskewMaximumDegrees: 0)
        let all = hits.first { $0.frame == .wholeFrame && $0.rows == .allGaps && $0.digits == .scanline }
        let pair = hits.first { $0.frame == .wholeFrame && $0.rows == .deepestPair && $0.digits == .scanline }
        #expect(all?.lineCount == 3)
        #expect(all?.text == "8\n8\n8")
        // Equal gaps tie. The upper gap wins, so the top digit stays alone
        // and the lower two share one line.
        #expect(pair?.lineCount == 2)
        #expect(pair?.text == "8\n88")
    }

    @Test func rowFindersLeaveASingleRowAsOneLine() {
        let image = SegmentPanel.render(rows: [atoms("8")])
        let hits = SevenSegmentOCR.searchPaths(in: image, deskewMaximumDegrees: 0)
        let all = hits.first { $0.frame == .wholeFrame && $0.rows == .allGaps && $0.digits == .scanline }
        let pair = hits.first { $0.frame == .wholeFrame && $0.rows == .deepestPair && $0.digits == .scanline }
        #expect(all?.lineCount == 1)
        #expect(all?.text == "8")
        #expect(pair?.lineCount == 1)
        #expect(pair?.text == "8")
    }

    /// Two rows are the common pump panel. Production decode must return both
    /// rows, in order, with no invented or dropped line (#721: asserts the
    /// production read, not a diagnostic search-matrix cell).
    @Test func rowFindersKeepATwoRowPanelAsTwoLines() async {
        let image = SegmentPanel.render(rows: [atoms("32.88"), atoms("8.022")])
        let read = await decode(image, maximum: 0).extractedText
        #expect(read.split(separator: "\n").count == 2)
        #expect(read == "32.88\n8.022")
    }

    /// Digit step. The scanline through the upper stems is erased. The band
    /// reader looks a few pixels off that line and still sees the stem.
    /// A digit's stem survives when the scanline row through it is empty. The
    /// production read of that image must be the digit drawn, "8" (#721:
    /// asserts production decode, not a searchPaths matrix cell).
    @Test func bandSampleReadsStemWhenTheScanlineRowIsEmpty() async {
        let glyphY = 16
        let quarter = glyphY + SegmentPanel.cellH / 4
        let punched = zeroRows(
            SegmentPanel.render(rows: [atoms("8")]),
            rows: (quarter - 2)..<(quarter + 3)
        )
        let knownIssueRead = await decode(punched, maximum: 0).extractedText
        withKnownIssue("Empty scanline stem still reads as 6 instead of 8 (#721)") {
            #expect(knownIssueRead == "8")
        }
    }

    /// Every labeled pump photo in the private fixtures repo, read the way
    /// the app reads a library photo (panel search on). The sale panel's
    /// total and gallons in the photo's `expected_values.json` must come
    /// back as rows. (Price per gallon is on a separate grade window on
    /// these pumps, not in the sale panel.) A photo that does not read is a
    /// failing test, not a known issue.
    @Test(
        .enabled(if: FileManager.default.fileExists(atPath: OCRSevenSegment576Tests.scenario1Photo)),
        arguments: OCRSevenSegment576Tests.pumpPhotos
    )
    func pumpPhotoReadsItsExpectedValues(_ photoPath: String) async throws {
        let photo = Self.sevenSegmentFixtures.appendingPathComponent(photoPath)
        let folder = photo.deletingLastPathComponent()
        let labels = try JSONSerialization.jsonObject(
            with: Data(contentsOf: folder.appendingPathComponent("expected_values.json"))
        ) as? [String: Any]
        let display = try #require(labels?["pump_display"] as? [String: String])
        let expected = ["totalCost", "gallons"].compactMap { display[$0] }.filter { !$0.isEmpty }
        let image = try #require(PlatformImage.cgImage(opening: Data(contentsOf: photo)))
        let read = await SevenSegmentOCR.decode(cgImage: image, localizeDigitPanel: true).extractedText
        let rows = Set(read.split(separator: "\n").map { $0.replacingOccurrences(of: " ", with: "") })
        let missing = expected.filter { !rows.contains($0) }
        #expect(missing.isEmpty, "\(photoPath): read [\(read)], expected \(expected), missing \(missing)")
    }

    /// Scenario 6 labels `4.849` on a grade window beside the sale LCD (#708).
    /// Scenario 7's frame is the sale glass; its price is the quotient, not a window.
    static let scenario6PumpPhoto = "fuel_purchase/scenario_6/ti_fp_s6_pump.jpg"

    /// The labeled price is a listed panel that is not the sale crop.
    /// On this photo the sale crop is the pump face and the grade windows
    /// sit below it. `digitPanelRegion` stays the sale crop. The sale
    /// crop's own read is a separate failure (`38`).
    @Test(
        .enabled(if: FileManager.default.fileExists(atPath: OCRSevenSegment576Tests.scenario1Photo))
    )
    func scenario6PricePerGallonIsASeparatePanel() async throws {
        let photo = Self.sevenSegmentFixtures.appendingPathComponent(Self.scenario6PumpPhoto)
        let image = try #require(PlatformImage.cgImage(opening: Data(contentsOf: photo)))
        let sale = try #require(SevenSegmentOCR.digitPanelRegion(in: image))
        let regions = SevenSegmentOCR.digitPanelRegions(in: image)
        // The grade windows sit below the sale crop. A price is any listed
        // panel that is not that crop.
        let prices = regions.filter { !Self.samePanel($0, sale) }
        let bounds = CGRect(x: 0, y: 0, width: CGFloat(image.width), height: CGFloat(image.height))
        var reads: [String] = []
        for region in prices {
            let rect = region.intersection(bounds).integral
            guard rect.width > 8, rect.height > 8, let crop = image.cropping(to: rect) else { continue }
            reads.append(
                await SevenSegmentOCR.decode(cgImage: crop, localizeDigitPanel: false).extractedText
            )
        }
        let rows = Set(
            reads.flatMap { text in
                text.split(separator: "\n").map { $0.replacingOccurrences(of: " ", with: "") }
            }
        )
        #expect(
            rows.contains("4.849"),
            "price windows \(prices) reads \(reads); sale \(sale)"
        )
    }

    /// `seven-segment/` in the private fixtures repo.
    static let sevenSegmentFixtures = URL(fileURLWithPath: scenario1Photo)
        .deletingLastPathComponent() // scenario_1
        .deletingLastPathComponent() // fuel_purchase
        .deletingLastPathComponent() // seven-segment

    /// Labeled pump photos, relative to `seven-segment/`.
    static let pumpPhotos: [String] = (1...9).map { "fuel_purchase/scenario_\($0)/ti_fp_s\($0)_pump.jpg" }
        + ["pump_display/light_digits_7493/IMG_7493.HEIC"]

    /// `Development/` for this checkout (`…/Tests/SixLayerFrameworkOCRImageTests/` → up 3).
    private static var developmentDirectory: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private static var repositoryRoot: URL {
        developmentDirectory.deletingLastPathComponent()
    }

    /// Scenario-1 pump photo from the private fixtures repo
    /// (`Development/TestFixtures/private`, schatt/sixlayer-test-fixtures).
    /// `Development/scripts/fetch-private-fixtures.sh` clones it; without access these tests skip.
    static let scenario1Photo = developmentDirectory
        .appendingPathComponent("TestFixtures/private/seven-segment/fuel_purchase/scenario_1/ti_fp_s1_pump.jpg")
        .path

    /// Private photo from the fixtures repo. This crop is the known-good glass
    /// (`620,1440 1480×820`). It does not run the finder.
    @Test(
        .enabled(if: FileManager.default.fileExists(atPath: OCRSevenSegment576Tests.scenario1Photo))
    )
    func uprightScenario1HandCropReadsBothRows() async throws {
        let path = Self.scenario1Photo
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let upright = try #require(PlatformImage.cgImage(opening: data))
        let hand = try #require(
            upright.cropping(to: CGRect(x: 620, y: 1440, width: 1480, height: 820))
        )
        let result = await SevenSegmentOCR.decode(
            cgImage: hand,
            deskewMaximumDegrees: 0,
            localizeDigitPanel: false
        )
        #expect(result.extractedText == "32.88\n8.022", "read [\(result.extractedText)]")
    }

    /// Private photo from the fixtures repo. The frame stays at the camera's
    /// own size. Localization searches a long-side cap and reads the mapped
    /// crop of the original.
    @Test(
        .enabled(if: FileManager.default.fileExists(atPath: OCRSevenSegment576Tests.scenario1Photo))
    )
    func uprightScenario1LocalizesAndReadsBothRows() async throws {
        let path = Self.scenario1Photo
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let upright = try #require(PlatformImage.cgImage(opening: data))
        let clock = ContinuousClock()
        let started = clock.now
        let result = await SevenSegmentOCR.decode(
            cgImage: upright,
            deskewMaximumDegrees: 0,
            localizeDigitPanel: true
        )
        let elapsed = started.duration(to: clock.now)
        #expect(result.extractedText == "32.88\n8.022", "read [\(result.extractedText)]")
        #expect(elapsed < .seconds(30), "elapsed \(elapsed)")
    }

    /// Same private frame. The lower label ink starts near y=2330. A panel
    /// that stops on the glass stays above that band; the #718 recovery walk
    /// grew this frame to maxY 2368 and the localize read became `02.2`.
    @Test(
        .enabled(if: FileManager.default.fileExists(atPath: OCRSevenSegment576Tests.scenario1Photo))
    )
    func uprightScenario1PanelStopsAboveTheLowerLabel() throws {
        let data = try Data(contentsOf: URL(fileURLWithPath: Self.scenario1Photo))
        let upright = try #require(PlatformImage.cgImage(opening: data))
        let region = try #require(SevenSegmentOCR.digitPanelRegion(in: upright))
        #expect(region.maxY > 2200, "panel bottom \(region.maxY) clips the lower glyphs")
        #expect(
            region.maxY < 2320,
            "panel bottom \(region.maxY) reached the lower label band"
        )
    }

    /// s7 sale glass from the lab hand panel (normalized on the upright
    /// 3024×4032 frame). Theory (#721): localize on that crop picks an interior
    /// `"88"` pocket; localize off should keep the sale rows.
    static let scenario7Photo = developmentDirectory
        .appendingPathComponent("TestFixtures/private/seven-segment/fuel_purchase/scenario_7/ti_fp_s7_pump.jpg")
        .path

    @Test(
        .enabled(if: FileManager.default.fileExists(atPath: OCRSevenSegment576Tests.scenario7Photo))
    )
    func scenario7HandPanelLocalizeFalseVsTrue() async throws {
        let data = try Data(contentsOf: URL(fileURLWithPath: Self.scenario7Photo))
        let image = try #require(PlatformImage.cgImage(opening: data))
        // Lab hand panel (schema packet on s7 editing example).
        let nx = 0.042369836030664396
        let ny = 0.3632104031206691
        let nw = 0.870228652044293
        let nh = 0.3088499520868825
        let rect = CGRect(
            x: nx * CGFloat(image.width),
            y: ny * CGFloat(image.height),
            width: nw * CGFloat(image.width),
            height: nh * CGFloat(image.height)
        )
        let hand = try #require(image.cropping(to: rect))
        let off = await SevenSegmentOCR.decode(
            cgImage: hand,
            deskewMaximumDegrees: 0,
            localizeDigitPanel: false
        ).extractedText
        let on = await SevenSegmentOCR.decode(
            cgImage: hand,
            deskewMaximumDegrees: 0,
            localizeDigitPanel: true
        ).extractedText
        let report = [
            "image=\(image.width)x\(image.height)",
            "crop=\(Int(rect.minX)),\(Int(rect.minY)) \(Int(rect.width))x\(Int(rect.height))",
            "localizeOff=\(off.replacingOccurrences(of: "\n", with: " | "))",
            "localizeOn=\(on.replacingOccurrences(of: "\n", with: " | "))"
        ].joined(separator: "\n")
        try report.write(
            toFile: "/tmp/ci-diag-721/s7-localize.txt",
            atomically: true,
            encoding: .utf8
        )
        // Production must keep the sale rows on a tight hand crop even when
        // localization is on (#721: must not collapse to an interior "88").
        #expect(on == "33.82\n6.974", "localizeOn [\(on)] localizeOff [\(off)]")
    }

    /// Classical full-frame locator on s7 must land on the sale glass, not the
    /// fragment pocket that reads as `"88"` (#721).
    @Test(
        .enabled(if: FileManager.default.fileExists(atPath: OCRSevenSegment576Tests.scenario7Photo))
    )
    func scenario7DigitPanelRegionOverlapsSaleGlass() async throws {
        let data = try Data(contentsOf: URL(fileURLWithPath: Self.scenario7Photo))
        let image = try #require(PlatformImage.cgImage(opening: data))
        let hand = CGRect(
            x: 0.042369836030664396 * CGFloat(image.width),
            y: 0.3632104031206691 * CGFloat(image.height),
            width: 0.870228652044293 * CGFloat(image.width),
            height: 0.3088499520868825 * CGFloat(image.height)
        )
        let found = try #require(SevenSegmentOCR.digitPanelRegion(in: image))
        let frames = SevenSegmentOCR.frameCandidates(in: image)
        let inter = found.intersection(hand)
        let uni = found.union(hand)
        let interArea = max(0 as CGFloat, inter.width) * max(0 as CGFloat, inter.height)
        let unionArea = max(0 as CGFloat, uni.width) * max(0 as CGFloat, uni.height)
        let iou = unionArea > 0 ? interArea / unionArea : 0
        let read = await SevenSegmentOCR.decode(
            cgImage: image,
            deskewMaximumDegrees: 3,
            localizeDigitPanel: true
        ).extractedText
        let readOneLine = read.replacingOccurrences(of: "\n", with: " | ")
        var reportLines = [
            "found=\(Int(found.minX)),\(Int(found.minY)) \(Int(found.width))x\(Int(found.height))",
            "hand=\(Int(hand.minX)),\(Int(hand.minY)) \(Int(hand.width))x\(Int(hand.height))",
            "iou=\(iou)",
            "read=\(readOneLine)",
            "frameCandidates=\(frames.count)"
        ]
        for (i, c) in frames.enumerated() {
            let r = c.rect
            let cInter = r.intersection(hand)
            let cUni = r.union(hand)
            let cInterA = max(0 as CGFloat, cInter.width) * max(0 as CGFloat, cInter.height)
            let cUniA = max(0 as CGFloat, cUni.width) * max(0 as CGFloat, cUni.height)
            let cIoU = cUniA > 0 ? cInterA / cUniA : 0
            reportLines.append(
                "cand[\(i)] \(c.finder.rawValue) \(Int(r.minX)),\(Int(r.minY)) \(Int(r.width))x\(Int(r.height)) iou=\(cIoU)"
            )
        }
        try reportLines.joined(separator: "\n").write(
            toFile: "/tmp/ci-diag-721/s7-region.txt",
            atomically: true,
            encoding: .utf8
        )
        #expect(iou > 0.4, "iou \(iou) found \(found) hand \(hand)")
        #expect(read == "33.82\n6.974", "read [\(read)]")
    }

    /// Sealed sale-glass crop should tighten under a second localize pass
    /// so trailing junk digits from the bezel fall away (#721).
    @Test(
        .enabled(if: FileManager.default.fileExists(atPath: OCRSevenSegment576Tests.scenario7Photo))
    )
    func scenario7SealedCropRelocalizeReadsExpected() async throws {
        let data = try Data(contentsOf: URL(fileURLWithPath: Self.scenario7Photo))
        let image = try #require(PlatformImage.cgImage(opening: data))
        let panel = try #require(SevenSegmentOCR.digitPanelRegion(in: image))
        let crop = try #require(image.cropping(to: panel.integral))
        let off = await SevenSegmentOCR.decode(
            cgImage: crop,
            deskewMaximumDegrees: 3,
            localizeDigitPanel: false
        ).extractedText
        let on = await SevenSegmentOCR.decode(
            cgImage: crop,
            deskewMaximumDegrees: 3,
            localizeDigitPanel: true
        ).extractedText
        let offOne = off.replacingOccurrences(of: "\n", with: " | ")
        let onOne = on.replacingOccurrences(of: "\n", with: " | ")
        let report = [
            "panel=\(Int(panel.minX)),\(Int(panel.minY)) \(Int(panel.width))x\(Int(panel.height))",
            "localizeOff=\(offOne)",
            "localizeOn=\(onOne)"
        ].joined(separator: "\n")
        try report.write(
            toFile: "/tmp/ci-diag-721/s7-relocalize.txt",
            atomically: true,
            encoding: .utf8
        )
        #expect(on == "33.82\n6.974", "localizeOn [\(on)] localizeOff [\(off)]")
    }

    /// Library photos are multi-megapixel. Panel localization must analyze a
    /// capped long edge and map the rect back (#650).
    ///
    /// The sealed panel is scaled so it occupies a similar fraction of the
    /// 4000×3000 canvas as the 1200×1600 fixture — a postage-stamp embed would
    /// fail sealed-area thresholds even after fitting, which is not the
    /// production pump-frame geometry.
    @Test func digitPanelRegionCapsAnalysisOnLargeFrame() {
        let panelImage = scaleGrayImage(sealedBothRowsPanel(), factor: 3)
        let originX = 600
        let originY = 900
        let frame = embed(
            panelImage,
            canvasWidth: 4000,
            canvasHeight: 3000,
            originX: originX,
            originY: originY,
            fill: 180
        )
        SevenSegmentOCR.lastDigitPanelAnalysisLongEdge = nil
        let region = SevenSegmentOCR.digitPanelRegion(in: frame)
        #expect(SevenSegmentOCR.lastDigitPanelAnalysisLongEdge != nil)
        #expect(
            (SevenSegmentOCR.lastDigitPanelAnalysisLongEdge ?? .max)
                <= SevenSegmentOCR.digitPanelAnalysisMaxSide
        )
        #expect(region != nil)
        guard let region else { return }
        let panelMidX = CGFloat(originX) + CGFloat(panelImage.width) / 2
        let panelMidY = CGFloat(originY) + CGFloat(panelImage.height) / 2
        #expect(region.minX < panelMidX && region.maxX > panelMidX)
        #expect(region.minY < panelMidY && region.maxY > panelMidY)
        #expect(abs(region.width - CGFloat(panelImage.width)) < 120)
        #expect(abs(region.height - CGFloat(panelImage.height)) < 120)
        #expect(abs(region.minX - CGFloat(originX)) < 64)
        #expect(abs(region.minY - CGFloat(originY)) < 64)
    }

    /// Training Decode hangs when `masks` runs on a multi-megapixel panel crop (#654).
    /// Scale just past the analysis cap so the red run stays finite without the fit.
    /// Exact glyph text on NN-enlarged synthetics is not the Done bar — the cap is.
    @Test func decodeCapsAnalysisOnLargePanelCrop() async {
        let base = sealedBothRowsPanel()
        var factor = 2
        while max(base.width, base.height) * factor <= SevenSegmentOCR.digitPanelAnalysisMaxSide {
            factor += 1
        }
        let panelImage = scaleGrayImage(base, factor: factor)
        #expect(max(panelImage.width, panelImage.height) > SevenSegmentOCR.digitPanelAnalysisMaxSide)
        SevenSegmentOCR.lastDecodeAnalysisLongEdge = nil
        _ = await SevenSegmentOCR.decode(
            cgImage: panelImage,
            deskewMaximumDegrees: 0,
            localizeDigitPanel: false
        )
        #expect(SevenSegmentOCR.lastDecodeAnalysisLongEdge != nil)
        #expect(
            (SevenSegmentOCR.lastDecodeAnalysisLongEdge ?? .max)
                <= SevenSegmentOCR.digitPanelAnalysisMaxSide
        )
    }

    /// Was a control asserting the raw frame misses (#596). Polarity and
    /// band fixes now read the sealed panel without localization (#661).
    @Test func fullFrameWithoutLocalizationReadsSealedBothRows() async {
        let frame = embed(
            sealedBothRowsPanel(),
            canvasWidth: 1200,
            canvasHeight: 1600,
            originX: 180,
            originY: 420,
            fill: 180
        )
        let raw = await SevenSegmentOCR.decode(
            cgImage: frame,
            localizeDigitPanel: false
        )
        #expect(raw.extractedText == "32.88\n8.022")
    }

    @Test func exactEmbedCropWithoutLocalizationStillReadsBothRows() async {
        let panelImage = sealedBothRowsPanel()
        #expect(await decode(panelImage).extractedText == "32.88\n8.022")
        let originX = 180
        let originY = 420
        let frame = embed(
            panelImage,
            canvasWidth: 1200,
            canvasHeight: 1600,
            originX: originX,
            originY: originY,
            fill: 180
        )
        let exact = crop(
            frame,
            x: originX,
            y: originY,
            width: panelImage.width,
            height: panelImage.height
        )
        #expect(await decode(exact).extractedText == "32.88\n8.022")
    }

    @Test func localizedDecodeReadsSealedPanelInFullFrame() async throws {
        let frame = embed(
            sealedBothRowsPanel(),
            canvasWidth: 1200,
            canvasHeight: 1600,
            originX: 180,
            originY: 420,
            fill: 180
        )
        let region = try #require(SevenSegmentOCR.digitPanelRegion(in: frame))
        let foundCrop = crop(
            frame,
            x: Int(region.minX.rounded(.down)),
            y: Int(region.minY.rounded(.down)),
            width: Int(region.width.rounded(.up)),
            height: Int(region.height.rounded(.up))
        )
        #expect(await decode(foundCrop).extractedText == "32.88\n8.022")
        let result = await SevenSegmentOCR.decode(
            cgImage: frame,
            localizeDigitPanel: true
        )
        #expect(result.extractedText == "32.88\n8.022")
        #expect(segmentTexts(result) == ["32.88", "8.022"])
    }

    /// #708: a price strip below the sale LCD is its own region. The chosen
    /// panel stays the sale glass, and the localized read stays the sale rows.
    @Test func digitPanelRegionsListsSecondSealedPanelWithoutReplacingPrimary() async throws {
        let sale = sealedBothRowsPanel()
        let price = SegmentPanel.render(
            rows: [atoms("4.849")],
            bezelLevel: 40,
            bezelWidth: 8
        )
        let saleX = 180
        let saleY = 300
        let priceX = 180
        let priceY = 1100
        let frame = stamp(
            price,
            onto: embed(
                sale,
                canvasWidth: 1200,
                canvasHeight: 1600,
                originX: saleX,
                originY: saleY,
                fill: 180
            ),
            originX: priceX,
            originY: priceY
        )
        let saleMid = CGPoint(
            x: CGFloat(saleX) + CGFloat(sale.width) / 2,
            y: CGFloat(saleY) + CGFloat(sale.height) / 2
        )
        let priceMid = CGPoint(
            x: CGFloat(priceX) + CGFloat(price.width) / 2,
            y: CGFloat(priceY) + CGFloat(price.height) / 2
        )
        let primary = try #require(SevenSegmentOCR.digitPanelRegion(in: frame))
        #expect(primary.contains(saleMid))
        #expect(!primary.contains(priceMid))
        let regions = SevenSegmentOCR.digitPanelRegions(in: frame)
        #expect(
            regions.contains { $0.contains(priceMid) && !$0.contains(saleMid) },
            "regions \(regions)"
        )
        let read = await SevenSegmentOCR.decode(cgImage: frame, localizeDigitPanel: true)
        #expect(segmentTexts(read) == ["32.88", "8.022"], "read [\(read.extractedText)]")
    }

    /// A one-line price above the sale glass is still not the sale panel.
    /// The window is small enough that the sale-glass floor drops it (#708).
    @Test func smallPriceAboveSaleIsListedWithoutBecomingTheSale() async throws {
        let sale = sealedBothRowsPanel()
        let price = shrinkGray(
            SegmentPanel.render(
                rows: [atoms("4.849")],
                padding: 2,
                bezelLevel: 40,
                bezelWidth: 4
            ),
            factor: 2
        )
        let saleX = 400
        let saleY = 900
        let priceX = 400
        let priceY = 160
        let frame = stamp(
            price,
            onto: embed(
                sale,
                canvasWidth: 3200,
                canvasHeight: 2400,
                originX: saleX,
                originY: saleY,
                fill: 180
            ),
            originX: priceX,
            originY: priceY
        )
        let saleMid = CGPoint(
            x: CGFloat(saleX) + CGFloat(sale.width) / 2,
            y: CGFloat(saleY) + CGFloat(sale.height) / 2
        )
        let priceMid = CGPoint(
            x: CGFloat(priceX) + CGFloat(price.width) / 2,
            y: CGFloat(priceY) + CGFloat(price.height) / 2
        )
        let primary = try #require(SevenSegmentOCR.digitPanelRegion(in: frame))
        #expect(primary.contains(saleMid))
        #expect(!primary.contains(priceMid))
        #expect(primary.minY > priceMid.y)
        let regions = SevenSegmentOCR.digitPanelRegions(in: frame)
        let priceRegion = regions.first { $0.contains(priceMid) && !Self.regionsOverlap($0, primary) }
        #expect(priceRegion != nil, "regions \(regions) primary \(primary) price \(price.width)x\(price.height)")
        let read = await SevenSegmentOCR.decode(cgImage: frame, localizeDigitPanel: true)
        #expect(segmentTexts(read) == ["32.88", "8.022"], "read [\(read.extractedText)]")
    }

    /// #810: a one-line price wider than a tile, sitting across a step
    /// boundary, is still listed. Tiles of ``digitPanelAnalysisMaxSide``
    /// stepped by half that side cut this glass on every tile, and a second
    /// grid shifted by half a step still cannot contain it. The price uses
    /// the same padding as the other sealed panels. The sale panel stays
    /// the larger glass.
    @Test func widePriceAcrossATileBoundaryIsListed() async throws {
        let tile = SevenSegmentOCR.digitPanelAnalysisMaxSide
        let overlap = tile / 2
        let sale = SegmentPanel.render(
            rows: [atoms("32.88"), atoms("8.022")],
            bezelLevel: 40,
            bezelWidth: 8,
            scale: 6
        )
        let price = SegmentPanel.render(
            rows: [atoms("4.849")],
            padding: 16,
            bezelLevel: 40,
            bezelWidth: 8,
            scale: 6
        )
        try #require(price.width > tile, "price \(price.width) still fits in one \(tile)-pixel tile")
        try #require(price.width > overlap)
        let priceX = 700
        let priceY = 40
        let saleX = 200
        let saleY = 1400
        let boundary = tile
        try #require(priceX < boundary && priceX + price.width > boundary)
        try #require(boundary - priceX > overlap, "only \(boundary - priceX)px of the price sits left of the step")
        let alone = await SevenSegmentOCR.decode(cgImage: price, localizeDigitPanel: false)
        #expect(segmentTexts(alone).contains("4.849"), "alone [\(alone.extractedText)] \(price.width)x\(price.height)")
        let frame = stamp(
            price,
            onto: embed(
                sale,
                canvasWidth: 4000,
                canvasHeight: 3200,
                originX: saleX,
                originY: saleY,
                fill: 180
            ),
            originX: priceX,
            originY: priceY
        )
        let priceMid = CGPoint(
            x: CGFloat(priceX) + CGFloat(price.width) / 2,
            y: CGFloat(priceY) + CGFloat(price.height) / 2
        )
        let saleMid = CGPoint(
            x: CGFloat(saleX) + CGFloat(sale.width) / 2,
            y: CGFloat(saleY) + CGFloat(sale.height) / 2
        )
        let primary = try #require(SevenSegmentOCR.digitPanelRegion(in: frame))
        #expect(primary.contains(saleMid), "primary \(primary) sale \(sale.width)x\(sale.height)")
        #expect(!primary.contains(priceMid))
        let regions = SevenSegmentOCR.digitPanelRegions(in: frame)
        #expect(
            regions.contains { $0.contains(priceMid) && !Self.regionsOverlap($0, primary) },
            "regions \(regions) primary \(primary) price \(price.width)x\(price.height)"
        )
        let read = await SevenSegmentOCR.decode(cgImage: frame, localizeDigitPanel: true)
        #expect(segmentTexts(read) == ["32.88", "8.022"], "read [\(read.extractedText)]")
    }

    /// #735: boxes from a localized decode normalize to the whole photo, so
    /// a consumer can draw them over the original frame. Crop-relative boxes
    /// land outside the panel.
    @Test func localizedSegmentBoxesNormalizeToTheWholeFrame() async {
        let panel = sealedBothRowsPanel()
        let originX = 180
        let originY = 420
        let frameWidth = 1200
        let frameHeight = 1600
        let frame = embed(
            panel,
            canvasWidth: frameWidth,
            canvasHeight: frameHeight,
            originX: originX,
            originY: originY,
            fill: 180
        )
        let result = await SevenSegmentOCR.decode(cgImage: frame, localizeDigitPanel: true)
        #expect(segmentTexts(result) == ["32.88", "8.022"])
        let panelBox = normalizedFrameRect(
            of: panel,
            originX: originX,
            originY: originY,
            frameWidth: frameWidth,
            frameHeight: frameHeight
        )
        let boxes = segmentBoxes(result)
        #expect(boxes.count == 2)
        for box in boxes {
            #expect(
                panelBox.insetBy(dx: -0.02, dy: -0.02).contains(CGPoint(x: box.midX, y: box.midY)),
                "box \(box) outside panel \(panelBox)"
            )
        }
    }

    /// #735 on a crop past the analysis cap: the crop is fitted before the
    /// rows are read, and the boxes still normalize to the whole frame.
    @Test func localizedSegmentBoxesNormalizeAfterTheAnalysisFit() async {
        let rows = [atoms("32.88"), atoms("8.022")]
        let base = SegmentPanel.render(rows: rows, bezelLevel: 40, bezelWidth: 8)
        // Native render at scale keeps strokes crisp. Nearest-neighbor enlarge
        // made the crop read fall back to the whole frame.
        var scale = 2
        while max(base.width, base.height) * scale <= SevenSegmentOCR.digitPanelAnalysisMaxSide {
            scale += 1
        }
        let panel = SegmentPanel.render(rows: rows, bezelLevel: 40, bezelWidth: 8, scale: scale)
        #expect(max(panel.width, panel.height) > SevenSegmentOCR.digitPanelAnalysisMaxSide)
        // A 2x frame puts the panel in the bottom-right quadrant. Crop-relative
        // boxes (top row near y 0.76) fall outside that quadrant, so this
        // geometry separates the two spaces.
        let frameWidth = panel.width * 2
        let frameHeight = panel.height * 2
        let originX = panel.width
        let originY = panel.height
        let frame = embed(
            panel,
            canvasWidth: frameWidth,
            canvasHeight: frameHeight,
            originX: originX,
            originY: originY,
            fill: 180
        )
        SevenSegmentOCR.lastDecodeAnalysisLongEdge = nil
        let result = await SevenSegmentOCR.decode(cgImage: frame, localizeDigitPanel: true)
        // The crop must have been chosen and fitted, or this does not test the
        // crop path.
        #expect(result.chosenPanelRect != nil)
        #expect((SevenSegmentOCR.lastDecodeAnalysisLongEdge ?? .max) <= SevenSegmentOCR.digitPanelAnalysisMaxSide)
        let boxes = segmentBoxes(result)
        #expect(!boxes.isEmpty)
        let panelBox = normalizedFrameRect(
            of: panel,
            originX: originX,
            originY: originY,
            frameWidth: frameWidth,
            frameHeight: frameHeight
        )
        for box in boxes {
            #expect(
                panelBox.insetBy(dx: -0.02, dy: -0.02).contains(CGPoint(x: box.midX, y: box.midY)),
                "box \(box) outside panel \(panelBox)"
            )
        }
    }

    /// #735: a panel stored on its side goes through the deskew turn. Its row
    /// boxes must still normalize to the whole photo.
    @Test func localizedSegmentBoxesNormalizeAfterAQuarterTurn() async {
        let panel = SegmentPanel.render(rows: [atoms("32.88"), atoms("8.022")], tiltDegrees: 90)
        let originX = 180
        let originY = 420
        let frameWidth = 1200
        let frameHeight = 1600
        let frame = embed(
            panel,
            canvasWidth: frameWidth,
            canvasHeight: frameHeight,
            originX: originX,
            originY: originY,
            fill: 180
        )
        let result = await SevenSegmentOCR.decode(cgImage: frame, localizeDigitPanel: true)
        #expect(segmentTexts(result) == ["32.88", "8.022"])
        let panelBox = normalizedFrameRect(
            of: panel,
            originX: originX,
            originY: originY,
            frameWidth: frameWidth,
            frameHeight: frameHeight
        )
        let boxes = segmentBoxes(result)
        #expect(boxes.count == 2)
        for box in boxes {
            #expect(
                panelBox.insetBy(dx: -0.02, dy: -0.02).contains(CGPoint(x: box.midX, y: box.midY)),
                "box \(box) outside panel \(panelBox)"
            )
        }
    }

    /// #735: labels are full-photo boxes (Vision). Row boxes from a localized
    /// decode must share that space, or the binder pairs labels with the
    /// wrong rows.
    @Test func localizedStructuredBindingUsesFullPhotoRowBoxes() async throws {
        let panel = sealedBothRowsPanel()
        let originX = 180
        let originY = 420
        let frameWidth = 1200
        let frameHeight = 1600
        let frame = embed(
            panel,
            canvasWidth: frameWidth,
            canvasHeight: frameHeight,
            originX: originX,
            originY: originY,
            fill: 180
        )
        let panelBox = normalizedFrameRect(
            of: panel,
            originX: originX,
            originY: originY,
            frameWidth: frameWidth,
            frameHeight: frameHeight
        )
        let labels = [
            OCRRecognizedText(
                text: "This Sale",
                boundingBox: CGRect(x: panelBox.minX, y: panelBox.maxY + 0.01, width: panelBox.width, height: 0.03),
                confidence: 0.2,
                role: .label
            ),
            OCRRecognizedText(
                text: "Gallons",
                boundingBox: CGRect(x: panelBox.minX, y: panelBox.minY - 0.04, width: panelBox.width, height: 0.025),
                confidence: 0.15,
                role: .label
            )
        ]
        let service = OCRService()
        let before = service.visionTextRecognitionRequestCount
        let context = OCRContext(
            extractionHints: ["sale": "This Sale", "volume": "Gallons"],
            extractionMode: .custom,
            processingMode: .ssocr,
            suppliedLabelFragments: labels
        )
        let result = try await service.processStructuredExtraction(PlatformImage(cgImage: frame), context: context)
        #expect(service.visionTextRecognitionRequestCount == before)
        #expect(result.structuredData["sale"] == "32.88")
        #expect(result.structuredData["volume"] == "8.022")
    }

    @Test func localizedDecodeOnEmptyFullFrameStaysQuiet() async {
        let frame = solidGray(width: 1200, height: 1600, level: 180)
        let result = await SevenSegmentOCR.decode(
            cgImage: frame,
            localizeDigitPanel: true
        )
        #expect(result.extractedText.isEmpty)
        #expect(result.recognizedTexts.isEmpty)
    }

    // MARK: - chosenPanelRect after localization (#724)

    /// Panel rect the classical finder reports for the sealed-panel fixture.
    private func classicalPanelFraction(_ frame: CGImage) throws -> DisplayOCRNormalizedBox {
        let panel = try #require(SevenSegmentOCR.digitPanelRegion(in: frame))
        return DisplayOCRNormalizedBox(pixelRect: panel, imageWidth: frame.width, imageHeight: frame.height)
    }

    private func staysInsideUnitSquare(_ rect: DisplayOCRNormalizedBox) -> Bool {
        rect.x >= 0 && rect.y >= 0 && rect.x + rect.width <= 1 && rect.y + rect.height <= 1
    }

    /// Segment boxes are Vision bottom-left; `chosenPanelRect` is top-left.
    private func glyphsInside(_ rect: DisplayOCRNormalizedBox, result: OCRResult) -> Bool {
        let slack = 0.001
        return segmentBoxes(result).allSatisfy { box in
            let minY = 1 - box.maxY
            let maxY = 1 - box.minY
            return box.minX >= rect.x - slack && box.maxX <= rect.x + rect.width + slack
                && minY >= rect.y - slack && maxY <= rect.y + rect.height + slack
        }
    }

    /// The #724 repro shape: half of the locator region lies off the frame.
    /// Its clamped corner holds no digits, so the corner must not be reported.
    @Test func offFrameLocatorRegionIsNotReportedAsThePanel() async throws {
        let frame = embed(
            sealedBothRowsPanel(),
            canvasWidth: 1200,
            canvasHeight: 1600,
            originX: 180,
            originY: 420,
            fill: 180
        )
        let locator = DisplayOCRPanelLocator { _ in CGRect(x: -165, y: -70, width: 458, height: 320) }
        let result = await SevenSegmentOCR.decode(cgImage: frame, localizeDigitPanel: true, panelLocator: locator)
        #expect(result.extractedText == "32.88\n8.022")
        let rect = try #require(result.chosenPanelRect)
        #expect(staysInsideUnitSquare(rect), "rect \(rect)")
        let panel = try classicalPanelFraction(frame)
        #expect(rect.iou(panel) > 0.9, "rect \(rect) vs classical \(panel)")
    }

    /// A located region in the frame that yields no digits is treated as no
    /// region: the classical finder reads the panel and reports its rect.
    @Test func digitFreeLocatorRegionFallsBackToTheClassicalFinder() async throws {
        let frame = embed(
            sealedBothRowsPanel(),
            canvasWidth: 1200,
            canvasHeight: 1600,
            originX: 180,
            originY: 420,
            fill: 180
        )
        let locator = DisplayOCRPanelLocator { _ in CGRect(x: 0, y: 0, width: 200, height: 200) }
        let result = await SevenSegmentOCR.decode(cgImage: frame, localizeDigitPanel: true, panelLocator: locator)
        #expect(result.extractedText == "32.88\n8.022")
        let rect = try #require(result.chosenPanelRect)
        let panel = try classicalPanelFraction(frame)
        #expect(rect.iou(panel) > 0.9, "rect \(rect) vs classical \(panel)")
    }

    /// The lower-right quadrant holds fewer than four digits, so the crop read
    /// is not trusted and the frame search replaces it. The reported rect must
    /// still be the region the returned glyphs were read from.
    @Test func frameSearchReplacementReportsRectThatContainsItsGlyphs() async throws {
        let frame = embed(
            sealedBothRowsPanel(),
            canvasWidth: 1200,
            canvasHeight: 1600,
            originX: 180,
            originY: 420,
            fill: 180
        )
        let panel = try #require(SevenSegmentOCR.digitPanelRegion(in: frame))
        let quadrant = CGRect(
            x: panel.midX,
            y: panel.midY,
            width: panel.width / 2,
            height: panel.height / 2
        )
        let locator = DisplayOCRPanelLocator { _ in quadrant }
        let result = await SevenSegmentOCR.decode(cgImage: frame, localizeDigitPanel: true, panelLocator: locator)
        #expect(result.extractedText == "32.88\n8.022")
        let rect = try #require(result.chosenPanelRect)
        #expect(staysInsideUnitSquare(rect), "rect \(rect)")
        #expect(glyphsInside(rect, result: result), "rect \(rect) does not contain glyphs \(segmentBoxes(result))")
        // The whole-frame search replaced the read, so its frame-normalized
        // boxes are reported against the whole frame.
        #expect(rect == DisplayOCRNormalizedBox(x: 0, y: 0, width: 1, height: 1), "rect \(rect)")
    }

    #if os(iOS) || os(macOS)
    @Test func ssocrServiceLocalizesSealedPanelInFullFrame() async throws {
        let frame = embed(
            sealedBothRowsPanel(),
            canvasWidth: 1200,
            canvasHeight: 1600,
            originX: 180,
            originY: 420,
            fill: 180
        )
        let service = OCRService()
        let strategy = OCRStrategy(
            supportedTextTypes: [],
            supportedLanguages: [.english],
            processingMode: .ssocr
        )
        let result = try await service.processImage(
            PlatformImage(cgImage: frame),
            context: OCRContext(processingMode: .ssocr),
            strategy: strategy
        )
        #expect(result.extractedText == "32.88\n8.022")
        #expect(segmentTexts(result) == ["32.88", "8.022"])
    }
    #endif

    // MARK: - Real photo both-direction (#666)

    /// Private HEIC: light digits on dark glass (IMG_7493). Production decode
    /// with flat arbitration must recover the labeled display rows. Mask-alone
    /// used to mint solid `8`s; locator/reader progress may now also pass
    /// without arbitration — still require the arbitration-on path (#721).
    /// Skips when the private fixtures tree is not checked out locally.
    @Test(
        .enabled(if: FileManager.default.fileExists(atPath: OCRSevenSegment576Tests.lightDigits7493Photo))
    )
    func lightDigits7493FlatArbitrationReadsLabeledRows() async throws {
        let photo = URL(fileURLWithPath: Self.lightDigits7493Photo)
        let labels = try JSONSerialization.jsonObject(
            with: Data(contentsOf: photo.deletingLastPathComponent().appendingPathComponent("expected_values.json"))
        ) as? [String: Any]
        let display = try #require(labels?["pump_display"] as? [String: String])
        let expected = ["totalCost", "gallons"].compactMap { display[$0] }.filter { !$0.isEmpty }
        #expect(expected.count == 2)
        let image = try #require(PlatformImage.cgImage(opening: Data(contentsOf: photo)))
        defer { SevenSegmentOCR.useFlatReadArbitration = true }

        SevenSegmentOCR.useFlatReadArbitration = true
        let full = await SevenSegmentOCR.decode(cgImage: image, localizeDigitPanel: true)
        let rows = Set(
            full.extractedText.split(separator: "\n").map { $0.replacingOccurrences(of: " ", with: "") }
        )
        let missing = expected.filter { !rows.contains($0) }
        #expect(missing.isEmpty, "read [\(full.extractedText)], missing \(missing)")
    }

    /// `Development/TestFixtures/private/…/IMG_7493.HEIC` (gitignored local checkout).
    static let lightDigits7493Photo = developmentDirectory
        .appendingPathComponent(
            "TestFixtures/private/seven-segment/pump_display/light_digits_7493/IMG_7493.HEIC"
        )
        .path

    /// `Development/TestFixtures/private/…/ti_fp_s5_pump.jpg` (gitignored local checkout).
    static let fuelPurchaseScenario5Photo = developmentDirectory
        .appendingPathComponent(
            "TestFixtures/private/seven-segment/fuel_purchase/scenario_5/ti_fp_s5_pump.jpg"
        )
        .path

    // MARK: - Private sale-display crop (#612)

    /// Scenario 5's localized crop is already the sale display. Hand-cut rows
    /// read `3  _25` / `7.6.23`; the combined crop used to collapse to `3` /
    /// `83.88_8` when readingSpan kept one short run. The two-row decode must
    /// at least match that hand-cut floor (#612). Skips when the private
    /// fixtures tree is not checked out locally.
    @Test(
        .enabled(if: FileManager.default.fileExists(atPath: OCRSevenSegment576Tests.fuelPurchaseScenario5Photo))
    )
    func scenario5SaleDisplayCropMatchesHandCutFloor() async throws {
        let photo = URL(fileURLWithPath: Self.fuelPurchaseScenario5Photo)
        let image = try #require(PlatformImage.cgImage(opening: Data(contentsOf: photo)))
        let fitted = try #require(fitIntoBox(image, width: 1200, height: 1600))
        let result = await SevenSegmentOCR.decode(
            cgImage: fitted,
            deskewMaximumDegrees: 3,
            localizeDigitPanel: true
        )
        let lines = result.extractedText
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
        #expect(lines.count >= 2, "read [\(result.extractedText)]")
        // Hand-cut floor: price keeps 3/_/25, volume 7.6.23. #612 only
        // requires those glyphs stay visible on the combined crop — not the
        // old short-run collapse (`3` / `83.88_8`). Extra mark noise around
        // the volume digits is recognition ceiling (#599 / #604), out of scope.
        let priceDigits = String(lines[0].filter(\.isNumber))
        let volumeDigits = String(lines[1].filter(\.isNumber))
        #expect(priceDigits.contains("3") && priceDigits.contains("25"), "price [\(lines[0])]")
        #expect(volumeDigits.contains("7623"), "volume [\(lines[1])]")
        #expect(lines[0] != "3" || !lines[1].contains("83"), "collapsed short run [\(result.extractedText)]")
    }

    // MARK: - Helpers

    /// Scale so the image fits inside the box (same production resize used
    /// when measuring fuel_purchase frames for #612).
    private func fitIntoBox(_ image: CGImage, width boxW: Int, height boxH: Int) -> CGImage? {
        let scale = min(Double(boxW) / Double(image.width), Double(boxH) / Double(image.height))
        let dw = max(1, Int((Double(image.width) * scale).rounded()))
        let dh = max(1, Int((Double(image.height) * scale).rounded()))
        guard let ctx = CGContext(
            data: nil,
            width: dw,
            height: dh,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: dw, height: dh))
        return ctx.makeImage()
    }


    private func service() -> OCRService { OCRService() }

    private func decode(_ image: CGImage, maximum: Double = 3) async -> OCRResult {
        await SevenSegmentOCR.decode(cgImage: image, deskewMaximumDegrees: maximum)
    }

    /// Lift strokes in the lower half of the content band above the hard <80
    /// peel cut while leaving the upper half dark enough to win densest-band.
    private func washLowerDigitHalf(_ image: CGImage, inkWash: UInt8) -> CGImage {
        let width = image.width
        let height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height)
        guard let provider = image.dataProvider,
              let data = provider.data,
              let bytes = CFDataGetBytePtr(data)
        else {
            return image
        }
        let rowBytes = image.bytesPerRow
        for y in 0..<height {
            for x in 0..<width {
                pixels[y * width + x] = bytes[y * rowBytes + x]
            }
        }
        let y0 = height / 2
        for y in y0..<height {
            for x in 0..<width {
                let index = y * width + x
                if pixels[index] < 80 {
                    pixels[index] = inkWash
                }
            }
        }
        return solidGrayImage(pixels: pixels, width: width, height: height)
    }

    /// Default ink/glass with a dark bezel so sealed-glass localization has a
    /// closed pocket, while decode stays on the path that still greens on this
    /// tip (washed-ink bezels are a separate follow-up).
    private func sealedBothRowsPanel() -> CGImage {
        SegmentPanel.render(
            rows: [atoms("32.88"), atoms("8.022")],
            bezelLevel: 40,
            bezelWidth: 8
        )
    }

    /// Sealed sale/gallons panel whose bright glass is darkened across the
    /// full width through the lower ~20 px of the gallons cells (#718). That
    /// is the shape that produced panel-bottom 660 vs glyph bottoms 680 under
    /// a TEMP omit of coveringSegmentInk. Stroke ink is left alone.
    private func sealedPanelWithDarkBottomThroughLowerGallonsGlyphs() -> CGImage {
        let padding = 16
        let bezelWidth = 8
        let image = SegmentPanel.render(
            rows: [atoms("41.01"), atoms("7.740")],
            padding: padding,
            bezelLevel: 40,
            bezelWidth: bezelWidth
        )
        let width = image.width
        let height = image.height
        let row2Bottom = padding + SegmentPanel.cellH + SegmentPanel.rowGap + SegmentPanel.cellH
        // Darken glass through the lower ~20 px of the gallons cells. That is
        // the shape that clipped panel maxY to 660 vs glyph bottoms at 680
        // when coveringSegmentInk was omitted. Decode is not asserted here.
        let darkFrom = max(bezelWidth, row2Bottom - 20)
        let darkTo = min(height - bezelWidth, height - 1)
        guard let provider = image.dataProvider,
              let data = provider.data,
              let bytes = CFDataGetBytePtr(data)
        else {
            return image
        }
        let rowBytes = image.bytesPerRow
        var pixels = [UInt8](repeating: 0, count: width * height)
        for y in 0..<height {
            for x in 0..<width {
                let pixel = bytes[y * rowBytes + x]
                let inDarkBand = y >= darkFrom && y <= darkTo
                pixels[y * width + x] = inDarkBand && pixel >= 80 ? 40 : pixel
            }
        }
        return solidGrayImage(pixels: pixels, width: width, height: height)
    }

    /// Same dark-band clip as `sealedPanelWithDarkBottomThroughLowerGallonsGlyphs`,
    /// with glass at 100 and strokes at 55. Those strokes sit above `glass / 4`.
    private func washedPanelWithDarkBottomThroughLowerGallonsGlyphs() -> CGImage {
        let padding = 16
        let bezelWidth = 8
        let image = SegmentPanel.render(
            rows: [atoms("41.01"), atoms("7.740")],
            padding: padding,
            inkLevel: 55,
            backgroundLevel: 100,
            bezelLevel: 40,
            bezelWidth: bezelWidth
        )
        let width = image.width
        let height = image.height
        let row2Bottom = padding + SegmentPanel.cellH + SegmentPanel.rowGap + SegmentPanel.cellH
        let darkFrom = max(bezelWidth, row2Bottom - 20)
        let darkTo = min(height - bezelWidth, height - 1)
        guard let provider = image.dataProvider,
              let data = provider.data,
              let bytes = CFDataGetBytePtr(data)
        else {
            return image
        }
        let rowBytes = image.bytesPerRow
        var pixels = [UInt8](repeating: 0, count: width * height)
        for y in 0..<height {
            for x in 0..<width {
                let pixel = bytes[y * rowBytes + x]
                let inDarkBand = y >= darkFrom && y <= darkTo
                pixels[y * width + x] = inDarkBand && pixel >= 80 ? 40 : pixel
            }
        }
        return solidGrayImage(pixels: pixels, width: width, height: height)
    }

    /// Dark band with sparse bright marks, the leftover-ink shape under a
    /// sealed panel that `coveringSegmentInk` must not treat as more digits.
    private func paintDarkMarks(
        _ image: CGImage,
        from: Int,
        through: Int,
        minX: Int,
        maxX: Int,
        glass: UInt8,
        mark: UInt8,
        step: Int
    ) -> CGImage {
        let width = image.width
        let height = image.height
        guard let provider = image.dataProvider,
              let data = provider.data,
              let bytes = CFDataGetBytePtr(data)
        else {
            return image
        }
        let rowBytes = image.bytesPerRow
        var pixels = [UInt8](repeating: 0, count: width * height)
        for y in 0..<height {
            for x in 0..<width {
                pixels[y * width + x] = bytes[y * rowBytes + x]
            }
        }
        let top = max(0, from)
        let bottom = min(height - 1, through)
        if top <= bottom {
            let left = max(0, minX)
            let right = min(width - 1, maxX)
            for y in top...bottom {
                for x in left...right {
                    pixels[y * width + x] = glass
                }
                for x in stride(from: left + 40, to: right - 40, by: step) {
                    pixels[y * width + x] = mark
                }
            }
        }
        return solidGrayImage(pixels: pixels, width: width, height: height)
    }

    /// Paint every row from `from` to the bottom of `image` at `level`.
    private func paintRows(_ image: CGImage, from: Int, level: UInt8) -> CGImage {
        let width = image.width
        let height = image.height
        guard let provider = image.dataProvider,
              let data = provider.data,
              let bytes = CFDataGetBytePtr(data)
        else {
            return image
        }
        let rowBytes = image.bytesPerRow
        var pixels = [UInt8](repeating: 0, count: width * height)
        for y in 0..<height {
            for x in 0..<width {
                pixels[y * width + x] = y >= from ? level : bytes[y * rowBytes + x]
            }
        }
        return solidGrayImage(pixels: pixels, width: width, height: height)
    }

    /// 210×200 canvas. Glass is 98×88 at (56, 56). The skirt from 72 to 210
    /// across 36px stays under the local-contrast ink rule at radius 4.
    private func darkSkirtAroundBrightGlass() -> CGImage {
        let width = 210
        let height = 200
        var pixels = [UInt8](repeating: 170, count: width * height)
        let panelX = 16
        let panelY = 16
        let panelW = 178
        let panelH = 168
        let seal = 4
        let skirt = 36
        let glassLevel = 210.0
        let skirtStart = 72.0
        for y in panelY..<(panelY + panelH) {
            for x in panelX..<(panelX + panelW) {
                let inset = min(x - panelX, panelX + panelW - 1 - x, y - panelY, panelY + panelH - 1 - y)
                let level: UInt8
                if inset < seal {
                    level = 16
                } else if inset < seal + skirt {
                    let t = Double(inset - seal) / Double(skirt)
                    level = UInt8((skirtStart * pow(glassLevel / skirtStart, t)).rounded())
                } else {
                    level = 210
                }
                pixels[y * width + x] = level
            }
        }
        return solidGrayImage(pixels: pixels, width: width, height: height)
    }

    private func embed(
        _ panel: CGImage,
        canvasWidth: Int,
        canvasHeight: Int,
        originX: Int,
        originY: Int,
        fill: UInt8
    ) -> CGImage {
        var pixels = [UInt8](repeating: fill, count: canvasWidth * canvasHeight)
        let panelW = panel.width
        let panelH = panel.height
        // Copy the panel's own top-left gray bytes. Avoid CGContext.draw — its
        // default bitmap orientation flips the fixture and empties localized
        // decode of an otherwise good ROI.
        guard let provider = panel.dataProvider,
              let data = provider.data,
              CFDataGetLength(data) >= panelW * panelH,
              let bytes = CFDataGetBytePtr(data)
        else {
            return solidGrayImage(pixels: pixels, width: canvasWidth, height: canvasHeight)
        }
        let rowBytes = panel.bytesPerRow
        for y in 0..<panelH {
            let destY = originY + y
            guard destY >= 0, destY < canvasHeight else { continue }
            for x in 0..<panelW {
                let destX = originX + x
                guard destX >= 0, destX < canvasWidth else { continue }
                pixels[destY * canvasWidth + destX] = bytes[y * rowBytes + x]
            }
        }
        return solidGrayImage(pixels: pixels, width: canvasWidth, height: canvasHeight)
    }

    /// Copy a gray panel onto an existing gray canvas. Same byte path as `embed`.
    private func stamp(_ panel: CGImage, onto canvas: CGImage, originX: Int, originY: Int) -> CGImage {
        let width = canvas.width
        let height = canvas.height
        var pixels = [UInt8](repeating: 0, count: width * height)
        guard let canvasProvider = canvas.dataProvider,
              let canvasData = canvasProvider.data,
              let canvasBytes = CFDataGetBytePtr(canvasData),
              let panelProvider = panel.dataProvider,
              let panelData = panelProvider.data,
              let panelBytes = CFDataGetBytePtr(panelData)
        else {
            return canvas
        }
        let canvasRow = canvas.bytesPerRow
        for y in 0..<height {
            for x in 0..<width {
                pixels[y * width + x] = canvasBytes[y * canvasRow + x]
            }
        }
        let panelRow = panel.bytesPerRow
        for y in 0..<panel.height {
            let destY = originY + y
            guard destY >= 0, destY < height else { continue }
            for x in 0..<panel.width {
                let destX = originX + x
                guard destX >= 0, destX < width else { continue }
                pixels[destY * width + destX] = panelBytes[y * panelRow + x]
            }
        }
        return solidGrayImage(pixels: pixels, width: width, height: height)
    }

    private func solidGray(width: Int, height: Int, level: UInt8) -> CGImage {
        solidGrayImage(
            pixels: [UInt8](repeating: level, count: width * height),
            width: width,
            height: height
        )
    }

    private func zeroRows(_ image: CGImage, rows: Range<Int>) -> CGImage {
        let width = image.width
        let height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height)
        guard let provider = image.dataProvider,
              let data = provider.data,
              let bytes = CFDataGetBytePtr(data)
        else {
            return solidGray(width: width, height: height, level: 0)
        }
        let rowBytes = image.bytesPerRow
        for y in 0..<height {
            for x in 0..<width {
                pixels[y * width + x] = bytes[y * rowBytes + x]
            }
        }
        let background = pixels.first ?? 214
        for y in rows where y >= 0 && y < height {
            for x in 0..<width {
                pixels[y * width + x] = background
            }
        }
        return solidGrayImage(pixels: pixels, width: width, height: height)
    }

    /// Nearest-neighbor enlarge for large-frame localization fixtures (#650).
    private func scaleGrayImage(_ image: CGImage, factor: Int) -> CGImage {
        guard factor > 1 else { return image }
        let width = image.width
        let height = image.height
        let newW = width * factor
        let newH = height * factor
        var output = [UInt8](repeating: 0, count: newW * newH)
        if let provider = image.dataProvider,
           let data = provider.data,
           let bytes = CFDataGetBytePtr(data) {
            let rowBytes = image.bytesPerRow
            for y in 0..<newH {
                for x in 0..<newW {
                    output[y * newW + x] = bytes[(y / factor) * rowBytes + (x / factor)]
                }
            }
        }
        return solidGrayImage(pixels: output, width: newW, height: newH)
    }

    /// Area-average shrink. Used so a price window falls under the sale-glass floor.
    private func shrinkGray(_ image: CGImage, factor: Int) -> CGImage {
        guard factor > 1 else { return image }
        let width = max(1, image.width / factor)
        let height = max(1, image.height / factor)
        var output = [UInt8](repeating: 0, count: width * height)
        guard let provider = image.dataProvider,
              let data = provider.data,
              let bytes = CFDataGetBytePtr(data)
        else {
            return solidGrayImage(pixels: output, width: width, height: height)
        }
        let rowBytes = image.bytesPerRow
        for y in 0..<height {
            for x in 0..<width {
                var sum = 0
                var count = 0
                for dy in 0..<factor {
                    let sy = y * factor + dy
                    guard sy < image.height else { continue }
                    for dx in 0..<factor {
                        let sx = x * factor + dx
                        guard sx < image.width else { continue }
                        sum += Int(bytes[sy * rowBytes + sx])
                        count += 1
                    }
                }
                output[y * width + x] = count > 0 ? UInt8(sum / count) : 0
            }
        }
        return solidGrayImage(pixels: output, width: width, height: height)
    }

    private static func regionsOverlap(_ a: CGRect, _ b: CGRect) -> Bool {
        let shared = a.intersection(b)
        guard !shared.isNull, shared.width > 0, shared.height > 0 else { return false }
        let smaller = min(a.width * a.height, b.width * b.height)
        guard smaller > 0 else { return false }
        return shared.width * shared.height > smaller * 0.5
    }

    /// Same panel: each rect covers most of the other. A price window inside
    /// an oversized sale crop is not the sale crop.
    private static func samePanel(_ a: CGRect, _ b: CGRect) -> Bool {
        let shared = a.intersection(b)
        guard !shared.isNull, shared.width > 0, shared.height > 0 else { return false }
        let area = shared.width * shared.height
        let aArea = a.width * a.height
        let bArea = b.width * b.height
        guard aArea > 0, bArea > 0 else { return false }
        return area > aArea * 0.8 && area > bArea * 0.8
    }

    private func crop(_ image: CGImage, x: Int, y: Int, width: Int, height: Int) -> CGImage {
        var pixels = [UInt8](repeating: 0, count: width * height)
        guard let provider = image.dataProvider,
              let data = provider.data,
              let bytes = CFDataGetBytePtr(data)
        else {
            return solidGray(width: width, height: height, level: 0)
        }
        let rowBytes = image.bytesPerRow
        for row in 0..<height {
            for col in 0..<width {
                pixels[row * width + col] = bytes[(y + row) * rowBytes + (x + col)]
            }
        }
        return solidGrayImage(pixels: pixels, width: width, height: height)
    }

    private func lineCrop(_ image: CGImage, visionBox: CGRect, pad: Int) -> CGImage {
        lineCrop(image, visionBox: visionBox, padX: pad, padTop: pad, padBottom: pad)
    }

    private func lineCrop(
        _ image: CGImage,
        visionBox: CGRect,
        padX: Int,
        padTop: Int,
        padBottom: Int
    ) -> CGImage {
        let width = image.width
        let height = image.height
        let minX = Int((visionBox.minX * CGFloat(width)).rounded(.down)) - padX
        let maxX = Int((visionBox.maxX * CGFloat(width)).rounded(.up)) + padX
        let minY = Int(((1 - visionBox.maxY) * CGFloat(height)).rounded(.down)) - padTop
        let maxY = Int(((1 - visionBox.minY) * CGFloat(height)).rounded(.up)) + padBottom
        let x = max(0, minX)
        let y = max(0, minY)
        let w = max(1, min(width, maxX) - x)
        let h = max(1, min(height, maxY) - y)
        return crop(image, x: x, y: y, width: w, height: h)
    }

    private func solidGrayImage(pixels: [UInt8], width: Int, height: Int) -> CGImage {
        let data = Data(pixels) as CFData
        let provider = CGDataProvider(data: data)!
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 8,
            bytesPerRow: width,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )!
    }

    private func panel(_ rows: [String]) -> CGImage {
        SegmentPanel.render(rows: rows.map(atoms))
    }

    /// Leave the strokes alone. Drop every other background pixel to a
    /// mid-gray, and keep a lattice of the original glass so a small window
    /// still sees a bright pixel beside the veil.
    private func midGrayVeil(_ image: CGImage, level: UInt8 = 100) -> CGImage {
        let width = image.width
        let height = image.height
        guard let provider = image.dataProvider,
              let data = provider.data,
              let bytes = CFDataGetBytePtr(data)
        else {
            return image
        }
        let rowBytes = image.bytesPerRow
        var pixels = [UInt8](repeating: 0, count: width * height)
        for y in 0..<height {
            for x in 0..<width {
                let pixel = bytes[y * rowBytes + x]
                let veiled = pixel >= 40 && (x + y) % 3 != 0
                pixels[y * width + x] = veiled ? level : pixel
            }
        }
        return solidGrayImage(pixels: pixels, width: width, height: height)
    }

    private func atoms(_ text: String) -> [SegmentPanel.Atom] {
        text.map { character in
            switch character {
            case "0"..."9":
                return .digit(digit(Int(String(character)) ?? 0))
            case ".":
                return .period
            case ",":
                return .comma
            case "-":
                return .hyphen
            case ":":
                return .colon
            case "_":
                return .topBar
            case " ":
                return .gap(SegmentPanel.groupGap)
            default:
                return .gap(0)
            }
        }
    }

    private func digit(_ value: Int) -> SevenSegmentPattern {
        switch value {
        case 0: return [.a, .b, .c, .d, .e, .f]
        case 1: return [.b, .c]
        case 2: return [.a, .b, .d, .e, .g]
        case 3: return [.a, .b, .c, .d, .g]
        case 4: return [.b, .c, .f, .g]
        case 5: return [.a, .c, .d, .f, .g]
        case 6: return [.a, .c, .d, .e, .f, .g]
        case 7: return [.a, .b, .c]
        case 8: return [.a, .b, .c, .d, .e, .f, .g]
        default: return [.a, .b, .c, .d, .f, .g]
        }
    }

    private func segmentTexts(_ result: OCRResult) -> [String] {
        result.recognizedTexts.filter { $0.role == .segment }.map(\.text)
    }

    private func segmentBoxes(_ result: OCRResult) -> [CGRect] {
        result.recognizedTexts.filter { $0.role == .segment }.map(\.boundingBox)
    }

    /// Where a panel sits in the frame, in Vision-style normalized coordinates
    /// (origin bottom-left), as a consumer would draw it over the photo.
    private func normalizedFrameRect(
        of panel: CGImage,
        originX: Int,
        originY: Int,
        frameWidth: Int,
        frameHeight: Int
    ) -> CGRect {
        CGRect(
            x: CGFloat(originX) / CGFloat(frameWidth),
            y: 1 - CGFloat(originY + panel.height) / CGFloat(frameHeight),
            width: CGFloat(panel.width) / CGFloat(frameWidth),
            height: CGFloat(panel.height) / CGFloat(frameHeight)
        )
    }

    private func fragment(
        _ text: String,
        x: CGFloat,
        y: CGFloat,
        w: CGFloat,
        h: CGFloat,
        role: OCRRecognizedText.Role
    ) -> OCRRecognizedText {
        OCRRecognizedText(text: text, boundingBox: CGRect(x: x, y: y, width: w, height: h), confidence: 1, role: role)
    }

    private func decoderSource() throws -> String {
        let url = Self.repositoryRoot
            .appendingPathComponent("Framework/Sources/Core/Services/SevenSegmentOCR.swift")
        return try String(contentsOf: url, encoding: .utf8)
    }
}

enum SegmentPanel {
    static let cellW = 50
    static let cellH = 90
    static let stroke = 12
    static let intra = 8
    static let groupGap = 48
    static let rowGap = 64

    enum Atom {
        case digit(SevenSegmentPattern)
        case period
        case comma
        case colon
        case hyphen
        case topBar
        case fill(width: Int, height: Int)
        case gap(Int)
        case oppositePeriod
        case oppositeComma
    }

    static func contentSize(rows: [[Atom]]) -> (width: Int, height: Int) {
        let laid = layout(rows: rows, padding: 0)
        return (laid.width, laid.height)
    }

    static func render(
        rows: [[Atom]],
        padding: Int = 16,
        invert: Bool = false,
        glare: Bool = false,
        tiltDegrees: Double = 0,
        inkLevel: UInt8? = nil,
        backgroundLevel: UInt8? = nil,
        bezelLevel: UInt8? = nil,
        bezelWidth: Int = 0,
        outerMargin: Int = 0,
        scale: Int = 1,
        gapGlare: Bool = false,
        edgeStrip: Bool = false,
        aboveDigitGlare: Bool = false,
        leftScratch: Bool = false,
        tallHaze: Bool = false,
        solidGapWashVolumeOnly: Bool = false,
        falseLowerLeftStemSpeck: Bool = false,
        valleyStreak: Bool = false
    ) -> CGImage {
        let laid = layout(rows: rows, padding: padding)
        let background: UInt8 = backgroundLevel ?? (invert ? 28 : 214)
        let ink: UInt8 = inkLevel ?? (invert ? 228 : 22)
        let markInk: UInt8 = 255
        var pixels = [UInt8](repeating: background, count: laid.width * laid.height)
        if bezelWidth > 0, let bezelLevel {
            let band = min(bezelWidth, min(laid.width, laid.height) / 2)
            fill(&pixels, width: laid.width, height: laid.height, rect: CGRect(x: 0, y: 0, width: laid.width, height: band), value: bezelLevel)
            fill(&pixels, width: laid.width, height: laid.height, rect: CGRect(x: 0, y: laid.height - band, width: laid.width, height: band), value: bezelLevel)
            fill(&pixels, width: laid.width, height: laid.height, rect: CGRect(x: 0, y: 0, width: band, height: laid.height), value: bezelLevel)
            fill(&pixels, width: laid.width, height: laid.height, rect: CGRect(x: laid.width - band, y: 0, width: band, height: laid.height), value: bezelLevel)
        }
        for stroke in laid.strokes where !stroke.opposite {
            fill(&pixels, width: laid.width, height: laid.height, rect: stroke.rect, value: ink)
        }
        for stroke in laid.strokes where stroke.opposite {
            fill(&pixels, width: laid.width, height: laid.height, rect: stroke.rect, value: markInk)
        }
        if falseLowerLeftStemSpeck {
            // One pixel on the lower-left stem scan of a 3. That glyph has
            // no `e`. The point sits in the open glass: below the crossbar,
            // above the bottom bar, and left of the right stem, so it does
            // not join a real stroke.
            let x = padding + stroke + 2
            let y = padding + (cellH * 3) / 4
            if x < laid.width, y < laid.height {
                pixels[y * laid.width + x] = ink
            }
        }
        if glare, let band = laid.rowBands.first {
            let y0 = max(0, band.midY - stroke)
            let y1 = min(laid.height, band.midY + stroke)
            for y in y0..<y1 {
                for x in 0..<laid.width {
                    let index = y * laid.width + x
                    pixels[index] = pixels[index] < 80 ? 176 : 250
                }
            }
        }
        var width = laid.width
        var height = laid.height
        if solidGapWashVolumeOnly {
            let volumeGaps = laid.gaps.filter { gap in
                guard let volume = laid.rowBands.dropFirst().first else { return false }
                return gap.minY >= volume.minY && gap.maxY <= volume.maxY
            }
            paintSolidGapWash(&pixels, width: width, height: height, ink: ink, gaps: volumeGaps)
        }
        if tallHaze {
            paintTallHaze(
                &pixels,
                width: width,
                height: height,
                ink: ink,
                bands: laid.rowBands,
                padding: padding
            )
        }
        if gapGlare {
            paintGapGlare(&pixels, width: width, height: height, bands: laid.rowBands)
        }
        if aboveDigitGlare {
            paintAboveDigitGlare(
                &pixels,
                width: width,
                height: height,
                ink: ink,
                bands: laid.rowBands,
                strokes: laid.strokes
            )
        }
        if leftScratch {
            paintLeftScratch(
                &pixels,
                width: width,
                height: height,
                ink: ink,
                background: background,
                padding: padding,
                bands: laid.rowBands
            )
        }
        if edgeStrip {
            paintEdgeStrip(
                &pixels,
                width: width,
                height: height,
                ink: ink,
                padding: padding,
                bands: laid.rowBands
            )
        }
        if valleyStreak {
            paintValleyStreak(
                &pixels,
                width: width,
                height: height,
                ink: ink,
                padding: padding,
                bands: laid.rowBands
            )
        }
        if abs(tiltDegrees) > 0.01 {
            let turned = rotate(pixels: pixels, width: width, height: height, degrees: tiltDegrees, fill: background)
            pixels = turned.pixels
            width = turned.width
            height = turned.height
        }
        if scale > 1 {
            let grown = scalePixels(pixels, width: width, height: height, factor: scale)
            pixels = grown.pixels
            width = grown.width
            height = grown.height
        }
        if outerMargin > 0 {
            let paddedW = width + outerMargin * 2
            let paddedH = height + outerMargin * 2
            var padded = [UInt8](repeating: background, count: paddedW * paddedH)
            for y in 0..<height {
                for x in 0..<width {
                    padded[(y + outerMargin) * paddedW + (x + outerMargin)] = pixels[y * width + x]
                }
            }
            pixels = padded
            width = paddedW
            height = paddedH
        }
        return image(pixels: pixels, width: width, height: height)
    }

    /// Fill volume-row intra-digit gaps to the full cell height. Column sums
    /// stay high across the bridge, so a valley cut has nothing to find.
    /// Approach D copies price-row digit pitch and force-cuts those slots.
    private static func paintSolidGapWash(
        _ pixels: inout [UInt8],
        width: Int,
        height: Int,
        ink: UInt8,
        gaps: [Gap]
    ) {
        for gap in gaps {
            let x0 = max(0, gap.minX)
            let x1 = min(width, gap.maxX)
            let y0 = max(0, gap.minY)
            let y1 = min(height, gap.maxY)
            guard x1 > x0, y1 > y0 else { continue }
            for y in y0..<y1 {
                for x in x0..<x1 {
                    pixels[y * width + x] = ink
                }
            }
        }
    }

    /// A bright line just above each digit row. A wide threshold window reaches
    /// it and marks the glass. A crop of the row's own ink does not include it.
    private static func paintGapGlare(
        _ pixels: inout [UInt8],
        width: Int,
        height: Int,
        bands: [RowBand]
    ) {
        for band in bands {
            let y = band.minY - 16
            guard y >= 0, y + 2 < height else { continue }
            let x0 = min(width, 8)
            let x1 = max(x0, width - 8)
            for dy in 0..<3 {
                for x in x0..<x1 {
                    pixels[(y + dy) * width + x] = 255
                }
            }
        }
    }

    /// Dense ink in each digit's own columns, sitting just above the top bar
    /// of the first row. The box grows into that glare, so the upper stem
    /// scans leave the glyph. Digits stay separated; a full-width slab would
    /// fuse them. Later rows are left clean — glare in the inter-row gap
    /// would join the bands and hide the digit-box failure.
    private static func paintAboveDigitGlare(
        _ pixels: inout [UInt8],
        width: Int,
        height: Int,
        ink: UInt8,
        bands: [RowBand],
        strokes: [Stroke]
    ) {
        guard let band = bands.first else { return }
        let digitStrokes = strokes.filter { !$0.opposite }
        let glareHeight = max(28, cellH * 2 / 5)
        let y1 = band.minY
        let y0 = max(0, y1 - glareHeight)
        guard y1 > y0 else { return }
        let topBars = digitStrokes.filter { painted in
            let rect = painted.rect
            let minY = Int(rect.minY)
            let barH = Int(rect.height.rounded(.up))
            return minY >= band.minY
                && minY < band.minY + stroke * 2
                && barH <= stroke + 2
                && Int(rect.width) > stroke
        }
        for bar in topBars {
            let rect = bar.rect
            let left = max(0, Int(rect.minX) - stroke)
            let right = min(width, Int(rect.maxX.rounded(.up)) + stroke)
            guard right > left else { continue }
            for y in y0..<y1 {
                for x in left..<right {
                    pixels[y * width + x] = ink
                }
            }
        }
    }

    /// Sparse dark marks above each digit row that keep the ink run open, so
    /// the detected band is taller than the digit cells (price-like height
    /// would be the densest stretch inside that band). Stay over the digit
    /// columns — do not bridge a left scratch across the padding gap.
    private static func paintTallHaze(
        _ pixels: inout [UInt8],
        width: Int,
        height: Int,
        ink: UInt8,
        bands: [RowBand],
        padding: Int = 16
    ) {
        let haze = max(48, cellH / 2)
        for band in bands {
            let top = max(0, band.minY - haze)
            guard top < band.minY else { continue }
            let x0 = min(width, max(padding, 8))
            let x1 = max(x0, width - 8)
            for y in top..<band.minY {
                for x in stride(from: x0, to: x1, by: 11) {
                    pixels[y * width + x] = ink
                    if x + 1 < width { pixels[y * width + x + 1] = ink }
                }
            }
        }
    }

    /// Left scratch inside each digit band, cleared through the row gap so it
    /// is not a bezel edge. A span that starts at x0 includes it; a span that
    /// starts on digit ink does not.
    private static func paintLeftScratch(
        _ pixels: inout [UInt8],
        width: Int,
        height: Int,
        ink: UInt8,
        background: UInt8,
        padding: Int,
        bands: [RowBand]
    ) {
        // Keep the scratch in the left padding with a clear gap before digits.
        let scratchEnd = min(width / 4, max(8, padding / 3))
        let haze = max(48, cellH / 2)
        guard scratchEnd > 4, let first = bands.first, let last = bands.last else { return }
        for band in bands {
            let top = max(0, band.minY - haze)
            for y in top..<band.maxY {
                for x in 2..<scratchEnd {
                    pixels[y * width + x] = ink
                }
            }
        }
        // Keep the gap empty so readingSpan does not treat the strip as edge.
        let gapTop = first.maxY
        let gapBottom = last.minY
        guard gapBottom > gapTop else { return }
        for y in gapTop..<gapBottom {
            for x in 4..<scratchEnd {
                pixels[y * width + x] = background
            }
        }
    }

    /// Vertical ink only in the inter-row valley, in the intra gap after "32"
    /// so it splits the digit field into two runs without sitting under the
    /// period (gapStrip would drop that mark). readingSpan treats the column
    /// as bezel and keeps only the inkiest run (#612). Leave clear rows under
    /// the upper band so hang reach cannot turn a nearby period into a comma.
    private static func paintValleyStreak(
        _ pixels: inout [UInt8],
        width: Int,
        height: Int,
        ink: UInt8,
        padding: Int,
        bands: [RowBand]
    ) {
        guard let first = bands.first, let last = bands.last else { return }
        let gapTop = first.maxY
        let gapBottom = last.minY
        let gap = gapBottom - gapTop
        guard gap > 0 else { return }
        let clear = max(8, gap / 4)
        let y0 = gapTop + clear
        let y1 = gapBottom - clear
        // Edge detection needs more than valley/3 ink pixels in the column.
        guard y1 - y0 > max(4, gap / 3) else { return }
        // End of the second digit cell — before the period between 32 and 88.
        let streakX = padding + 2 * cellW + intra
        let streakEnd = min(width, streakX + max(4, stroke / 2))
        guard streakEnd > streakX else { return }
        for y in y0..<y1 {
            for x in streakX..<streakEnd {
                pixels[y * width + x] = ink
            }
        }
    }

    /// A full-height strip past the strokes, then a short mark that does not
    /// enter the gap. The mark is close enough to be grouped with the digits
    /// unless the strip blocks that jump.
    private static func paintEdgeStrip(
        _ pixels: inout [UInt8],
        width: Int,
        height: Int,
        ink: UInt8,
        padding: Int,
        bands: [RowBand]
    ) {
        guard let first = bands.first, let last = bands.last else { return }
        let contentEnd = width - padding
        let stripX = contentEnd + 24
        let stripEnd = min(width, stripX + 6)
        guard stripEnd > stripX else { return }
        for y in first.minY..<last.maxY {
            for x in stripX..<stripEnd {
                pixels[y * width + x] = ink
            }
        }
        let speckX = stripEnd + 2
        let speckEnd = min(width, speckX + 4)
        guard speckEnd > speckX else { return }
        for band in bands {
            let top = band.minY + max(1, (band.maxY - band.minY) / 5)
            let bottom = min(band.maxY, top + max(4, (band.maxY - band.minY) / 3))
            for y in top..<bottom {
                for x in speckX..<speckEnd {
                    pixels[y * width + x] = ink
                }
            }
        }
    }

    private static func scalePixels(_ pixels: [UInt8], width: Int, height: Int, factor: Int) -> (pixels: [UInt8], width: Int, height: Int) {
        let newW = width * factor
        let newH = height * factor
        var output = [UInt8](repeating: 0, count: newW * newH)
        for y in 0..<newH {
            for x in 0..<newW {
                output[y * newW + x] = pixels[(y / factor) * width + (x / factor)]
            }
        }
        return (output, newW, newH)
    }

    private struct Stroke {
        var rect: CGRect
        var opposite: Bool
    }

    private struct RowBand {
        var minY: Int
        var maxY: Int
        var midY: Int { (minY + maxY) / 2 }
    }

    private struct Gap {
        var minX: Int
        var maxX: Int
        var minY: Int
        var maxY: Int
    }

    private struct Layout {
        var width: Int
        var height: Int
        var strokes: [Stroke]
        var rowBands: [RowBand]
        var gaps: [Gap]
    }

    private static func layout(rows: [[Atom]], padding: Int) -> Layout {
        var strokes: [Stroke] = []
        var bands: [RowBand] = []
        var gaps: [Gap] = []
        var y = padding
        var maxX = padding
        for row in rows {
            var x = padding
            let rowTop = y
            var previousEnd: Int?
            for atom in row {
                switch atom {
                case .gap(let extra):
                    previousEnd = nil
                    x += extra
                case .digit(let pattern):
                    if let end = previousEnd, end < x {
                        gaps.append(Gap(minX: end, maxX: x, minY: rowTop, maxY: rowTop + cellH))
                    }
                    strokes.append(contentsOf: digitStrokes(pattern, x: x, y: y, opposite: false))
                    previousEnd = x + cellW
                    x += cellW + intra
                case .period:
                    if let end = previousEnd, end < x {
                        gaps.append(Gap(minX: end, maxX: x, minY: rowTop, maxY: rowTop + cellH))
                    }
                    strokes.append(Stroke(rect: periodRect(x: x, y: y), opposite: false))
                    previousEnd = x + stroke
                    x += stroke + intra
                case .comma:
                    if let end = previousEnd, end < x {
                        gaps.append(Gap(minX: end, maxX: x, minY: rowTop, maxY: rowTop + cellH))
                    }
                    strokes.append(contentsOf: commaStrokes(x: x, y: y, opposite: false))
                    previousEnd = x + stroke
                    x += stroke + intra
                case .colon:
                    if let end = previousEnd, end < x {
                        gaps.append(Gap(minX: end, maxX: x, minY: rowTop, maxY: rowTop + cellH))
                    }
                    strokes.append(contentsOf: colonStrokes(x: x, y: y))
                    previousEnd = x + stroke
                    x += stroke + intra
                case .hyphen:
                    if let end = previousEnd, end < x {
                        gaps.append(Gap(minX: end, maxX: x, minY: rowTop, maxY: rowTop + cellH))
                    }
                    strokes.append(Stroke(rect: CGRect(x: x, y: y + cellH / 2 - stroke / 2, width: cellW, height: stroke), opposite: false))
                    previousEnd = x + cellW
                    x += cellW + intra
                case .topBar:
                    if let end = previousEnd, end < x {
                        gaps.append(Gap(minX: end, maxX: x, minY: rowTop, maxY: rowTop + cellH))
                    }
                    strokes.append(Stroke(rect: CGRect(x: x, y: y, width: cellW, height: stroke), opposite: false))
                    previousEnd = x + cellW
                    x += cellW + intra
                case .fill(let width, let height):
                    previousEnd = nil
                    strokes.append(Stroke(rect: CGRect(x: x, y: y + max(0, (cellH - height) / 2), width: width, height: height), opposite: false))
                    x += width + intra
                case .oppositePeriod:
                    if let end = previousEnd, end < x {
                        gaps.append(Gap(minX: end, maxX: x, minY: rowTop, maxY: rowTop + cellH))
                    }
                    strokes.append(Stroke(rect: periodRect(x: x, y: y), opposite: true))
                    previousEnd = x + stroke
                    x += stroke + intra
                case .oppositeComma:
                    if let end = previousEnd, end < x {
                        gaps.append(Gap(minX: end, maxX: x, minY: rowTop, maxY: rowTop + cellH))
                    }
                    strokes.append(contentsOf: commaStrokes(x: x, y: y, opposite: true))
                    previousEnd = x + stroke
                    x += stroke + intra
                }
            }
            maxX = max(maxX, x)
            bands.append(RowBand(minY: rowTop, maxY: rowTop + cellH))
            y += cellH + rowGap
        }
        let height = max(padding, y - rowGap + padding)
        let width = max(padding, maxX - intra + padding)
        return Layout(width: max(width, 1), height: max(height, 1), strokes: strokes, rowBands: bands, gaps: gaps)
    }

    private static func isNarrowOne(_ pattern: SevenSegmentPattern) -> Bool {
        pattern == [.b, .c]
    }

    private static func periodRect(x: Int, y: Int) -> CGRect {
        CGRect(x: x, y: y + cellH - stroke, width: stroke, height: stroke)
    }

    private static func commaStrokes(x: Int, y: Int, opposite: Bool) -> [Stroke] {
        [
            Stroke(rect: periodRect(x: x, y: y), opposite: opposite),
            Stroke(rect: CGRect(x: x + stroke / 3, y: y + cellH, width: stroke / 2, height: stroke + 4), opposite: opposite)
        ]
    }

    private static func colonStrokes(x: Int, y: Int) -> [Stroke] {
        [
            Stroke(rect: CGRect(x: x, y: y + cellH / 5, width: stroke, height: stroke), opposite: false),
            Stroke(rect: CGRect(x: x, y: y + cellH * 3 / 5, width: stroke, height: stroke), opposite: false)
        ]
    }

    private static func digitStrokes(_ pattern: SevenSegmentPattern, x: Int, y: Int, opposite: Bool) -> [Stroke] {
        let mid = y + cellH / 2 - stroke / 2
        var rects: [CGRect] = []
        if pattern.contains(.a) { rects.append(CGRect(x: x + stroke, y: y, width: cellW - 2 * stroke, height: stroke)) }
        if pattern.contains(.b) { rects.append(CGRect(x: x + cellW - stroke, y: y + stroke, width: stroke, height: cellH / 2 - stroke)) }
        if pattern.contains(.c) { rects.append(CGRect(x: x + cellW - stroke, y: y + cellH / 2, width: stroke, height: cellH / 2 - stroke)) }
        if pattern.contains(.d) { rects.append(CGRect(x: x + stroke, y: y + cellH - stroke, width: cellW - 2 * stroke, height: stroke)) }
        if pattern.contains(.e) { rects.append(CGRect(x: x, y: y + cellH / 2, width: stroke, height: cellH / 2 - stroke)) }
        if pattern.contains(.f) { rects.append(CGRect(x: x, y: y + stroke, width: stroke, height: cellH / 2 - stroke)) }
        if pattern.contains(.g) { rects.append(CGRect(x: x + stroke, y: mid, width: cellW - 2 * stroke, height: stroke)) }
        // A one is a full cell. The stem is the right edge, not a narrower glyph.
        if isNarrowOne(pattern) {
            rects = [CGRect(x: x + cellW - stroke, y: y, width: stroke, height: cellH)]
        }
        return rects.map { Stroke(rect: $0, opposite: opposite) }
    }

    private static func fill(_ pixels: inout [UInt8], width: Int, height: Int, rect: CGRect, value: UInt8) {
        let x0 = max(0, Int(rect.minX))
        let y0 = max(0, Int(rect.minY))
        let x1 = min(width, Int(rect.maxX.rounded(.up)))
        let y1 = min(height, Int(rect.maxY.rounded(.up)))
        guard x1 > x0, y1 > y0 else { return }
        for y in y0..<y1 {
            for x in x0..<x1 {
                pixels[y * width + x] = value
            }
        }
    }

    private static func image(pixels: [UInt8], width: Int, height: Int) -> CGImage {
        let colorSpace = CGColorSpaceCreateDeviceGray()
        let data = Data(pixels) as CFData
        guard let provider = CGDataProvider(data: data) else {
            fatalError("segment fixture could not wrap pixels")
        }
        guard let image = CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 8,
            bytesPerRow: width,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        ) else {
            fatalError("segment fixture could not build an image")
        }
        return image
    }

    private static func rotate(
        pixels: [UInt8],
        width: Int,
        height: Int,
        degrees: Double,
        fill: UInt8
    ) -> (pixels: [UInt8], width: Int, height: Int) {
        let radians = degrees * Double.pi / 180
        let cosine = cos(radians)
        let sine = sin(radians)
        let centerX = Double(width) / 2
        let centerY = Double(height) / 2
        let corners = [(0.0, 0.0), (Double(width), 0), (0, Double(height)), (Double(width), Double(height))]
        let turned = corners.map { point -> (Double, Double) in
            let dx = point.0 - centerX
            let dy = point.1 - centerY
            return (cosine * dx - sine * dy + centerX, sine * dx + cosine * dy + centerY)
        }
        let minX = turned.map(\.0).min() ?? 0
        let minY = turned.map(\.1).min() ?? 0
        let maxX = turned.map(\.0).max() ?? 0
        let maxY = turned.map(\.1).max() ?? 0
        let newW = max(1, Int(ceil(maxX - minX)))
        let newH = max(1, Int(ceil(maxY - minY)))
        let destCenterX = Double(newW) / 2
        let destCenterY = Double(newH) / 2
        var output = [UInt8](repeating: fill, count: newW * newH)
        for y in 0..<newH {
            for x in 0..<newW {
                let dx = Double(x) - destCenterX
                let dy = Double(y) - destCenterY
                let sourceX = Int((cosine * dx + sine * dy + centerX).rounded())
                let sourceY = Int((-sine * dx + cosine * dy + centerY).rounded())
                guard sourceX >= 0, sourceY >= 0, sourceX < width, sourceY < height else { continue }
                output[y * newW + x] = pixels[sourceY * width + sourceX]
            }
        }
        return (output, newW, newH)
    }
}
