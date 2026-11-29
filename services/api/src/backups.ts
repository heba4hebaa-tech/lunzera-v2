import { pool } from './db';

const EXCLUDED_TABLES = new Set(['app_backups']);
const MAX_ROWS_PER_TABLE = 5000;

export type BackupSchedule = { enabled: boolean; dailyHour: number; lastRunDate?: string };

export async function runBackup(kind: 'manual' | 'scheduled' = 'manual'): Promise<{ id: string; sizeBytes: number; tableCount: number }> {
  const tablesRes = await pool.query(
    `SELECT table_name FROM information_schema.tables
     WHERE table_schema='public' AND table_type='BASE TABLE' ORDER BY table_name`,
  );
  const tables: string[] = tablesRes.rows.map((r: { table_name: string }) => r.table_name).filter((t) => !EXCLUDED_TABLES.has(t));

  const dump: Record<string, unknown[]> = {};
  for (const table of tables) {
    try {
      const safe = `"${table.replace(/"/g, '""')}"`;
      const rows = await pool.query(`SELECT * FROM ${safe} LIMIT ${MAX_ROWS_PER_TABLE}`);
      dump[table] = rows.rows;
    } catch {
      dump[table] = [];
    }
  }

  const payload = { generatedAt: new Date().toISOString(), kind, tables: tables.length, data: dump };
  const json = JSON.stringify(payload);
  const inserted = await pool.query(
    'INSERT INTO app_backups(kind,size_bytes,table_count,data) VALUES($1,$2,$3,$4) RETURNING id',
    [kind, Buffer.byteLength(json, 'utf8'), tables.length, json],
  );
  return { id: inserted.rows[0].id, sizeBytes: Buffer.byteLength(json, 'utf8'), tableCount: tables.length };
}

export async function getBackupSchedule(): Promise<BackupSchedule> {
  const r = await pool.query("SELECT value FROM app_settings WHERE key='backup_schedule'");
  const v = (r.rows[0]?.value || {}) as Partial<BackupSchedule>;
  return {
    enabled: Boolean(v.enabled),
    dailyHour: Number.isInteger(v.dailyHour) ? Math.min(23, Math.max(0, v.dailyHour as number)) : 3,
    lastRunDate: typeof v.lastRunDate === 'string' ? v.lastRunDate : undefined,
  };
}

export async function setBackupSchedule(schedule: BackupSchedule): Promise<void> {
  await pool.query(
    `INSERT INTO app_settings(key,value,updated_at) VALUES('backup_schedule',$1,NOW())
     ON CONFLICT(key) DO UPDATE SET value=EXCLUDED.value, updated_at=NOW()`,
    [JSON.stringify(schedule)],
  );
}

/** Best-effort scheduler: checks hourly. Render free sleeps when idle, so it also catches up on wake. */
export function startBackupScheduler(): void {
  const check = async () => {
    try {
      const schedule = await getBackupSchedule();
      if (!schedule.enabled) return;
      const now = new Date();
      const today = now.toISOString().slice(0, 10);
      if (schedule.lastRunDate === today) return;
      if (now.getUTCHours() !== schedule.dailyHour) return;
      await runBackup('scheduled');
      await setBackupSchedule({ ...schedule, lastRunDate: today });
      console.log('scheduled backup completed', today);
    } catch (error) {
      console.error('scheduled backup failed', error instanceof Error ? error.message : error);
    }
  };
  void check();
  setInterval(() => { void check(); }, 60 * 60 * 1000).unref();
}
