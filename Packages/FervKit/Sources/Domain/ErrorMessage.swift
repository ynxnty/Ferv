import Foundation

/// Explains errors of the Git and GitHub boundaries to the user.
public enum ErrorMessage {
    public static func text(for error: Error, language: Language) -> String {
        let t = { (text: String, vars: [String: CustomStringConvertible]) in I18n.translate(language, text, vars) }
        switch error {
        case let error as GitError:
            switch error {
            case .invalidBranchName(let name): return t("{{branch}} is not a valid branch name.", ["branch": name])
            case .branchExists(let name): return t("The branch {{branch}} already exists.", ["branch": name])
            case .remoteNotFound: return t("No remote of the local clone points to this GitHub repository.", [:])
            case .unsavedWork: return t("The worktree has work that is not saved elsewhere.", [:])
            case .failed(let message): return message
            }
        case let error as GitHubAPIError:
            switch error {
            case .rateLimited: return t("GitHub rate limit reached. Try again later.", [:])
            case .offline: return t("GitHub cannot be reached. Check your network connection.", [:])
            case .notInstalled: return t("GitHub CLI is not installed.", [:])
            case .unauthorized: return t("GitHub authentication failed. Run `gh auth login`.", [:])
            case .notFound: return t("Not found on GitHub.", [:])
            case .server(let message): return message
            }
        default:
            return error.localizedDescription
        }
    }
}
