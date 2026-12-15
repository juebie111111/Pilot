import Foundation

/// 注入到 TRAE 工作台 DOM 里执行的脚本。
/// 选择器来自真实页面探测：聊天区 .turn / .user-message__text-content / .turn__agent-message，
/// 输入框 .chat-input-v2-input-box-editable，发送按钮 button.chat-input-v2-send-button。
enum TraeJS {

    static let readState = #"""
    (function () {
      try {
        var turns = Array.prototype.slice.call(document.querySelectorAll('.ai-chat.chat-session .turn'));
        if (!turns.length) {
          turns = Array.prototype.slice.call(document.querySelectorAll('.turn'));
        }
        var messages = [];
        turns.forEach(function (turn, index) {
          var userNode = turn.querySelector('.user-message__text-content, .user-message-query-text');
          var userText = userNode ? (userNode.innerText || '').trim() : '';
          if (userText) {
            messages.push({ id: 't' + index + 'u', role: 'user', text: userText.slice(0, 6000) });
          }
          var agentNode = turn.querySelector('.turn__agent-message');
          var agentText = agentNode ? (agentNode.innerText || '').trim() : '';
          agentText = agentText.replace(/^TRAE\s*\n?/, '');
          var images = [];
          Array.prototype.slice.call(turn.querySelectorAll('img')).forEach(function (img) {
            var src = img.currentSrc || img.src || '';
            var rect = img.getBoundingClientRect();
            if (src && rect.width >= 40 && rect.height >= 40 && !img.closest('.user-message')) {
              images.push(src);
            }
          });
          if (agentText || images.length) {
            messages.push({ id: 't' + index + 'a', role: 'assistant', text: agentText.slice(0, 12000), images: images });
          }
        });
        var busy = !!document.querySelector('.chat-input-v2-container [class*="stop"], .chat-input-v2-container .codicon-debug-stop');
        if (!messages.length) {
          var root = document.querySelector('.ai-chat.chat-session');
          var body = root ? (root.innerText || '').trim() : '';
          if (body) {
            messages.push({ id: 'fallback', role: 'assistant', text: body.slice(-4000) });
          }
        }
        return JSON.stringify({
          messages: messages,
          stop: busy,
          title: document.title,
          url: location.href
        });
      } catch (e) {
        return JSON.stringify({ messages: [], stop: false, error: String(e) });
      }
    })()
    """#

    static let focusComposer = #"""
    (function () {
      try {
        var el = document.querySelector('.chat-input-v2-input-box-editable');
        if (!el) {
          var list = Array.prototype.slice.call(document.querySelectorAll('[contenteditable="true"]')).filter(function (e) {
            var r = e.getBoundingClientRect();
            return r.width > 200 && r.height > 16;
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

    static let clickSend = #"""
    (function () {
      try {
        var button = document.querySelector('button.chat-input-v2-send-button');
        if (!button) return JSON.stringify({ ok: false, reason: 'no-button' });
        if (button.disabled || String(button.className).indexOf('disabled') >= 0) {
          return JSON.stringify({ ok: false, reason: 'disabled' });
        }
        button.click();
        return JSON.stringify({ ok: true });
      } catch (e) {
        return JSON.stringify({ ok: false, reason: String(e) });
      }
    })()
    """#

    static let clickStop = #"""
    (function () {
      try {
        var node = document.querySelector('.chat-input-v2-container [class*="stop"], .chat-input-v2-container .codicon-debug-stop');
        if (!node) return 'false';
        var target = node.closest('button') || node;
        target.click();
        return 'true';
      } catch (e) {
        return 'false';
      }
    })()
    """#

    static let readSessions = #"""
    (function () {
      try {
        var items = Array.prototype.slice.call(document.querySelectorAll('[class*="task-item"]')).filter(function (e) {
          return e.querySelector('[class*="task-title"]') && e.getBoundingClientRect().height > 12;
        });
        var out = items.slice(0, 30).map(function (e, i) {
          var titleNode = e.querySelector('[class*="task-title"]');
          var timeNode = e.querySelector('[class*="task-type-wrap__time"]');
          var cls = String(e.className).toLowerCase();
          return {
            id: 's' + i,
            title: (titleNode ? titleNode.innerText : '').trim().slice(0, 80),
            subtitle: (timeNode ? timeNode.innerText : '').trim().slice(0, 30),
            active: /active|selected|current/.test(cls)
          };
        });
        return JSON.stringify({ sessions: out });
      } catch (e) {
        return JSON.stringify({ sessions: [], error: String(e) });
      }
    })()
    """#

    static func clickSession(index: Int) -> String {
        #"""
        (function () {
          try {
            var items = Array.prototype.slice.call(document.querySelectorAll('[class*="task-item"]')).filter(function (e) {
              return e.querySelector('[class*="task-title"]') && e.getBoundingClientRect().height > 12;
            });
            var el = items[\#(index)];
            if (!el) return 'false';
            el.click();
            return 'true';
          } catch (e) {
            return 'false';
          }
        })()
        """#
    }

    static let readCredits = #"""
    (function () {
      try {
        var node = document.querySelector('.icube-titlebar-cn-free-upgrade-button, [class*="credits"]');
        var text = node ? (node.innerText || '').trim() : '';
        var match = text.match(/([\d,]+(?:\.\d+)?)/);
        return JSON.stringify({ credits: match ? match[1].replace(/,/g, '') : null });
      } catch (e) {
        return JSON.stringify({ credits: null });
      }
    })()
    """#

    static let composerLength = #"""
    (function () {
      try {
        var el = document.querySelector('.chat-input-v2-input-box-editable');
        return JSON.stringify({ length: el ? (el.innerText || '').trim().length : -1 });
      } catch (e) {
        return JSON.stringify({ length: -1 });
      }
    })()
    """#

    static func fetchImageDataURL(_ source: String) -> String {
        let quoted: String
        if let data = try? JSONEncoder().encode(source), let text = String(data: data, encoding: .utf8) {
            quoted = text
        } else {
            quoted = "\"\""
        }
        return """
        (async function () {
          try {
            var response = await fetch(\(quoted), { credentials: 'include' });
            var blob = await response.blob();
            return await new Promise(function (resolve) {
              var reader = new FileReader();
              reader.onloadend = function () { resolve(reader.result || ''); };
              reader.readAsDataURL(blob);
            });
          } catch (e) {
            return '';
          }
        })()
        """
    }

    static let diagnose = #"""
    (function () {
      try {
        return JSON.stringify({
          title: document.title,
          url: location.href,
          turns: document.querySelectorAll('.turn').length,
          composer: !!document.querySelector('.chat-input-v2-input-box-editable'),
          sendButton: !!document.querySelector('button.chat-input-v2-send-button'),
          taskItems: document.querySelectorAll('[class*="task-item"]').length
        });
      } catch (e) {
        return JSON.stringify({ error: String(e) });
      }
    })()
    """#
}
