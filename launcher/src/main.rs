// ViceHarvest 设置与升级（Windows 原生界面，egui/eframe，单个 exe，没有命令行窗口）
//
//   - 选 mods 文件夹（自动探测常见加载器）
//   - 改 mod 设置（写 scripts\viceharvest\config.ini，和游戏内「设置」页同一个文件）
//   - 从 GitHub Releases 升级 ViceHarvest 自己
//   - 从 GitHub Releases 升级 ViceHook 运行环境（ViceHook.dll + ViceLua.asi，缺菜单时补 ViceMenu.asi）

#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

use std::fs;
use std::io;
use std::path::{Path, PathBuf};
use std::sync::mpsc::{self, Receiver, Sender};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use serde::Deserialize;

const MOD_REPO: &str = "mpegavi/ViceHarvest";
const HOOK_REPO: &str = "0x000NULL/vicehook";
const MOD_ID: &str = "viceharvest";
const APP_TITLE: &str = "ViceHarvest 设置与升级";

// ---- 设置（config.ini） ------------------------------------------------------------------------

#[derive(Clone)]
struct Config {
    window_key: String,
    radius: String,
    animal_points: bool,
    status: bool,
    log_file: bool,
    headshot: bool,
}

impl Config {
    fn defaults() -> Self {
        Self {
            window_key: "ctrl+shift+z".into(),
            radius: "120".into(),
            animal_points: true,
            status: true,
            log_file: true,
            headshot: false,
        }
    }

    fn from_ini(path: &Path) -> Self {
        let mut c = Self::defaults();
        let Ok(text) = fs::read_to_string(path) else { return c };
        let mut section = String::new();
        for line in text.lines() {
            let t = line.trim();
            if t.starts_with('[') && t.ends_with(']') {
                section = t[1..t.len() - 1].trim().to_ascii_lowercase();
                continue;
            }
            let Some((k, v)) = t.split_once('=') else { continue };
            let key = k.trim().to_ascii_lowercase();
            let val = v.split(';').next().unwrap_or("").trim().to_string();
            match (section.as_str(), key.as_str()) {
                ("keys", "window") => {
                    if !val.is_empty() {
                        c.window_key = val.to_ascii_lowercase();
                    }
                }
                ("scan", "radius") => c.radius = val,
                ("map", "animal_points") => c.animal_points = truthy(&val),
                ("hud", "status") => c.status = truthy(&val),
                ("log", "file") => c.log_file = truthy(&val),
                ("quality", "headshot") => c.headshot = truthy(&val),
                _ => {}
            }
        }
        if !matches!(c.radius.as_str(), "60" | "120" | "200") {
            c.radius = "120".into();
        }
        c
    }

    fn write_ini(&self, path: &Path) -> io::Result<()> {
        let b = |v: bool| if v { "1" } else { "0" };
        let text = format!(
            "[keys]\nwindow = {}\n\n[scan]\nradius = {}\n\n[map]\nanimal_points = {}\n\n[hud]\nstatus = {}\n\n[log]\nfile = {}\n\n[quality]\nheadshot = {}\n",
            self.window_key,
            self.radius,
            b(self.animal_points),
            b(self.status),
            b(self.log_file),
            b(self.headshot),
        );
        fs::write(path, text)
    }
}

fn truthy(s: &str) -> bool {
    matches!(s.trim().to_ascii_lowercase().as_str(), "1" | "true" | "on" | "yes")
}

// ---- GitHub Releases ---------------------------------------------------------------------------

#[derive(Deserialize, Clone)]
struct Asset {
    name: String,
    browser_download_url: String,
}

#[derive(Deserialize, Clone)]
struct Release {
    tag_name: String,
    assets: Vec<Asset>,
}

impl Release {
    fn version(&self) -> String {
        self.tag_name.trim_start_matches('v').to_string()
    }
    fn asset_matching(&self, pred: impl Fn(&str) -> bool) -> Option<&Asset> {
        self.assets.iter().find(|a| pred(&a.name))
    }
}

fn client() -> Result<reqwest::blocking::Client, String> {
    reqwest::blocking::Client::builder()
        .user_agent(format!("ViceHarvest-Setup/{}", env!("CARGO_PKG_VERSION")))
        .timeout(Duration::from_secs(120))
        .build()
        .map_err(|e| format!("HTTP 客户端：{e}"))
}

fn latest_release(c: &reqwest::blocking::Client, repo: &str) -> Result<Release, String> {
    let url = format!("https://api.github.com/repos/{repo}/releases/latest");
    let resp = c
        .get(&url)
        .header("Accept", "application/vnd.github+json")
        .send()
        .map_err(|e| format!("请求 {url} 失败：{e}"))?;
    if !resp.status().is_success() {
        return Err(format!("{url} 返回 {}", resp.status()));
    }
    resp.json::<Release>().map_err(|e| format!("解析 Release 失败：{e}"))
}

/// 把版本号拆成数字段比较：新 > 旧 返回 true
fn is_newer(candidate: &str, current: &str) -> bool {
    fn parts(s: &str) -> Vec<u64> {
        s.trim_start_matches('v')
            .split(|c: char| !c.is_ascii_digit())
            .filter(|p| !p.is_empty())
            .filter_map(|p| p.parse().ok())
            .collect()
    }
    let a = parts(candidate);
    let b = parts(current);
    for i in 0..a.len().max(b.len()) {
        let x = a.get(i).copied().unwrap_or(0);
        let y = b.get(i).copied().unwrap_or(0);
        if x != y {
            return x > y;
        }
    }
    false
}

fn download(c: &reqwest::blocking::Client, url: &str, to: &Path) -> Result<(), String> {
    let bytes = c
        .get(url)
        .header("Accept", "application/octet-stream")
        .send()
        .map_err(|e| format!("下载失败：{e}"))?
        .error_for_status()
        .map_err(|e| format!("下载失败：{e}"))?
        .bytes()
        .map_err(|e| format!("读取下载内容失败：{e}"))?;
    fs::write(to, &bytes).map_err(|e| format!("写文件 {} 失败：{e}", to.display()))
}

fn extract_zip(zip_path: &Path, dest: &Path) -> Result<(), String> {
    let file = fs::File::open(zip_path).map_err(|e| format!("打开 zip 失败：{e}"))?;
    let mut archive = zip::ZipArchive::new(file).map_err(|e| format!("读取 zip 失败：{e}"))?;
    fs::create_dir_all(dest).map_err(|e| format!("创建目录失败：{e}"))?;
    for i in 0..archive.len() {
        let mut entry = archive.by_index(i).map_err(|e| format!("读 zip 条目失败：{e}"))?;
        let Some(rel) = entry.enclosed_name() else { continue };
        let out = dest.join(rel);
        if entry.is_dir() {
            fs::create_dir_all(&out).map_err(|e| format!("创建目录失败：{e}"))?;
        } else {
            if let Some(p) = out.parent() {
                fs::create_dir_all(p).map_err(|e| format!("创建目录失败：{e}"))?;
            }
            let mut f = fs::File::create(&out).map_err(|e| format!("写文件失败：{e}"))?;
            io::copy(&mut entry, &mut f).map_err(|e| format!("写文件失败：{e}"))?;
        }
    }
    Ok(())
}

fn timestamp() -> u64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_secs()).unwrap_or(0)
}

// ---- 安装 -------------------------------------------------------------------------------------

/// 下载并安装 ViceHarvest：只覆盖 zip 里的 mod 文件，store.json / config.ini / mod.log 保留
fn install_mod(c: &reqwest::blocking::Client, rel: &Release, mods_dir: &Path, log: &dyn Fn(String)) -> Result<(), String> {
    let asset = rel
        .asset_matching(|n| n.starts_with(&format!("{MOD_ID}-")) && n.ends_with(".zip"))
        .ok_or_else(|| format!("这个 Release 里没找到 {MOD_ID}-*.zip"))?;
    let tmp = std::env::temp_dir().join(format!("viceharvest-setup-{}", std::process::id()));
    let _ = fs::remove_dir_all(&tmp);
    fs::create_dir_all(&tmp).map_err(|e| format!("建临时目录失败：{e}"))?;
    let result = (|| -> Result<(), String> {
        let zip = tmp.join("mod.zip");
        log(format!("下载 {} ...", asset.name));
        download(c, &asset.browser_download_url, &zip)?;
        let ex = tmp.join("x");
        extract_zip(&zip, &ex)?;
        let src = ex.join("scripts").join(MOD_ID);
        if !src.join("main.lua").is_file() {
            return Err("zip 里没有 scripts\\viceharvest\\main.lua".into());
        }
        let dst = mods_dir.join("scripts").join(MOD_ID);
        fs::create_dir_all(&dst).map_err(|e| format!("建目录失败：{e}"))?;
        let skip = ["store.json", "store.json.bad", "mod.log", "mod.old.log", "config.ini"];
        let mut n = 0;
        copy_tree(&src, &src, &dst, &skip, &mut n)?;
        log(format!("装好了：{}（{} 个文件）", dst.display(), n));
        Ok(())
    })();
    let _ = fs::remove_dir_all(&tmp);
    result
}

fn copy_tree(root: &Path, from: &Path, dst: &Path, skip: &[&str], n: &mut usize) -> Result<(), String> {
    for entry in fs::read_dir(from).map_err(|e| format!("读目录失败：{e}"))? {
        let entry = entry.map_err(|e| format!("读目录失败：{e}"))?;
        let path = entry.path();
        let rel = path.strip_prefix(root).map_err(|e| format!("路径错误：{e}"))?;
        if path.is_dir() {
            copy_tree(root, &path, dst, skip, n)?;
        } else {
            let rel_s = rel.to_string_lossy().to_ascii_lowercase();
            if skip.contains(&rel_s.as_str()) {
                continue;
            }
            let out = dst.join(rel);
            if let Some(p) = out.parent() {
                fs::create_dir_all(p).map_err(|e| format!("建目录失败：{e}"))?;
            }
            fs::copy(&path, &out).map_err(|e| format!("复制 {} 失败：{e}", path.display()))?;
            *n += 1;
        }
    }
    Ok(())
}

/// 下载并安装 ViceHook：ViceHook.dll + ViceLua.asi（没有菜单时补 ViceMenu.asi），旧文件备份
fn install_hook(c: &reqwest::blocking::Client, rel: &Release, mods_dir: &Path, log: &dyn Fn(String)) -> Result<(), String> {
    let asset = rel
        .asset_matching(|n| n.starts_with("ViceHook-") && n.ends_with("-windows-x64.zip"))
        .ok_or_else(|| "这个 Release 里没找到 ViceHook-*-windows-x64.zip".to_string())?;
    let tmp = std::env::temp_dir().join(format!("viceharvest-setup-hook-{}", std::process::id()));
    let _ = fs::remove_dir_all(&tmp);
    fs::create_dir_all(&tmp).map_err(|e| format!("建临时目录失败：{e}"))?;
    let result = (|| -> Result<(), String> {
        let zip = tmp.join("hook.zip");
        log(format!("下载 {} ...", asset.name));
        download(c, &asset.browser_download_url, &zip)?;
        let ex = tmp.join("x");
        extract_zip(&zip, &ex)?;
        let bin = find_dir(&ex, "bin").ok_or_else(|| "zip 里没有 bin 文件夹".to_string())?;
        let mut wanted = vec!["ViceHook.dll", "ViceLua.asi"];
        let has_menu = mods_dir.join("ViceMenu.asi").is_file() || mods_dir.join("Kerosene.asi").is_file();
        if !has_menu {
            wanted.push("ViceMenu.asi");
        }
        let backup = mods_dir.join(format!("ViceHook-backup-{}", timestamp()));
        let mut n = 0;
        for w in wanted {
            let src = bin.join(w);
            if !src.is_file() {
                log(format!("（zip 里没有 {w}，跳过）"));
                continue;
            }
            let dst = mods_dir.join(w);
            if dst.is_file() {
                fs::create_dir_all(&backup).map_err(|e| format!("建备份目录失败：{e}"))?;
                fs::copy(&dst, backup.join(w)).map_err(|e| format!("备份 {w} 失败：{e}"))?;
            }
            fs::copy(&src, &dst).map_err(|e| format!("复制 {w} 失败：{e}"))?;
            log(format!("已更新 {w}"));
            n += 1;
        }
        if n == 0 {
            return Err("zip 里没有可安装的文件".into());
        }
        if backup.is_dir() {
            log(format!("旧文件备份在 {}", backup.display()));
        }
        Ok(())
    })();
    let _ = fs::remove_dir_all(&tmp);
    result
}

fn find_dir(root: &Path, name: &str) -> Option<PathBuf> {
    let mut stack = vec![root.to_path_buf()];
    while let Some(dir) = stack.pop() {
        let mut entries: Vec<_> = fs::read_dir(&dir).ok()?.filter_map(|e| e.ok()).collect();
        entries.sort_by_key(|e| e.file_name());
        for e in entries {
            let p = e.path();
            if p.is_dir() {
                if e.file_name() == name {
                    return Some(p);
                }
                stack.push(p);
            }
        }
    }
    None
}

// ---- 路径 -------------------------------------------------------------------------------------

fn mod_folder(mods_dir: &str) -> Option<PathBuf> {
    let d = mods_dir.trim();
    if d.is_empty() {
        return None;
    }
    Some(Path::new(d).join("scripts").join(MOD_ID))
}

fn installed_mod_version(mods_dir: &str) -> Option<String> {
    let dir = mod_folder(mods_dir)?;
    let text = fs::read_to_string(dir.join("manifest.ini")).ok()?;
    for line in text.lines() {
        if let Some((k, v)) = line.split_once('=') {
            if k.trim().eq_ignore_ascii_case("version") {
                return Some(v.trim().to_string());
            }
        }
    }
    None
}

fn installed_hook_version(mods_dir: &str) -> Option<String> {
    let p = Path::new(mods_dir.trim()).join("ViceHook.dll");
    if !p.is_file() {
        return None;
    }
    // 读 PE 版本号太麻烦，直接用文件大小/日期说明“已安装”
    Some("已安装".into())
}

fn find_candidates() -> Vec<String> {
    #[cfg_attr(not(windows), allow(unused_mut))]
    let mut out: Vec<String> = Vec::new();
    #[cfg(windows)]
    if let Some(local) = std::env::var_os("LOCALAPPDATA") {
        let local = PathBuf::from(local);
        for sub in ["victory\\mods", "VODKA\\mods", "larp\\mods", "darner\\mods"] {
            let p = local.join(sub);
            if p.is_dir() {
                let s = p.display().to_string();
                if !out.contains(&s) {
                    out.push(s);
                }
            }
        }
    }
    out
}

fn state_file() -> Option<PathBuf> {
    #[cfg(windows)]
    let base = std::env::var_os("APPDATA").map(PathBuf::from)?;
    #[cfg(not(windows))]
    let base = PathBuf::from(std::env::var_os("HOME")?).join(".config");
    Some(base.join("ViceHarvest").join("launcher.json"))
}

fn load_saved_dir() -> Option<String> {
    let p = state_file()?;
    let text = fs::read_to_string(p).ok()?;
    let v: serde_json::Value = serde_json::from_str(&text).ok()?;
    v.get("mods_dir")?.as_str().map(|s| s.to_string())
}

fn save_dir(dir: &str) {
    if let Some(p) = state_file() {
        if let Some(parent) = p.parent() {
            let _ = fs::create_dir_all(parent);
        }
        let v = serde_json::json!({ "mods_dir": dir });
        let _ = fs::write(p, v.to_string());
    }
}

// ---- 后台任务消息 -----------------------------------------------------------------------------

enum Msg {
    Log(String),
    Releases(Option<Release>, Option<Release>),
    Done,
    Error(String),
}

// ---- 界面 -------------------------------------------------------------------------------------

struct App {
    mods_dir: String,
    candidates: Vec<String>,
    cfg: Config,
    latest_mod: Option<Release>,
    latest_hook: Option<Release>,
    log: Vec<String>,
    rx: Option<Receiver<Msg>>,
    busy: bool,
}

impl App {
    fn new(cc: &eframe::CreationContext<'_>) -> Self {
        setup_fonts(&cc.egui_ctx);
        let candidates = find_candidates();
        let mut mods_dir = load_saved_dir().unwrap_or_default();
        if mods_dir.is_empty() {
            // 优先选已经有 ViceHook.dll 的那个
            mods_dir = candidates
                .iter()
                .find(|c| Path::new(c).join("ViceHook.dll").is_file())
                .cloned()
                .or_else(|| candidates.first().cloned())
                .unwrap_or_default();
        }
        let cfg = mod_folder(&mods_dir)
            .map(|d| Config::from_ini(&d.join("config.ini")))
            .unwrap_or_else(Config::defaults);
        Self {
            mods_dir,
            candidates,
            cfg,
            latest_mod: None,
            latest_hook: None,
            log: Vec::new(),
            rx: None,
            busy: false,
        }
    }

    fn push_log(&mut self, s: impl Into<String>) {
        let line = format!("{}  {}", now_hms(), s.into());
        self.log.push(line);
        if self.log.len() > 400 {
            self.log.remove(0);
        }
    }

    fn start(&mut self, ctx: &egui::Context, job: impl FnOnce(Sender<Msg>) + Send + 'static) {
        if self.busy {
            return;
        }
        self.busy = true;
        let (tx, rx) = mpsc::channel::<Msg>();
        self.rx = Some(rx);
        let ctx = ctx.clone();
        std::thread::spawn(move || {
            job(tx.clone());
            let _ = tx.send(Msg::Done);
            ctx.request_repaint();
        });
    }

    fn poll(&mut self) {
        let mut msgs = Vec::new();
        if let Some(rx) = &self.rx {
            while let Ok(msg) = rx.try_recv() {
                msgs.push(msg);
            }
        }
        let mut done = false;
        for msg in msgs {
            match msg {
                Msg::Log(s) => self.push_log(s),
                Msg::Releases(m, h) => {
                    self.latest_mod = m;
                    self.latest_hook = h;
                }
                Msg::Error(e) => self.push_log(format!("失败：{e}")),
                Msg::Done => done = true,
            }
        }
        if done {
            self.busy = false;
            self.rx = None;
        }
    }

    fn do_check(&mut self, ctx: &egui::Context) {
        self.start(ctx, move |tx| {
            let _ = tx.send(Msg::Log("检查 GitHub 上的最新版本...".into()));
            let c = match client() {
                Ok(c) => c,
                Err(e) => {
                    let _ = tx.send(Msg::Error(e));
                    return;
                }
            };
            let m = latest_release(&c, MOD_REPO);
            let h = latest_release(&c, HOOK_REPO);
            match &m {
                Ok(r) => {
                    let _ = tx.send(Msg::Log(format!("ViceHarvest 最新：{}", r.tag_name)));
                }
                Err(e) => {
                    let _ = tx.send(Msg::Error(format!("ViceHarvest：{e}")));
                }
            }
            match &h {
                Ok(r) => {
                    let _ = tx.send(Msg::Log(format!("ViceHook 最新：{}", r.tag_name)));
                }
                Err(e) => {
                    let _ = tx.send(Msg::Error(format!("ViceHook：{e}")));
                }
            }
            let _ = tx.send(Msg::Releases(m.ok(), h.ok()));
        });
    }

    fn do_upgrade_mod(&mut self, ctx: &egui::Context) {
        let Some(rel) = self.latest_mod.clone() else {
            self.push_log("先点「检查更新」");
            return;
        };
        let mods_dir = PathBuf::from(self.mods_dir.trim());
        if self.mods_dir.trim().is_empty() || !mods_dir.is_dir() {
            self.push_log("先选好 mods 文件夹");
            return;
        }
        self.start(ctx, move |tx| {
            let txc = tx.clone();
            let log = move |s: String| {
                let _ = txc.send(Msg::Log(s));
            };
            let c = match client() {
                Ok(c) => c,
                Err(e) => {
                    let _ = tx.send(Msg::Error(e));
                    return;
                }
            };
            if let Err(e) = install_mod(&c, &rel, &mods_dir, &log) {
                let _ = tx.send(Msg::Error(e));
            }
        });
    }

    fn do_upgrade_hook(&mut self, ctx: &egui::Context) {
        let Some(rel) = self.latest_hook.clone() else {
            self.push_log("先点「检查更新」");
            return;
        };
        let mods_dir = PathBuf::from(self.mods_dir.trim());
        if self.mods_dir.trim().is_empty() || !mods_dir.is_dir() {
            self.push_log("先选好 mods 文件夹");
            return;
        }
        self.start(ctx, move |tx| {
            let txc = tx.clone();
            let log = move |s: String| {
                let _ = txc.send(Msg::Log(s));
            };
            let c = match client() {
                Ok(c) => c,
                Err(e) => {
                    let _ = tx.send(Msg::Error(e));
                    return;
                }
            };
            if let Err(e) = install_hook(&c, &rel, &mods_dir, &log) {
                let _ = tx.send(Msg::Error(e));
            }
        });
    }
}

fn now_hms() -> String {
    let secs = SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_secs()).unwrap_or(0);
    let s = secs % 86400;
    format!("{:02}:{:02}:{:02}", s / 3600, (s % 3600) / 60, s % 60)
}

fn setup_fonts(ctx: &egui::Context) {
    let candidates = [
        "C:\\Windows\\Fonts\\msyh.ttc",
        "C:\\Windows\\Fonts\\msyh.ttf",
        "C:\\Windows\\Fonts\\simhei.ttf",
        "/System/Library/Fonts/PingFang.ttc",
        "/System/Library/Fonts/STHeiti Medium.ttc",
        "/System/Library/Fonts/Hiragino Sans GB.ttc",
        "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc",
    ];
    for path in candidates {
        let Ok(bytes) = fs::read(path) else { continue };
        let mut data = egui::FontData::from_owned(bytes);
        data.index = 0;
        let mut fonts = egui::FontDefinitions::default();
        fonts.font_data.insert("cjk".to_owned(), std::sync::Arc::new(data));
        fonts
            .families
            .entry(egui::FontFamily::Proportional)
            .or_default()
            .insert(0, "cjk".to_owned());
        fonts
            .families
            .entry(egui::FontFamily::Monospace)
            .or_default()
            .push("cjk".to_owned());
        ctx.set_fonts(fonts);
        return;
    }
}

impl eframe::App for App {
    fn ui(&mut self, ui: &mut egui::Ui, _frame: &mut eframe::Frame) {
        self.poll();
        let ctx = ui.ctx().clone();
        if self.busy {
            ctx.request_repaint_after(Duration::from_millis(100));
        }

        egui::Frame::central_panel(ui.style()).show(ui, |ui| {
            ui.heading(APP_TITLE);
            ui.add_space(6.0);

            // mods 文件夹
            egui::Frame::group(ui.style()).show(ui, |ui| {
                ui.strong("mods 文件夹（ViceHook 所在的那个）");
                ui.horizontal(|ui| {
                    if ui
                        .add(egui::TextEdit::singleline(&mut self.mods_dir).desired_width(420.0))
                        .changed()
                    {
                        save_dir(&self.mods_dir);
                    }
                    if ui.button("浏览...").clicked() {
                        if let Some(p) = rfd::FileDialog::new().pick_folder() {
                            self.mods_dir = p.display().to_string();
                            save_dir(&self.mods_dir);
                            if let Some(dir) = mod_folder(&self.mods_dir) {
                                self.cfg = Config::from_ini(&dir.join("config.ini"));
                            }
                        }
                    }
                    if ui.button("重新探测").clicked() {
                        self.candidates = find_candidates();
                        if let Some(first) = self
                            .candidates
                            .iter()
                            .find(|c| Path::new(c).join("ViceHook.dll").is_file())
                            .cloned()
                            .or_else(|| self.candidates.first().cloned())
                        {
                            self.mods_dir = first;
                            save_dir(&self.mods_dir);
                        }
                    }
                });
                if !self.candidates.is_empty() {
                    ui.horizontal_wrapped(|ui| {
                        ui.label("探测到：");
                        for c in &self.candidates {
                            if ui.small_button(c).clicked() {
                                self.mods_dir = c.clone();
                                save_dir(&self.mods_dir);
                            }
                        }
                    });
                }
                let d = self.mods_dir.trim();
                if !d.is_empty() {
                    let has_hook = Path::new(d).join("ViceHook.dll").is_file();
                    let mod_ver = installed_mod_version(d);
                    ui.label(format!(
                        "ViceHook.dll：{}　·　ViceHarvest：{}",
                        if has_hook { "在" } else { "没有" },
                        match &mod_ver {
                            Some(v) => format!("已安装 {v}"),
                            None => "未安装".to_string(),
                        }
                    ));
                }
            });
            ui.add_space(6.0);

            // 设置
            egui::Frame::group(ui.style()).show(ui, |ui| {
                ui.strong("设置（写 scripts\\viceharvest\\config.ini，和游戏内「设置」页是同一个文件）");
                egui::Grid::new("cfg").num_columns(2).spacing([16.0, 8.0]).show(ui, |ui| {
                    ui.label("呼出窗口的快捷键");
                    egui::ComboBox::from_id_salt("hotkey")
                        .selected_text(self.cfg.window_key.clone())
                        .show_ui(ui, |ui| {
                            for k in ["ctrl+shift+z", "ctrl+shift+h", "ctrl+alt+z", "f12", "f13"] {
                                ui.selectable_value(&mut self.cfg.window_key, k.to_string(), k);
                            }
                        });
                    ui.end_row();
                    ui.label("动物扫描半径");
                    egui::ComboBox::from_id_salt("radius")
                        .selected_text(format!("{} 米", self.cfg.radius))
                        .show_ui(ui, |ui| {
                            for r in ["60", "120", "200"] {
                                ui.selectable_value(&mut self.cfg.radius, r.to_string(), format!("{r} 米"));
                            }
                        });
                    ui.end_row();
                    ui.label("地图上显示动物点");
                    ui.checkbox(&mut self.cfg.animal_points, "每个见过的物种一个橙点");
                    ui.end_row();
                    ui.label("左上角状态");
                    ui.checkbox(&mut self.cfg.status, "显示目标和附近见过的动物");
                    ui.end_row();
                    ui.label("日志");
                    ui.checkbox(&mut self.cfg.log_file, "写 mod.log");
                    ui.end_row();
                    ui.label("品质");
                    ui.checkbox(&mut self.cfg.headshot, "爆头提高品质（native 未在游戏里核实，慎开）");
                    ui.end_row();
                });
                ui.horizontal(|ui| {
                    if ui.button("保存设置").clicked() {
                        match mod_folder(&self.mods_dir) {
                            Some(dir) if dir.is_dir() => match self.cfg.write_ini(&dir.join("config.ini")) {
                                Ok(()) => {
                                    self.push_log(format!("已保存设置：{}", dir.join("config.ini").display()))
                                }
                                Err(e) => self.push_log(format!("保存失败：{e}")),
                            },
                            _ => self.push_log("先选好已安装 ViceHarvest 的 mods 文件夹"),
                        }
                    }
                    if ui.button("恢复默认").clicked() {
                        self.cfg = Config::defaults();
                    }
                });
            });
            ui.add_space(6.0);

            // 升级
            egui::Frame::group(ui.style()).show(ui, |ui| {
                ui.strong("升级（从 GitHub Releases 下载并安装）");
                ui.horizontal(|ui| {
                    let cur = installed_mod_version(self.mods_dir.trim());
                    let newest = self.latest_mod.as_ref().map(|r| r.version());
                    ui.label(format!(
                        "ViceHarvest：当前 {}　最新 {}",
                        cur.unwrap_or_else(|| "未安装".into()),
                        newest.unwrap_or_else(|| "?".into())
                    ));
                });
                ui.horizontal(|ui| {
                    let cur_hook = installed_hook_version(self.mods_dir.trim());
                    let newest = self.latest_hook.as_ref().map(|r| r.version());
                    ui.label(format!(
                        "ViceHook 运行环境：当前 {}　最新 {}",
                        cur_hook.unwrap_or_else(|| "未安装".into()),
                        newest.unwrap_or_else(|| "?".into())
                    ));
                });
                ui.horizontal(|ui| {
                    if ui.add_enabled(!self.busy, egui::Button::new("检查更新")).clicked() {
                        self.do_check(&ctx);
                    }
                    let mod_can = !self.busy && self.latest_mod.is_some() && {
                        let cur = installed_mod_version(self.mods_dir.trim());
                        match cur {
                            Some(c) => is_newer(&self.latest_mod.as_ref().unwrap().tag_name, &c),
                            None => true,
                        }
                    };
                    if ui.add_enabled(mod_can, egui::Button::new("升级 ViceHarvest")).clicked() {
                        self.do_upgrade_mod(&ctx);
                    }
                    let hook_can = !self.busy && self.latest_hook.is_some();
                    if ui.add_enabled(hook_can, egui::Button::new("升级 ViceHook")).clicked() {
                        self.do_upgrade_hook(&ctx);
                    }
                    if self.busy {
                        ui.spinner();
                    }
                });
                ui.label("升级前请关闭游戏和加载器；旧文件会备份到 mods\\ViceHook-backup-*。");
            });
            ui.add_space(6.0);

            // 日志
            ui.strong("日志");
            egui::ScrollArea::vertical()
                .auto_shrink([false, false])
                .max_height(160.0)
                .stick_to_bottom(true)
                .show(ui, |ui| {
                    for line in &self.log {
                        ui.monospace(line);
                    }
                });
        });
    }
}

fn main() -> eframe::Result<()> {
    let options = eframe::NativeOptions {
        viewport: egui::ViewportBuilder::default()
            .with_inner_size([760.0, 640.0])
            .with_min_inner_size([640.0, 520.0])
            .with_title(APP_TITLE),
        ..Default::default()
    };
    eframe::run_native(
        APP_TITLE,
        options,
        Box::new(|cc| Ok(Box::new(App::new(cc)))),
    )
}
