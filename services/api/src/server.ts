import { createApp } from './app';
import { config } from './config';
import { startBackupScheduler } from './backups';

import { startWorker } from './worker';
import { initSentry } from './metrics';

createApp().listen(config.port, () => console.log(`LUNZERA API listening on port ${config.port}`));
startBackupScheduler();
void initSentry();
startWorker();
