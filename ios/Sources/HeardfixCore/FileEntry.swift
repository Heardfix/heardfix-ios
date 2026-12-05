import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// A JSON file of the state kept on the device, written whole through a
/// `.tmp` file then renamed, so that a reader never sees half of it.
enum FileEntry {
    static func write(_ entry: JSONValue, named fileName: String, in folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let destination = folder.appendingPathComponent(fileName)
        let temporary = folder.appendingPathComponent(fileName + ".tmp")
        try entry.encoded().write(to: temporary)
        // rename(2) replaces the destination at once, where FileManager fails
        // on an existing file.
        guard rename(temporary.path, destination.path) == 0 else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: destination.path])
        }
    }

    /// Nil when the file is missing or is not JSON.
    static func read(named fileName: String, in folder: URL) -> JSONValue? {
        read(folder.appendingPathComponent(fileName))
    }

    static func read(_ file: URL) -> JSONValue? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONValue.decode(data)
    }
}
