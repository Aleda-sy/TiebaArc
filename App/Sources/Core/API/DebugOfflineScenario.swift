#if DEBUG
import Foundation
import UIKit
import SwiftProtobuf
import os

/// Opt-in, entirely offline data for exercising the production navigation and decoders.
enum DebugOfflineScenario {
    private static let signScenario = true
    static let releaseExclusionMarker = "TiebaArc-P41-OFFLINE-ONLY"
    static let account = Account(uid: "340034", name: "林间来信",
                                 portrait: imageURL("avatar"),
                                 bduss: signScenario ? "p41-offline-bduss" : "",
                                 stoken: signScenario ? "p41-offline-stoken" : "",
                                 tbs: signScenario ? "p41-offline-tbs" : "",
                                 zid: "", cookie: "")
    static let forumNames = [
        "Swift开发", "摄影日常", "桌面改造", "开源软件", "咖啡笔记", "单车通勤",
        "书影音记", "极简美学", "城市散步", "植物观察", "周末烘焙", "独立游戏",
        "胶片相机", "居家收纳", "露营手帐", "音乐分享",
    ]
    static let threadTitles = [
        "把一周的零碎灵感整理成了一个小工具",
        "傍晚的光落在旧街区，刚好带了相机",
        "周末重新布置了桌面，终于留出一块空白",
        "最近在用的几款轻量开源应用",
        "手冲参数记录：浅烘豆的甜感怎么更明显",
        "通勤路线多绕两公里，风景意外地好",
        "读完这本书，记下三个想慢慢实践的习惯",
        "给房间减掉一点颜色之后，反而更放松了",
        "下班后沿河走了半小时，顺手记下路线",
        "阳台的新叶冒出来了，今天的光线也很好",
        "第一次做恰巴塔，外壳比想象中脆",
        "最近玩到一款节奏很舒服的独立游戏",
        "一卷过期胶片的意外颜色",
        "用十分钟把玄关整理清楚了",
        "轻装露营清单：这次少带了不少东西",
        "循环播放的三首歌，适合慢慢收尾一天",
    ]
    static let threadSummaries = [
        "把重复的步骤收进快捷指令里，周末再补上使用说明。",
        "没有刻意找机位，只沿着熟悉的路慢慢走了一圈。",
        "留下常用的东西，把不常用的收进抽屉，桌面清爽很多。",
        "偏爱启动快、干扰少的工具，这里整理了自己的使用感受。",
        "水温略降、注水放慢后，果香更干净，尾韵也柔和不少。",
        "路过一段安静的绿道，骑行体验比主路轻松很多。",
        "记下几个能放进日常的小想法，不追求一次全部做到。",
        "木色和白墙留得多一点，植物就成了刚好的点缀。",
        "天气转凉后河边很安静，适合把脑子里的事情理一理。",
        "新叶比上周大了一圈，最近只是规律浇水，没有额外折腾。",
        "面团发酵时间比预想久，切开后组织倒是很松软。",
        "玩法简单但很耐玩，适合睡前来一小局。",
        "颜色偏暖，颗粒也柔和，反而挺喜欢这次的偏差。",
        "只把钥匙、包和常穿的鞋留下，出门终于不用找东西。",
        "轻量化不等于少带必需品，这份清单是几次之后留下来的。",
        "三首歌都不太热闹，适合给一天留个安静的结尾。",
    ]
    static let primaryForumID: Int64 = 3401
    static let primaryThreadID: Int64 = 340_100_001
    static let fixedTime: UInt32 = 1_795_650_000

    static func imageURL(_ name: String) -> String { "https://offline-p41.tieba.invalid/tiebaarc/\(name).jpg" }

    static func forumID(named name: String) -> Int64 {
        Int64(forumNames.firstIndex(of: name) ?? 0) + primaryForumID
    }

    static func forumName(id: Int64) -> String {
        let index = Int(id - primaryForumID)
        return forumNames.indices.contains(index) ? forumNames[index] : forumNames[0]
    }

    /// Call during app setup to prepare all bitmap fixtures once on the main thread.
    @MainActor static func prepareImages() { _ = images }

    static func image(named name: String) -> Data? { images[name] }

    private static let images: [String: Data] = {
        func render(_ size: CGSize, draw: (CGContext, CGRect) -> Void) -> Data {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
                draw(renderer.cgContext, CGRect(origin: .zero, size: size))
            }.pngData() ?? Data()
        }

        func gradient(_ context: CGContext, _ rect: CGRect,
                      _ colors: [UIColor], _ start: CGPoint, _ end: CGPoint) {
            let values = colors.map(\.cgColor) as CFArray
            let locations = (0..<colors.count).map { CGFloat($0) / CGFloat(max(1, colors.count - 1)) }
            guard let value = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                         colors: values, locations: locations) else { return }
            context.saveGState()
            context.clip(to: rect)
            context.drawLinearGradient(value, start: start, end: end, options: [])
            context.restoreGState()
        }

        func polygon(_ points: [CGPoint], _ color: UIColor) {
            guard let first = points.first else { return }
            let path = UIBezierPath()
            path.move(to: first)
            for point in points.dropFirst() { path.addLine(to: point) }
            path.close()
            color.setFill()
            path.fill()
        }

        let reader = render(CGSize(width: 1600, height: 1000)) { context, rect in
            gradient(context, rect,
                     [UIColor(red: 0.95, green: 0.88, blue: 0.78, alpha: 1),
                      UIColor(red: 0.86, green: 0.72, blue: 0.62, alpha: 1)],
                     CGPoint(x: 0, y: 0), CGPoint(x: rect.width, y: rect.height))

            UIColor.white.withAlphaComponent(0.54).setFill()
            UIBezierPath(roundedRect: CGRect(x: 110, y: 110, width: 610, height: 560),
                         cornerRadius: 26).fill()
            UIColor(red: 0.54, green: 0.74, blue: 0.80, alpha: 0.42).setFill()
            UIBezierPath(roundedRect: CGRect(x: 136, y: 136, width: 558, height: 508),
                         cornerRadius: 16).fill()
            UIColor.white.withAlphaComponent(0.72).setStroke()
            let windowDivider = UIBezierPath()
            windowDivider.move(to: CGPoint(x: 415, y: 136))
            windowDivider.addLine(to: CGPoint(x: 415, y: 644))
            windowDivider.move(to: CGPoint(x: 136, y: 390))
            windowDivider.addLine(to: CGPoint(x: 694, y: 390))
            windowDivider.lineWidth = 8
            windowDivider.stroke()

            gradient(context, CGRect(x: 0, y: 680, width: 1600, height: 320),
                     [UIColor(red: 0.55, green: 0.38, blue: 0.29, alpha: 1),
                      UIColor(red: 0.31, green: 0.23, blue: 0.20, alpha: 1)],
                     CGPoint(x: 0, y: 680), CGPoint(x: 1400, y: 1000))

            context.saveGState()
            context.translateBy(x: 540, y: 710)
            context.rotate(by: -0.055)
            UIColor(red: 0.98, green: 0.96, blue: 0.91, alpha: 1).setFill()
            UIBezierPath(roundedRect: CGRect(x: 0, y: 0, width: 690, height: 260),
                         cornerRadius: 18).fill()
            for row in 0..<5 {
                UIColor(red: 0.36, green: 0.33, blue: 0.30, alpha: 0.48).setFill()
                UIBezierPath(roundedRect: CGRect(x: 70, y: 54 + row * 38,
                                                  width: row.isMultiple(of: 3) ? 310 : 470,
                                                  height: 7),
                             cornerRadius: 4).fill()
            }
            context.restoreGState()

            UIColor(red: 0.14, green: 0.31, blue: 0.32, alpha: 1).setFill()
            UIBezierPath(roundedRect: CGRect(x: 1320, y: 790, width: 148, height: 118),
                         cornerRadius: 46).fill()
            UIColor(red: 0.72, green: 0.43, blue: 0.27, alpha: 1).setFill()
            context.fillEllipse(in: CGRect(x: 1328, y: 762, width: 132, height: 46))

            UIColor(red: 0.22, green: 0.40, blue: 0.27, alpha: 0.9).setFill()
            for leaf in 0..<7 {
                context.saveGState()
                context.translateBy(x: 1200, y: 680 - CGFloat(leaf) * 58)
                context.rotate(by: CGFloat(leaf - 3) * 0.23)
                context.fillEllipse(in: CGRect(x: -18, y: -76, width: 46, height: 96))
                context.restoreGState()
            }
            UIColor(red: 0.24, green: 0.19, blue: 0.17, alpha: 1).setFill()
            UIBezierPath(roundedRect: CGRect(x: 1170, y: 650, width: 74, height: 104),
                         cornerRadius: 18).fill()

            polygon([CGPoint(x: 612, y: 0), CGPoint(x: 1000, y: 0),
                     CGPoint(x: 930, y: 760), CGPoint(x: 760, y: 760)],
                    UIColor.white.withAlphaComponent(0.14))
        }

        let street = render(CGSize(width: 1600, height: 1000)) { context, rect in
            gradient(context, rect,
                     [UIColor(red: 0.08, green: 0.28, blue: 0.38, alpha: 1),
                      UIColor(red: 0.44, green: 0.63, blue: 0.61, alpha: 1),
                      UIColor(red: 0.95, green: 0.64, blue: 0.40, alpha: 1)],
                     CGPoint(x: 1200, y: 0), CGPoint(x: 260, y: rect.height))
            UIColor(red: 1, green: 0.83, blue: 0.56, alpha: 0.92).setFill()
            context.fillEllipse(in: CGRect(x: 1060, y: 130, width: 180, height: 180))

            polygon([CGPoint(x: 0, y: 650), CGPoint(x: 1600, y: 560),
                     CGPoint(x: 1600, y: 1000), CGPoint(x: 0, y: 1000)],
                    UIColor(red: 0.18, green: 0.23, blue: 0.25, alpha: 1))
            polygon([CGPoint(x: 0, y: 710), CGPoint(x: 520, y: 590),
                     CGPoint(x: 960, y: 1000), CGPoint(x: 0, y: 1000)],
                    UIColor(red: 0.10, green: 0.16, blue: 0.19, alpha: 1))
            polygon([CGPoint(x: 1240, y: 548), CGPoint(x: 1600, y: 500),
                     CGPoint(x: 1600, y: 1000), CGPoint(x: 1040, y: 1000)],
                    UIColor(red: 0.12, green: 0.19, blue: 0.22, alpha: 1))
            UIColor(red: 0.98, green: 0.78, blue: 0.47, alpha: 0.7).setFill()
            context.fill(CGRect(x: 1260, y: 590, width: 38, height: 72))
            context.fill(CGRect(x: 1335, y: 576, width: 38, height: 86))

            UIColor(red: 0.19, green: 0.25, blue: 0.26, alpha: 1).setFill()
            let lamp = UIBezierPath()
            lamp.move(to: CGPoint(x: 1010, y: 760))
            lamp.addLine(to: CGPoint(x: 1010, y: 545))
            lamp.addLine(to: CGPoint(x: 1240, y: 545))
            lamp.lineWidth = 14
            lamp.stroke()
            context.fillEllipse(in: CGRect(x: 1180, y: 520, width: 58, height: 58))

            polygon([CGPoint(x: 180, y: 0), CGPoint(x: 730, y: 0),
                     CGPoint(x: 520, y: 1000), CGPoint(x: 0, y: 1000)],
                    UIColor.white.withAlphaComponent(0.12))
        }

        let river = render(CGSize(width: 1200, height: 1200)) { context, rect in
            gradient(context, rect,
                     [UIColor(red: 0.61, green: 0.82, blue: 0.82, alpha: 1),
                      UIColor(red: 0.32, green: 0.58, blue: 0.54, alpha: 1)],
                     CGPoint(x: 200, y: 0), CGPoint(x: 1000, y: rect.height))
            UIColor.white.withAlphaComponent(0.62).setFill()
            context.fillEllipse(in: CGRect(x: 780, y: 130, width: 170, height: 170))
            polygon([CGPoint(x: 0, y: 560), CGPoint(x: 260, y: 300), CGPoint(x: 530, y: 560),
                     CGPoint(x: 800, y: 340), CGPoint(x: 1200, y: 610),
                     CGPoint(x: 1200, y: 1200), CGPoint(x: 0, y: 1200)],
                    UIColor(red: 0.20, green: 0.39, blue: 0.34, alpha: 0.72))
            polygon([CGPoint(x: 0, y: 730), CGPoint(x: 390, y: 520), CGPoint(x: 710, y: 760),
                     CGPoint(x: 1200, y: 580), CGPoint(x: 1200, y: 1200), CGPoint(x: 0, y: 1200)],
                    UIColor(red: 0.13, green: 0.34, blue: 0.30, alpha: 0.92))
            gradient(context, CGRect(x: 0, y: 720, width: 1200, height: 480),
                     [UIColor.white.withAlphaComponent(0.28),
                      UIColor(red: 0.11, green: 0.34, blue: 0.42, alpha: 0.78)],
                     CGPoint(x: 600, y: 720), CGPoint(x: 600, y: 1200))
            UIColor.white.withAlphaComponent(0.46).setStroke()
            for line in 0..<8 {
                let path = UIBezierPath()
                let y = 790 + CGFloat(line) * 44
                path.move(to: CGPoint(x: 140 + CGFloat(line % 3) * 80, y: y))
                path.addCurve(to: CGPoint(x: 1060, y: y + 24),
                              controlPoint1: CGPoint(x: 420, y: y - 18),
                              controlPoint2: CGPoint(x: 760, y: y + 38))
                path.lineWidth = 5
                path.stroke()
            }
            UIColor(red: 0.10, green: 0.28, blue: 0.21, alpha: 0.8).setFill()
            for blade in 0..<16 {
                let x = CGFloat(blade) * 76 + 10
                polygon([CGPoint(x: x, y: 1200), CGPoint(x: x + 16, y: 920 - CGFloat(blade % 4) * 42),
                         CGPoint(x: x + 28, y: 1200)], UIColor(red: 0.08, green: 0.25, blue: 0.19, alpha: 0.68))
            }
        }

        let avatar = render(CGSize(width: 800, height: 800)) { context, rect in
            gradient(context, rect,
                     [UIColor(red: 0.88, green: 0.76, blue: 0.58, alpha: 1),
                      UIColor(red: 0.31, green: 0.57, blue: 0.54, alpha: 1)],
                     CGPoint(x: 120, y: 0), CGPoint(x: 700, y: 800))
            UIColor(red: 0.90, green: 0.86, blue: 0.73, alpha: 0.95).setFill()
            context.fillEllipse(in: CGRect(x: 280, y: 150, width: 240, height: 240))
            UIColor(red: 0.18, green: 0.36, blue: 0.34, alpha: 0.9).setFill()
            context.fillEllipse(in: CGRect(x: 150, y: 470, width: 500, height: 420))
            UIColor.white.withAlphaComponent(0.24).setFill()
            context.fillEllipse(in: CGRect(x: 480, y: 90, width: 150, height: 150))
        }

        let forum = render(CGSize(width: 1600, height: 1000)) { context, rect in
            gradient(context, rect,
                     [UIColor(red: 0.10, green: 0.40, blue: 0.52, alpha: 1),
                      UIColor(red: 0.34, green: 0.67, blue: 0.60, alpha: 1),
                      UIColor(red: 0.86, green: 0.64, blue: 0.39, alpha: 1)],
                     CGPoint(x: 0, y: 0), CGPoint(x: 1600, y: 1000))
            UIColor.white.withAlphaComponent(0.22).setFill()
            context.fillEllipse(in: CGRect(x: 1030, y: -130, width: 600, height: 600))
            polygon([CGPoint(x: 0, y: 720), CGPoint(x: 340, y: 470),
                     CGPoint(x: 680, y: 760), CGPoint(x: 1050, y: 470),
                     CGPoint(x: 1600, y: 760), CGPoint(x: 1600, y: 1000),
                     CGPoint(x: 0, y: 1000)],
                    UIColor(red: 0.09, green: 0.28, blue: 0.28, alpha: 0.72))
        }

        return ["post-1": reader, "post-2": street, "post-3": river,
                "avatar": avatar, "forum": forum]
    }()

    static func user(id: Int64 = 340034) -> Tieba_User {
        var value = Tieba_User()
        let levels: [Int32] = [11, 2, 7, 18, 11, 3, 9, 16]
        let names = ["林间来信", "木木", "清风慢行", "山岚", "栖迟", "听雨", "南枝", "小满"]
        let index = Int(abs(id - 340034) % Int64(levels.count))
        value.id = id
        value.name = id == 340034 ? "linjian" : "slowday_\(id)"
        value.nameShow = names[index]
        value.portrait = imageURL("avatar")
        value.intro = "记录日常灵感，也分享正在认真喜欢的事。"
        value.concernNum = 128
        value.fansNum = 256
        value.postNum = 42
        value.levelID = levels[index]
        value.levelName = ["石火风烛", "初来乍到", "核心吧友", "功德圆满", "石火风烛", "崭露头角", "声名鹊起", "炉火纯青"][index]
        value.ipAddress = "河北"
        // 虚构吧务：吧主 / 小吧主各一名，用于离线核验身份徽章
        if id == 340035 { value.isBawu = 1; value.bawuType = "manager" }
        if id == 340036 { value.isBawu = 1; value.bawuType = "assist" }
        return value
    }

    static func text(_ string: String) -> Tieba_PbContent {
        var value = Tieba_PbContent()
        value.type = 0
        value.text = string
        return value
    }

    static func picture(_ index: Int) -> Tieba_PbContent {
        var value = Tieba_PbContent()
        value.type = 3
        value.src = imageURL("post-\(index)")
        value.bigSrc = value.src
        value.originSrc = value.src
        value.cdnSrc = value.src
        value.bigCdnSrc = value.src
        value.width = index <= 2 ? 1600 : 1200
        value.height = index <= 2 ? 1000 : 1200
        value.bsize = "\(value.width),\(value.height)"
        value.originSize = 100_000
        return value
    }

    static func thread(id: Int64, forumID: Int64, title: String, pictures: Bool = false,
                       previewImageCount: Int = 3) -> Tieba_ThreadInfo {
        var value = Tieba_ThreadInfo()
        value.id = id
        value.threadID = id
        value.title = title
        value.forumID = forumID
        value.forumName = forumName(id: forumID)
        value.forumInfo.id = forumID
        value.forumInfo.name = value.forumName
        value.forumInfo.avatar = imageURL("forum")
        value.forumInfo.memberNum = 31_000
        value.forumInfo.postNum = 91_000
        value.author = user()
        value.authorID = value.author.id
        value.replyNum = 8
        value.viewNum = 240
        value.agreeNum = 34
        value.agree.agreeNum = 34
        value.agree.hasAgree_p = 0
        value.createTime = Int32(fixedTime)
        value.lastTimeInt = Int32(fixedTime)
        value.firstPostID = id + 10_000
        value.richAbstract = [text(Self.threadSummaries[Int(id % Int64(Self.threadSummaries.count))])]
        if pictures {
            let count = max(1, min(3, previewImageCount))
            let offset = Int(id % 3)
            value.media = (0..<count).map { index in
                let content = picture((offset + index) % 3 + 1)
                var media = Tieba_Media()
                media.type = 3
                media.bigPic = content.src
                media.srcPic = content.src
                media.originPic = content.src
                media.width = content.width
                media.height = content.height
                media.postID = value.firstPostID
                return media
            }
        }
        return DebugOfflineURLProtocol.remember(value)
    }
    static func posts(for thread: Tieba_ThreadInfo, likes: [Int64: Bool] = [:]) -> [Tieba_Post] {
        let counts: [Int64] = [34, 8, 120, 3, 68, 250, 1, 40]
        return (0..<8).map { index in
            var post = Tieba_Post()
            post.id = UInt64(thread.firstPostID + Int64(index))
            post.tid = thread.id
            post.floor = UInt32(index + 1)
            post.time = fixedTime + UInt32(index * 60)
            post.author = user(id: 340034 + Int64(index))
            post.authorID = post.author.id
            post.agree.hasAgree_p = likes[Int64(bitPattern: post.id)] == true ? 1 : 0
            post.agree.agreeNum = counts[index] + Int64(post.agree.hasAgree_p)
            let replies = [
                "最近把每天随手记下的灵感重新整理了一遍，留下真正会用到的几个小习惯，也想听听大家平时的做法。",
                "我也习惯先把最常用的东西留在手边，桌面一下清爽很多。",
                "这个思路很实用，准备周末照着整理一下自己的书桌。",
                "光线好的时候随手记录，回头看会有不少意外的小惊喜。",
                "最近也在试着给日程留一点空白，节奏反而更稳了。",
                "谢谢分享，已经记进待办清单，之后慢慢实践。",
                "照片里的氛围很好，能感受到认真生活的小细节。",
                "认真整理之后，很多小事都会变得顺手，期待后续更新。"
            ]
            post.content = [text(replies[index])]
            if index == 1 {
                post.content.append(text("原生表情也放在同一行 😔"))
            }
            if index == 2 {
                post.content.append(text("贴吧表情也放在同一行 "))
                var emoticon = Tieba_PbContent()
                emoticon.type = 2
                emoticon.text = "image_emoticon33"
                emoticon.c = "喷"
                post.content.append(emoticon)
            }
            if index == 0 {
                post.content.append(picture(1))
            }
            if index == 3 { post.content += [picture(2)] }
            if index == 4 { post.content += [picture(2), picture(3)] }
            if index == 5 { post.content += [picture(1), picture(2), picture(3)] }
            if index == 7 { post.content.append(text(String(repeating: "继续阅读长帖，返回时应保留发现流的位置。\n", count: 24))) }
            if [2, 4, 6].contains(index) {
                post.subPostList.subPostList = (0..<2).map { offset in
                    var sub = Tieba_SubPostList()
                    sub.id = post.id * 10 + UInt64(offset + 1)
                    // 第 3 楼第一条楼中楼由楼主本人回复，用于核验楼主标记
                    sub.author = user(id: index == 2 && offset == 0 ? 340034 : 340035 + Int64(offset))
                    sub.authorID = sub.author.id
                    sub.time = fixedTime + UInt32(offset * 60)
                    sub.content = [text(offset == 0
                        ? "我也有类似习惯，先从最容易坚持的一步开始就好。"
                        : "这个建议不错，周末准备试试看。")]
                    return sub
                }
                post.subPostNumber = 2
            }
            return post
        }
    }

}

final class DebugOfflineURLProtocol: URLProtocol, @unchecked Sendable {
    struct RequestDiagnostic: Sendable, Equatable {
        let path: String
        let parameters: [String: String]
    }

    private struct State {
        var enabled = ProcessInfo.processInfo.arguments.contains("-p41Scenario")
        var counts: [String: Int] = [:]
        var threads: [Int64: Tieba_ThreadInfo] = [:]
        var agreedPosts: [Int64: Bool] = [:]
        var diagnostics: [RequestDiagnostic] = []
    }
    private static let state = OSAllocatedUnfairLock(initialState: State())
    private static let logger = Logger(subsystem: "com.tieba.arc", category: "P41Offline")

    static var enabled: Bool {
        get { state.withLock { $0.enabled } }
        set { state.withLock { $0.enabled = newValue } }
    }

    static var requestCounts: [String: Int] { state.withLock { $0.counts } }
    static var requestDiagnostics: [RequestDiagnostic] { state.withLock { $0.diagnostics } }

    static func remember(_ thread: Tieba_ThreadInfo) -> Tieba_ThreadInfo {
        state.withLock {
            var thread = thread
            let liked = $0.agreedPosts[thread.firstPostID] == true
            thread.agreeNum = 34 + (liked ? 1 : 0)
            thread.agree.agreeNum = Int64(thread.agreeNum)
            thread.agree.hasAgree_p = liked ? 1 : 0
            $0.threads[thread.id] = thread
            return thread
        }
    }

    /// Intentionally records only explicitly allowed, non-credential request fields.
    private static func recordRequest(_ path: String, parameters: [String: String]) {
        let allowed: Set<String> = ["tid", "pid", "r", "lz", "pn", "rn", "sort_type", "is_good",
                                    "post_id", "thread_id", "agree_type", "obj_type", "op_type", "_client_version"]
        let parameters = parameters.filter { allowed.contains($0.key) }
        let diagnostic = RequestDiagnostic(path: path, parameters: parameters)
        state.withLock {
            $0.diagnostics.append(diagnostic)
            if $0.diagnostics.count > 128 { $0.diagnostics.removeFirst($0.diagnostics.count - 128) }
        }
        let details = parameters.keys.sorted().map { "\($0)=\(parameters[$0] ?? "")" }.joined(separator: " ")
        logger.notice("P41 offline \(path, privacy: .public) \(details, privacy: .public)")
    }

    private static func nextRequest(_ path: String) -> Int {
        state.withLock {
            let next = ($0.counts[path] ?? 0) + 1
            $0.counts[path] = next
            return next
        }
    }

    override class func canInit(with request: URLRequest) -> Bool {
        enabled && ["https", "http"].contains(request.url?.scheme?.lowercased() ?? "")
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        do {
            let result = try Self.response(for: request)
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                                           headerFields: ["Content-Type": result.contentType,
                                                          "X-TiebaArc-Scenario": DebugOfflineScenario.releaseExclusionMarker,
                                                          "Cache-Control": "no-store"])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: result.data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}

    private struct Response {
        let data: Data
        let contentType: String
    }

    private static func proto<M: SwiftProtobuf.Message>(_ message: M) throws -> Response {
        Response(data: try message.serializedData(), contentType: "application/x-protobuf")
    }

    private static func json(_ value: [String: Any]) throws -> Response {
        Response(data: try JSONSerialization.data(withJSONObject: value), contentType: "application/json")
    }

    private static func response(for request: URLRequest) throws -> Response {
        let path = request.url?.path ?? ""
        let count = nextRequest(path)
        if request.url?.host == "offline-p41.tieba.invalid" {
            let name = request.url?.deletingPathExtension().lastPathComponent ?? ""
            guard let data = DebugOfflineScenario.image(named: name) else { throw unavailable(path) }
            return Response(data: data, contentType: "image/png")
        }
        if ProcessInfo.processInfo.arguments.contains("-p41ScenarioOffline") {
            throw URLError(.notConnectedToInternet)
        }
        let body = requestBody(request)
        let payload = multipartPayload(body)
        switch path {
        case "/c/f/excellent/personalized":
            let input = try? Tieba_PersonalizedRequest(serializedBytes: payload)
            recordRequest(path, parameters: ["pn": "\(input?.data.pn ?? 1)"])
            var response = Tieba_PersonalizedResponse()
            if (input?.data.pn ?? 1) <= 2 {
                let page = Int(input?.data.pn ?? 1)
                response.data.threadList = (0..<8).map { offset in
                    let index = ((page - 1) * 8 + offset) % DebugOfflineScenario.threadTitles.count
                    let fid = DebugOfflineScenario.primaryForumID + Int64(index)
                    return DebugOfflineScenario.thread(id: fid * 100_000 + Int64(index + 1), forumID: fid,
                                              title: DebugOfflineScenario.threadTitles[index],
                                              pictures: true, previewImageCount: index % 3 + 1)
                }
            } else { response.data = .init() }
            return try proto(response)
        case "/c/f/forum/forumrecommend":
            var response = Tieba_ForumRecommend_ForumRecommendResponse()
            response.data.isLogin = 1
            response.data.likeForum = DebugOfflineScenario.forumNames.enumerated().map { index, name in
                var forum = Tieba_ForumRecommend_LikeForum()
                forum.forumID = DebugOfflineScenario.primaryForumID + Int64(index)
                forum.forumName = name
                forum.avatar = DebugOfflineScenario.imageURL("forum")
                forum.levelID = Int32(index % 12 + 1)
                forum.isSign = 1
                return forum
            }
            return try proto(response)
        case "/c/f/forum/gethistoryforum":
            var response = Tieba_GetHistoryForum_GetHistoryForumResponse()
            let names = ProcessInfo.processInfo.arguments.contains("-p58EmptyRemoteHistory")
                ? [] : Array(DebugOfflineScenario.forumNames.prefix(4))
            response.data.historyForum = names.enumerated().map { index, name in
                var forum = Tieba_HistoryForumInfo()
                forum.forumID = DebugOfflineScenario.primaryForumID + Int64(index)
                forum.forumName = name
                forum.avatar = DebugOfflineScenario.imageURL("forum")
                return forum
            }
            return try proto(response)
        case "/c/f/forum/getforumlist":
            return try json(["error_code": "0", "can_use": "1", "level": "2", "msign_step_num": "10"])
        case "/c/c/forum/msign":
            let ids = (formParameters(body)["forum_ids"] ?? "").split(separator: ",").map(String.init)
            return try json(["error_code": "0", "info": ids.enumerated().map { index, id in
                ["forum_id": id, "signed": index == 0 ? "1" : "0"]
            }])
        case "/c/c/forum/sign":
            if ProcessInfo.processInfo.arguments.contains("-p39SignFail") {
                return try json(["error_code": "1", "error_msg": "离线场景：签到服务暂时不可用，请重试"])
            }
            return try json(["error_code": "0", "user_info": ["is_sign_in": "1", "sign_bonus_point": "8"]])
        case "/c/f/forum/forumGuide":
            if request.value(forHTTPHeaderField: "Content-Type")?.contains("application/x-www-form-urlencoded") == true {
                let page = Int(formParameters(body)["page_no"] ?? "1") ?? 1
                let indices = page == 1 ? [0, 1] : [2]
                let forums: [[String: Any]] = indices.map { index in
                    ["forum_id": DebugOfflineScenario.primaryForumID + Int64(index),
                     "forum_name": DebugOfflineScenario.forumNames[index], "level_id": index + 1, "is_sign": 0]
                }
                return try json(["error_code": "0", "is_login": 1,
                                 "like_forum_has_more": page == 1, "like_forum": forums])
            }
            var response = Tieba_ForumGuide_ForumGuideResponse()
            response.data.isLogin = 1
            response.data.likeForum = DebugOfflineScenario.forumNames.enumerated().map { index, name in
                var forum = Tieba_ForumGuide_LikeForum()
                forum.forumID = UInt64(DebugOfflineScenario.primaryForumID + Int64(index))
                forum.forumName = name
                forum.avatar = DebugOfflineScenario.imageURL("forum")
                forum.levelID = Int32(index % 12 + 1)
                forum.isSign = 1
                return forum
            }
            return try proto(response)
        case "/c/f/frs/page": return try forumPage(payload)
        case "/c/f/frs/generalTabList": return try generalTabList(payload)
        case "/c/f/pb/page": return try postPage(payload)
        case "/c/f/pb/floor":
            let input = try Tieba_PbFloor_PbFloorRequest(serializedBytes: payload)
            let tid = input.data.kz
            let thread = state.withLock { $0.threads[tid] } ?? DebugOfflineScenario.thread(id: tid, forumID: 3401, title: "离线楼中楼")
            let posts = DebugOfflineScenario.posts(for: thread)
            guard let host = posts.first(where: { Int64(bitPattern: $0.id) == input.data.pid }) else { throw unavailable(path) }
            var response = Tieba_PbFloor_PbFloorResponse()
            response.data.post = host
            response.data.thread = thread
            response.data.forum.id = thread.forumID
            response.data.forum.name = thread.forumName
            response.data.subpostList = host.subPostList.subPostList
            response.data.page.currentPage = 1
            response.data.page.totalPage = 1
            response.data.page.totalCount = Int32(response.data.subpostList.count)
            return try proto(response)
        case "/c/c/agree/opAgree": return try agree(formParameters(body))
        case "/c/u/user/profile":
            if count == 1 && ProcessInfo.processInfo.arguments.contains("-p41ScenarioFailProfileOnce") { throw unavailable(path) }
            let input = try? Tieba_Profile_ProfileRequest(serializedBytes: payload)
            let uid = input?.data.friendUid ?? 0
            var response = Tieba_Profile_ProfileResponse()
            response.data.user = DebugOfflineScenario.user(id: uid > 0 ? uid : 340034)
            response.data.postList = userPosts()
            return try proto(response)
        case "/c/u/feed/userpost":
            var response = Tieba_UserPost_UserPostResponse()
            response.data.postList = userPosts()
            return try proto(response)
        case "/c/f/forum/getforumdetail":
            let input = try? Tieba_GetForumDetail_GetForumDetailRequest(serializedBytes: payload)
            let fid = input?.data.forumID ?? DebugOfflineScenario.primaryForumID
            var response = Tieba_GetForumDetail_GetForumDetailResponse()
            response.data.forumInfo.forumID = UInt64(max(1, fid))
            response.data.forumInfo.forumName = DebugOfflineScenario.forumName(id: fid)
            response.data.forumInfo.avatar = DebugOfflineScenario.imageURL("forum")
            response.data.forumInfo.memberCount = 123_456
            response.data.forumInfo.threadCount = 78_901
            response.data.forumInfo.slogan = "欢迎分享你的灵感与日常"
            response.data.forumInfo.content = [DebugOfflineScenario.text("这里是友善交流、分享创作与生活片段的虚构社区。")]
            return try proto(response)
        case "/c/f/forum/getBawuInfo":
            let input = try? Tieba_GetBawuInfo_GetBawuInfoRequest(serializedBytes: payload)
            var response = Tieba_GetBawuInfo_GetBawuInfoResponse()
            response.data.bawuTeamInfo.totalNum = 3
            response.data.bawuTeamInfo.bawuTeamList = [role("吧主", ids: [340035], forumID: input?.data.forumID ?? 3401),
                                                       role("小吧主", ids: [340036, 340037], forumID: input?.data.forumID ?? 3401)]
            return try proto(response)
        case "/c/f/forum/getLevelInfo":
            var response = Tieba_GetLevelInfo_GetLevelInfoResponse()
            response.data.userLevel = 9
            response.data.levelName = "正式会员"
            response.data.isLike = 1
            response.data.levelInfo = (1...18).map { index in
                var level = Tieba_LevelInfo()
                level.id = Int32(index)
                level.name = ["初来乍到", "新进会员", "正式会员", "核心会员", "资深会员", "荣誉会员"][(index - 1) / 3]
                level.score = Int32((index - 1) * (index - 1) * 10)
                return level
            }
            return try proto(response)
        case "/c/f/forum/forumRuleDetail":
            var response = Tieba_ForumRuleDetail_ForumRuleDetailResponse()
            response.data.title = "社区吧规"
            response.data.preface = "请共同维护友善、清晰的讨论环境。"
            response.data.publishTime = "2026-11-26"
            response.data.bazhu = role("吧主", ids: [340035], forumID: 3401).roleInfo[0]
            response.data.rules = ["尊重他人", "按主题发帖", "保护隐私"].enumerated().map { index, title in
                var rule = Tieba_ForumRule()
                rule.title = title
                rule.content = [DebugOfflineScenario.text("第\(index + 1)条：保持友善交流，尊重原创并保护个人隐私。")]
                return rule
            }
            return try proto(response)
        case "/c/f/concern/userlike":
            var response = Tieba_UserLike_UserLikeResponse()
            response.data.threadInfo = (0..<5).map { index in
                var item = Tieba_UserLike_ConcernData()
                item.threadList = DebugOfflineScenario.thread(id: 340_100_700 + Int64(index), forumID: 3401,
                                                     title: "关注动态 · 第\(index + 1)帖", pictures: index == 0)
                return item
            }
            response.data.hasMore_p = 0
            return try proto(response)
        case "/c/f/forum/hotThreadList":
            var response = Tieba_HotThreadList_HotThreadListResponse()
            response.data.threadInfo = (0..<6).map { index in
                DebugOfflineScenario.thread(id: 340_100_800 + Int64(index), forumID: 3401, title: DebugOfflineScenario.threadTitles[index])
            }
            return try proto(response)
        case "/c/u/feed/replyme", "/c/u/feed/atme", "/c/u/feed/agreeme": return try notifications(path)
        case "/c/s/msg": return try json(["error_code": "0", "msg": ["replyme": 2, "atme": 1, "fans": 0]])
        case "/c/f/forum/like":
            let forums: [[String: Any]] = DebugOfflineScenario.forumNames.enumerated().map { index, name in
                ["id": "\(3401 + index)", "name": name, "level_id": "\(index % 12 + 1)", "avatar": DebugOfflineScenario.imageURL("forum")]
            }
            return try json(["error_code": "0", "forum_list": ["non-gconforum": forums]])
        case "/user/posts":
            let replies: [[String: Any]] = (0..<6).map { index in
                ["threadId": "\(DebugOfflineScenario.primaryThreadID + Int64(index))", "title": DebugOfflineScenario.threadTitles[index],
                 "postId": "\(DebugOfflineScenario.primaryThreadID + 10_000 + Int64(index))", "forumName": DebugOfflineScenario.forumNames[index],
                 "content": DebugOfflineScenario.threadSummaries[index], "createTime": Int(DebugOfflineScenario.fixedTime)]
            }
            return Response(data: try JSONSerialization.data(withJSONObject: replies), contentType: "application/json")
        case "/c/f/pb/picpage":
            let pictures: [[String: Any]] = (1...3).map { index in
                let content = DebugOfflineScenario.picture(index)
                let image: [String: Any] = ["id": tiebaPicId(from: content.src), "width": "\(content.width)", "height": "\(content.height)",
                                            "original_src": content.src, "url": content.src, "format": "png"]
                return ["overall_index": "\(index)", "post_id": "340110001", "img": ["original": image, "screen": image]]
            }
            return try json(["error_code": "0", "forum": ["id": "3401", "name": "新百合"], "pic_amount": "3", "pic_list": pictures])
        default:
            // Never forward virtual account requests or unimplemented writes to the network.
            throw unavailable(path)
        }
    }

    private static func forumPage(_ payload: Data) throws -> Response {
        let input = try? Tieba_FrsPage_FrsPageRequest(serializedBytes: payload)
        let requestedName = input?.data.kw ?? ""
        let name = requestedName.isEmpty ? DebugOfflineScenario.forumNames[0] : requestedName
        let fid = DebugOfflineScenario.forumID(named: name)
        let good = input?.data.isGood == 1
        let pn = input?.data.pn ?? 1
        recordRequest("/c/f/frs/page", parameters: ["pn": "\(pn)", "sort_type": "\(input?.data.sortType ?? 0)",
                                                   "is_good": good ? "1" : "0"])
        var response = Tieba_FrsPage_FrsPageResponse()
        response.data.user = DebugOfflineScenario.user()
        response.data.forum.id = fid
        response.data.forum.name = name
        response.data.forum.avatar = DebugOfflineScenario.imageURL("forum")
        response.data.forum.slogan = "在这里分享与发现喜欢的内容"
        // One directory entry has server artwork; the others exercise the avatar fallback.
        if name == "摄影" {
            var header = Tieba_FrsPage_HeadImgs()
            header.imgURL = DebugOfflineScenario.imageURL("post-2")
            response.data.activityHead.headImgs = [header]
        }
        response.data.forum.isExists = 1
        response.data.forum.isLike = 1
        response.data.forum.memberNum = 123_456
        response.data.forum.threadNum = 78_901
        response.data.forum.postNum = 567_890
        response.data.forum.userLevel = 9
        response.data.forum.levelName = "正式会员"
        response.data.forum.curScore = 640
        response.data.forum.levelupScore = 810
        response.data.navTabInfo.tab = [
            forumCategory(id: 15_001, name: "教程", isDefault: 1,
                          sort: [("按发帖时间", 7), ("按回复时间", 8)]),
            forumCategory(id: 15_002, name: "作品", sort: []),
            forumCategory(id: 15_003, name: "非分类标签", type: 3, sort: [])
        ]
        response.data.forum.goodClassify = ["全部", "攻略", "讨论"].enumerated().map { index, name in
            var category = Tieba_FrsPage_Classify()
            category.classID = Int32(index)
            category.name = name
            return category
        }
        response.data.page.currentPage = pn
        response.data.page.hasMore_p = 0
        response.data.page.totalPage = 1
        response.data.page.totalCount = good ? 3 : 18
        response.data.threadList = (0..<(good ? 3 : 18)).map { index in
            var thread = DebugOfflineScenario.thread(id: fid * 100_000 + (good ? 1000 : 0) + Int64(index + 1), forumID: fid,
                                            title: DebugOfflineScenario.threadTitles[index % DebugOfflineScenario.threadTitles.count],
                                            pictures: true, previewImageCount: index % 3 + 1)
            thread.isGood = good ? 1 : 0
            thread.isTop = !good && index == 0 ? 1 : 0
            return thread
        }
        return try proto(response)
    }

    private static func forumCategory(id: Int32, name: String, isDefault: Int32 = 0,
                                      type: Int32 = 15,
                                      sort: [(String, Int32)]) -> Tieba_FrsTabInfo {
        var tab = Tieba_FrsTabInfo()
        tab.tabID = id
        tab.tabType = type
        tab.tabName = name
        tab.isGeneralTab = 1
        tab.isDefault = isDefault
        tab.sortMenu = sort.map { text, sourceID in
            var option = Tieba_SortButton()
            option.text = text
            option.sourceID = sourceID
            return option
        }
        return tab
    }

    private static func generalTabList(_ payload: Data) throws -> Response {
        let input = try? Tieba_GeneralTabList_GeneralTabListRequest(serializedBytes: payload)
        let tabID = input?.data.tabID ?? 0
        let page = max(1, Int(input?.data.pn ?? 1))
        var response = Tieba_GeneralTabList_GeneralTabListResponse()
        response.data.userList = (340034...340041).map { DebugOfflineScenario.user(id: $0) }
        response.data.generalList = (0..<6).map { offset in
            let index = ((page - 1) * 6 + offset) % DebugOfflineScenario.threadTitles.count
            let thread = DebugOfflineScenario.thread(
                id: 3_401_000_000 + Int64(tabID) * 10_000 + Int64(page * 100 + offset),
                forumID: DebugOfflineScenario.primaryForumID,
                title: DebugOfflineScenario.threadTitles[index],
                pictures: true,
                previewImageCount: offset % 3 + 1
            )
            return thread
        }
        response.data.hasMore_p = page == 1 ? 1 : 0
        return try proto(response)
    }

    private static func postPage(_ payload: Data) throws -> Response {
        let input = try? Tieba_PbPage_PbPageRequest(serializedBytes: payload)
        let id = input?.data.kz ?? DebugOfflineScenario.primaryThreadID
        let order = input?.data.r ?? 0
        let onlyAuthor = input?.data.lz == 1
        recordRequest("/c/f/pb/page", parameters: ["tid": "\(id)", "pid": "\(input?.data.pid ?? 0)",
                                                  "r": "\(order)", "lz": onlyAuthor ? "1" : "0",
                                                  "pn": "\(input?.data.pn ?? 0)", "rn": "\(input?.data.rn ?? 0)"])
        let cached = state.withLock { $0.threads[id] }
        let thread = cached ?? DebugOfflineScenario.thread(id: id, forumID: 3401, title: "把喜欢的日常认真记下来", pictures: true)
        var response = Tieba_PbPage_PbPageResponse()
        response.data.user = DebugOfflineScenario.user()
        response.data.thread = thread
        response.data.sortType = order
        response.data.forum.id = thread.forumID
        response.data.forum.name = thread.forumName
        response.data.forum.avatar = DebugOfflineScenario.imageURL("forum")
        response.data.userList = (340034...340041).map { DebugOfflineScenario.user(id: $0) }
        response.data.page.currentPage = 1
        response.data.page.totalPage = 1
        response.data.page.hasMore_p = 0
        let postLikes = state.withLock { $0.agreedPosts }
        let allPosts = DebugOfflineScenario.posts(for: thread, likes: postLikes)
        // Descending/hot deliberately omit the main post from postList. The real
        // firstFloorPost field exercises first-floor pinning independently of order.
        response.data.firstFloorPost = allPosts[0]
        let filtered = allPosts.filter { !onlyAuthor || $0.authorID == thread.authorID }
        switch order {
        case 1:
            response.data.postList = filtered.filter { $0.floor != 1 }.sorted { $0.floor > $1.floor }
        case 2:
            response.data.postList = filtered.filter { $0.floor != 1 }.sorted {
                if $0.agree.agreeNum == $1.agree.agreeNum { return $0.floor < $1.floor }
                return $0.agree.agreeNum > $1.agree.agreeNum
            }
        default:
            response.data.postList = filtered.sorted { $0.floor < $1.floor }
        }
        response.data.page.totalCount = Int32(filtered.count)
        return try proto(response)
    }

    private static func agree(_ form: [String: String]) throws -> Response {
        recordRequest("/c/c/agree/opAgree", parameters: form)
        guard let tid = Int64(form["thread_id"] ?? ""), tid > 0,
              let pid = Int64(form["post_id"] ?? ""), pid > 0,
              form["agree_type"] == "2", form["obj_type"] == "3",
              let operation = Int(form["op_type"] ?? ""), (0...1).contains(operation) else {
            return try json(["error_code": "400", "error_msg": "点赞请求参数无效"])
        }
        guard !ProcessInfo.processInfo.arguments.contains("-p35AgreeFail") else {
            return try json(["error_code": "1", "error_msg": "暂时无法点赞，请稍后再试"])
        }
        state.withLock {
            let liked = operation == 0
            $0.agreedPosts[pid] = liked
            if var thread = $0.threads[tid], thread.firstPostID == pid {
                thread.agreeNum = 34 + (liked ? 1 : 0)
                thread.agree.agreeNum = Int64(thread.agreeNum)
                thread.agree.hasAgree_p = liked ? 1 : 0
                $0.threads[tid] = thread
            }
        }
        return try json(["error_code": "0", "error_msg": ""])
    }

    private static func userPosts() -> [Tieba_PostInfoList] {
        (0..<6).map { index in
            let id = DebugOfflineScenario.primaryThreadID + Int64(index)
            var post = Tieba_PostInfoList()
            post.forumID = 3401
            post.forumName = "新百合"
            post.threadID = UInt64(id)
            post.postID = UInt64(id + 10_000)
            post.isThread = 1
            post.title = DebugOfflineScenario.threadTitles[index]
            post.contentThread = DebugOfflineScenario.threadSummaries[index]
            post.createTime = DebugOfflineScenario.fixedTime
            post.replyNum = 8
            return post
        }
    }

    private static func role(_ name: String, ids: [Int64], forumID: UInt64) -> Tieba_BawuRoleDes {
        var role = Tieba_BawuRoleDes()
        role.roleName = name
        role.roleInfo = ids.map { id in
            let source = DebugOfflineScenario.user(id: id)
            var user = Tieba_BawuRoleInfoPub()
            user.forumID = forumID
            user.userID = id
            user.userName = source.name
            user.nameShow = source.nameShow
            user.portrait = source.portrait
            user.roleName = name
            user.userLevel = name == "吧主" ? 18 : 12
            user.levelName = "核心会员"
            return user
        }
        return role
    }

    private static func notifications(_ path: String) throws -> Response {
        let title = path.hasSuffix("atme") ? "提到了你" : (path.hasSuffix("agreeme") ? "赞了你的帖子" : "回复了你的帖子")
        let messages: [[String: Any]] = (0..<7).map { index in
            ["title": "社区新回复 · \(index + 1)", "content": "\(title)：有人接着聊了刚才的话题。",
             "quote_content": "欢迎参与社区交流", "thread_id": "\(DebugOfflineScenario.primaryThreadID + Int64(index))",
             "post_id": "\(DebugOfflineScenario.primaryThreadID + 10_000 + Int64(index))", "time": Int(DebugOfflineScenario.fixedTime),
             "fname": "新百合", "unread": 1,
             "replyer": ["id": "340035", "name": "mumu", "name_show": "木木", "portrait": DebugOfflineScenario.imageURL("avatar")]]
        }
        return try json(["error_code": "0", "reply_list": messages, "at_list": messages,
                         "page": ["current_page": 0, "has_more": 0], "message": ["replyme": 7, "atme": 7, "fans": 0]])
    }

    private static func requestBody(_ request: URLRequest) -> Data {
        var body = request.httpBody ?? Data()
        if body.isEmpty, let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 4096)
            defer { buffer.deallocate() }
            while stream.hasBytesAvailable {
                let count = stream.read(buffer, maxLength: 4096)
                guard count > 0 else { break }
                body.append(buffer, count: count)
            }
        }
        return body
    }

    private static func formParameters(_ body: Data) -> [String: String] {
        guard let text = String(data: body, encoding: .utf8) else { return [:] }
        var components = URLComponents()
        components.percentEncodedQuery = text.replacingOccurrences(of: "+", with: "%20")
        return Dictionary((components.queryItems ?? []).map { ($0.name, $0.value ?? "") },
                          uniquingKeysWith: { _, latest in latest })
    }

    private static func multipartPayload(_ body: Data) -> Data {
        let marker = Data("name=\"data\"; filename=\"file\"\r\n\r\n".utf8)
        guard let start = body.range(of: marker)?.upperBound else { return Data() }
        let suffix = Data("\r\n--\(ProtobufEnvelope.boundary)".utf8)
        guard let end = body.range(of: suffix, in: start..<body.endIndex)?.lowerBound else { return Data() }
        return body.subdata(in: start..<end)
    }

    private static func unavailable(_ path: String) -> NSError {
        NSError(domain: "DebugOfflineScenario", code: 404,
                userInfo: [NSLocalizedDescriptionKey: "离线演示数据未提供此请求：\(path)"])
    }
}
#endif
