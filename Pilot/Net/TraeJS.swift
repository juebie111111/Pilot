import Foundation

/// 注入到 TRAE 工作台 DOM 里执行的脚本。
/// 选择器采用「多组候选 + 可见性过滤」，等完成 DOM 探测定稿后只需改这里。
enum TraeJS {

    /// 读取当前对话：消息列表、是否正在生成、页面信息。
    static let readState = #"""
    (function () {
      try {
        function visible(e) {
          var r = e.getBoundingClientRect();
          return r.width > 40 && r.height > 6 && getComputedStyle(e).visibility !== 'hidden';
        }
        function pick(selectors, scope) {
          for (var s = 0; s < selectors.length; s++) {
            var nodes = Array.prototype.slice.call((scope || document).querySelectorAll(selectors[s])).filter(visible);
            if (nodes.length) return nodes;
          }
          return [];
        }
        var roots = pick([
          '[class*="interactive-session"]',
          '[class*="chat-container"]',
          '[class*="chat-editor"]',
          '[class*="chat"]'
        ]);
        var root = roots.length ? roots[0] : document.body;
        var items = pick([
          '[class*="chat-message"]',
          '[class*="message-container"]',
          '[class*="interactive-item"]',
          '[class*="chat-row"]',
          '.monaco-list-row'
        ], root);
        items = items.filter(function (e) {
          return !items.some(function (other) { return other !== e && e.contains(other); });
        });
        var messages = [];
        items.forEach(function (e, i) {
          var text = (e.innerText || '').trim();
          if (!text) return;
          var cls = String((e.className || '') + ' ' + (e.getAttribute('aria-label') || '') + ' ' + (e.getAttribute('data-testid') || '')).toLowerCase();
          var role = 'unknown';
          if (/user|human|prompt/.test(cls)) role = 'user';
          else if (/assistant|agent|response|answer/.test(cls)) role = 'assistant';
          messages.push({ id: 'm' + i, role: role, text: text.slice(0, 6000) });
        });
        var buttons = Array.prototype.slice.call(document.querySelectorAll('button, [role="button"], a.action-label'));
        var stop = buttons.some(function (b) {
          var label = ((b.getAttribute('aria-label') || '') + ' ' + (b.getAttribute('title') || '') + ' ' + (b.className || '')).toLowerCase();
          return /停止|stop|cancel/.test(label) && b.offsetParent !== null;
        });
        if (!messages.length) {
          var body = (root.innerText || '').trim();
          if (body) messages.push({ id: 'fallback', role: 'assistant', text: body.slice(-6000) });
        }
        return JSON.stringify({
          messages: messages,
          stop: stop,
          title: document.title,
          url: location.href
        });
      } catch (e) {
        return JSON.stringify({ messages: [], stop: false, error: String(e) });
      }
    })()
    """#

    /// 聚焦对话输入框，返回输入框中心坐标（用于真实鼠标点击）。
    static let focusComposer = #"""
    (function () {
      try {
        var selectors = [
          '[class*="chat-input"] textarea',
          '[class*="chat-input"] [contenteditable="true"]',
          '[class*="interactive-input"] textarea',
          '[class*="interactive-input"] [contenteditable="true"]',
          '[class*="chat"] textarea',
          '[class*="chat"] [contenteditable="true"]',
          'textarea'
        ];
        var el = null;
        for (var i = 0; i < selectors.length && !el; i++) {
          var list = Array.prototype.slice.call(document.querySelectorAll(selectors[i])).filter(function (e) {
            var r = e.getBoundingClientRect();
            return r.width > 80 && r.height > 10 && getComputedStyle(e).visibility !== 'hidden';
          });
          if (list.length) el = list[list.length - 1];
        }
        if (!el) return JSON.stringify({ ok: false });
        el.focus();
        var rect = el.getBoundingClientRect();
        return JSON.stringify({ ok: true, x: rect.left + rect.width / 2, y: rect.top + rect.height / 2 });
      } catch (e) {
        return JSON.stringify({ ok: false });
      }
    })()
    """#

    /// 点击「停止生成」按钮。
    static let clickStop = #"""
    (function () {
      var nodes = Array.prototype.slice.call(document.querySelectorAll('button, [role="button"], a.action-label'));
      for (var i = 0; i < nodes.length; i++) {
        var n = nodes[i];
        var label = ((n.getAttribute('aria-label') || '') + ' ' + (n.getAttribute('title') || '') + ' ' + (n.className || '')).toLowerCase();
        if (/停止|stop|cancel/.test(label) && n.offsetParent !== null) {
          n.click();
          return 'true';
        }
      }
      return 'false';
    })()
    """#

    /// 读取左侧任务/会话列表（启发式，DOM 探测定稿后替换）。
    static let readSessions = #"""
    (function () {
      try {
        var rows = Array.prototype.slice.call(document.querySelectorAll(
          '[class*="task"] .monaco-list-row, [class*="session"] .monaco-list-row, [class*="history"] .monaco-list-row'
        ));
        var out = [];
        rows.forEach(function (e, i) {
          var text = (e.innerText || '').trim();
          if (!text) return;
          var active = /active|selected|focused/.test(String(e.className || '').toLowerCase()) || e.getAttribute('aria-selected') === 'true';
          var lines = text.split('\n').filter(function (l) { return l.trim().length > 0; });
          out.push({
            id: 's' + i,
            title: (lines[0] || text).slice(0, 80),
            subtitle: (lines[1] || '').slice(0, 60),
            active: active
          });
        });
        return JSON.stringify({ sessions: out });
      } catch (e) {
        return JSON.stringify({ sessions: [], error: String(e) });
      }
    })()
    """#

    /// 点击左侧第 index 个任务/会话。
    static func clickSession(index: Int) -> String {
        #"""
        (function () {
          try {
            var rows = Array.prototype.slice.call(document.querySelectorAll(
              '[class*="task"] .monaco-list-row, [class*="session"] .monaco-list-row, [class*="history"] .monaco-list-row'
            ));
            var row = rows[\#(index)];
            if (!row) return JSON.stringify({ ok: false });
            row.click();
            return JSON.stringify({ ok: true });
          } catch (e) {
            return JSON.stringify({ ok: false });
          }
        })()
        """#
    }

    /// 读取右上角/状态栏里的积分余额。
    static let readCredits = #"""
    (function () {
      try {
        var nodes = document.querySelectorAll('div, span, a, button');
        var found = null;
        for (var i = 0; i < nodes.length && i < 5000; i++) {
          var n = nodes[i];
          if (n.children.length > 3) continue;
          var t = (n.innerText || '').trim();
          if (!t || t.length > 40) continue;
          if (/积分|credits?/i.test(t)) {
            var m = t.match(/([\d,]+(?:\.\d+)?)/);
            if (m) found = m[1].replace(/,/g, '');
          }
        }
        return JSON.stringify({ credits: found });
      } catch (e) {
        return JSON.stringify({ credits: null });
      }
    })()
    """#

    /// 页面自检，用于设置页的「连接诊断」。
    static let diagnose = #"""
    (function () {
      try {
        return JSON.stringify({
          title: document.title,
          url: location.href,
          textareas: document.querySelectorAll('textarea').length,
          editables: document.querySelectorAll('[contenteditable="true"]').length,
          buttons: document.querySelectorAll('button, [role="button"]').length
        });
      } catch (e) {
        return JSON.stringify({ error: String(e) });
      }
    })()
    """#
}
