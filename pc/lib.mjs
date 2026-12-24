// Pure logic shared by the server and its tests.
import path from 'node:path';

/** The id in a chat's claude.ai/code address. Anything else is refused, because the phone will open it. */
export const chatId = (v) => /^(?:cse|session)_([A-Za-z0-9]{1,64})$/.exec(typeof v === 'string' ? v : '')?.[1].replace(/^/, 'session_');

/** Markdown reads badly in a small card, so drop its marks and keep the words. */
export const plain = (s) => s.replace(/```[^\n]*\n?/g, '').replace(/\[([^\]]+)\]\([^)]*\)/g, '$1').replace(/^\s*(#{1,6}|>|[-*+])\s+/gm, '')
  .replace(/(\*\*|__|`)/g, '').replace(/\s+/g, ' ').trim();
const short = (s, n) => (s.length > n ? s.slice(0, n - 1) + '…' : s);

export function describeTool(name, input = {}) {
  if (name === 'ExitPlanMode') return String(input.plan ?? '');
  const v = input.command ?? input.file_path ?? input.url ?? input.query;
  if (name === 'Bash' || name === 'PowerShell') return String(input.command ?? '');
  // Anything else (edits, MCP tools): show every field so nothing is approved unseen.
  const rest = Object.entries(input).filter(([, x]) => x !== v)
    .map(([k, x]) => `${k}: ${typeof x === 'string' ? x : JSON.stringify(x)}`);
  return [v, ...rest].filter((x) => x !== undefined).join('\n');
}

/** Turn a hook event into a prompt for the phone, or null if there is nothing to ask. */
export function toPrompt(ev) {
  const project = path.basename(String(ev.cwd ?? '').replace(/\\/g, '/')) || 'session';
  const base = { project, session: ev.session_id ?? '' };
  const tool = ev.tool_name;
  if (ev.hook_event_name === 'PreToolUse' && tool === 'AskUserQuestion') {
    const questions = (ev.tool_input?.questions ?? []).map((q) => ({
      question: q.question, header: q.header ?? '', multiSelect: !!q.multiSelect,
      options: (q.options ?? []).map((o) => ({ label: o.label, description: o.description ?? '' })),
    }));
    return questions.length ? { ...base, kind: 'question', title: questions[0].question, questions } : null;
  }
  if (ev.hook_event_name === 'PermissionRequest') {
    if (tool === 'AskUserQuestion') return null; // answered through PreToolUse
    const detail = describeTool(tool, ev.tool_input);
    // Widgets have little room. Anything longer must be read in full first.
    const long = detail.length > 110 || detail.split('\n').length > 3;
    const kind = tool === 'ExitPlanMode' ? 'plan' : 'permission';
    const always = (ev.permission_suggestions ?? []).filter((s) => s.behavior === 'allow' && s.type === 'addRules');
    return {
      ...base, kind, tool,
      title: kind === 'plan' ? 'Approve this plan?' : tool === 'Bash' || tool === 'PowerShell' ? 'Run this command?' : `Allow ${tool}?`,
      detail, long, note: short(String(ev.tool_input?.description ?? ''), 120), canAlways: always.length > 0,
    };
  }
  if (ev.hook_event_name === 'Elicitation') {
    if (ev.mode === 'url') return null;
    const schema = ev.requested_schema ?? {};
    const fields = Object.entries(schema.properties ?? {}).map(([name, p]) => ({
      name, title: p.title ?? name, type: p.type ?? 'string', options: p.enum ?? [],
      required: (schema.required ?? []).includes(name),
    }));
    return { ...base, kind: 'form', title: ev.message ?? 'A tool needs details', fields };
  }
  if (ev.hook_event_name === 'Stop') {
    const said = String(ev.last_assistant_message || 'Finished.');
    return { ...base, kind: 'done', title: short(plain(said) || 'Finished.', 300), detail: short(said, 100000) };
  }
  return null;
}

/** Turn the phone's answer into hook output. Returns null to leave the choice to the computer. */
export function toHookOutput(ev, prompt, a) {
  const wrap = (o) => ({ hookSpecificOutput: { hookEventName: ev.hook_event_name, ...o } });
  if (a.action === 'skip') return null;
  if (prompt.kind === 'question') {
    const answers = {};
    for (const q of prompt.questions) {
      const v = a.answers?.[q.question];
      if (typeof v !== 'string' || !v.trim()) return null;
      answers[q.question] = v;
    }
    return wrap({ permissionDecision: 'allow', updatedInput: { ...ev.tool_input, answers } });
  }
  if (prompt.kind === 'permission' || prompt.kind === 'plan') {
    if (a.action === 'deny') {
      return wrap({ decision: { behavior: 'deny', message: a.text ? `The user replied: ${a.text}` : 'Denied from phone.' } });
    }
    if (a.action !== 'allow' && a.action !== 'always') return null;
    const decision = { behavior: 'allow' };
    if (prompt.kind === 'plan') decision.updatedInput = ev.tool_input;
    if (a.action === 'always') {
      decision.updatedPermissions = (ev.permission_suggestions ?? []).filter((s) => s.behavior === 'allow' && s.type === 'addRules');
    }
    return wrap({ decision });
  }
  if (prompt.kind === 'form') {
    if (a.action === 'deny') return wrap({ action: 'decline' });
    return a.action === 'submit' ? wrap({ action: 'accept', content: a.content ?? {} }) : null;
  }
  if (prompt.kind === 'done') {
    return a.action === 'reply' && a.text?.trim()
      ? { decision: 'block', reason: `The user sent this next instruction from their phone: ${a.text.trim()}` }
      : null;
  }
  return null;
}

/** A few plain words for what a chat just did. */
export function describeStep(ev) {
  const t = ev.tool_name ?? '', i = ev.tool_input ?? {};
  const file = path.basename(String(i.file_path ?? i.notebook_path ?? '').replace(/\\/g, '/'));
  if (t === 'Bash' || t === 'PowerShell') return short(String(i.description || i.command || 'Ran a command').split('\n')[0], 60);
  if (/^(Edit|MultiEdit|Write|NotebookEdit)$/.test(t)) return `Edited ${file}`;
  if (t === 'Read') return `Read ${file}`;
  if (t === 'Grep' || t === 'Glob') return 'Searched the code';
  if (t === 'WebSearch' || t === 'WebFetch') return 'Looked something up';
  if (t === 'Task' || t === 'Agent') return 'Used a helper';
  if (/^(TodoWrite|Task\w+)$/.test(t)) return 'Updated its to-do list';
  if (t.startsWith('mcp__')) return `Used ${t.split('__')[1].replace(/_/g, ' ')}`;
  return t ? `Used ${t}` : '';
}
