// Copyright © 2026 Hemal Modi. All rights reserved.

// Only the active paired screenshot session may consume a launch request.
// Callers may name only apps this phone lists as installed. No arguments,
// environment, or process controls.
mod quick_launch {
    use std::sync::Mutex;
    use std::time::{Duration, Instant};

    use tokio::sync::Notify;
    static WAKE: Notify = Notify::const_new();
    static LIST: Notify = Notify::const_new();

    struct Request {
        picked: Option<Instant>,
        finished: Option<Instant>,
        id: u64,
        bundle: String,
        link: Option<String>,
        created: Instant,
        status: i32,
    }
    static SLOT: Mutex<(bool, u64, Option<Request>)> = Mutex::new((false, 0, None));

    /// Name and bundle ID of every app the connected phone reported.
    static APPS: Mutex<Vec<(String, String)>> = Mutex::new(Vec::new());

    /// Why the list is missing. Error text only.
    static PROBLEM: Mutex<String> = Mutex::new(String::new());

    pub(super) struct Owner;
    impl Owner {
        pub(super) fn register() -> Option<Self> {
            let mut slot = SLOT.lock().ok()?;
            if slot.0 { return None; }
            slot.0 = true;
            Some(Self)
        }

        pub(super) fn next(&self) -> Option<(u64, String, Option<String>)> {
            let mut slot = SLOT.lock().ok()?;
            let r = slot.2.as_mut()?;
            if r.status != 0 { return None; }
            if r.created.elapsed() > Duration::from_millis(1200) {
                r.status = -1;
                return None;
            }
            r.picked = Some(Instant::now());
            r.status = 2;
            Some((r.id, r.bundle.clone(), r.link.clone()))
        }
    }
    impl Drop for Owner {
        fn drop(&mut self) {
            if let Ok(mut slot) = SLOT.lock() {
                slot.0 = false;
                slot.2 = None;
            }
            if let Ok(mut apps) = APPS.lock() { apps.clear(); }
        }
    }

    /// Start a fixed launch, returning zero when no session can accept it.
    #[unsafe(no_mangle)]
    pub extern "C" fn skydive_launch_begin(target: u32) -> u64 {
        let bundle = match target {
            1 => "com.apple.mobiletimer",
            2 => "com.spotify.client",
            3 => "com.apple.Maps",
            _ => return 0,
        };
        begin(bundle.to_string(), None)
    }

    /// Start an installed app. Returns zero if this phone listed its apps without it.
    ///
    /// # Safety
    /// `bundle` and `link` must each be null or a valid NUL-terminated string.
    #[unsafe(no_mangle)]
    pub unsafe extern "C" fn skydive_launch_installed(bundle: *const std::ffi::c_char, link: *const std::ffi::c_char) -> u64 {
        if bundle.is_null() { return 0; }
        let Ok(bundle) = (unsafe { std::ffi::CStr::from_ptr(bundle) }).to_str() else { return 0 };
        // Until this connection's list arrives, the phone itself refuses unknown apps.
        if !APPS.lock().is_ok_and(|apps| apps.is_empty() || apps.iter().any(|(_, id)| id == bundle)) { return 0; }
        if link.is_null() { return begin(bundle.to_string(), None); }
        let Ok(link) = (unsafe { std::ffi::CStr::from_ptr(link) }).to_str() else { return 0 };
        if !permitted(link) { return 0; }
        begin(bundle.to_string(), Some(link.to_string()))
    }

    /// Copy "name<TAB>bundle<LF>" lines. Returns the bytes needed; copies
    /// nothing when they do not fit.
    ///
    /// # Safety
    /// `out` must be null or valid for `capacity` bytes.
    #[unsafe(no_mangle)]
    pub unsafe extern "C" fn skydive_installed_apps(out: *mut u8, capacity: usize) -> usize {
        let Ok(apps) = APPS.lock() else { return 0 };
        let text: String = apps.iter().map(|(name, id)| format!("{name}\t{id}\n")).collect();
        if !out.is_null() && text.len() <= capacity {
            unsafe { std::ptr::copy_nonoverlapping(text.as_ptr(), out, text.len()) };
        }
        text.len()
    }

    /// Copy the last listing error, cut to `capacity`. Returns the bytes copied.
    ///
    /// # Safety
    /// `out` must be null or valid for `capacity` bytes.
    #[unsafe(no_mangle)]
    pub unsafe extern "C" fn skydive_apps_problem(out: *mut u8, capacity: usize) -> usize {
        let Ok(text) = PROBLEM.lock() else { return 0 };
        let length = text.len().min(capacity);
        if out.is_null() { return 0; }
        unsafe { std::ptr::copy_nonoverlapping(text.as_ptr(), out, length) };
        length
    }

    /// Errors arrive as an archived NSError printed byte by byte. Keep its words.
    fn readable(error: &str) -> String {
        let mut text = String::new();
        for part in error.split(['[', ']', ',', ' ']) {
            match part.parse::<u8>() {
                Ok(byte) if (32..127).contains(&byte) => text.push(byte as char),
                Ok(_) => if !text.ends_with(' ') { text.push(' ') },
                Err(_) => { text.push_str(part); text.push(' '); }
            }
        }
        text
    }

    /// Links that show a page, a search or a route. None can send, buy or change anything.
    fn permitted(link: &str) -> bool {
        const SHOWS: [&str; 7] = ["https://", "youtube://results?", "maps://?", "comgooglemaps://?",
            "spotify:search:", "prefs:root=", "itms-apps://search.itunes.apple.com/"];
        link.len() <= 2000 && link.bytes().all(|b| (33..127).contains(&b)) && SHOWS.iter().any(|s| link.starts_with(s))
    }

    fn begin(bundle: String, link: Option<String>) -> u64 {
        let Ok(mut slot) = SLOT.lock() else { return 0 };
        if !slot.0 || slot.2.is_some() { return 0; }
        slot.1 = slot.1.wrapping_add(1).max(1);
        slot.2 = Some(Request { id: slot.1, bundle, link, created: Instant::now(), status: 0, picked: None, finished: None });
        WAKE.notify_one();
        slot.1
    }

    /// Zero pending, one accepted, negative unavailable/connection/rejection/timeout.
    #[unsafe(no_mangle)]
    pub extern "C" fn skydive_launch_poll(id: u64, clear: bool) -> i32 {
        let Ok(mut slot) = SLOT.lock() else { return -1 };
        let Some(r) = slot.2.as_ref().filter(|r| r.id == id) else { return -1 };
        let status = r.status;
        if clear { slot.2 = None; }
        if status == 2 { 0 } else { status }
    }

    pub(super) fn finish(id: u64, status: i32) {
        if let Ok(mut slot) = SLOT.lock() {
            if let Some(r) = slot.2.as_mut().filter(|r| r.id == id) {
                r.finished = Some(Instant::now());
                r.status = status;
            }
        }
    }

    /// Only advertise the app service when this phone exposes it.
    #[unsafe(no_mangle)]
    pub extern "C" fn skydive_launch_available() -> bool {
        SLOT.lock().is_ok_and(|slot| slot.0)
    }

    /// Monotonic queue or service time. No app identifiers are recorded.
    #[unsafe(no_mangle)]
    pub extern "C" fn skydive_launch_ms(id: u64, service: bool) -> i32 {
        let Ok(slot) = SLOT.lock() else { return -1 };
        let Some(r) = slot.2.as_ref().filter(|r| r.id == id) else { return -1 };
        let Some(picked) = r.picked else { return -1 };
        let elapsed = if service {
            r.finished.unwrap_or_else(Instant::now).duration_since(picked)
        } else { picked.duration_since(r.created) };
        elapsed.as_millis().min(i32::MAX as u128) as i32
    }

    /// Ask the connected phone for its app list. The answer replaces any earlier one.
    #[unsafe(no_mangle)]
    pub extern "C" fn skydive_apps_refresh() { LIST.notify_one(); }

    struct Browser(idevice::Idevice);
    impl idevice::RsdService for Browser {
        fn rsd_service_name() -> std::borrow::Cow<'static, str> { "com.apple.mobile.installation_proxy.shim.remote".into() }
        async fn from_stream(stream: Box<dyn idevice::ReadWrite>) -> Result<Self, idevice::IdeviceError> {
            let mut device = idevice::Idevice::new(stream, "skydive");
            device.rsd_checkin().await?;
            Ok(Self(device))
        }
    }

    /// Names and bundle IDs only. Nothing about what is inside an app is asked for.
    async fn browse(adapter: &mut super::tcp::handle::AdapterHandle, handshake: &mut super::RsdHandshake) -> Result<Vec<(String, String)>, idevice::IdeviceError> {
        use idevice::RsdService as _;
        use plist::{Dictionary, Value};
        let mut service = Browser::connect_rsd(adapter, handshake).await?;
        let wanted = ["CFBundleIdentifier", "CFBundleDisplayName", "CFBundleName", "SBAppTags"].map(|k| Value::String(k.into())).to_vec();
        let mut options = Dictionary::new();
        options.insert("ApplicationType".into(), Value::String("Any".into()));
        options.insert("ReturnAttributes".into(), Value::Array(wanted));
        let mut request = Dictionary::new();
        request.insert("Command".into(), Value::String("Browse".into()));
        request.insert("ClientOptions".into(), Value::Dictionary(options));
        service.0.send_plist(Value::Dictionary(request)).await?;
        let mut apps = Vec::new();
        loop {
            let reply = service.0.read_plist().await?;
            for app in reply.get("CurrentList").and_then(Value::as_array).into_iter().flatten().filter_map(Value::as_dictionary) {
                let text = |key: &str| app.get(key).and_then(Value::as_string).map(str::trim).filter(|t| !t.is_empty());
                let hidden = app.get("SBAppTags").and_then(Value::as_array).is_some_and(|tags| tags.iter().any(|t| t.as_string() == Some("hidden")));
                let (Some(id), Some(name)) = (text("CFBundleIdentifier"), text("CFBundleDisplayName").or(text("CFBundleName"))) else { continue };
                if !hidden && !name.contains(['\t', '\n']) { apps.push((name.to_string(), id.to_string())); }
            }
            match reply.get("Status").and_then(Value::as_string) {
                Some("Complete") | None => return Ok(apps),
                _ => {}
            }
        }
    }

    /// Ask once, patiently, then once more. Repeated requests can jam the
    /// phone's app service for every tool that uses it.
    async fn list(adapter: &mut super::tcp::handle::AdapterHandle, handshake: &mut super::RsdHandshake) {
        use idevice::{RsdService as _, core_device::AppServiceClient};
        use tokio::time::{sleep, timeout};
        // The older service streams the list in a moment. The newer one can take a minute, or never answer.
        match timeout(Duration::from_secs(15), browse(adapter, handshake)).await {
            Ok(Ok(found)) if !found.is_empty() => {
                if let Ok(mut apps) = APPS.lock() { *apps = found; }
                if let Ok(mut problem) = PROBLEM.lock() { problem.clear(); }
                return;
            }
            Ok(Err(error)) => if let Ok(mut problem) = PROBLEM.lock() { *problem = readable(&format!("{error:?}")); },
            _ => if let Ok(mut problem) = PROBLEM.lock() { *problem = "browse gave nothing".to_string(); },
        }
        for _ in 0..1 {
            let failure = match timeout(Duration::from_secs(4), AppServiceClient::connect_rsd(adapter, handshake)).await {
                Ok(Ok(mut client)) => match timeout(Duration::from_secs(60), client.list_apps(false, true, false, false, true)).await {
                    Err(_) => "listing timed out".to_string(),
                    Ok(Err(error)) => readable(&format!("{error:?}")),
                    Ok(Ok(found)) if found.is_empty() => "the list was empty".to_string(),
                    Ok(Ok(found)) => {
                        if let Ok(mut apps) = APPS.lock() {
                            *apps = found.into_iter()
                                .filter(|a| !a.is_hidden && !a.is_app_clip && !a.name.contains(['\t', '\n']))
                                .map(|a| (a.name, a.bundle_identifier)).collect();
                        }
                        if let Ok(mut problem) = PROBLEM.lock() { problem.clear(); }
                        return;
                    }
                },
                _ => "app service did not connect".to_string(),
            };
            if let Ok(mut problem) = PROBLEM.lock() { *problem = failure; }
            sleep(Duration::from_secs(10)).await;
        }
    }

    pub(super) async fn serve(mut adapter: super::tcp::handle::AdapterHandle,
                              mut handshake: super::RsdHandshake) {
        use idevice::{RsdService, core_device::AppServiceClient};
        use tokio::time::timeout;
        if super::require_prepared_service(&handshake, &AppServiceClient::rsd_service_name()).is_err() {
            return std::future::pending().await;
        }
        let Some(owner) = Owner::register() else { return std::future::pending().await };
        // The list can take many seconds. Its own connection keeps launches free.
        let mut list_adapter = adapter.clone();
        let mut list_handshake = handshake.clone();
        let listing = async {
            loop {
                LIST.notified().await;
                list(&mut list_adapter, &mut list_handshake).await;
            }
        };
        let launching = async {
        let mut client = None;
        loop {
            // Prewarm when first polled. Never replay a possibly delivered
            // command. Discard an interrupted XPC stream before the next use.
            if client.is_none() {
                client = timeout(Duration::from_millis(850),
                    AppServiceClient::connect_rsd(&mut adapter, &mut handshake)).await.ok().and_then(Result::ok);
            }
            WAKE.notified().await;
            let Some((id, bundle, link)) = owner.next() else { continue };
            let Some(active) = client.as_mut() else {
                finish(id, -2);
                continue;
            };
            let result = timeout(Duration::from_millis(2500),
                active.launch_showing(&bundle, link)).await;
            let status = match result {
                Ok(Ok(_)) => 1,
                Ok(Err(_)) => -3,
                Err(_) => -4,
            };
            if status != 1 { client = None; }
            finish(id, status);
        }
        };
        tokio::join!(listing, launching);
    }

    #[cfg(test)]
    #[test]
    fn scoped_requests() {
        assert_eq!(skydive_launch_begin(1), 0);
        let owner = Owner::register().unwrap();
        assert!(Owner::register().is_none());
        assert!(skydive_launch_available());
        let rt = tokio::runtime::Builder::new_current_thread().enable_time().build().unwrap();
        rt.block_on(async {
            let id = skydive_launch_begin(3);
            tokio::time::timeout(Duration::from_millis(50), WAKE.notified()).await.unwrap();
            assert_eq!(owner.next(), Some((id, "com.apple.Maps".into(), None)));
            finish(id, 1);
            assert!(skydive_launch_ms(id, false) >= 0 && skydive_launch_ms(id, true) >= 0);
            skydive_launch_poll(id, true);
        });
        assert_eq!(skydive_launch_begin(4), 0);
        let first = skydive_launch_begin(1);
        assert_ne!(first, 0);
        assert_eq!(skydive_launch_begin(2), 0);
        assert_eq!(owner.next(), Some((first, "com.apple.mobiletimer".into(), None)));
        assert_eq!(owner.next(), None);
        skydive_launch_poll(first, true);
        let second = skydive_launch_begin(2);
        finish(first, 1);
        assert_eq!(skydive_launch_poll(second, false), 0);
        assert_eq!(owner.next(), Some((second, "com.spotify.client".into(), None)));
        finish(second, 1);
        assert_eq!(skydive_launch_poll(second, false), 1);
        drop(owner);
        assert!(!skydive_launch_available());
        assert_eq!(skydive_launch_poll(second, false), -1);
    }
}
