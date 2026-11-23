import Darwin
import Foundation
import Metal

struct HardwareRuntimeProfile: Equatable, Sendable {
    let performanceCoreCount: Int
    let totalCoreCount: Int
    let physicalMemoryBytes: UInt64
    let metalWorkingSetBytes: UInt64
    let inferenceSlotCount: Int
    let contextTokensPerSlot: Int
    let extractionWorkerCount: Int
    let engineCpuThreadCount: Int

    var totalContextTokens: Int {
        inferenceSlotCount * contextTokensPerSlot
    }

    var activeExtractionConcurrency: Int {
        Self.isPowerOrThermallyConstrained ? min(2, extractionWorkerCount) : extractionWorkerCount
    }

    var activeInferenceConcurrency: Int {
        Self.isPowerOrThermallyConstrained ? 1 : inferenceSlotCount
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

    static func resolve(modelSizeBytes: Int64 = 1_700_000_000) -> HardwareRuntimeProfile {
        let totalCores = max(2, readSysctlInt("hw.physicalcpu") ?? ProcessInfo.processInfo.activeProcessorCount)
        let detectedPerfCores = readSysctlInt("hw.perflevel0.physicalcpu") ?? 0
        let performanceCores = detectedPerfCores > 0 ? detectedPerfCores : max(2, totalCores / 2)

        let physicalMem = ProcessInfo.processInfo.physicalMemory
        let fallbackWorkingSet = (physicalMem * 2) / 3
        let rawMetalBudget = MTLCreateSystemDefaultDevice()?.recommendedMaxWorkingSetSize ?? fallbackWorkingSet
        let metalBudget = rawMetalBudget > 0 ? rawMetalBudget : fallbackWorkingSet

        let clampedModelBytes = UInt64(max(50_000_000, modelSizeBytes))
        let headroomBytes = metalBudget > clampedModelBytes ? (metalBudget - clampedModelBytes) : 0
        let headroomGiB = Double(headroomBytes) / 1_073_741_824.0
        let ramGiB = Double(physicalMem) / 1_073_741_824.0

        let computedSlots: Int
        if isPowerOrThermallyConstrained || headroomGiB < 2.5 || ramGiB < 11.0 {
            computedSlots = 1
        } else if ramGiB <= 56.0 || performanceCores < 12 {
            computedSlots = 2
        } else {
            computedSlots = 3
        }

        let envSlots = ProcessInfo.processInfo.environment["SIFTIFY_PARALLEL_SLOTS"].flatMap(Int.init)
        let resolvedSlots = min(6, max(1, envSlots ?? computedSlots))

        let computedWorkers: Int
        if isPowerOrThermallyConstrained || ramGiB < 7.5 {
            computedWorkers = 2
        } else if ramGiB <= 12.5 {
            computedWorkers = 3
        } else {
            computedWorkers = min(10, max(4, performanceCores - 2))
        }

        let envWorkers = ProcessInfo.processInfo.environment["SIFTIFY_XRAY_WORKERS"].flatMap(Int.init)
        let resolvedWorkers = min(12, max(1, envWorkers ?? computedWorkers))

        let engineThreads = min(4, max(2, performanceCores / 2))

        return HardwareRuntimeProfile(
            performanceCoreCount: performanceCores,
            totalCoreCount: totalCores,
            physicalMemoryBytes: physicalMem,
            metalWorkingSetBytes: metalBudget,
            inferenceSlotCount: resolvedSlots,
            contextTokensPerSlot: 4096,
            extractionWorkerCount: resolvedWorkers,
            engineCpuThreadCount: engineThreads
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
