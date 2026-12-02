import AppKit
import SwiftUI
import Foundation
import CryptoKit

// MARK: - 供应商模型

struct Provider: Codable, Identifiable, Equatable {
    var id: String = UUID().uuidString
    var name: String = "新供应商"
    var type: String = "http"          // http | aliyun | tencent | volcengine
    var url: String = ""
    var apiKey: String = ""
    var amountPath: String = ""
    var detailTemplate: String = ""
    var unit: String = "CNY"
    var link: String = ""
    var enabled: Bool = true
    // 云厂商 AK/SK（阿里云 / 腾讯云 / 火山引擎）
    var cloudId: String = ""
    var cloudSecret: String = ""

    init(id: String = UUID().uuidString, name: String = "新供应商", type: String = "http",
         url: String = "", apiKey: String = "", amountPath: String = "",
         detailTemplate: String = "", unit: String = "CNY", link: String = "",
         enabled: Bool = true, cloudId: String = "", cloudSecret: String = "") {
        self.id = id; self.name = name; self.type = type; self.url = url
        self.apiKey = apiKey; self.amountPath = amountPath
        self.detailTemplate = detailTemplate; self.unit = unit; self.link = link
        self.enabled = enabled; self.cloudId = cloudId; self.cloudSecret = cloudSecret
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(String.self, forKey: .id)) ?? UUID().uuidString
        name = (try? c.decode(String.self, forKey: .name)) ?? "供应商"
        type = (try? c.decode(String.self, forKey: .type)) ?? "http"
        url = (try? c.decode(String.self, forKey: .url)) ?? ""
        apiKey = (try? c.decode(String.self, forKey: .apiKey)) ?? ""
        amountPath = (try? c.decode(String.self, forKey: .amountPath)) ?? ""
        detailTemplate = (try? c.decode(String.self, forKey: .detailTemplate)) ?? ""
        unit = (try? c.decode(String.self, forKey: .unit)) ?? "CNY"
        link = (try? c.decode(String.self, forKey: .link)) ?? ""
        enabled = (try? c.decode(Bool.self, forKey: .enabled)) ?? true
        cloudId = (try? c.decode(String.self, forKey: .cloudId)) ?? ""
        cloudSecret = (try? c.decode(String.self, forKey: .cloudSecret)) ?? ""
        // 旧版字段兼容：aliKeyId / aliKeySecret
        if let dyn = try? decoder.container(keyedBy: AnyKey.self) {
            if cloudId.isEmpty { cloudId = (try? dyn.decode(String.self, forKey: AnyKey("aliKeyId"))) ?? "" }
            if cloudSecret.isEmpty { cloudSecret = (try? dyn.decode(String.self, forKey: AnyKey("aliKeySecret"))) ?? "" }
        }
    }
}

struct AnyKey: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }
    init(_ s: String) { stringValue = s }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { return nil }
}

struct AppConfig: Codable {
    var providers: [Provider] = []
    var refreshMinutes: Int = 5
    var autoLaunch: Bool = false
    var schemaVersion: Int? = nil

    static var dirURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AIBalance", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
    static var fileURL: URL { dirURL.appendingPathComponent("config.json") }

    static func load() -> AppConfig {
        var cfg = AppConfig()
        guard let data = try? Data(contentsOf: fileURL),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            cfg.providers = seedProviders()
            return cfg
        }
        if let minutes = obj["refreshMinutes"] as? Int { cfg.refreshMinutes = minutes }
        if let auto = obj["autoLaunch"] as? Bool { cfg.autoLaunch = auto }
        if let arr = obj["providers"] as? [[String: Any]],
           let json = try? JSONSerialization.data(withJSONObject: arr),
           let list = try? JSONDecoder().decode([Provider].self, from: json), !list.isEmpty {
            cfg.providers = list
        } else {
            cfg.providers = seedProviders(alias: obj)
        }
        // 旧配置升级：补齐新接入的厂商（不覆盖用户已有条目、不写入任何密钥）
        if (obj["schemaVersion"] as? Int) == nil {
            for preset in [ProviderPresets.kimi, ProviderPresets.minimax,
                           ProviderPresets.volcengine, ProviderPresets.tencent] {
                if !cfg.providers.contains(where: { $0.type == preset.type && $0.type != "http" }),
                   !cfg.providers.contains(where: { $0.name == preset.name }) {
                    cfg.providers.append(preset)
                }
            }
            cfg.schemaVersion = 2
            cfg.save()
        }
        return cfg
    }

    static func seedProviders(alias legacy: [String: Any] = [:]) -> [Provider] {
        var list: [Provider] = []
        var ds = ProviderPresets.deepseek
        ds.apiKey = (legacy["deepseekKey"] as? String) ?? ""
        list.append(ds)

        var qw = ProviderPresets.qwen
        qw.cloudId = (legacy["aliAccessKeyId"] as? String) ?? ""
        qw.cloudSecret = (legacy["aliAccessKeySecret"] as? String) ?? ""
        list.append(qw)

        var zp = ProviderPresets.zhipu
        zp.apiKey = (legacy["zhipuKey"] as? String) ?? ""
        list.append(zp)

        list.append(ProviderPresets.kimi)
        list.append(ProviderPresets.minimax)
        list.append(ProviderPresets.volcengine)
        list.append(ProviderPresets.tencent)
        return list
    }

    func save() {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(self) {
            try? data.write(to: AppConfig.fileURL)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600],
                                                   ofItemAtPath: AppConfig.fileURL.path)
        }
    }
}

// MARK: - 预设（中国大陆主流模型）

enum ProviderPresets {
    static let deepseek = Provider(
        name: "DeepSeek",
        url: "https://api.deepseek.com/user/balance",
        amountPath: "balance_infos.0.total_balance",
        detailTemplate: "充值 ¥{balance_infos.0.topped_up_balance} · 赠送 ¥{balance_infos.0.granted_balance}",
        unit: "CNY", link: "https://platform.deepseek.com")

    static let qwen = Provider(
        name: "千问 · 阿里云",
        type: "aliyun",
        detailTemplate: "阿里云账户可用额度",
        unit: "CNY", link: "https://platform.qianwenai.com")

    static let zhipu = Provider(
        name: "智谱 GLM",
        url: "https://open.bigmodel.cn/api/biz/account/query-customer-account-report",
        amountPath: "data.availableBalance",
        detailTemplate: "充值 ¥{data.rechargeAmount} · 已用 ¥{data.totalSpendAmount}",
        unit: "CNY", link: "https://open.bigmodel.cn")

    static let kimi = Provider(
        name: "Kimi · Moonshot",
        url: "https://api.moonshot.cn/v1/users/me/balance",
        amountPath: "data.available_balance",
        detailTemplate: "现金 ¥{data.cash_balance} · 代金券 ¥{data.voucher_balance}",
        unit: "CNY", link: "https://platform.moonshot.cn")

    static let minimax = Provider(
        name: "MiniMax",
        url: "https://api.minimaxi.com/account/query_balance",
        amountPath: "available_amount",
        detailTemplate: "现金 ¥{cash_balance} · 代金券 ¥{voucher_balance}",
        unit: "CNY", link: "https://platform.minimaxi.com")

    static let volcengine = Provider(
        name: "火山引擎 · 方舟",
        type: "volcengine",
        detailTemplate: "火山账户可用余额",
        unit: "CNY", link: "https://console.volcengine.com/ark")

    static let tencent = Provider(
        name: "腾讯云 · 混元",
        type: "tencent",
        detailTemplate: "腾讯云账户可用余额",
        unit: "CNY", link: "https://console.cloud.tencent.com/hunyuan")

    static let blank = Provider()

    static var all: [(String, Provider)] {
        [("DeepSeek", deepseek), ("智谱 GLM", zhipu), ("Kimi · Moonshot", kimi),
         ("MiniMax", minimax), ("千问 · 阿里云（AK/SK）", qwen),
         ("火山引擎 · 方舟（AK/SK）", volcengine), ("腾讯云 · 混元（AK/SK）", tencent),
         ("自定义接口", blank)]
    }
}

// MARK: - 接口

struct BalanceResult {
    var amount: Double?
    var unit: String = "CNY"
    var detail: String = ""
    var ok: Bool = false
}

enum BalanceFetcher {

    static func fetch(_ p: Provider) async -> BalanceResult {
        switch p.type {
        case "aliyun":     return await aliyun(ak: p.cloudId, sk: p.cloudSecret)
        case "tencent":    return await tencent(sid: p.cloudId, skey: p.cloudSecret)
        case "volcengine": return await volcengine(ak: p.cloudId, sk: p.cloudSecret)
        default:           return await http(p)
        }
    }

    static func getJSON(_ req: URLRequest) async throws -> Any {
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw NSError(domain: "AIBalance", code: http.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: "HTTP \(http.statusCode) \(body.prefix(120))"])
        }
        if let obj = try? JSONSerialization.jsonObject(with: data) { return obj }
        throw NSError(domain: "AIBalance", code: -1,
                      userInfo: [NSLocalizedDescriptionKey: "返回内容不是 JSON"])
    }

    static func http(_ p: Provider) async -> BalanceResult {
        guard !p.url.isEmpty else { return BalanceResult(unit: p.unit, detail: "未配置请求地址") }
        guard let url = URL(string: p.url) else { return BalanceResult(unit: p.unit, detail: "地址格式不对") }

        if p.apiKey.isEmpty { return BalanceResult(unit: p.unit, detail: "填 API Key 即可显示") }

        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("Bearer \(p.apiKey)", forHTTPHeaderField: "Authorization")

        do {
            let obj = try await getJSON(req)
            guard let raw = value(at: p.amountPath, in: obj), let amount = toDouble(raw) else {
                return BalanceResult(unit: p.unit, detail: messageHint(obj) ?? "未在 \(p.amountPath) 找到余额")
            }
            var detail = render(p.detailTemplate, in: obj)
            if detail.isEmpty { detail = p.name }
            if amount < -0.004 { detail = "已欠费 · " + detail }
            return BalanceResult(amount: amount, unit: p.unit, detail: detail, ok: true)
        } catch {
            var msg = short(error.localizedDescription)
            if msg.contains("HTTP 401") { msg = "Key 无效或无权限（部分平台需管理员密钥）" }
            return BalanceResult(unit: p.unit, detail: msg)
        }
    }

    // MARK: 阿里云（BssOpenApi，RPC 签名）

    static func aliyun(ak: String, sk: String) async -> BalanceResult {
        guard !ak.isEmpty, !sk.isEmpty else { return BalanceResult(detail: "填阿里云 AccessKey ID / Secret 即可显示") }
        do {
            let query = RPC.sign(action: "QueryAccountBalance", version: "2017-12-14", ak: ak, sk: sk)
            var comps = URLComponents(string: "https://business.aliyuncs.com/")!
            comps.percentEncodedQuery = query
            guard let url = comps.url else { return BalanceResult(detail: "签名失败") }
            let obj = try await getJSON(URLRequest(url: url))
            guard let dict = obj as? [String: Any], let data = dict["Data"] as? [String: Any] else {
                return BalanceResult(detail: short((obj as? [String: Any])?["Message"] as? String ?? "无返回数据"))
            }
            let amount = firstNumber(data, ["AvailableAmount", "AvailableCashAmount"]) ?? 0
            let currency = (data["Currency"] as? String) ?? "CNY"
            return BalanceResult(amount: amount, unit: currency, detail: "阿里云账户可用额度", ok: true)
        } catch {
            return BalanceResult(detail: short(error.localizedDescription))
        }
    }

    // MARK: 腾讯云（TC3-HMAC-SHA256）

    static func tencent(sid: String, skey: String) async -> BalanceResult {
        guard !sid.isEmpty, !skey.isEmpty else { return BalanceResult(detail: "填腾讯云 SecretId / SecretKey 即可显示") }
        let host = "billing.tencentcloudapi.com"
        let action = "QueryAccountBalance"
        let version = "2018-07-09"
        let service = "billing"
        let body = "{}"
        let timestamp = Int(Date().timeIntervalSince1970)
        let dateFmt = DateFormatter()
        dateFmt.locale = Locale(identifier: "en_US_POSIX")
        dateFmt.timeZone = TimeZone(identifier: "UTC")
        dateFmt.dateFormat = "yyyy-MM-dd"
        let date = dateFmt.string(from: Date())

        let contentType = "application/json; charset=utf-8"
        let canonicalHeaders = "content-type:\(contentType)\nhost:\(host)\nx-tc-action:\(action.lowercased())\n"
        let signedHeaders = "content-type;host;x-tc-action"
        let payloadHash = SHA.hashHex(body)
        let canonicalRequest = "POST\n/\n\n\(canonicalHeaders)\n\(signedHeaders)\n\(payloadHash)"
        let scope = "\(date)/\(service)/tc3_request"
        let toSign = "TC3-HMAC-SHA256\n\(timestamp)\n\(scope)\n\(SHA.hashHex(canonicalRequest))"
        let kDate = HMAC256(Data(skey.utf8), date)
        let kService = HMAC256(kDate.data, service)
        let kSigning = HMAC256(kService.data, "tc3_request")
        let signature = HMAC256(kSigning.data, toSign).hex

        var req = URLRequest(url: URL(string: "https://\(host)/")!)
        req.httpMethod = "POST"
        req.timeoutInterval = 15
        req.httpBody = Data(body.utf8)
        req.setValue(contentType, forHTTPHeaderField: "Content-Type")
        req.setValue(action, forHTTPHeaderField: "X-TC-Action")
        req.setValue(version, forHTTPHeaderField: "X-TC-Version")
        req.setValue(String(timestamp), forHTTPHeaderField: "X-TC-Timestamp")
        req.setValue("TC3-HMAC-SHA256 Credential=\(sid)/\(scope), SignedHeaders=\(signedHeaders), Signature=\(signature)",
                     forHTTPHeaderField: "Authorization")

        do {
            let obj = try await getJSON(req)
            guard let dict = obj as? [String: Any],
                  let resp = dict["Response"] as? [String: Any] else {
                return BalanceResult(detail: short(messageHint(obj) ?? "无返回数据"))
            }
            if let err = resp["Error"] as? [String: Any] {
                return BalanceResult(detail: short((err["Message"] as? String) ?? "接口报错"))
            }
            guard let amount = firstNumber(resp, ["RealBalance", "AvailableBalance", "Balance", "CashBalance"]) else {
                return BalanceResult(detail: "未找到余额字段")
            }
            return BalanceResult(amount: amount, detail: "腾讯云账户可用余额", ok: true)
        } catch {
            return BalanceResult(detail: short(error.localizedDescription))
        }
    }

    // MARK: 火山引擎（Signature V4）

    static func volcengine(ak: String, sk: String) async -> BalanceResult {
        guard !ak.isEmpty, !sk.isEmpty else { return BalanceResult(detail: "填火山 AccessKey ID / Secret 即可显示") }
        let host = "open.volcengineapi.com"
        let service = "billing"
        let region = "cn-north-1"
        let query = "Action=QueryBalanceAcct&Version=2022-01-01"

        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone(identifier: "UTC")
        df.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        let xDate = df.string(from: Date())
        let date = String(xDate.prefix(8))

        let payloadHash = SHA.hashHex("")
        let canonicalHeaders = "host:\(host)\nx-content-sha256:\(payloadHash)\nx-date:\(xDate)\n"
        let signedHeaders = "host;x-content-sha256;x-date"
        let canonicalRequest = "GET\n/\n\(query)\n\(canonicalHeaders)\n\(signedHeaders)\n\(payloadHash)"
        let scope = "\(date)/\(region)/\(service)/request"
        let toSign = "HMAC-SHA256\n\(xDate)\n\(scope)\n\(SHA.hashHex(canonicalRequest))"
        let kDate = HMAC256(Data(sk.utf8), date)
        let kRegion = HMAC256(kDate.data, region)
        let kService = HMAC256(kRegion.data, service)
        let kSigning = HMAC256(kService.data, "request")
        let signature = HMAC256(kSigning.data, toSign).hex

        var req = URLRequest(url: URL(string: "https://\(host)/?\(query)")!)
        req.timeoutInterval = 15
        req.setValue(xDate, forHTTPHeaderField: "X-Date")
        req.setValue(payloadHash, forHTTPHeaderField: "X-Content-Sha256")
        req.setValue("HMAC-SHA256 Credential=\(ak)/\(scope), SignedHeaders=\(signedHeaders), Signature=\(signature)",
                     forHTTPHeaderField: "Authorization")

        do {
            let obj = try await getJSON(req)
            guard let dict = obj as? [String: Any] else { return BalanceResult(detail: "无返回数据") }
            if let meta = dict["ResponseMetadata"] as? [String: Any],
               let err = meta["Error"] as? [String: Any] {
                return BalanceResult(detail: short((err["Message"] as? String) ?? "接口报错"))
            }
            var target: [String: Any] = dict
            if let result = dict["Result"] as? [String: Any] { target = result }
            guard let amount = firstNumber(target, ["AvailableBalance", "CashBalance", "CreditLimit"]) else {
                return BalanceResult(detail: "未找到余额字段")
            }
            return BalanceResult(amount: amount, detail: "火山账户可用余额", ok: true)
        } catch {
            return BalanceResult(detail: short(error.localizedDescription))
        }
    }

    // MARK: 工具

    static func firstNumber(_ dict: [String: Any], _ keys: [String]) -> Double? {
        for key in keys {
            if let v = dict[key], let d = toDouble(v) { return d }
            if let s = dict[key] as? String, let d = Double(s) { return d }
        }
        return nil
    }

    static func value(at path: String, in root: Any) -> Any? {
        guard !path.isEmpty else { return nil }
        var cur: Any? = root
        for comp in path.split(separator: ".") {
            let key = String(comp)
            if let dict = cur as? [String: Any] {
                cur = dict[key]
            } else if let arr = cur as? [Any], let idx = Int(key), arr.indices.contains(idx) {
                cur = arr[idx]
            } else { return nil }
        }
        return cur
    }

    static func toDouble(_ v: Any) -> Double? {
        if let d = v as? Double { return d }
        if let i = v as? Int { return Double(i) }
        if let n = v as? NSNumber { return n.doubleValue }
        if let s = v as? String { return Double(s) }
        return nil
    }

    static func render(_ template: String, in root: Any) -> String {
        guard !template.isEmpty, let regex = try? NSRegularExpression(pattern: "\\{([^}]+)\\}") else { return "" }
        let ns = template as NSString
        let matches = regex.matches(in: template, range: NSRange(location: 0, length: ns.length))
        var out = template
        for m in matches.reversed() {
            let path = ns.substring(with: NSRange(location: m.range.location + 1, length: m.range.length - 2))
            let raw = value(at: path, in: root)
            var text = "—"
            if let d = raw.flatMap(toDouble) { text = String(format: "%.2f", abs(d) < 0.005 ? 0 : d) }
            else if let s = raw as? String { text = s }
            out = (out as NSString).replacingCharacters(in: m.range, with: text)
        }
        return out
    }

    static func messageHint(_ obj: Any) -> String? {
        guard let dict = obj as? [String: Any] else { return nil }
        for key in ["msg", "message", "error", "Message"] {
            if let s = dict[key] as? String { return s }
            if let e = dict[key] as? [String: Any], let s = e["message"] as? String { return s }
        }
        return nil
    }

    static func short(_ s: String) -> String { s.count > 80 ? String(s.prefix(80)) + "…" : s }
}

// MARK: - 加密工具

enum SHA {
    static func hashHex(_ s: String) -> String {
        let digest = SHA256.hash(data: Data(s.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

struct HMACResult {
    let data: Data
    var hex: String { data.map { String(format: "%02x", $0) }.joined() }
}

func HMAC256(_ key: Data, _ message: String) -> HMACResult {
    let mac = HMAC<SHA256>.authenticationCode(for: Data(message.utf8),
                                              using: SymmetricKey(data: key))
    return HMACResult(data: Data(mac))
}

enum RPC {
    static func encode(_ s: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-_.~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }

    static func sign(action: String, version: String, ak: String, sk: String) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = TimeZone(identifier: "UTC")
        fmt.dateFormat = "yyyy-MM-dd'T'HH:mm:ss'Z'"
        var p: [String: String] = [
            "AccessKeyId": ak, "Action": action, "Format": "JSON",
            "SignatureMethod": "HMAC-SHA1", "SignatureNonce": UUID().uuidString,
            "SignatureVersion": "1.0", "Timestamp": fmt.string(from: Date()), "Version": version,
        ]
        let canonical = p.keys.sorted().map { encode($0) + "=" + encode(p[$0]!) }.joined(separator: "&")
        let toSign = "GET&" + encode("/") + "&" + encode(canonical)
        let mac = HMAC<Insecure.SHA1>.authenticationCode(for: Data(toSign.utf8),
                                                         using: SymmetricKey(data: Data((sk + "&").utf8)))
        p["Signature"] = Data(mac).base64EncodedString()
        return p.keys.sorted().map { encode($0) + "=" + encode(p[$0]!) }.joined(separator: "&")
    }
}

// MARK: - 状态

struct Row: Identifiable {
    let id: String
    var name: String
    var amount: Double?
    var unit: String
    var detail: String
    var link: String
    var updated: Date?
}

@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    @Published var rows: [Row] = []
    @Published var config: AppConfig = AppConfig.load()
    @Published var refreshing = false
    @Published var lastUpdated: Date?

    var onStatusText: ((String) -> Void)?
    private var timer: Timer?

    var total: Double { rows.compactMap { $0.amount }.reduce(0, +) }
    var totalText: String {
        let unit = rows.first { $0.amount != nil }?.unit ?? "CNY"
        return "\(unit == "CNY" ? "¥" : unit + " ")\(AppState.fmt(total))"
    }
    static func fmt(_ v: Double) -> String { String(format: "%.2f", abs(v) < 0.005 ? 0 : v) }

    func start() {
        scheduleTimer()
        Task { await refresh() }
    }

    func scheduleTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: Double(max(config.refreshMinutes, 1)) * 60,
                                     repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        }
    }

    func refresh() async {
        guard !refreshing else { return }
        refreshing = true
        let providers = config.providers.filter { $0.enabled }

        var results: [String: BalanceResult] = [:]
        await withTaskGroup(of: (String, BalanceResult).self) { group in
            for p in providers { group.addTask { (p.id, await BalanceFetcher.fetch(p)) } }
            for await (id, result) in group { results[id] = result }
        }

        let now = Date()
        rows = providers.map { p in
            let r = results[p.id] ?? BalanceResult(detail: "无结果")
            return Row(id: p.id, name: p.name, amount: r.amount,
                       unit: r.unit.isEmpty ? p.unit : r.unit, detail: r.detail,
                       link: p.link, updated: now)
        }
        lastUpdated = now
        refreshing = false
        onStatusText?(totalText)
    }

    func saveConfig() {
        config.save()
        applyAutoLaunch()
        scheduleTimer()
        Task { await refresh() }
    }

    func applyAutoLaunch() {
        let plistPath = NSString(string: "~/Library/LaunchAgents/com.chiniyao.aibalance.plist").expandingTildeInPath
        let fm = FileManager.default
        if config.autoLaunch {
            let plist: [String: Any] = ["Label": "com.chiniyao.aibalance",
                                        "ProgramArguments": [Bundle.main.executablePath ?? ""],
                                        "RunAtLoad": true]
            if let d = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) {
                try? fm.createDirectory(atPath: NSString(string: "~/Library/LaunchAgents").expandingTildeInPath,
                                        withIntermediateDirectories: true)
                try? d.write(to: URL(fileURLWithPath: plistPath))
            }
        } else {
            try? fm.removeItem(atPath: plistPath)
        }
    }
}

// MARK: - 面板

struct PanelView: View {
    @ObservedObject var state: AppState
    var onOpenSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("AI 余额").font(.system(size: 14, weight: .semibold))
                Spacer()
                Button { Task { await state.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless).help("立即刷新")
                Button(action: onOpenSettings) { Image(systemName: "gearshape") }
                    .buttonStyle(.borderless).help("设置 / 添加供应商")
            }
            .padding(.bottom, 10)

            Divider()

            if state.rows.count > 6 {
                ScrollView { rowsStack }.frame(height: 300)
            } else {
                rowsStack
            }

            HStack {
                Text("合计").font(.system(size: 12, weight: .medium))
                Spacer()
                Text(state.totalText).font(.system(size: 13, weight: .bold, design: .monospaced))
            }
            .padding(.top, 8)

            Text(footerText).font(.system(size: 9)).foregroundStyle(.tertiary).padding(.top, 6)
        }
        .padding(14)
        .frame(width: 336)
    }

    var rowsStack: some View {
        VStack(spacing: 0) {
            ForEach(state.rows) { row in
                HStack(spacing: 8) {
                    Circle().fill(row.amount == nil ? Color.secondary.opacity(0.3) : Color.green)
                        .frame(width: 6, height: 6)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            Text(row.name).font(.system(size: 12, weight: .medium))
                            if !row.link.isEmpty, let url = URL(string: row.link) {
                                Button { NSWorkspace.shared.open(url) } label: {
                                    Image(systemName: "arrow.up.right").font(.system(size: 8))
                                }
                                .buttonStyle(.borderless).foregroundStyle(.tertiary).help("打开官网")
                            }
                        }
                        Text(row.detail).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Text(row.amount == nil ? "—" : AppState.fmt(row.amount!))
                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                    Text(row.amount == nil ? "" : row.unit)
                        .font(.system(size: 9)).foregroundStyle(.secondary)
                        .frame(width: 26, alignment: .leading)
                }
                .padding(.vertical, 6)
                Divider().opacity(0.35)
            }
        }
    }

    var footerText: String {
        let f = DateFormatter(); f.dateFormat = "HH:mm"
        let t = state.lastUpdated.map { f.string(from: $0) } ?? "—"
        return "每 \(state.config.refreshMinutes) 分钟刷新 · 最近更新 \(t)"
    }
}

// MARK: - 设置

struct SettingsView: View {
    @ObservedObject var state: AppState
    @State private var editing: Provider?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("供应商 · \(state.config.providers.count) 家").font(.system(size: 13, weight: .semibold))
                Spacer()
                Button {
                    editing = ProviderPresets.blank
                } label: { Label("添加", systemImage: "plus") }
            }

            ScrollView {
                VStack(spacing: 0) {
                    ForEach(state.config.providers) { p in
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.name).font(.system(size: 12, weight: .medium))
                                Text(subtitle(p)).font(.system(size: 9)).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            Toggle("", isOn: bindingEnabled(p)).labelsHidden()
                                .toggleStyle(.switch).controlSize(.mini)
                            Button("编辑") { editing = p }.controlSize(.small)
                            Button("删除") { remove(p) }.controlSize(.small)
                        }
                        .padding(.vertical, 5)
                        Divider().opacity(0.35)
                    }
                }
            }
            .frame(height: min(CGFloat(max(state.config.providers.count, 1)) * 40 + 6, 300))

            Divider()

            HStack {
                Text("自动刷新").font(.system(size: 11))
                Spacer()
                Stepper(value: $state.config.refreshMinutes, in: 1...120) {
                    Text("\(state.config.refreshMinutes) 分钟").font(.system(size: 11))
                }
            }
            Toggle("开机自动启动", isOn: $state.config.autoLaunch).font(.system(size: 11))

            HStack(spacing: 8) {
                Text("密钥只存本机，界面全部掩码").font(.system(size: 9)).foregroundStyle(.tertiary)
                Spacer()
                Button("保存并刷新") { state.saveConfig() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 480, height: 470, alignment: .top)
        .sheet(item: $editing) { p in
            EditorView(provider: p) { saved in
                if let idx = state.config.providers.firstIndex(where: { $0.id == saved.id }) {
                    state.config.providers[idx] = saved
                } else {
                    state.config.providers.append(saved)
                }
                state.saveConfig()
                editing = nil
            } onCancel: { editing = nil }
        }
    }

    func subtitle(_ p: Provider) -> String {
        if p.type != "http" {
            let name = ["aliyun": "阿里云", "tencent": "腾讯云", "volcengine": "火山引擎"][p.type] ?? p.type
            return p.cloudId.isEmpty ? "\(name) · 未配置 AK/SK" : "\(name) · 已配置 AK/SK"
        }
        return p.url.isEmpty ? "未配置地址" : p.url
    }

    func bindingEnabled(_ p: Provider) -> Binding<Bool> {
        Binding(get: { p.enabled }, set: { v in
            if let idx = state.config.providers.firstIndex(where: { $0.id == p.id }) {
                state.config.providers[idx].enabled = v
                state.saveConfig()
            }
        })
    }

    func remove(_ p: Provider) {
        state.config.providers.removeAll { $0.id == p.id }
        state.saveConfig()
    }
}

struct EditorView: View {
    @State var provider: Provider
    var onSave: (Provider) -> Void
    var onCancel: () -> Void
    @State private var testText: String = ""
    @State private var testing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("编辑供应商").font(.system(size: 13, weight: .semibold))
                Spacer()
                Menu("套用预设") {
                    ForEach(ProviderPresets.all, id: \.0) { item in
                        Button(item.0) {
                            var p = item.1
                            p.id = provider.id
                            provider = p
                            testText = ""
                        }
                    }
                }
                .menuStyle(.borderlessButton).fixedSize()
            }

            TextField("名称", text: $provider.name).textFieldStyle(.roundedBorder)

            Picker("类型", selection: $provider.type) {
                Text("接口 Key").tag("http")
                Text("阿里云").tag("aliyun")
                Text("腾讯云").tag("tencent")
                Text("火山引擎").tag("volcengine")
            }
            .pickerStyle(.segmented)

            if provider.type == "http" {
                TextField("请求地址", text: $provider.url).textFieldStyle(.roundedBorder)
                SecureField("API Key（Bearer）", text: $provider.apiKey).textFieldStyle(.roundedBorder)
                TextField("余额字段路径，如 data.balance", text: $provider.amountPath)
                    .textFieldStyle(.roundedBorder)
                TextField("说明模板，如 账户 ¥{data.rechargeAmount}", text: $provider.detailTemplate)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    TextField("单位", text: $provider.unit).textFieldStyle(.roundedBorder).frame(width: 70)
                    TextField("官网链接（可选）", text: $provider.link).textFieldStyle(.roundedBorder)
                }
            } else {
                Text(cloudHint).font(.system(size: 10)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                TextField(cloudIdLabel, text: $provider.cloudId).textFieldStyle(.roundedBorder)
                SecureField(cloudSecretLabel, text: $provider.cloudSecret).textFieldStyle(.roundedBorder)
            }

            HStack(spacing: 8) {
                Button(testing ? "测试中…" : "测试") {
                    testing = true
                    testText = ""
                    let snapshot = provider
                    Task {
                        let r = await BalanceFetcher.fetch(snapshot)
                        await MainActor.run {
                            testing = false
                            if let a = r.amount {
                                testText = "✓ \(AppState.fmt(a)) \(r.unit) · \(r.detail)"
                            } else {
                                testText = "✗ " + r.detail
                            }
                        }
                    }
                }
                .disabled(testing)

                Text(testText).font(.system(size: 10))
                    .foregroundStyle(testText.hasPrefix("✗") ? .red : .secondary)
                    .lineLimit(2)
                Spacer()
                Button("取消") { onCancel() }
                Button("保存") { onSave(provider) }.keyboardShortcut(.defaultAction)
            }

            Spacer(minLength: 0)
        }
        .padding(18)
        .frame(width: 440, height: provider.type == "http" ? 410 : 300, alignment: .top)
    }

    var cloudHint: String {
        switch provider.type {
        case "aliyun": return "阿里云：RAM → AccessKey 管理创建，权限给 AliyunBSSReadOnlyAccess（只读账务）。"
        case "tencent": return "腾讯云：访问管理 CAM → API 密钥管理创建 SecretId/SecretKey，账号需有财务权限。"
        default: return "火山引擎：控制台 → 访问控制 → 密钥管理创建 AccessKey，需费用中心只读权限。"
        }
    }

    var cloudIdLabel: String {
        switch provider.type {
        case "tencent": return "SecretId"
        default: return "AccessKey ID"
        }
    }

    var cloudSecretLabel: String {
        switch provider.type {
        case "tencent": return "SecretKey"
        default: return "Secret Access Key"
        }
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate {
    var statusItem: NSStatusItem!
    var popover: NSPopover!
    var settingsWindow: NSWindow?
    let state = AppState.shared

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "creditcard.fill", accessibilityDescription: "AI 余额")
            button.imagePosition = .imageLeading
            button.title = " …"
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
            button.target = self
            button.action = #selector(togglePopover)
        }
        state.onStatusText = { [weak self] text in self?.statusItem.button?.title = " " + text }

        let root = PanelView(state: state, onOpenSettings: { [weak self] in self?.openSettings() })
        let controller = NSHostingController(rootView: root)
        popover = NSPopover()
        popover.behavior = .transient
        popover.animates = false
        popover.contentViewController = controller

        state.start()

        if CommandLine.arguments.contains("--demo-settings") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                NSApp.activate(ignoringOtherApps: true)
                self?.openSettings()
            }
        }
        if CommandLine.arguments.contains("--demo-popover") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [weak self] in
                NSApp.activate(ignoringOtherApps: true)
                self?.popover.behavior = .applicationDefined
                self?.togglePopover()
            }
        }
    }

    @objc func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.behavior = .transient
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    func openSettings() {
        popover.performClose(nil)
        if let w = settingsWindow {
            w.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let hosting = NSHostingView(rootView: SettingsView(state: state))
        hosting.frame = NSRect(x: 0, y: 0, width: 480, height: 500)
        let w = NSWindow(contentRect: hosting.frame,
                         styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.title = "AI 余额 · 设置"
        w.contentView = hosting
        w.isReleasedWhenClosed = false
        w.center()
        settingsWindow = w
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

// MARK: - 入口

if CommandLine.arguments.contains("--selftest") {
    let cfg = AppConfig.load()
    let sem = DispatchSemaphore(value: 0)
    Task {
        for p in cfg.providers {
            let r = await BalanceFetcher.fetch(p)
            print("\(p.name.padding(toLength: 22, withPad: " ", startingAt: 0)) amount=\(r.amount.map { String(format: "%.2f", $0) } ?? "-")  \(r.detail)")
        }
        sem.signal()
    }
    sem.wait()
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
