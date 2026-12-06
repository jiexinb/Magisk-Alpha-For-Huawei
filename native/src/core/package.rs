use crate::consts::{APP_DATA_DIR, APP_PACKAGE_NAME};
use crate::daemon::{AID_APP_END, AID_APP_START, MagiskD, to_app_id};
use base::WalkResult::{Abort, Continue, Skip};
use base::const_format::concatcp;
use base::{
    Directory, FsPathBuilder, LoggedResult, Utf8CStrBuf, Utf8CString, cstr, pre_order_walk,
};
use bit_set::BitSet;
use std::time::Duration;

const PACKAGES_XML: &str = "/data/system/packages.xml";

// Huawei compatibility: APK signature verification has been removed entirely.
// The original implementation (read_certificate + TRUSTED_CERT comparison in
// check_apk) could reject/force-uninstall a repackaged or Alpha manager APK on
// Huawei devices, which made su appear "unrecognized". Certificates are no
// longer parsed or compared here; any installed manager APK is accepted.

fn find_apk_path() -> Option<Utf8CString> {
    let mut buf = Utf8CString::default();
    pre_order_walk(cstr!("/data/app"), |e, path| {
        if !e.is_dir() {
            return Ok(Skip);
        }
        let name = e.name();
        if name.starts_with(concatcp!(APP_PACKAGE_NAME, "-")) {
            // Found the APK path, we can abort now
            buf.append_path(path).append_path("base.apk");
            return Ok(Abort);
        }
        if name.starts_with("~~") {
            return Ok(Continue);
        }
        Ok(Skip)
    })
    .ok()?;
    if buf.is_empty() { None } else { Some(buf) }
}

fn get_package_uid(user: i32, pkg: &str) -> i32 {
    let path = cstr::buf::default()
        .join_path(APP_DATA_DIR)
        .join_path_fmt(user)
        .join_path(pkg);
    path.get_attr()
        .map(|attr| attr.st.st_uid as i32)
        .unwrap_or(-1)
}

#[derive(Default)]
pub struct TrackedFile {
    path: Utf8CString,
    timestamp: Duration,
}

impl TrackedFile {
    fn new(path: Utf8CString) -> TrackedFile {
        let attr = match path.get_attr() {
            Ok(attr) => attr,
            Err(_) => return TrackedFile::default(),
        };
        let timestamp = Duration::new(attr.st.st_ctime as u64, attr.st.st_ctime_nsec as u32);
        TrackedFile { path, timestamp }
    }

    fn is_same(&self) -> bool {
        if self.path.is_empty() {
            return false;
        }
        let attr = match self.path.get_attr() {
            Ok(attr) => attr,
            Err(_) => return false,
        };
        let timestamp = Duration::new(attr.st.st_ctime as u64, attr.st.st_ctime_nsec as u32);
        timestamp == self.timestamp
    }
}

fn check_apk(tracked: &mut TrackedFile) -> bool {
    // Huawei compatibility: no signature/certificate verification. As long as
    // a manager APK is installed at the expected package path, accept it as
    // the manager. This prevents repackaged/Alpha builds from being rejected
    // or force-uninstalled, which was the cause of su being "unrecognized".
    let Some(apk) = find_apk_path() else {
        return false;
    };

    *tracked = TrackedFile::new(apk);
    true
}

impl MagiskD {
    pub fn get_manager_uid(&self, user: i32) -> i32 {
        let mut tracked = self.manager_info.lock();
        if tracked.is_same() {
            return if &tracked.path == PACKAGES_XML {
                // no APK
                -1
            } else {
                // APK is still the same
                get_package_uid(user, APP_PACKAGE_NAME)
            };
        }

        if check_apk(&mut tracked) {
            return get_package_uid(user, APP_PACKAGE_NAME);
        }

        // If we cannot find any manager, track packages.xml for new package installs
        *tracked = TrackedFile::new(PACKAGES_XML.into());
        -1
    }

    // app_id = app_no + AID_APP_START
    // app_no range: [0, 9999]
    pub fn get_app_no_list(&self) -> BitSet {
        let mut list = BitSet::new();
        let _ = || -> LoggedResult<()> {
            let mut app_data_dir = Directory::open(cstr!(APP_DATA_DIR))?;
            // For each user
            loop {
                let entry = match app_data_dir.read()? {
                    None => break,
                    Some(e) => e,
                };
                let mut user_dir = match entry.open_as_dir() {
                    Err(_) => continue,
                    Ok(dir) => dir,
                };
                // For each package
                while let Some(e) = user_dir.read()? {
                    let st = e.get_stat()?;
                    let app_id = to_app_id(st.st_uid as i32);
                    if (AID_APP_START..=AID_APP_END).contains(&app_id) {
                        let app_no = app_id - AID_APP_START;
                        list.insert(app_no as usize);
                    }
                }
            }
            Ok(())
        }();
        list
    }

    pub fn get_users(&self) -> Vec<i32> {
        let mut users = Vec::new();
        let _ = || -> LoggedResult<()> {
            let mut app_data_dir = Directory::open(cstr!(APP_DATA_DIR))?;
            while let Some(e) = app_data_dir.read()? {
                if e.is_dir()
                    && let Ok(user) = e.name().parse::<i32>()
                {
                    if self.is_headless && user == 0 {
                        continue;
                    }
                    if user >= 0 {
                        users.push(user);
                    }
                }
            }
            Ok(())
        }();
        if users.is_empty() {
            users.push(0);
        }
        users.sort_unstable();
        users.dedup();
        users
    }

    pub fn get_app_id(&self, pkg: &str) -> i32 {
        for user in self.get_users() {
            let uid = get_package_uid(user, pkg);
            if uid >= 0 {
                return to_app_id(uid);
            }
        }
        0
    }
}
