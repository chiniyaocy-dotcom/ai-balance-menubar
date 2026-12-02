# AI 余额（macOS 菜单栏）

**下载**：[AI-Balance-1.3.dmg](https://github.com/chiniyaocy-dotcom/ai-balance-menubar/releases/download/v1.3/AI-Balance-1.3.dmg) · [zip](https://github.com/chiniyaocy-dotcom/ai-balance-menubar/releases/download/v1.3/AI-Balance-1.3.zip) · [全部发布版本](https://github.com/chiniyaocy-dotcom/ai-balance-menubar/releases)

在一处看 7 家国内大模型平台余额，供应商可增删改。安装包内不含任何密钥。

实时汇总各家大模型平台余额，常驻菜单栏。v1.3 起覆盖中国大陆 7 家主流厂商，供应商可增删改。

## 目录

- `Sources/main.swift` — 全部代码（AppKit + SwiftUI 单文件）
- `Sources/Info.plist` — bundle 元数据（LSUIElement=true，无 Dock 图标）
- `build.sh` — 编译 + 打包 + ad-hoc 签名
- `Dist/` — 分发包：`AI-Balance-1.3.dmg`（拖拽安装）、`AI-Balance-1.3.zip`、`安装说明.md`
- `预览-七家面板.png` / `预览-七家设置.png` — 界面截图

## 构建

```bash
./build.sh
open "build/AI 余额.app"
```

自测（逐家打印余额，不显示任何密钥）：

```bash
"build/AI 余额.app/Contents/MacOS/AIBalance" --selftest
```

## 架构

- `Provider{id,name,type,url,apiKey,amountPath,detailTemplate,unit,link,enabled,cloudId,cloudSecret}`，整个配置是一个数组，新增厂商=加一条记录，无需改代码。
- `type` 决定取数方式：
  - `http` — 通用 JSON：Bearer Key + 点号路径（数组用下标）+ `{path}` 模板拼说明
  - `aliyun` — 阿里云 BssOpenApi `QueryAccountBalance`，RPC HMAC-SHA1 签名
  - `tencent` — 腾讯云财务 `QueryAccountBalance`，TC3-HMAC-SHA256 签名
  - `volcengine` — 火山费用中心 `QueryBalanceAcct`，Signature V4
- 其它厂商（DeepSeek / 智谱 / Kimi / MiniMax）都走 `http` 预设，只要余额路径对就能取。
- 配置存 `~/Library/Application Support/AIBalance/config.json`（600）。旧版字段（`deepseekKey` / `aliAccessKeyId` 等）自动迁移；`schemaVersion` 缺省时自动补齐新厂商条目。

## 凭据与安全

- 二进制与安装包内**不含任何密钥**；密钥只在用户本机配置文件里，界面输入框全部掩码。
- 阿里云 / 腾讯云 / 火山引擎需要云账号 AK/SK（`sk-` 模型 Key 查不到账户余额）；建议用只读子账号。
- MiniMax 余额走 `/account/query_balance`，普通 `sk-api-` Key 可用；`/v1/account/balance` 要 admin key，会 403。

## 分发给他人

`Dist/AI-Balance-1.3.dmg` 直接给出去即可：内含 app、`Applications` 快捷方式、安装说明。分发包不含本机配置，对方首次打开是空配置、自己填 Key。
当前为 ad-hoc 签名、未公证，对方首次打开需右键「打开」，或执行 `xattr -dr com.apple.quarantine "/Applications/AI 余额.app"`。
