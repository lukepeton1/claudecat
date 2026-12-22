// Optional alerts. Long polling, so nothing on this computer is exposed to the internet.
export function telegram({ token, chatId, includeDetails = true }, onAnswer, log = console.log) {
  if (!token || !chatId) return { notify() {}, resolved() {} };
  const api = async (method, body) => {
    const r = await fetch(`https://api.telegram.org/bot${token}/${method}`, {
      method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(body),
      signal: AbortSignal.timeout(70000),
    });
    const j = await r.json();
    if (!j.ok) throw new Error(j.description);
    return j.result;
  };
  const sent = new Map(); // message id -> { prompt, answers }
  const send = async (prompt, answers = {}) => {
    const q = prompt.kind === 'question' ? prompt.questions[Object.keys(answers).length] : null;
    let text = `${prompt.project}\n${q ? q.question : prompt.title}`;
    let buttons = [];
    if (q) {
      buttons = q.options.map((o, i) => [{ text: o.label, callback_data: `o${i}` }]);
      text += q.multiSelect ? '\n\nReply with your choices, separated by commas, or tap one.' : '\n\nTap one, or reply with your own answer.';
    } else if (prompt.kind === 'permission' || prompt.kind === 'plan') {
      const full = includeDetails && prompt.detail.length <= 3000;
      if (full) text += `\n\n${prompt.detail}`;
      else text += '\n\nOpen the app to read it all before approving.';
      buttons = [[...(full ? [{ text: 'Allow', callback_data: 'allow' }] : []), { text: 'Deny', callback_data: 'deny' }]];
      if (full && prompt.canAlways) buttons.push([{ text: 'Always allow', callback_data: 'always' }]);
    } else if (prompt.kind === 'done') {
      text += '\n\nReply with the next task.';
      buttons = [[{ text: 'Nothing else', callback_data: 'skip' }]];
    } else {
      text += '\n\nFill this in from the app.';
      buttons = [[{ text: 'Decline', callback_data: 'deny' }]];
    }
    const m = await api('sendMessage', { chat_id: chatId, text: text.slice(0, 4000), reply_markup: { inline_keyboard: buttons } });
    sent.set(m.message_id, { prompt, answers });
  };
  const take = (id, value) => {
    const entry = sent.get(id);
    if (!entry) return false;
    const { prompt, answers } = entry;
    sent.delete(id);
    if (prompt.kind === 'question') {
      const q = prompt.questions[Object.keys(answers).length];
      const picked = value.option !== undefined ? q.options[value.option]?.label : value.text;
      const next = { ...answers, [q.question]: picked };
      if (Object.keys(next).length < prompt.questions.length) { send(prompt, next).catch((e) => log(e.message)); return true; }
      return onAnswer(prompt.id, { action: 'answer', answers: next });
    }
    if (value.action) return onAnswer(prompt.id, { action: value.action });
    if (prompt.kind === 'done') return onAnswer(prompt.id, { action: 'reply', text: value.text });
    if (prompt.kind === 'permission' || prompt.kind === 'plan') return onAnswer(prompt.id, { action: 'deny', text: value.text });
    return false;
  };
  let offset = 0;
  (async function poll() {
    for (;;) {
      try {
        for (const u of await api('getUpdates', { offset, timeout: 50 })) {
          offset = u.update_id + 1;
          const cb = u.callback_query;
          const msg = u.message;
          // Only the configured chat may answer.
          if (cb && String(cb.message?.chat.id) === String(chatId)) {
            const ok = take(cb.message.message_id, /^o\d+$/.test(cb.data) ? { option: +cb.data.slice(1) } : { action: cb.data });
            await api('answerCallbackQuery', { callback_query_id: cb.id, text: ok ? 'Sent' : 'No longer waiting' });
          } else if (msg?.text && String(msg.chat.id) === String(chatId)) {
            const id = msg.reply_to_message?.message_id ?? [...sent.keys()].pop();
            if (!take(id, { text: msg.text })) await api('sendMessage', { chat_id: chatId, text: 'Nothing is waiting for that.' });
          }
        }
      } catch (e) {
        log(`telegram: ${e.message}`);
        await new Promise((r) => setTimeout(r, 5000));
      }
    }
  })();
  return {
    notify: (prompt) => send(prompt).catch((e) => log(`telegram: ${e.message}`)),
    resolved: (promptId) => { for (const [k, v] of sent) if (v.prompt.id === promptId) sent.delete(k); },
  };
}
