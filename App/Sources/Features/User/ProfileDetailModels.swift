import Foundation

struct UserProfileIdentity: Equatable {
    let uid: Int64
    let name: String
    let portrait: String

    init(uid: Int64, preview: UserPreview? = nil, account: Account? = nil,
         user: Tieba_User? = nil, showBoth: Bool = false) {
        self.uid = uid
        let ownAccount = account.flatMap { Int64($0.uid) == uid && uid > 0 ? $0 : nil }
        let username = Self.first(user?.name, preview?.username)
        let nickname = Self.first(user?.nameShow, preview?.nickname, ownAccount?.name)
        let display = displayAccountName(username: username, nickname: nickname, showBoth: showBoth)
        name = display.isEmpty ? "贴吧用户" : display
        portrait = Self.first(user?.portrait, preview?.portrait, ownAccount?.portrait)
    }

    private static func first(_ values: String?...) -> String {
        values.compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty } ?? ""
    }

    static func validate(_ response: Tieba_Profile_ProfileResponseData, targetUID: Int64) throws {
        guard targetUID > 0, response.hasUser,
              response.user.id == 0 || response.user.id == targetUID,
              response.user.id > 0 || !response.user.name.isEmpty || !response.user.nameShow.isEmpty || !response.user.portrait.isEmpty else {
            throw TiebaAPIError.apiError(code: -1, message: "未获取到有效用户资料，请重试")
        }
    }
}

enum ForumDetailPart: CaseIterable, Hashable {
    case introduction, team, levels
}

enum ForumDetailPresentation {
    static func levels(_ values: [Tieba_LevelInfo]) -> [Tieba_LevelInfo] {
        uniqueItems(values.filter { $0.id > 0 }, existingIDs: [], id: \.id)
            .sorted { $0.id < $1.id }
    }

    static func userRoute(_ user: Tieba_BawuRoleInfoPub) -> AppRoute? {
        guard user.userID > 0 else { return nil }
        return .user(uid: user.userID, preview: UserPreview(username: user.userName,
                                                           nickname: user.nameShow, portrait: user.portrait))
    }
}
