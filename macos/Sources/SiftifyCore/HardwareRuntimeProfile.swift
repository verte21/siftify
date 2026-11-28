import Darwin
import Foundation
import Metal

enum ScanPerformanceMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case quiet
    case balanced
    case fast

    var id: String { rawValue }

    var title: String {
        switch self {
        case .quiet: return "Cool & Quiet"
        case .balanced: return "Balanced"
        case .fast: return "Fast"
        }
    }

    var subtitle: String {
        switch self {
        case .quiet: return "Longer scan, minimal GPU heat and quiet fans"
        case .balanced: return "Steady speed with light thermal pacing"
        case .fast: return "Full Apple Silicon Metal speed, warmest"
        }
    }

    var icon: String {
        switch self {
        case .quiet: return "leaf.fill"
        case .balanced: return "gauge.with.dots.needle.50percent"
        case .fast: return "bolt.fill"
        }
    }

    var batchSize: Int {
        switch self {
        case .quiet: return 256
        case .balanced: return 512
        case .fast: return 1024
        }
    }

    var microBatchSize: Int {
        switch self {
        case .quiet: return 128
        case .balanced: return 256
        case .fast: return 512
        }
    }

    var interInferenceCooldownNanoseconds: UInt64 {
        let info = ProcessInfo.processInfo
        if info.isLowPowerModeEnabled {
            return self == .fast ? 45_000_000 : 160_000_000
        }
        switch (self, info.thermalState) {
        case (.quiet, .nominal):
            return 110_000_000
        case (.quiet, .fair):
            return 160_000_000
        case (.quiet, _):
            return 220_000_000
        case (.balanced, .nominal):
            return 28_000_000
        case (.balanced, .fair):
            return 60_000_000
        case (.balanced, _):
            return 110_000_000
        case (.fast, .nominal):
            return 0
        case (.fast, .fair):
            return 15_000_000
        case (.fast, _):
            return 50_000_000
        }
    }
}

struct HardwareRuntimeProfile: Equatable, Sendable {
    let performanceMode: ScanPerformanceMode
    let performanceCoreCount: Int
    let totalCoreCount: Int
    let physicalMemoryBytes: UInt64
    let metalWorkingSetBytes: UInt64
    let inferenceSlotCount: Int
    let contextTokensPerSlot: Int
    let batchSize: Int
    let microBatchSize: Int
    let extractionWorkerCount: Int
    let engineCpuThreadCount: Int

    var totalContextTokens: Int {
        inferenceSlotCount * contextTokensPerSlot
    }

    var activeExtractionConcurrency: Int {
        if performanceMode == .quiet || Self.isPowerOrThermallyConstrained {
            return 1
        }
        return extractionWorkerCount
    }

    var activeInferenceConcurrency: Int {
        if performanceMode == .quiet || Self.isPowerOrThermallyConstrained {
            return 1
        }
        return inferenceSlotCount
    }

    static var isPowerOrThermallyConstrained: Bool {
        let info = ProcessInfo.processInfo
        if info.isLowPowerModeEnabled {
            return true
        }
        switch info.thermalState {
        case .serious, .critical:
            return true
        default:
            return false
        }
    }

    static func resolve(
        modelSizeBytes: Int64 = 1_700_000_000,
        performanceMode: ScanPerformanceMode = .balanced
    ) -> HardwareRuntimeProfile {
        let totalCores = max(2, readSysctlInt("hw.physicalcpu") ?? ProcessInfo.processInfo.activeProcessorCount)
        let detectedPerfCores = readSysctlInt("hw.perflevel0.physicalcpu") ?? 0
        let performanceCores = detectedPerfCores > 0 ? detectedPerfCores : max(2, totalCores / 2)

        let physicalMem = ProcessInfo.processInfo.physicalMemory
        let fallbackWorkingSet = (physicalMem * 2) / 3
        let rawMetalBudget = MTLCreateSystemDefaultDevice()?.recommendedMaxWorkingSetSize ?? fallbackWorkingSet
        let metalBudget = rawMetalBudget > 0 ? rawMetalBudget : fallbackWorkingSet
        let ramGiB = Double(physicalMem) / 1_073_741_824.0

        let defaultSlots: Int
        let defaultWorkers: Int
        switch performanceMode {
        case .quiet:
            defaultSlots = 1
            defaultWorkers = 1
        case .balanced:
            defaultSlots = 1
            defaultWorkers = 2
        case .fast:
            defaultSlots = (ramGiB >= 20.0 && !isPowerOrThermallyConstrained) ? 2 : 1
            defaultWorkers = ramGiB >= 16.0 ? 3 : 2
        }

        let envSlots = ProcessInfo.processInfo.environment["SIFTIFY_PARALLEL_SLOTS"].flatMap(Int.init)
        let resolvedSlots = min(4, max(1, envSlots ?? defaultSlots))

        let envWorkers = ProcessInfo.processInfo.environment["SIFTIFY_XRAY_WORKERS"].flatMap(Int.init)
        let resolvedWorkers = min(6, max(1, envWorkers ?? defaultWorkers))

        return HardwareRuntimeProfile(
            performanceMode: performanceMode,
            performanceCoreCount: performanceCores,
            totalCoreCount: totalCores,
            physicalMemoryBytes: physicalMem,
            metalWorkingSetBytes: metalBudget,
            inferenceSlotCount: resolvedSlots,
            contextTokensPerSlot: 2048,
            batchSize: performanceMode.batchSize,
            microBatchSize: performanceMode.microBatchSize,
            extractionWorkerCount: resolvedWorkers,
            engineCpuThreadCount: 2
        )
    }

    private static func readSysctlInt(_ name: String) -> Int? {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0, value > 0 else {
            return nil
        }
        return Int(value)
    }
}
