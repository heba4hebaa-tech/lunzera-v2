import { createApp } from './app';
import { config } from './config';
import { startBackupScheduler } from './backups';

createApp().listen(config.port, () => console.log(`LUNZERA API listening on port ${config.port}`));
startBackupScheduler();
