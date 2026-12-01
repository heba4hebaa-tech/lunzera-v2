'use client';

/**
 * مكوّنات الحالة الموحّدة (U2): تحميل / فارغ / خطأ مع إعادة محاولة.
 * تُستخدم في كل الصفحات الجديدة وتُستبدل بها الأنماط القديمة في الصفحات المعدّلة.
 */
import type { ReactNode } from 'react';
import { useI18n } from '../lib/i18n';

export function LoadingState({ label }: { label?: string }) {
  const { t } = useI18n();
  return (
    <div className="lnState lnLoading" role="status" aria-live="polite">
      <span className="lnSpinner" aria-hidden="true" />
      <span>{label ?? t('common.loadingData')}</span>
    </div>
  );
}

export function EmptyState({ title, action }: { title?: string; action?: ReactNode }) {
  const { t } = useI18n();
  return (
    <div className="lnState lnEmpty">
      <span className="lnStateIcon" aria-hidden="true">◇</span>
      <span>{title ?? t('common.noData')}</span>
      {action ? <div className="lnStateAction">{action}</div> : null}
    </div>
  );
}

export function ErrorState({ message, retry }: { message?: string; retry?: () => void }) {
  const { t } = useI18n();
  return (
    <div className="lnState lnError" role="alert">
      <span className="lnStateIcon" aria-hidden="true">!</span>
      <span>{message || t('common.error')}</span>
      {retry ? (
        <div className="lnStateAction">
          <button className="miniButton" onClick={retry}>{t('common.retry')}</button>
        </div>
      ) : null}
    </div>
  );
}
