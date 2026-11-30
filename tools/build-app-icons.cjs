#!/usr/bin/env node
/**
 * يبني أيقونات التشغيل (Launcher icons) لكل تطبيقات LUNZERA من الشعارات المعتمدة.
 *
 * الاستخدام:
 *   node tools/build-app-icons.cjs ["<shop image>" "<admin image>" "<delivery image>"]
 *
 * بدون وسائط يستخدم ملفات .cloud-attachments المرفقة في المحادثة.
 * يحدّث: Android mipmap (كل الكثافات)، iOS AppIcon.appiconset، وأصول العلامة.
 */
const fs = require('fs');
const path = require('path');

const root = path.resolve(__dirname, '..');
let sharp;
try {
  sharp = require(path.join(root, 'apps/admin_web/node_modules/sharp'));
} catch {
  console.error('sharp غير متوفر داخل apps/admin_web/node_modules');
  process.exit(1);
}

const defaults = {
  shop: '.cloud-attachments/d89ffe05bfca413aa45e56522229b7fc3ed25ef0e1500f3473c7fd22e5d29aba.webp',
  admin: '.cloud-attachments/b93ddbae0911ecfd0766c2e3c4df1cdec9ecb08000b4b66b0f3c3e7ceea05e57.webp',
  delivery: '.cloud-attachments/223e60a2675843e1cd13cc1d4bba666ef08c2fe4c071c04e1aed285a7bf0e7ef.webp',
};

const [, , ...cli] = process.argv;
const sources = {
  shop: cli[0] || defaults.shop,
  admin: cli[1] || defaults.admin,
  delivery: cli[2] || defaults.delivery,
};

const apps = [
  { key: 'shop', dir: 'shop_mobile' },
  { key: 'admin', dir: 'admin_mobile' },
  { key: 'delivery', dir: 'delivery_mobile' },
];

const androidDensities = [
  ['mipmap-mdpi', 48],
  ['mipmap-hdpi', 72],
  ['mipmap-xhdpi', 96],
  ['mipmap-xxhdpi', 144],
  ['mipmap-xxxhdpi', 192],
];

/** أيقونة مربعة: الشعار كاملاً داخل مربع بخلفية بيضاء لتفادي قص التاج. */
async function squareIcon(file, size, { cover = false } = {}) {
  const base = sharp(file).resize(size, size, {
    fit: cover ? 'cover' : 'contain',
    background: { r: 255, g: 255, b: 255, alpha: 1 },
    position: 'centre',
  });
  return base.png({ compressionLevel: 9 });
}

async function iosSizes(setDir) {
  const contentsPath = path.join(setDir, 'Contents.json');
  if (!fs.existsSync(contentsPath)) return [];
  const contents = JSON.parse(fs.readFileSync(contentsPath, 'utf8'));
  const out = [];
  for (const image of contents.images || []) {
    if (!image.filename || !image.size) continue;
    const [w] = String(image.size).split('x');
    const scale = Number(String(image.scale || '1x').replace('x', '')) || 1;
    const px = Math.round(parseFloat(w) * scale);
    if (px > 0) out.push({ filename: image.filename, px });
  }
  return out;
}

(async () => {
  for (const app of apps) {
    const src = path.resolve(root, sources[app.key]);
    if (!fs.existsSync(src)) {
      console.warn(`تجاوز ${app.key}: لم يوجد ${sources[app.key]}`);
      continue;
    }
    const base = path.join(root, 'apps', app.dir);
    const isShop = app.key === 'shop';

    // أصول العلامة داخل التطبيق (للشاشات والطباعة)
    const branding = path.join(base, 'assets/branding');
    fs.mkdirSync(branding, { recursive: true });
    await sharp(src)
      .resize(1024, 1024, { fit: isShop ? 'contain' : 'cover', background: { r: 255, g: 255, b: 255, alpha: 1 } })
      .png()
      .toFile(path.join(branding, `${app.key}-logo.png`));

    // Android launcher
    for (const [folder, size] of androidDensities) {
      const dir = path.join(base, 'android/app/src/main/res', folder);
      if (!fs.existsSync(dir)) continue;
      await (await squareIcon(src, size, { cover: !isShop })).toFile(path.join(dir, 'ic_launcher.png'));
      await (await squareIcon(src, size, { cover: !isShop })).toFile(path.join(dir, 'ic_launcher_round.png'));
    }

    // iOS AppIcon
    const iosSet = path.join(base, 'ios/Runner/Assets.xcassets/AppIcon.appiconset');
    const sizes = await iosSizes(iosSet);
    for (const { filename, px } of sizes) {
      await (await squareIcon(src, px, { cover: !isShop })).toFile(path.join(iosSet, filename));
    }

    console.log(`✓ ${app.key}: android + ios (${sizes.length} مقاس) + assets/branding/${app.key}-logo.png`);
  }
})().catch((error) => {
  console.error(error);
  process.exit(1);
});
