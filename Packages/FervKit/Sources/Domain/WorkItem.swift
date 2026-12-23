import CryptoKit
import Foundation

/// Whether a work item is an issue or a pull request.
public enum WorkItemKind: String, Codable, Sendable, CaseIterable {
    case issue
    case pullRequest
}

/// The GitHub state of a work item. Pull requests can also be merged.
public enum WorkItemState: String, Codable, Sendable {
    case open
    case closed
    case merged

    public var isOpen: Bool { self == .open }
}

/// The aggregate CI state of a pull request's head commit.
public enum WorkItemCIStatus: String, Codable, Sendable {
    case none
    case passed
    case failed
    case running
}

public struct WorkItemLabel: Codable, Hashable, Sendable {
    public let name: String
    public let color: String?

    public init(name: String, color: String? = nil) {
        self.name = name
        self.color = color
    }
}

public struct WorkItemPerson: Codable, Hashable, Sendable {
    public let login: String

    public init(login: String) {
        self.login = login
    }

    /// Short label for avatars, derived from the GitHub login.
    public var initials: String {
        let parts = login.split(whereSeparator: { $0 == "-" || $0 == "_" || $0 == "." || $0 == " " })
        let letters: String
        if parts.count >= 2 {
            letters = String(parts[0].prefix(1)) + String(parts[1].prefix(1))
        } else {
            letters = String(login.prefix(2))
        }
        return letters.uppercased()
    }
}

/// A reference to another issue or pull request, tracked by repository and number.
public struct WorkItemReference: Codable, Hashable, Sendable, Identifiable {
    public let repository: String
    public let number: Int
    public let title: String?

    public init(repository: String, number: Int, title: String? = nil) {
        self.repository = repository
        self.number = number
        self.title = title
    }

    public var id: String { "\(repository.lowercased())#\(number)" }
    public var displayText: String { "#\(number)" }
}

/// The light-weight representation used in lists and cached summaries.
public struct WorkItemSummary: Codable, Equatable, Sendable, Identifiable {
    public let id: WorkItemID
    public let kind: WorkItemKind
    public let title: String
    public let state: WorkItemState
    public let author: String
    public let labels: [WorkItemLabel]
    public let updatedAt: Date
    public let commentCount: Int
    public let sourceBranch: String?
    public let targetBranch: String?
    /// Reviewers of an open pull request.
    public let reviewers: [WorkItemReviewer]

    public init(
        id: WorkItemID,
        kind: WorkItemKind,
        title: String,
        state: WorkItemState,
        author: String,
        labels: [WorkItemLabel] = [],
        updatedAt: Date,
        commentCount: Int = 0,
        sourceBranch: String? = nil,
        targetBranch: String? = nil,
        reviewers: [WorkItemReviewer] = []
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.state = state
        self.author = author
        self.labels = labels
        self.updatedAt = updatedAt
        self.commentCount = commentCount
        self.sourceBranch = sourceBranch
        self.targetBranch = targetBranch
        self.reviewers = reviewers
    }
}

public struct WorkItemComment: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let author: String
    public let body: String
    public let createdAt: Date
    /// The code a review comment refers to, such as `src/auth.ts:12`.
    public let location: String?

    public init(id: String, author: String, body: String, createdAt: Date, location: String? = nil) {
        self.id = id
        self.author = author
        self.body = body
        self.createdAt = createdAt
        self.location = location
    }
}

/// One CI check on a pull request's head commit.
public struct WorkItemCheck: Codable, Equatable, Sendable {
    public let name: String
    public let status: WorkItemCIStatus
    public let url: String?

    public init(name: String, status: WorkItemCIStatus, url: String? = nil) {
        self.name = name
        self.status = status
        self.url = url
    }
}

public enum WorkItemReviewVerdict: String, Codable, Sendable {
    case approved
    case changesRequested
    /// Asked for a review that has not been given yet.
    case pending
    /// Reviewed without approving or requesting changes.
    case commented
}

public struct WorkItemReviewer: Codable, Equatable, Sendable, Identifiable {
    public let login: String
    public let verdict: WorkItemReviewVerdict

    public init(login: String, verdict: WorkItemReviewVerdict) {
        self.login = login
        self.verdict = verdict
    }

    public var id: String { login }
}

public struct WorkItemCommit: Codable, Equatable, Sendable, Identifiable {
    public let sha: String
    public let message: String
    public let author: String
    public let date: Date

    public init(sha: String, message: String, author: String, date: Date) {
        self.sha = sha
        self.message = message
        self.author = author
        self.date = date
    }

    public var id: String { sha }
    public var shortSHA: String { String(sha.prefix(7)) }
    public var summary: String { message.split(whereSeparator: \.isNewline).first.map(String.init) ?? message }
}

public struct WorkItemFileDiff: Codable, Equatable, Sendable, Identifiable {
    public let path: String
    public let additions: Int
    public let deletions: Int
    /// Unified diff patch. GitHub omits it for binary and very large files.
    public let patch: String?

    public init(path: String, additions: Int, deletions: Int, patch: String?) {
        self.path = path
        self.additions = additions
        self.deletions = deletions
        self.patch = patch
    }

    public var id: String { path }

    /// GitHub's page for this file in a pull request.
    public func url(pullRequestURL: String) -> URL? {
        let digest = SHA256.hash(data: Data(path.utf8)).map { String(format: "%02x", $0) }.joined()
        return URL(string: "\(pullRequestURL)/files#diff-\(digest)")
    }
}

/// The complete details shown when a work item is opened.
public struct WorkItemDetail: Codable, Equatable, Sendable, Identifiable {
    public let id: WorkItemID
    public let kind: WorkItemKind
    public let title: String
    public let state: WorkItemState
    public let author: String
    public let body: String
    public let createdAt: Date
    public let updatedAt: Date
    public let labels: [WorkItemLabel]
    public let assignees: [WorkItemPerson]
    public let milestone: String?
    public let linkedItems: [WorkItemReference]
    public let comments: [WorkItemComment]
    public let sourceBranch: String?
    public let targetBranch: String?
    /// Whether a pull request's branch belongs to another repository.
    public let isFromFork: Bool
    /// The latest commit of a pull request. `commits` can be incomplete for very long ones.
    public let headSHA: String?
    public let url: String
    public let checks: [WorkItemCheck]
    public let reviewers: [WorkItemReviewer]
    public let commits: [WorkItemCommit]
    public let files: [WorkItemFileDiff]

    public init(
        id: WorkItemID,
        kind: WorkItemKind,
        title: String,
        state: WorkItemState,
        author: String,
        body: String = "",
        createdAt: Date,
        updatedAt: Date,
        labels: [WorkItemLabel] = [],
        assignees: [WorkItemPerson] = [],
        milestone: String? = nil,
        linkedItems: [WorkItemReference] = [],
        comments: [WorkItemComment] = [],
        sourceBranch: String? = nil,
        targetBranch: String? = nil,
        isFromFork: Bool = false,
        headSHA: String? = nil,
        url: String = "",
        checks: [WorkItemCheck] = [],
        reviewers: [WorkItemReviewer] = [],
        commits: [WorkItemCommit] = [],
        files: [WorkItemFileDiff] = []
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.state = state
        self.author = author
        self.body = body
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.labels = labels
        self.assignees = assignees
        self.milestone = milestone
        self.linkedItems = linkedItems
        self.comments = comments
        self.sourceBranch = sourceBranch
        self.targetBranch = targetBranch
        self.isFromFork = isFromFork
        self.headSHA = headSHA
        self.url = url
        self.checks = checks
        self.reviewers = reviewers
        self.commits = commits
        self.files = files
    }

    /// The checks combined: a failure outweighs a running check.
    public var ciStatus: WorkItemCIStatus {
        for status in [WorkItemCIStatus.failed, .running, .passed] where checks.contains(where: { $0.status == status }) {
            return status
        }
        return .none
    }

    public var summary: WorkItemSummary {
        WorkItemSummary(
            id: id,
            kind: kind,
            title: title,
            state: state,
            author: author,
            labels: labels,
            updatedAt: updatedAt,
            commentCount: comments.count,
            sourceBranch: sourceBranch,
            targetBranch: targetBranch,
            reviewers: state.isOpen ? reviewers : []
        )
    }
}

/// A line rendered in a pull request's file diff.
public struct WorkItemDiffLine: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case hunk
        case context
        case addition
        case deletion
    }

    public let kind: Kind
    public let oldLineNumber: Int?
    public let newLineNumber: Int?
    public let content: String

    public init(kind: Kind, oldLineNumber: Int?, newLineNumber: Int?, content: String) {
        self.kind = kind
        self.oldLineNumber = oldLineNumber
        self.newLineNumber = newLineNumber
        self.content = content
    }
}

/// Turns a unified diff patch from GitHub into numbered lines.
public enum WorkItemDiffParser {
    public static func lines(from patch: String) -> [WorkItemDiffLine] {
        var result: [WorkItemDiffLine] = []
        var oldNumber: Int?
        var newNumber: Int?
        let rawLines = patch.components(separatedBy: "\n")

        for (index, raw) in rawLines.enumerated() {
            // A trailing newline produces one empty component that is not a diff line.
            if index == rawLines.count - 1 && raw.isEmpty { continue }

            if raw.hasPrefix("@@") {
                let numbers = hunkStartNumbers(raw)
                oldNumber = numbers.old
                newNumber = numbers.new
                result.append(WorkItemDiffLine(kind: .hunk, oldLineNumber: nil, newLineNumber: nil, content: raw))
                continue
            }

            let prefix = raw.first
            let content = prefix == nil ? raw : String(raw.dropFirst())
            switch prefix {
            case "+":
                result.append(WorkItemDiffLine(kind: .addition, oldLineNumber: nil, newLineNumber: newNumber, content: content))
                newNumber = newNumber.map { $0 + 1 }
            case "-":
                result.append(WorkItemDiffLine(kind: .deletion, oldLineNumber: oldNumber, newLineNumber: nil, content: content))
                oldNumber = oldNumber.map { $0 + 1 }
            case "\\":
                result.append(WorkItemDiffLine(kind: .context, oldLineNumber: nil, newLineNumber: nil, content: raw))
            default:
                result.append(WorkItemDiffLine(kind: .context, oldLineNumber: oldNumber, newLineNumber: newNumber, content: prefix == " " ? content : raw))
                oldNumber = oldNumber.map { $0 + 1 }
                newNumber = newNumber.map { $0 + 1 }
            }
        }
        return result
    }

    private static func hunkStartNumbers(_ header: String) -> (old: Int?, new: Int?) {
        let parts = header.split(separator: " ")
        guard let oldPart = parts.first(where: { $0.hasPrefix("-") }),
              let newPart = parts.first(where: { $0.hasPrefix("+") })
        else { return (nil, nil) }
        let oldStart = oldPart.dropFirst().split(separator: ",").first.flatMap { Int($0) }
        let newStart = newPart.dropFirst().split(separator: ",").first.flatMap { Int($0) }
        return (oldStart, newStart)
    }
}
