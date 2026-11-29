'use client';

import { useEffect, useState } from 'react';

type Pending =
  | { kind: 'confirm'; message: string; resolve: (v: boolean) => void }
  | { kind: 'prompt'; message: string; def: string; resolve: (v: string | null) => void }
  | null;

let emit: ((p: Pending) => void) | null = null;

function ensureHost(): void {
  // host is mounted by <DialogHost/> in layout; no-op if missing
}

/** Custom in-app confirm dialog (replaces window.confirm). */
export function lnmConfirm(message: string): Promise<boolean> {
  ensureHost();
  return new Promise((resolve) => {
    if (!emit) { resolve(window.confirm(message)); return; }
    emit({ kind: 'confirm', message, resolve });
  });
}

/** Custom in-app prompt dialog (replaces window.prompt). Returns null on cancel. */
export function lnmPrompt(message: string, def = ''): Promise<string | null> {
  ensureHost();
  return new Promise((resolve) => {
    if (!emit) { resolve(window.prompt(message, def)); return; }
    emit({ kind: 'prompt', message, def, resolve });
  });
}

export function DialogHost() {
  const [pending, setPending] = useState<Pending>(null);
  const [value, setValue] = useState('');

  useEffect(() => {
    emit = (p) => { setValue(p && p.kind === 'prompt' ? p.def : ''); setPending(p); };
    return () => { emit = null; };
  }, []);

  if (!pending) return null;

  const close = (result: boolean | string | null) => {
    const p = pending;
    setPending(null);
    if (p.kind === 'confirm') p.resolve(result === true);
    else p.resolve(typeof result === 'string' ? result : null);
  };

  const overlay: React.CSSProperties = { position: 'fixed', inset: 0, background: 'rgba(0,0,0,.45)', zIndex: 9999, display: 'grid', placeItems: 'center', padding: 16 };
  const card: React.CSSProperties = { background: '#fff', color: '#382333', borderRadius: 16, padding: 22, maxWidth: 420, width: '100%', boxShadow: '0 12px 48px #0004', fontFamily: 'Cairo,Arial,sans-serif' };
  const btn: React.CSSProperties = { padding: '10px 16px', borderRadius: 10, border: 0, cursor: 'pointer', fontWeight: 800 };

  return (
    <div dir="rtl" style={overlay} onClick={() => close(pending.kind === 'confirm' ? false : null)}>
      <div style={card} onClick={(e) => e.stopPropagation()}>
        <p style={{ marginTop: 0, lineHeight: 1.9 }}>{pending.message}</p>
        {pending.kind === 'prompt' && (
          <input
            autoFocus
            value={value}
            onChange={(e) => setValue(e.target.value)}
            onKeyDown={(e) => { if (e.key === 'Enter') close(value); if (e.key === 'Escape') close(null); }}
            style={{ width: '100%', boxSizing: 'border-box', padding: 12, borderRadius: 10, border: '1px solid #edd6e2', marginBottom: 14, outline: 'none' }}
          />
        )}
        <div style={{ display: 'flex', gap: 10, justifyContent: 'flex-start' }}>
          <button style={{ ...btn, background: '#b51d61', color: '#fff' }}
            onClick={() => close(pending.kind === 'confirm' ? true : value)}>
            {pending.kind === 'confirm' ? 'تأكيد' : 'موافق'}
          </button>
          <button style={{ ...btn, background: '#f0e6ec', color: '#765d6c' }} onClick={() => close(pending.kind === 'confirm' ? false : null)}>إلغاء</button>
        </div>
      </div>
    </div>
  );
}
