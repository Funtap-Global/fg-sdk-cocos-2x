// KHÔNG thêm shebang (#!): worker build của Cocos 3.x require file này qua wrapper riêng, dòng #! thành lỗi cú pháp.
/*
 * fg-local-config.js — nạp config từ thư mục `<project>/fgsdk-config/`, thay cho Fetch Config (gọi server bằng API key).
 * Dùng chung 3 engine:  Cocos 3.x (plugins/tools/)  Cocos 2.x (fgsdk-native/tools/)  Flutter (funtap_global_sdk/tools/)
 * MASTER ở native/tools/ — `node tools/sync-sdk.js` rải 3 bản copy. Sửa ở master, KHÔNG sửa bản copy.
 *
 * VÌ SAO: đối tác nhận bộ file tải từ web tool (thường qua zip / chat) chứ không có API key. Bắt họ tự đổi tên file, chia ra
 * 2–5 thư mục, đổi keystore_info.txt sang JSON là chỗ sai nhiều nhất. Ở đây đọc NGUYÊN bộ đó và dựng lại đúng object mà
 * server trả (FGBundleResponse) ⇒ mỗi engine đưa vào hàm `writeBundle` sẵn có của nó — đường ghi file, vá project, áp
 * keystore giữ y như Fetch Config, không có đường thứ hai để lệch.
 *
 * Chấp nhận:
 *   - tên có hậu tố trình duyệt ` (1)`, ` (2)` (`fg_main_config (1).json`); không phân biệt hoa thường.
 *   - keystore `*.keystore` / `*.jks` + `keystore_info.txt` (bản web tool cho người đọc) HOẶC `keystore_info.json`.
 *     keystore_info.txt: LUÔN lấy `Store Password` / `Key Password`. Dòng `Password (raw)` là chuỗi gốc trước khi web tool
 *     sinh mật khẩu — KHÔNG mở được keystore (đã thử bằng keytool trên bộ thật), chép nhầm dòng đó là build release lỗi ký.
 *   - `iap_packs.json` (server không sinh, game tự khai) — trả riêng ở `iapPacks`, engine tự chép.
 *
 * Node thuần (không npm). CLI kiểm nhanh:  node fg-local-config.js --project <root>
 */
'use strict';
var fs = require('fs');
var path = require('path');

var CONFIG_DIR = 'fgsdk-config';
var README_NAME = 'README.txt';
var GITIGNORE_MARK = '# FGSDK: config + keystore + mat khau — KHONG commit';

var README_TEXT = [
    'Chep NGUYEN bo file config tai tu web tool vao thu muc nay, roi build.',
    '',
    'Gom: fg_main_config.json, fg_ads_config.json, google-services.json, GoogleService-Info.plist,',
    '     file keystore (.keystore / .jks) + keystore_info.txt, iap_packs.json (neu co).',
    'Ten co hau to " (1)" do trinh duyet them van dung duoc, khong can doi ten.',
    '',
    'Moi lan build SDK tu dua cac file nay vao dung cho trong project.',
    'Doi config: chep de file moi vao day roi build lai.',
    '',
    'Thu muc chua keystore va mat khau: KHONG commit len git (SDK da them vao .gitignore).',
    ''
].join('\r\n');

/** `Fg_Main_Config (1).JSON` → `fg_main_config.json`. */
function normalizeName(name) {
    return String(name).toLowerCase().replace(/\s*\(\d+\)(?=\.[^.]+$)/, '').trim();
}

function readText(p) { return fs.readFileSync(p, 'utf8').replace(/^﻿/, ''); }

function readJson(p) {
    try { return JSON.parse(readText(p)); } catch (e) { return undefined; }
}

/** Thư mục config của project (không tạo). */
function configDir(projectRoot) { return path.join(projectRoot, CONFIG_DIR); }

/**
 * Tạo `fgsdk-config/` + README.txt nếu chưa có, thêm vào .gitignore của project. Idempotent.
 * @returns {{dir: string, created: boolean, gitignore: boolean}}
 */
function ensureConfigDir(projectRoot) {
    var dir = configDir(projectRoot);
    var created = false;
    if (!fs.existsSync(dir)) { fs.mkdirSync(dir, { recursive: true }); created = true; }
    var readme = path.join(dir, README_NAME);
    if (!fs.existsSync(readme)) fs.writeFileSync(readme, README_TEXT, 'utf8');
    return { dir: dir, created: created, gitignore: protectGitignore(projectRoot) };
}

/** Thêm `/fgsdk-config/` vào .gitignore (tạo file nếu chưa có). true = vừa ghi. */
function protectGitignore(projectRoot) {
    var gi = path.join(projectRoot, '.gitignore');
    var cur = fs.existsSync(gi) ? readText(gi) : '';
    var lines = cur.split(/\r?\n/).map(function (l) { return l.trim(); });
    if (lines.indexOf('/' + CONFIG_DIR + '/') >= 0 || lines.indexOf(CONFIG_DIR + '/') >= 0 ||
        lines.indexOf('/' + CONFIG_DIR) >= 0 || lines.indexOf(CONFIG_DIR) >= 0) return false;
    var eol = cur.indexOf('\r\n') >= 0 ? '\r\n' : '\n';
    var add = (cur && !/\r?\n$/.test(cur) ? eol : '') + (cur ? eol : '') + GITIGNORE_MARK + eol + '/' + CONFIG_DIR + '/' + eol;
    fs.writeFileSync(gi, cur + add, 'utf8');
    return true;
}

/** `Key : Value` mỗi dòng → map (khoá giữ nguyên chữ, bỏ khoảng trắng 2 đầu). */
function parseKeystoreTxt(text) {
    var o = {};
    String(text).split(/\r?\n/).forEach(function (l) {
        var m = /^\s*([^:]+?)\s*:\s*(.*?)\s*$/.exec(l);
        if (m) o[m[1].toLowerCase()] = m[2];
    });
    if (!o['alias'] || !o['store password']) return null;
    return {
        alias: o['alias'],
        storePassword: o['store password'],
        keyPassword: o['key password'] || o['store password'],
        keystoreFile: o['keystore file'] || ''
    };
}

/** keystore_info.json — nhận cả dạng server (`alias/storePassword/keyPassword`) lẫn dạng Fetch ghi (`keystorePath`). */
function parseKeystoreJson(j) {
    if (!j || typeof j !== 'object' || !j.alias || !j.storePassword) return null;
    return {
        alias: j.alias,
        storePassword: j.storePassword,
        keyPassword: j.keyPassword || j.storePassword,
        keystoreFile: j.keystorePath ? path.basename(String(j.keystorePath)) : (j.keystoreFile || '')
    };
}

/** Gom file theo tên chuẩn; trùng tên chuẩn (`x.json` + `x (1).json`) thì lấy file sửa gần nhất. */
function scan(dir) {
    var byName = {};
    var dup = [];
    fs.readdirSync(dir).forEach(function (f) {
        var full = path.join(dir, f);
        var st;
        try { st = fs.statSync(full); } catch (e) { return; }
        if (!st.isFile()) return;
        var n = normalizeName(f);
        var item = { file: f, full: full, mtime: st.mtimeMs };
        if (byName[n]) {
            dup.push(n);
            if (item.mtime > byName[n].mtime) byName[n] = item;
        } else byName[n] = item;
    });
    return { byName: byName, dup: dup };
}

/**
 * Đọc `fgsdk-config/` → object đúng hình FGBundleResponse của server.
 * @returns {null | {bundle: object, iapPacks: (object|undefined), log: string[], found: number, missing: string[]}}
 *   null = thư mục chưa có hoặc chưa có file config nào (chỉ README) — engine giữ nguyên config đang có.
 */
function readLocalBundle(projectRoot) {
    var dir = configDir(projectRoot);
    if (!fs.existsSync(dir)) return null;
    var s = scan(dir);
    var by = s.byName;
    var log = [];
    var files = {};
    var found = 0;
    var missing = [];

    s.dup.forEach(function (n) { log.push('⚠ ' + CONFIG_DIR + '/ có nhiều bản ' + n + ' — dùng bản sửa gần nhất (' + by[n].file + ').'); });

    var main = by['fg_main_config.json'];
    if (main) {
        var mj = readJson(main.full);
        if (mj === undefined) log.push('❌ ' + main.file + ' không phải JSON hợp lệ — bỏ qua.');
        else { files.mainConfig = { filename: 'fg_main_config.json', json: mj }; found++; }
    } else missing.push('fg_main_config.json');

    var ads = by['fg_ads_config.json'];
    if (ads) {
        var aj = readJson(ads.full);
        if (aj === undefined) log.push('❌ ' + ads.file + ' không phải JSON hợp lệ — bỏ qua.');
        else { files.adsConfig = { filename: 'fg_ads_config.json', json: aj }; found++; }
    } else missing.push('fg_ads_config.json');

    var gs = by['google-services.json'];
    var gi = by['googleservice-info.plist'];
    if (gs || gi) {
        files.googleServices = {};
        if (gs) { files.googleServices.android = { filename: 'google-services.json', contentBase64: fs.readFileSync(gs.full).toString('base64') }; found++; }
        if (gi) { files.googleServices.ios = { filename: 'GoogleService-Info.plist', contentBase64: fs.readFileSync(gi.full).toString('base64') }; found++; }
    }

    var info = null;
    if (by['keystore_info.txt']) info = parseKeystoreTxt(readText(by['keystore_info.txt'].full));
    if (!info && by['keystore_info.json']) info = parseKeystoreJson(readJson(by['keystore_info.json'].full));
    var ksNames = Object.keys(by).filter(function (n) { return /\.(keystore|jks)$/.test(n); });
    var ksName = null;
    if (info && info.keystoreFile) {
        var want = normalizeName(info.keystoreFile);
        if (ksNames.indexOf(want) >= 0) ksName = want;
    }
    if (!ksName && ksNames.length) {
        ksName = ksNames[0];
        if (ksNames.length > 1) log.push('⚠ Có ' + ksNames.length + ' file keystore — dùng ' + by[ksName].file + '.');
    }
    if (ksName) {
        var ks = by[ksName];
        files.keystore = { filename: ks.file.replace(/\s*\(\d+\)(?=\.[^.]+$)/, ''), contentBase64: fs.readFileSync(ks.full).toString('base64') };
        if (info) files.keystore.info = { alias: info.alias, storePassword: info.storePassword, keyPassword: info.keyPassword };
        else log.push('⚠ Có keystore nhưng thiếu keystore_info.txt — build không tự ký được, khai keystore tay.');
        found++;
    } else if (info) log.push('⚠ Có keystore_info nhưng không thấy file .keystore / .jks.');

    var iap;
    if (by['iap_packs.json']) {
        iap = readJson(by['iap_packs.json'].full);
        if (iap === undefined) log.push('❌ iap_packs.json không phải JSON hợp lệ — bỏ qua.');
        else found++;
    }

    if (!found) return null;
    var mainJson = files.mainConfig && files.mainConfig.json;
    var app = (mainJson && mainJson.app) || {};
    var bundle = {
        gameCode: app.gameCode || '',
        appKey: app.appKey || '',
        appName: '',
        // configVersion TẦNG NGOÀI = schema app trên web tool (4 = 2 file). Chỉ dùng cho câu nhắc khi thiếu file ads.
        configVersion: files.adsConfig ? 4 : 3,
        files: files,
        // KHÔNG đưa vào bundle.missing: writeBundle in nó thành "Chưa có trên server" — sai ngữ cảnh. Engine tự log danh sách thiếu (trường missing).
        missing: []
    };
    return { bundle: bundle, iapPacks: iap, log: log, found: found, missing: missing };
}

module.exports = {
    CONFIG_DIR: CONFIG_DIR,
    README_TEXT: README_TEXT,
    normalizeName: normalizeName,
    configDir: configDir,
    ensureConfigDir: ensureConfigDir,
    protectGitignore: protectGitignore,
    parseKeystoreTxt: parseKeystoreTxt,
    readLocalBundle: readLocalBundle
};

if (require.main === module) {
    var i = process.argv.indexOf('--project');
    var root = path.resolve(i >= 0 ? process.argv[i + 1] : process.cwd());
    var r = readLocalBundle(root);
    if (!r) { console.log('[fgsdk-config] chưa có file config trong ' + configDir(root)); process.exit(0); }
    var f = r.bundle.files;
    console.log('[fgsdk-config] ' + configDir(root));
    console.log('  main config   : ' + (f.mainConfig ? 'có' : 'THIẾU'));
    console.log('  ads config    : ' + (f.adsConfig ? 'có' : 'THIẾU — không có quảng cáo'));
    console.log('  google-services.json     : ' + (f.googleServices && f.googleServices.android ? 'có' : 'không'));
    console.log('  GoogleService-Info.plist : ' + (f.googleServices && f.googleServices.ios ? 'có' : 'không'));
    console.log('  keystore      : ' + (f.keystore ? f.keystore.filename + (f.keystore.info ? ' (alias ' + f.keystore.info.alias + ')' : ' (thiếu thông tin)') : 'không'));
    console.log('  iap_packs.json: ' + (r.iapPacks ? 'có' : 'không'));
    r.log.forEach(function (l) { console.log('  ' + l); });
}
