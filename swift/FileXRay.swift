import Foundation

@main
enum FileXRayCLI {
    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        var slots = Array<FileXRayData?>(repeating: nil, count: args.count)
        let lock = NSLock()
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = HardwareRuntimeProfile.resolve().activeExtractionConcurrency

        for (idx, path) in args.enumerated() {
            queue.addOperation {
                let item = FileXRayExtractor.inspect(path: path)
                lock.lock()
                slots[idx] = item
                lock.unlock()
            }
        }
        queue.waitUntilAllOperationsAreFinished()

        let results = slots.compactMap { $0 }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        if let data = try? encoder.encode(results), let json = String(data: data, encoding: .utf8) {
            print(json)
        } else {
            print("[]")
        }
    }
}
