import Foundation
import Testing

@testable import TaerKit

private let referenceNow = Date(timeIntervalSince1970: 1_800_000_000)
private let secondsPerDay: TimeInterval = 86_400

private func makeFacts(
    name: String = "file.pdf",
    modifiedDaysAgo: Double = 40,
    openedDaysAgo: Double? = nil,
    size: Int64 = 1_000,
    isUploaded: Bool = true,
    hasLocalCopy: Bool = true,
    isPinned: Bool = false
) -> FileFacts {
    FileFacts(
        url: URL(fileURLWithPath: "/cloud/\(name)"),
        modified: referenceNow.addingTimeInterval(-modifiedDaysAgo * secondsPerDay),
        lastUsed: openedDaysAgo.map { referenceNow.addingTimeInterval(-$0 * secondsPerDay) },
        size: size,
        isUploaded: isUploaded,
        hasLocalCopy: hasLocalCopy,
        isPinned: isPinned
    )
}

@Test func untouchedUploadedFileIsEligible() {
    let facts = makeFacts(modifiedDaysAgo: 40)
    #expect(SelectionPolicy.ineligibility(for: facts, now: referenceNow, retentionDays: 30) == nil)

    let plan = SelectionPolicy.plan(facts: [facts], now: referenceNow, retentionDays: 30)
    #expect(plan.candidates.count == 1)
    #expect(plan.skipped.total == 0)
}

@Test func everyIneligibilityReasonIsReportedInPriorityOrder() {
    let cutoff = SelectionPolicy.cutoff(now: referenceNow, retentionDays: 30)

    #expect(
        SelectionPolicy.ineligibility(
            for: makeFacts(modifiedDaysAgo: 10),
            now: referenceNow,
            retentionDays: 30
        ) == .modifiedRecently
    )
    #expect(
        SelectionPolicy.ineligibility(
            for: makeFacts(modifiedDaysAgo: 40, openedDaysAgo: 5),
            now: referenceNow,
            retentionDays: 30
        ) == .openedRecently
    )
    #expect(
        SelectionPolicy.ineligibility(
            for: makeFacts(modifiedDaysAgo: 40, isPinned: true),
            now: referenceNow,
            retentionDays: 30
        ) == .pinned
    )
    #expect(
        SelectionPolicy.ineligibility(
            for: makeFacts(modifiedDaysAgo: 40, isUploaded: false),
            now: referenceNow,
            retentionDays: 30
        ) == .notUploaded
    )
    #expect(
        SelectionPolicy.ineligibility(
            for: makeFacts(modifiedDaysAgo: 40, hasLocalCopy: false),
            now: referenceNow,
            retentionDays: 30
        ) == .alreadyInCloud
    )

    let modifiedExactlyAtCutoff = makeFacts(modifiedDaysAgo: 30)
    #expect(modifiedExactlyAtCutoff.modified == cutoff)
    #expect(
        SelectionPolicy.ineligibility(
            for: modifiedExactlyAtCutoff,
            now: referenceNow,
            retentionDays: 30
        ) == .modifiedRecently
    )
}

@Test func openedExactlyAtCutoffCountsAsRecent() {
    let facts = makeFacts(modifiedDaysAgo: 100, openedDaysAgo: 30)
    #expect(
        SelectionPolicy.ineligibility(for: facts, now: referenceNow, retentionDays: 30)
            == .openedRecently
    )
}

@Test func skippedCountsAddUp() {
    let facts = [
        makeFacts(name: "recent", modifiedDaysAgo: 1),
        makeFacts(name: "opened", modifiedDaysAgo: 40, openedDaysAgo: 2),
        makeFacts(name: "pinned", modifiedDaysAgo: 40, isPinned: true),
        makeFacts(name: "uploading", modifiedDaysAgo: 40, isUploaded: false),
        makeFacts(name: "cloud", modifiedDaysAgo: 40, hasLocalCopy: false),
        makeFacts(name: "eligible", modifiedDaysAgo: 40),
    ]
    let plan = SelectionPolicy.plan(facts: facts, now: referenceNow, retentionDays: 30)
    #expect(plan.candidates.map(\.url.lastPathComponent) == ["eligible"])
    #expect(plan.skipped.modifiedRecently == 1)
    #expect(plan.skipped.openedRecently == 1)
    #expect(plan.skipped.pinned == 1)
    #expect(plan.skipped.notUploaded == 1)
    #expect(plan.skipped.alreadyInCloud == 1)
    #expect(plan.skipped.total == 5)
}

@Test func touchedIsTheLaterOfModifiedAndOpened() {
    let openedLater = makeFacts(modifiedDaysAgo: 100, openedDaysAgo: 40)
    let modifiedLater = makeFacts(modifiedDaysAgo: 40, openedDaysAgo: 100)
    let neverOpened = makeFacts(modifiedDaysAgo: 40)

    #expect(
        SelectionPolicy.touched(modified: openedLater.modified, lastUsed: openedLater.lastUsed)
            == referenceNow.addingTimeInterval(-40 * secondsPerDay)
    )
    #expect(
        SelectionPolicy.touched(modified: modifiedLater.modified, lastUsed: modifiedLater.lastUsed)
            == referenceNow.addingTimeInterval(-40 * secondsPerDay)
    )
    #expect(
        SelectionPolicy.touched(modified: neverOpened.modified, lastUsed: nil)
            == neverOpened.modified
    )
}

@Test func oldestFirstSortsByTouchedThenPath() {
    let candidates = [
        Candidate(
            url: URL(fileURLWithPath: "/cloud/b"),
            touched: referenceNow.addingTimeInterval(-10 * secondsPerDay),
            size: 1
        ),
        Candidate(
            url: URL(fileURLWithPath: "/cloud/a"),
            touched: referenceNow.addingTimeInterval(-10 * secondsPerDay),
            size: 1
        ),
        Candidate(
            url: URL(fileURLWithPath: "/cloud/old"),
            touched: referenceNow.addingTimeInterval(-100 * secondsPerDay),
            size: 1
        ),
    ]

    let ordered = SelectionPolicy.oldestFirst(candidates)
    #expect(ordered.map(\.url.lastPathComponent) == ["old", "a", "b"])
}

@Test func planUsesTouchedForOrdering() {
    let facts = [
        makeFacts(name: "newest", modifiedDaysAgo: 200, openedDaysAgo: 31),
        makeFacts(name: "oldest", modifiedDaysAgo: 500),
        makeFacts(name: "middle", modifiedDaysAgo: 100, openedDaysAgo: 60),
    ]
    let plan = SelectionPolicy.plan(facts: facts, now: referenceNow, retentionDays: 30)
    #expect(plan.candidates.map(\.url.lastPathComponent) == ["oldest", "middle", "newest"])
}
