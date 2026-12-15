import Foundation
import Darwin

/// A value snapshot of the completed fetch, including the options in effect at
/// the time of the request. Retry writes this same batch, even after a later
/// failed network check or a preference change.
struct SnapshotExport {
    let articles: [Article]
    let desks: [DeskResult]
    let scanned: Int
    let fetchedAt: String
    let lookback: Double

    static func distributing(_ articles: [Article], among results: [DeskResult]) -> [DeskResult] {
        var byDesk: [Desk: [Article]] = [:]
        for article in articles {
            for desk in article.displayDesks { byDesk[desk, default: []].append(article) }
        }
        return results.map { result in
            // Discard the network cache proposals after commit. Retaining them
            // in published view state keeps a copy of every feed in memory.
            DeskResult(desk: result.desk, articles: byDesk[result.desk, default: []],
                       skippedOld: result.skippedOld, skippedDup: result.skippedDup,
                       sourceErrors: result.sourceErrors, sourceChecks: result.sourceChecks)
        }
    }

    func write(in directory: URL) throws {
        var categories: [String: [[String: Any]]] = Dictionary(uniqueKeysWithValues:
            Desk.allCases.map { ($0.title, []) })
        let wire = articles.map { article in
            let row = article.wire
            let display = row["display_desks"] as? [String] ?? row["desks"] as? [String] ?? [article.desk.rawValue]
            for desk in display.compactMap(Desk.init(rawValue:)) {
                categories[desk.title, default: []].append(row)
            }
            return row
        }
        let payload: [String: Any] = [
            "fetched_at": fetchedAt, "finished_at": fetchedAt, "scanned": scanned,
            "total_articles": articles.count, "coverage": Coverage.summary(desks.flatMap(\.coverageChecks)),
            "desks": desks.map(\.wire), "articles": wire, "lookback_hours": lookback, "categories": categories
        ]
        let archive = try SnapshotWriter.save(payload, in: directory)
        prunePreviousExports(in: directory, keeping: 50, newest: archive)
    }

    private func prunePreviousExports(in folder: URL, keeping count: Int, newest: URL) {
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder,
                  includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles]) else { return }
        let candidates = files.compactMap { url -> (URL, Date)? in
            guard url.lastPathComponent != newest.lastPathComponent, url.pathExtension == "json" else { return nil }
            let parts = url.deletingPathExtension().lastPathComponent.split(separator: "_")
            guard parts.count == 3, parts[0] == "wireshadows", Int(parts[1]) != nil, UUID(uuidString: String(parts[2])) != nil
            else { return nil }
            var info = stat()
            guard lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
                  info.st_uid == getuid(), info.st_nlink == 1 else { return nil }
            return (url, Date(timeIntervalSince1970: TimeInterval(info.st_mtimespec.tv_sec)))
        }.sorted { $0.1 == $1.1 ? $0.0.lastPathComponent > $1.0.lastPathComponent : $0.1 > $1.1 }
        for (file, _) in candidates.dropFirst(max(0, count - 1)) {
            // unlink cannot recursively remove a directory if a path changes.
            _ = unlink(file.path)
        }
    }
}
