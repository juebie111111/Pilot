import Foundation

/// 注入到 TRAE 工作台 DOM 里执行的脚本。
enum TraeJS {

    /// 只取真正的回答正文（markdown-renderer），过滤掉文件卡片、命令卡片、思考过程、消耗统计等界面噪音。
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
          var parts = [];
          if (agentNode) {
            Array.prototype.slice.call(agentNode.querySelectorAll('.markdown-renderer')).forEach(function (block) {
              var text = (block.innerText || '').trim();
              if (text && parts.indexOf(text) < 0) parts.push(text);
            });
          }
          var agentText = parts.join('\n\n');

          if (!agentText && agentNode) {
            var clone = agentNode.cloneNode(true);
            Array.prototype.slice.call(clone.querySelectorAll(
              '.core-toolcall-base-card, .run-command-inline, .todo-progress-container, .agent-plan-item, .thinking, .core-expandable-section, .user-message__action-buttons'
            )).forEach(function (node) { node.remove(); });
            agentText = (clone.innerText || '').trim();
          }
          agentText = agentText.replace(/^TRAE\s*\n?/, '');

          var images = [];
          if (agentNode) {
            Array.prototype.slice.call(agentNode.querySelectorAll('img')).forEach(function (img) {
              var src = img.currentSrc || img.src || '';
              var rect = img.getBoundingClientRect();
              if (src && rect.width >= 40 && rect.height >= 40 && !img.closest('.user-message')) {
                images.push(src);
              }
            });
          }

          if (agentText || images.length) {
            messages.push({ id: 't' + index + 'a', role: 'assistant', text: agentText.slice(0, 12000), images: images });
          }
        });

        var busy = !!document.querySelector(
          '.chat-input-v2-container [class*="stop"], .chat-input-v2-container .codicon-debug-stop, .chat-input-v2-container [aria-label*="停止"], .chat-input-v2-container [aria-label*="Stop"]'
        );

        var followups = [];
        var seen = {};
        Array.prototype.slice.call(document.querySelectorAll(
          '.interactive-followup-command, .interactive-followup-reply, .interactive-session-followups *, .interactive-input-followups *'
        )).forEach(function (element) {
          var text = (element.innerText || '').trim();
          var rect = element.getBoundingClientRect();
          if (!text || text.length < 2 || text.length > 100) return;
          if (rect.width < 20 || rect.height < 12) return;
          if (element.querySelector('.interactive-followup-command, .interactive-followup-reply')) return;
          if (seen[text]) return;
          seen[text] = true;
          followups.push(text);
        });

        return JSON.stringify({
          messages: messages,
          stop: busy,
          followups: followups.slice(0, 8),
          title: document.title,
          url: location.href
        });
      } catch (e) {
        return JSON.stringify({ messages: [], stop: false, followups: [], error: String(e) });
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
        var node = document.querySelector(
          '.chat-input-v2-container [class*="stop"], .chat-input-v2-container .codicon-debug-stop, .chat-input-v2-container [aria-label*="停止"]'
        );
        if (!node) return 'false';
        var target = node.closest('button') || node;
        target.click();
        return 'true';
      } catch (e) {
        return 'false';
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

    static let readSessions = #"""
    (function () {
      try {
        var items = Array.prototype.slice.call(document.querySelectorAll('[class*="task-item___"]'));
        var out = [];
        var seen = {};
        items.forEach(function (e) {
          var titleNode = e.querySelector('[class*="task-title"]');
          if (!titleNode) return;
          var rect = e.getBoundingClientRect();
          if (rect.height < 12) return;
          var title = (titleNode.innerText || '').trim().slice(0, 80);
          if (!title || seen[title]) return;
          seen[title] = true;
          var cls = String(e.className).toLowerCase();
          out.push({
            id: 's' + out.length,
            title: title,
            active: /selected|active|current/.test(cls)
          });
        });
        return JSON.stringify({ sessions: out.slice(0, 40) });
      } catch (e) {
        return JSON.stringify({ sessions: [], error: String(e) });
      }
    })()
    """#

    static func clickSession(index: Int) -> String {
        #"""
        (function () {
          try {
            var items = Array.prototype.slice.call(document.querySelectorAll('[class*="task-item___"]')).filter(function (e) {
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

    static func sessionRect(index: Int) -> String {
        #"""
        (function () {
          try {
            var items = Array.prototype.slice.call(document.querySelectorAll('[class*="task-item___"]')).filter(function (e) {
              return e.querySelector('[class*="task-title"]') && e.getBoundingClientRect().height > 12;
            });
            var el = items[\#(index)];
            if (!el) return JSON.stringify({ ok: false });
            var rect = el.getBoundingClientRect();
            return JSON.stringify({ ok: true, x: rect.left + rect.width / 2, y: rect.top + rect.height / 2 });
          } catch (e) {
            return JSON.stringify({ ok: false });
          }
        })()
        """#
    }

    static func clickFollowup(index: Int) -> String {
        #"""
        (function () {
          try {
            var nodes = Array.prototype.slice.call(document.querySelectorAll(
              '.interactive-followup-command, .interactive-followup-reply, .interactive-session-followups *, .interactive-input-followups *'
            )).filter(function (e) {
              var t = (e.innerText || '').trim();
              var r = e.getBoundingClientRect();
              return t && t.length >= 2 && t.length <= 100 && r.width >= 20 && r.height >= 12 &&
                !e.querySelector('.interactive-followup-command, .interactive-followup-reply');
            });
            var el = nodes[\#(index)];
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
          taskItems: document.querySelectorAll('[class*="task-item___"]').length,
          followups: document.querySelectorAll('.interactive-followup-command, .interactive-followup-reply').length
        });
      } catch (e) {
        return JSON.stringify({ error: String(e) });
      }
    })()
    """#
}
