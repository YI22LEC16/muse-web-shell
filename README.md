# Muse 网页版壳（硬包）

最小 WKWebView 壳 App，打开 https://muse.ai。

- 显示名：Muse
- 包名：dev.lec.museweb
- 图标：奶龙头像
- 进度条（无下拉刷新、无前后退手势）
- 外站链接跳 Safari，Meta 登录域名留在壳内
- 下载类链接（.ipa/.zip 等、muse.ai/files/ 直链）跳 Safari 下载，不在壳内加载
- 取消类错误（-999/帧框中断）静默忽略，真失败才弹重试
- cookie 持久化，保持登录

## 注意

- 没有推送通知（硬包壳拿不到 APNs 推送）
- 网页版登录可能被拦截，贴近 Safari 的 UA 只是降低概率
- 未签名 IPA，侧载工具用免费 Apple ID 签名后 7 天过期需刷新

## 构建

GitHub Actions（macos runner）跑 `build-ipa.sh`，产物 artifact 里是
`Muse-web-unsigned.ipa`。本地有 Xcode 的 Mac 也可直接 `bash build-ipa.sh`，
或打开 `MuseWeb.xcodeproj`。
