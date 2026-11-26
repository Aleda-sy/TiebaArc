import Foundation

/// Android OfficialProtobufTiebaApi + MixedTiebaApiImpl, all V12 with STOKEN.
enum ForumDetailEndpoints {
    enum Endpoint {
        case introduction, team, levels

        var path: String {
            switch self {
            case .introduction: return "/c/f/forum/getforumdetail"
            case .team: return "/c/f/forum/getBawuInfo"
            case .levels: return "/c/f/forum/getLevelInfo"
            }
        }

        var command: Int {
            switch self {
            case .introduction: return 303021
            case .team: return 301007
            case .levels: return 301005
            }
        }
    }

    static func introduction(client: TiebaAPIClient, forumID: Int64) async throws -> Tieba_RecommendForumInfo {
        try validateID(forumID)
        var data = Tieba_GetForumDetail_GetForumDetailRequestData()
        data.common = CommonRequestBuilder.buildV12(account: client.accountProvider())
        data.forumID = forumID
        var request = Tieba_GetForumDetail_GetForumDetailRequest()
        request.data = data
        let endpoint = Endpoint.introduction
        let response: Tieba_GetForumDetail_GetForumDetailResponse = try await client.request(
            path: endpoint.path, cmd: endpoint.command, requestData: request,
            responseType: Tieba_GetForumDetail_GetForumDetailResponse.self)
        try validateError(response.error)
        guard response.hasData, response.data.hasForumInfo else { throw missing("吧简介") }
        return response.data.forumInfo
    }

    static func team(client: TiebaAPIClient, forumID: Int64) async throws -> Tieba_BawuTeam {
        try validateID(forumID)
        var data = Tieba_GetBawuInfo_GetBawuInfoRequestData()
        data.common = CommonRequestBuilder.buildV12(account: client.accountProvider())
        data.forumID = UInt64(forumID)
        var request = Tieba_GetBawuInfo_GetBawuInfoRequest()
        request.data = data
        let endpoint = Endpoint.team
        let response: Tieba_GetBawuInfo_GetBawuInfoResponse = try await client.request(
            path: endpoint.path, cmd: endpoint.command, requestData: request,
            responseType: Tieba_GetBawuInfo_GetBawuInfoResponse.self)
        return try team(from: response)
    }

    static func levels(client: TiebaAPIClient, forumID: Int64) async throws -> Tieba_GetLevelInfo_GetLevelInfoResponseData {
        try validateID(forumID)
        var data = Tieba_GetLevelInfo_GetLevelInfoRequestData()
        data.common = CommonRequestBuilder.buildV12(account: client.accountProvider())
        data.forumID = UInt64(forumID)
        var request = Tieba_GetLevelInfo_GetLevelInfoRequest()
        request.data = data
        let endpoint = Endpoint.levels
        let response: Tieba_GetLevelInfo_GetLevelInfoResponse = try await client.request(
            path: endpoint.path, cmd: endpoint.command, requestData: request,
            responseType: Tieba_GetLevelInfo_GetLevelInfoResponse.self)
        return try levels(from: response)
    }

    // These two messages carry error at field 2, unlike ProtoCommonResponse.error (field 1).
    static func team(from response: Tieba_GetBawuInfo_GetBawuInfoResponse) throws -> Tieba_BawuTeam {
        try validateError(response.error)
        guard response.hasData else { throw missing("吧务团队") }
        return response.data.bawuTeamInfo
    }

    static func levels(from response: Tieba_GetLevelInfo_GetLevelInfoResponse) throws -> Tieba_GetLevelInfo_GetLevelInfoResponseData {
        try validateError(response.error)
        guard response.hasData else { throw missing("等级头衔") }
        return response.data
    }

    private static func validateID(_ id: Int64) throws {
        guard id > 0 else { throw missing("有效吧 ID") }
    }

    private static func validateError(_ error: Tieba_Error) throws {
        guard error.errorCode == 0 else {
            throw TiebaAPIError.apiError(code: Int(error.errorCode), message: TiebaAPIError.message(from: error))
        }
    }

    private static func missing(_ name: String) -> TiebaAPIError {
        .apiError(code: -1, message: "未获取到\(name)，请重试")
    }
}
