import type { ReactNode } from 'react';

export function Loading({ label = 'جارٍ التحميل…' }: { label?: string }) {
  return (
    <div className="loading" role="status">
      <div className="spinner" aria-hidden="true" />
      {label}
    </div>
  );
}

export function Empty({ message, action }: { message: string; action?: ReactNode }) {
  return (
    <div className="emptyState">
      <div style={{ fontSize: 40, marginBottom: 8 }}>🗂️</div>
      <div>{message}</div>
      {action ? <div style={{ marginTop: 14 }}>{action}</div> : null}
    </div>
  );
}

export function ErrorState({
  message,
  onRetry,
}: {
  message: string;
  onRetry?: () => void;
}) {
  return (
    <div className="emptyState" role="alert">
      <div style={{ fontSize: 40, marginBottom: 8 }}>⚠️</div>
      <div>{message}</div>
      {onRetry && (
        <div style={{ marginTop: 14 }}>
          <button className="btn btnSm" onClick={onRetry}>
            إعادة المحاولة
          </button>
        </div>
      )}
    </div>
  );
}
