import Foundation

/// Computes a fast (< 2 ms) metadata fingerprint across common AI coding agent log directories
/// so TokenBar skips spawning external collector processes completely when nothing changed.
public struct DirectoryChangeDetector: Sendable {
    public let watchedRoots: [String]

    public init(watchedRoots: [String] = DirectoryChangeDetector.defaultWatchedRoots()) {
        self.watchedRoots = watchedRoots
    }

    public static func defaultWatchedRoots() -> [String] {
        let home = NSHomeDirectory()
        return [
            "\(home)/.claude/projects",
            "\(home)/.codex/sessions",
            "\(home)/.local/share/opencode",
            "\(home)/.config/opencode",
            "\(home)/.gemini",
            "\(home)/.gemini/antigravity",
            "\(home)/.pi",
            "\(home)/.cline",
            "\(home)/.kiro",
            "\(home)/.cursor",
            "\(home)/.hermes",
            "\(home)/.kilo",
            "\(home)/.zcode",
            "\(home)/.dsh",
            "\(home)/.local/share/dsh",
            "\(home)/.amp",
            "\(home)/.config/goose",
            "\(home)/.local/share/goose",
            "\(home)/.copilot",
            "\(home)/.qwen",
            "\(home)/.openclaw"
        ]
    }

    /// Scans root directories and up to 2 levels of subdirectories using only `stat` mtime/size.
    /// Returns a compact fingerprint string that changes whenever new/updated log files appear.
    public func computeFingerprint() -> String {
        let fm = FileManager.default
        var hasher = Hasher()
        var newestMtime: TimeInterval = 0
        var checkedCount = 0

        for root in watchedRoots {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: root, isDirectory: &isDir), isDir.boolValue else {
                continue
            }
            inspectDirectory(
                URL(fileURLWithPath: root),
                depth: 0,
                maxDepth: 2,
                fm: fm,
                hasher: &hasher,
                newestMtime: &newestMtime,
                checkedCount: &checkedCount
            )
        }

        let hashVal = hasher.finalize()
        return "\(checkedCount)|\(Int64(newestMtime * 1000))|\(hashVal)"
    }

    private func inspectDirectory(
        _ url: URL,
        depth: Int,
        maxDepth: Int,
        fm: FileManager,
        hasher: inout Hasher,
        newestMtime: inout TimeInterval,
        checkedCount: inout Int
    ) {
        if let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]) {
            if let mtime = values.contentModificationDate?.timeIntervalSince1970 {
                newestMtime = max(newestMtime, mtime)
                hasher.combine(url.path)
                hasher.combine(Int64(mtime * 1000))
                checkedCount += 1
            }
        }

        guard depth < maxDepth else { return }
        guard let children = try? fm.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        // Only descend into the most recently modified subdirectories to keep stat count bounded.
        var subdirs: [(URL, TimeInterval)] = []
        for child in children {
            guard let vals = try? child.resourceValues(forKeys: [.isDirectoryKey, .contentModificationDateKey, .fileSizeKey]) else {
                continue
            }
            let mtime = vals.contentModificationDate?.timeIntervalSince1970 ?? 0
            let size = vals.fileSize ?? 0
            newestMtime = max(newestMtime, mtime)
            hasher.combine(child.lastPathComponent)
            hasher.combine(Int64(mtime * 1000))
            hasher.combine(size)
            checkedCount += 1

            if vals.isDirectory == true {
                subdirs.append((child, mtime))
            }
        }

        let topSubdirs = subdirs.sorted { $0.1 > $1.1 }.prefix(6)
        for (subdir, _) in topSubdirs {
            inspectDirectory(
                subdir,
                depth: depth + 1,
                maxDepth: maxDepth,
                fm: fm,
                hasher: &hasher,
                newestMtime: &newestMtime,
                checkedCount: &checkedCount
            )
        }
    }
}
