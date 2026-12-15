import UIKit
import WebKit

// 去掉键盘上方附件栏（上下箭头+对勾）：iOS 13+ 子类化 WKWebView
// 重写 inputAccessoryView 返回 nil 即可，无需 swizzle 私有类。
final class NoAccessoryWebView: WKWebView {
    override var inputAccessoryView: UIView? { nil }
}

final class ViewController: UIViewController, WKNavigationDelegate, WKUIDelegate {
    private let homeURL = URL(string: "https://muse.ai")!
    private var webView: WKWebView!
    private let progressView = UIProgressView(progressViewStyle: .bar)
    private var progressObservation: NSKeyValueObservation?

    // 登录流程可能跳转到 Meta 账号域名，这些必须留在壳内，
    // 否则登录完回不来；其余外链跳 Safari。
    private let internalHostSuffixes = [
        "muse.ai",
        "meta.com",
        "facebook.com",
        "instagram.com",
        "threads.net"
    ]

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.10, green: 0.10, blue: 0.10, alpha: 1.0) // 与网页深色一致，安全区不露白边

        let configuration = WKWebViewConfiguration()
        // 默认持久化 data store：cookie / localStorage 跨启动保留登录态
        configuration.websiteDataStore = .default()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
        // 打字时只看输入框：输入框聚焦（键盘弹出）时隐藏网页底部标签栏，
        // 失焦恢复。脚本只藏「贴底、够宽、含多个可点项、且不含输入框」的
        // 容器，输入框所在容器被排除，不会误藏。
        let hideBottomNavScript = WKUserScript(
            source: Self.hideBottomNavJS,
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: true
        )
        configuration.userContentController.addUserScript(hideBottomNavScript)

        webView = NoAccessoryWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.backgroundColor = view.backgroundColor
        webView.scrollView.backgroundColor = view.backgroundColor
        webView.isOpaque = false
        // 贴近 Safari 的 UA，降低网页版把壳当成异常客户端拦截登录的概率
        webView.customUserAgent =
            "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) " +
            "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
        webView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(webView)

        progressView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(progressView)

        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: -14), // 网页自身有顶部内边距，往上顶14pt使顶栏紧贴灵动岛下方且中间头像不被挡
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            progressView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            progressView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            progressView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])

        progressObservation = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] webView, _ in
            guard let self else { return }
            self.progressView.progress = Float(webView.estimatedProgress)
            self.progressView.isHidden = webView.estimatedProgress >= 1.0
        }

        webView.load(URLRequest(url: homeURL))
    }

    // 注入脚本：聚焦编辑框时给 html 加 lec-kb 类并标记底部导航，
    // CSS 只在 lec-kb 时隐藏被标记元素；失焦去掉类即恢复。
    private static let hideBottomNavJS = #"""
    (function () {
      if (window.__lecKbNav) return;
      window.__lecKbNav = true;

      var style = document.createElement('style');
      style.textContent =
        'html.lec-kb [data-lec-bottom-nav="1"]{display:none !important;}' +
        '[data-lec-gift="1"]{display:none !important;}';
      (document.head || document.documentElement).appendChild(style);

      function isEditable(el) {
        if (!el) return false;
        var tag = (el.tagName || '').toLowerCase();
        return tag === 'textarea' || tag === 'input' ||
               el.isContentEditable === true ||
               el.getAttribute && el.getAttribute('role') === 'textbox';
      }

      function markBottomNav() {
        var vh = window.innerHeight, vw = window.innerWidth;
        var nodes = document.querySelectorAll('nav, [role="navigation"], div, footer');
        for (var i = 0; i < nodes.length; i++) {
          var el = nodes[i];
          if (el.getAttribute('data-lec-bottom-nav') === '1') continue;
          // 含输入框的容器（输入区）绝不藏
          if (el.querySelector('textarea, input, [contenteditable="true"], [role="textbox"]')) continue;
          var r = el.getBoundingClientRect();
          if (r.height < 36 || r.height > 110) continue;
          if (r.width < vw * 0.8) continue;
          // 贴近视口底部（键盘弹出时布局视口收缩，标签栏仍贴底）
          if (r.bottom < vh - 160 || r.bottom > vh + 4) continue;
          var clickables = el.querySelectorAll('a, button, [role="button"], [role="tab"]');
          if (clickables.length < 3) continue;
          // 只标记最内层符合条件的，避免藏掉整页容器
          var hasMarkedChild = el.querySelector('[data-lec-bottom-nav="1"]');
          if (hasMarkedChild) continue;
          el.setAttribute('data-lec-bottom-nav', '1');
        }
      }

      // 右上角礼物/邀请按钮：优先按无障碍标签匹配，
      // 兜底按位置（右上角小圆形图标按钮）匹配，避免误藏其他按钮
      function markGift() {
        var vw = window.innerWidth;
        var nodes = document.querySelectorAll('button, a, [role="button"]');
        for (var i = 0; i < nodes.length; i++) {
          var el = nodes[i];
          if (el.getAttribute('data-lec-gift') === '1') continue;
          var label = ((el.getAttribute('aria-label') || '') + ' ' +
                       (el.getAttribute('title') || '')).toLowerCase();
          var r = el.getBoundingClientRect();
          var labelled = /invite|gift|refer|邀请|礼物/.test(label);
          var topRightIcon = r.top >= 0 && r.top < 110 &&
                             r.right > vw - 24 && r.left > vw - 96 &&
                             r.width >= 28 && r.width <= 64 &&
                             r.height >= 28 && r.height <= 64 &&
                             el.querySelector('svg, img');
          if (labelled || topRightIcon) {
            el.setAttribute('data-lec-gift', '1');
          }
        }
      }

      // 底栏恢复 bug：划掉/收起键盘时输入框常常仍保持聚焦
      // （activeElement 还是 textarea），只看失焦永远不恢复。
      // 改看键盘是否真的弹出：visualViewport 高度比全高矮 120pt 以上
      // 才算键盘开着；高度恢复即强制去掉 lec-kb，底栏回来。
      var maxVH = Math.max(window.innerHeight,
        window.visualViewport ? window.visualViewport.height : 0);
      function keyboardOpen() {
        if (!window.visualViewport) return isEditable(document.activeElement);
        var h = window.visualViewport.height;
        if (h > maxVH) maxVH = h;
        return (maxVH - h) > 120;
      }

      // 输入框贴键盘：底栏藏了，但输入框容器仍带着给底栏留的
      // 底部偏移，键盘和输入框之间留一条空白。打字时量出空白高度，
      // 把输入框容器整体下移贴到键盘上方；关键盘恢复原位。
      var shiftedEl = null;
      function restoreInput() {
        if (shiftedEl) {
          shiftedEl.style.transform = shiftedEl.getAttribute('data-lec-orig-transform') || '';
          shiftedEl.removeAttribute('data-lec-orig-transform');
          shiftedEl = null;
        }
      }
      function shiftInputToKeyboard() {
        var ae = document.activeElement;
        if (!isEditable(ae) || !window.visualViewport) return;
        if (shiftedEl && document.contains(shiftedEl)) return; // 已下移，不重复量
        // 找输入框容器：向上找含输入框、够宽、不太高、不含底栏的最外层
        var vw = window.innerWidth, container = null, el = ae;
        for (var i = 0; i < 10 && el && el !== document.body; i++) {
          el = el.parentElement;
          if (!el) break;
          var r = el.getBoundingClientRect();
          if (r.width >= vw * 0.8 && r.height >= 40 && r.height <= 200 &&
              !el.querySelector('[data-lec-bottom-nav="1"]')) {
            container = el;
          }
        }
        if (!container) return;
        var visibleBottom = window.visualViewport.offsetTop +
                            window.visualViewport.height;
        var rect = container.getBoundingClientRect();
        var gap = visibleBottom - rect.bottom;
        if (gap <= 12 || gap > 140) return; // 没空白或量错了就不动
        container.setAttribute('data-lec-orig-transform',
                               container.style.transform || '');
        container.style.transform = 'translateY(' + Math.round(gap - 8) + 'px)';
        shiftedEl = container;
      }

      function update() {
        // 先切换显隐再标记，标记出错也不能挡住底栏恢复
        var typing = isEditable(document.activeElement) && keyboardOpen();
        document.documentElement.classList.toggle('lec-kb', typing);
        try { markBottomNav(); } catch (e) {}
        try { markGift(); } catch (e) {}
        try {
          if (typing) shiftInputToKeyboard(); else restoreInput();
        } catch (e) {}
      }

      document.addEventListener('focusin', function () {
        setTimeout(update, 50); setTimeout(update, 350);
      }, true);
      document.addEventListener('focusout', function () {
        // 失焦立即恢复，不等键盘动画；稍后再复查一次
        document.documentElement.classList.remove('lec-kb');
        try { restoreInput(); } catch (e) {}
        setTimeout(update, 120);
      }, true);
      if (window.visualViewport) {
        window.visualViewport.addEventListener('resize', function () {
          update(); setTimeout(update, 150);
        });
      }
      window.addEventListener('resize', function () { update(); });
      window.addEventListener('orientationchange', function () {
        maxVH = 0; setTimeout(update, 300);
      });
      // SPA 重渲染后新出现的标签栏也要能被标记
      var observer = new MutationObserver(function () {
        markGift();
        if (document.documentElement.classList.contains('lec-kb')) markBottomNav();
      });
      observer.observe(document.documentElement, { childList: true, subtree: true });
      markBottomNav();
      markGift();
    })();
    """#

    private func isInternal(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return internalHostSuffixes.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    // 下载类链接 WKWebView 显示不了，硬加载只会弹「帧框加载已中断」，
    // 一律跳 Safari 打开（Safari 会走系统下载）。普通 muse.ai 页面不受影响。
    private let downloadExtensions: Set<String> = [
        "ipa", "zip", "apk", "dmg", "pkg", "exe", "msi",
        "tar", "gz", "tgz", "bz2", "xz", "7z", "rar",
        "hmod", "jar", "mcpack", "mcaddon", "mcworld",
        "bin", "deb", "rpm", "iso", "img"
    ]

    private func isDownload(_ url: URL) -> Bool {
        // Muse 文件存储直链：muse.ai/files/... 一律是文件下载
        if let host = url.host?.lowercased(),
           host == "muse.ai" || host.hasSuffix(".muse.ai"),
           url.path.hasPrefix("/files/") {
            return true
        }
        return downloadExtensions.contains(url.pathExtension.lowercased())
    }

    // MARK: - WKNavigationDelegate

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }
        // 非 http(s)（tel:、mailto: 等）交给系统
        if let scheme = url.scheme?.lowercased(), scheme != "http", scheme != "https" {
            UIApplication.shared.open(url)
            decisionHandler(.cancel)
            return
        }
        // 下载类链接（含 muse.ai/files/ 直链）跳 Safari，不在壳内加载
        if isDownload(url) || navigationAction.shouldPerformDownload {
            UIApplication.shared.open(url)
            decisionHandler(.cancel)
            return
        }
        // 用户点开的外站链接跳 Safari；页面自身跳转（登录重定向等）留在壳内
        if navigationAction.navigationType == .linkActivated, !isInternal(url) {
            UIApplication.shared.open(url)
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    // 兜底：响应是 WKWebView 显示不了的类型（附件下载等），跳 Safari
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationResponse: WKNavigationResponse,
        decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
    ) {
        if !navigationResponse.canShowMIMEType, let url = navigationResponse.response.url {
            UIApplication.shared.open(url)
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    // 取消类错误静默忽略，不弹「加载失败」：
    // NSURLErrorCancelled (-999，跳 Safari/快速连点/重定向取消) 与
    // WebKitErrorDomain 102（帧框加载已中断）。真失败才提示重试。
    private func isCancelledError(_ error: Error) -> Bool {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorCancelled {
            return true
        }
        if nsError.domain == "WebKitErrorDomain", nsError.code == 102 {
            return true
        }
        return false
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if isCancelledError(error) { return }
        showLoadError(error)
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        if isCancelledError(error) { return }
        showLoadError(error)
    }

    private func showLoadError(_ error: Error) {
        if presentedViewController != nil { return }
        let alert = UIAlertController(
            title: "加载失败",
            message: error.localizedDescription,
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "重试", style: .default) { [weak self] _ in
            guard let self else { return }
            if self.webView.url == nil {
                self.webView.load(URLRequest(url: self.homeURL))
            } else {
                self.webView.reload()
            }
        })
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(alert, animated: true)
    }

    // MARK: - WKUIDelegate

    // target=_blank：站内在当前页打开，外站跳 Safari
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let url = navigationAction.request.url {
            if isDownload(url) || navigationAction.shouldPerformDownload {
                UIApplication.shared.open(url)
            } else if isInternal(url) {
                webView.load(URLRequest(url: url))
            } else {
                UIApplication.shared.open(url)
            }
        }
        return nil
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping () -> Void
    ) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default) { _ in completionHandler() })
        present(alert, animated: true)
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (Bool) -> Void
    ) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(false) })
        alert.addAction(UIAlertAction(title: "好", style: .default) { _ in completionHandler(true) })
        present(alert, animated: true)
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptTextInputPanelWithPrompt prompt: String,
        defaultText: String?,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (String?) -> Void
    ) {
        let alert = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
        alert.addTextField { $0.text = defaultText }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(nil) })
        alert.addAction(UIAlertAction(title: "好", style: .default) { _ in
            completionHandler(alert.textFields?.first?.text)
        })
        present(alert, animated: true)
    }
}
