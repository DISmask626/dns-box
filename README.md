# 域名工具箱 · iOS 原生版（SwiftUI）

桌面/网页手机版的完整原生重写：**SwiftUI 原生界面，不使用 WebView**，同样包含 4 个页签：

- **生成**：多格式识别（英文/数字/混合/汉字）、中文数字、顺子/对子/豹子/回文/排除等约束、多规则按数量分配、格式库、检测未注册（RDAP + NS）
- **DNS 查询**：A/AAAA/CNAME/MX/TXT/NS/CAA/SOA、Cloudflare/Google/AliDNS、自动间隔与成功数停止、CNAME 目标追踪、常见于桌面的逐条结果卡 + 复制
- **发证检查**：Cloudflare / AliDNS / Google / 任意一个 / Cloudflare+AliDNS、预期解析、自动重试、可发证 / 部分 / 不能统计
- **拼接**：域名与网址左右拼接、逆向拆分、复制、导出 CSV
- **层级提取**：一级 / 二级 / 三级分节、中文域名自动转 Punycode、复制纯域名

数据全部在本机处理，只直接请求 DoH（cloudflare-dns.com / dns.google / dns.alidns.com）和 rdap.org。

## 怎么拿到 IPA（Windows 电脑也能做）

项目已配好 GitHub Actions 自动构建，不需要装 Xcode：

1. 在 GitHub 新建一个空仓库（建议私有）。
2. 把本文件夹 `DomainToolbox` **里面的全部内容**（`project.yml`、`Sources`、`.github`、`README.md`）上传到仓库根目录。
   - 注意：`.github/workflows/ios-build.yml` 必须位于仓库根目录的 `.github/workflows/` 下，否则 Actions 不会出现。
   - 如果网页拖拽上传时 `.github` 文件夹没带上：在仓库页点 **Add file → Create new file**，文件名填 `.github/workflows/ios-build.yml`，把本文件夹里这个文件的内容整段粘贴进去提交即可。
3. 打开仓库的 **Actions** 页 → 选择 **Build unsigned iOS IPA** → 点 **Run workflow**（push 到 main 也会自动触发）。
4. 等 3–5 分钟，进入本次运行页面 → 在 **Artifacts** 下载 `DomainToolbox-unsigned-ipa`（zip），解压得到 **`DomainToolbox.ipa`**。

> 这是未签名 IPA，必须再用自己的 Apple ID 签一次名才能装到 iPhone（见下）。

## 安装到 iPhone（免 99 美元开发者账号）

任选一个签名工具：

- **Sideloadly**（Windows/macOS 都可）：连接手机，把 IPA 拖进去，填 Apple ID 和密码（会申请专用密码），点 Start。
- **爱思助手**（Windows）：工具箱 → IPA 签名 → 导入 IPA、登录 Apple ID 签名 → 安装到设备。
- **AltStore / SideStore**：用 AltServer 在电脑上安装 AltStore 后导入 IPA。

签名后首次启动如果提示“未受信任的开发者”，去 iPhone **设置 → 通用 → VPN 与设备管理** 里信任对应描述文件。
iOS 16 及以上还需要在 **设置 → 隐私与安全性 → 开发者模式** 打开开发者模式并重启（签过名的自签 App 才会出现该选项）。

免费 Apple ID 签名的有效期是 **7 天**，到期后重新用同一工具签名即可（数据在本机，重签不会丢）。

## 改成你自己的 Bundle ID

默认 `project.yml` 里是 `com.example.domaintoolbox`，不会和别人的冲突；如果签名时提示重名或想换，编辑 `project.yml` 里的这一行即可：

```yaml
targets:
  DomainToolbox:
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: com.你的名字.domaintoolbox
```

## 在 Mac 上本地构建（可选）

```bash
brew install xcodegen
cd DomainToolbox
xcodegen generate
open DomainToolbox.xcodeproj   # 在 Xcode 里选签名 Team 后直接 Run
```

或命令行无签名构建：

```bash
xcodebuild -project DomainToolbox.xcodeproj -scheme DomainToolbox \
  -configuration Release -destination 'generic/platform=iOS' -derivedDataPath build \
  CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO clean build
```

## 已知差异

- 与桌面版不同，iOS 版不播放提示音。
- 目录里没有一个能让你直接在手机中点“安装”的已签名包：受苹果规则限制，自签必须使用你自己的 Apple ID。
- 检测未注册使用 RDAP + NS，不做 WHOIS 深度查询（与网页手机版一致）。
