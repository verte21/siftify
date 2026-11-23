import Foundation

struct ScanPipelineUpdate: Sendable {
    let orderedItems: [ScanItem]
    let completedCount: Int
    let activeFilename: String
    let activePath: String
    let activeClue: String
}

private struct ExtractedFileCandidate: Sendable {
    let index: Int
    let url: URL
    let xray: FileXRayData
}

private actor BoundedExtractionQueue {
    private let urls: [URL]
    private let maxBufferedCount: Int
    private var nextURLIndex: Int = 0
    private var remainingProducers: Int
    private var readyItems: [ExtractedFileCandidate] = []
    private var producerWaiters: [CheckedContinuation<Void, Never>] = []
    private var consumerWaiters: [CheckedContinuation<ExtractedFileCandidate?, Never>] = []
    private var aborted: Bool = false

    init(urls: [URL], producerCount: Int, maxBufferedCount: Int) {
        self.urls = urls
        self.remainingProducers = producerCount
        self.maxBufferedCount = max(2, maxBufferedCount)
    }

    func claimNextURL() -> (index: Int, url: URL)? {
        guard !aborted, nextURLIndex < urls.count else {
            return nil
        }
        let idx = nextURLIndex
        nextURLIndex += 1
        return (idx, urls[idx])
    }

    func enqueue(_ candidate: ExtractedFileCandidate) async {
        guard !aborted else { return }
        if !consumerWaiters.isEmpty {
            let waiter = consumerWaiters.removeFirst()
            waiter.resume(returning: candidate)
            return
        }
        readyItems.append(candidate)
        if readyItems.count >= maxBufferedCount && !aborted {
            await withCheckedContinuation { continuation in
                if aborted || readyItems.count < maxBufferedCount {
                    continuation.resume()
                } else {
                    producerWaiters.append(continuation)
                }
            }
        }
    }

    func dequeue() async -> ExtractedFileCandidate? {
        if aborted {
            return nil
        }
        if !readyItems.isEmpty {
            let item = readyItems.removeFirst()
            if !producerWaiters.isEmpty && readyItems.count < maxBufferedCount {
                let prod = producerWaiters.removeFirst()
                prod.resume()
            }
            return item
        }
        if remainingProducers == 0 {
            return nil
        }
        return await withCheckedContinuation { continuation in
            if aborted || (readyItems.isEmpty && remainingProducers == 0) {
                continuation.resume(returning: nil)
            } else if !readyItems.isEmpty {
                let item = readyItems.removeFirst()
                if !producerWaiters.isEmpty && readyItems.count < maxBufferedCount {
                    let prod = producerWaiters.removeFirst()
                    prod.resume()
                }
                continuation.resume(returning: item)
            } else {
                consumerWaiters.append(continuation)
            }
        }
    }

    func markProducerFinished() {
        remainingProducers = max(0, remainingProducers - 1)
        if remainingProducers == 0 && readyItems.isEmpty {
            let waiters = consumerWaiters
            consumerWaiters.removeAll()
            for waiter in waiters {
                waiter.resume(returning: nil)
            }
        }
    }

    func abort() {
        guard !aborted else { return }
        aborted = true
        readyItems.removeAll()

        let pWaiters = producerWaiters
        producerWaiters.removeAll()
        for waiter in pWaiters {
            waiter.resume()
        }

        let cWaiters = consumerWaiters
        consumerWaiters.removeAll()
        for waiter in cWaiters {
            waiter.resume(returning: nil)
        }
    }
}

private actor ScanProgressAccumulator {
    private var completedByIndex: [(index: Int, item: ScanItem)] = []
    private var activeFilename: String = ""
    private var activePath: String = ""
    private var activeClue: String = ""
    private var hasDirtyProgress: Bool = false
    private var inferenceFinished: Bool = false

    func recordActiveInspecting(url: URL, clue: String) {
        activeFilename = url.lastPathComponent
        activePath = url.path
        activeClue = clue
        hasDirtyProgress = true
    }

    func recordCompleted(index: Int, item: ScanItem) {
        let insertAt = completedByIndex.firstIndex { $0.index > index } ?? completedByIndex.endIndex
        completedByIndex.insert((index, item), at: insertAt)
        hasDirtyProgress = true
    }

    func markInferenceFinished() {
        inferenceFinished = true
        hasDirtyProgress = true
    }

    func consumeUpdateIfNeeded(force: Bool = false) -> (update: ScanPipelineUpdate?, isDone: Bool) {
        guard force || hasDirtyProgress else {
            return (nil, inferenceFinished)
        }
        hasDirtyProgress = false
        let snapshot = ScanPipelineUpdate(
            orderedItems: completedByIndex.map(\.item),
            completedCount: completedByIndex.count,
            activeFilename: activeFilename,
            activePath: activePath,
            activeClue: activeClue
        )
        return (snapshot, inferenceFinished)
    }
}

enum ScanPipelineCoordinator {
    private static func inspectOffCooperativePool(path: String) async -> FileXRayData {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let extracted = FileXRayExtractor.inspect(path: path)
                continuation.resume(returning: extracted)
            }
        }
    }

    static func execute(
        urls: [URL],
        config: TidyConfig,
        wrongCost: Double,
        service: ClassifierService,
        onUpdate: @escaping @MainActor @Sendable (ScanPipelineUpdate) -> Void
    ) async throws {
        guard !urls.isEmpty else { return }

        let profile = service.runtimeProfile
        let extractionWorkers = min(urls.count, max(1, profile.activeExtractionConcurrency))
        let inferenceSlots = min(urls.count, max(1, min(service.inferenceSlotCount, profile.activeInferenceConcurrency)))
        let fallbackTopKey = config.sortedTags.first?.key ?? "documents_notes"

        let queue = BoundedExtractionQueue(
            urls: urls,
            producerCount: extractionWorkers,
            maxBufferedCount: extractionWorkers * 2 + inferenceSlots
        )
        let accumulator = ScanProgressAccumulator()

        try await withTaskCancellationHandler {
            try await withThrowingTaskGroup(of: Void.self) { group in
                group.addTask {
                    while !Task.isCancelled {
                        try? await Task.sleep(nanoseconds: 40_000_000)
                        let (maybeUpdate, isDone) = await accumulator.consumeUpdateIfNeeded()
                        if let update = maybeUpdate {
                            await onUpdate(update)
                        }
                        if isDone {
                            break
                        }
                    }
                }

                for _ in 0..<extractionWorkers {
                    group.addTask {
                        defer {
                            Task { await queue.markProducerFinished() }
                        }
                        while !Task.isCancelled, let claimed = await queue.claimNextURL() {
                            await accumulator.recordActiveInspecting(
                                url: claimed.url,
                                clue: "Looking inside file locally…"
                            )
                            let xray = await inspectOffCooperativePool(path: claimed.url.path)
                            if Task.isCancelled { break }
                            await queue.enqueue(
                                ExtractedFileCandidate(index: claimed.index, url: claimed.url, xray: xray)
                            )
                        }
                    }
                }

                try await withThrowingTaskGroup(of: Void.self) { inferenceGroup in
                    for slotID in 0..<inferenceSlots {
                        inferenceGroup.addTask {
                            while !Task.isCancelled, let candidate = await queue.dequeue() {
                                await accumulator.recordActiveInspecting(
                                    url: candidate.url,
                                    clue: candidate.xray.friendlyClueDescription
                                )
                                do {
                                    let item = try await service.classifyFile(
                                        xray: candidate.xray,
                                        config: config,
                                        wrongCost: wrongCost,
                                        slotID: slotID
                                    )
                                    if Task.isCancelled { break }
                                    await accumulator.recordCompleted(index: candidate.index, item: item)
                                } catch {
                                    if Task.isCancelled || error is CancellationError || !service.isProcessRunning {
                                        throw error
                                    }
                                    let deferredFallback = ScanItem(
                                        xray: candidate.xray,
                                        topKey: fallbackTopKey,
                                        topConfidence: 0.0,
                                        topProbabilities: [:],
                                        subKey: nil,
                                        subConfidence: nil,
                                        subProbabilities: [:],
                                        elapsedMs: 0
                                    )
                                    await accumulator.recordCompleted(index: candidate.index, item: deferredFallback)
                                }
                            }
                        }
                    }
                    do {
                        try await inferenceGroup.waitForAll()
                    } catch {
                        await queue.abort()
                        await accumulator.markInferenceFinished()
                        throw error
                    }
                    await accumulator.markInferenceFinished()
                }

                try await group.waitForAll()
            }

            let (finalUpdate, _) = await accumulator.consumeUpdateIfNeeded(force: true)
            if let finalUpdate {
                await onUpdate(finalUpdate)
            }
        } onCancel: {
            Task {
                await queue.abort()
                await accumulator.markInferenceFinished()
            }
        }
    }
}
