import Foundation

extension SignInQuestion {
    struct Choice {
        let title: String
        let answer: SignInAnswer
    }

    var title: String {
        switch self {
        case .sameServer: return String(localized: "Same Server as Before?")
        case .whichAccount: return String(localized: "Which Account Is This?")
        case .ownsSaves: return String(localized: "Are These Your Saves?")
        }
    }

    var message: String {
        switch self {
        case .sameServer(_, let previousURL):
            return String(localized: """
            You were signed in to \(previousURL). If this is the same server at a new address, \
            your downloads and saves carry over. For a different server they are kept apart, \
            and they come back when you sign in to the old one again.
            """)
        case .whichAccount:
            return String(localized: """
            The server did not say who is signed in. Saves are kept apart per account, \
            so pick the one you signed in with.
            """)
        case .ownsSaves(let username):
            let account = username.map { String(localized: "\"\($0)\"") } ?? String(localized: "this account")
            return String(localized: """
            Saves are now kept apart per account, and this device has some from before. \
            If they belong to \(account), they stay with it. \
            Otherwise they are left untouched and are not synced.
            """)
        }
    }

    var choices: [Choice] {
        switch self {
        case .sameServer:
            return [
                Choice(title: String(localized: "Same Server"), answer: .sameServer(true)),
                Choice(title: String(localized: "Different Server"), answer: .sameServer(false))
            ]
        case .whichAccount(let accounts):
            return accounts.map { Choice(title: $0.username, answer: .account(id: $0.id)) }
                + [Choice(title: String(localized: "Another Account"), answer: .account(id: nil))]
        case .ownsSaves:
            return [
                Choice(title: String(localized: "Yes, They Are Mine"), answer: .ownsSaves(true)),
                Choice(title: String(localized: "No"), answer: .ownsSaves(false))
            ]
        }
    }
}
