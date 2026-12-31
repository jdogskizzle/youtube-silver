import Foundation

enum FeedSource: Hashable {
    case home, subscriptions, history
    case channel(String)
    case search(String)
}

extension YouTubePage {
    func feed(_ source: FeedSource, continuation: String? = nil) async throws -> FeedPage {
        let endpoint: String
        var body: [String: Any]
        switch source {
        case .home: (endpoint, body) = ("browse", ["browseId": "FEwhat_to_watch"])
        case .subscriptions: (endpoint, body) = ("browse", ["browseId": "FEsubscriptions"])
        case .history: (endpoint, body) = ("browse", ["browseId": "FEhistory"])
        case .channel(let id):
            // The parameter selects the channel's Videos tab.
            (endpoint, body) = ("browse", ["browseId": id, "params": "EgZ2aWRlb3PyBgQKAjoA"])
        case .search(let query): (endpoint, body) = ("search", ["query": query])
        }
        if let continuation = continuation { body = ["continuation": continuation] }
        return Parser.feed(try await request(endpoint, body))
    }

    func accountList() async throws -> [Account] {
        Parser.accounts(try await request("account/accounts_list", [
            "requestType": "ACCOUNTS_LIST_REQUEST_TYPE_CHANNEL_SWITCHER",
            "callCircumstance": "SWITCHING_USERS_FULL",
        ]))
    }

    func watchInfo(_ id: String) async throws -> WatchInfo {
        Parser.watch(try await request("next", ["videoId": id]))
    }
}
