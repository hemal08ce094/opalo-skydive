// Copyright © 2026 Hemal Modi. All rights reserved.

#![allow(dead_code)]
extern crate self as idevice;
use std::sync::atomic::{AtomicUsize, Ordering::SeqCst};
static CONNECTIONS: AtomicUsize = AtomicUsize::new(0);
static REQUESTS: AtomicUsize = AtomicUsize::new(0);
static LINKS: AtomicUsize = AtomicUsize::new(0);
mod tcp {
    pub mod handle {
        #[derive(Clone)]
        pub struct AdapterHandle;
    }
}
#[derive(Clone)]
struct RsdHandshake;
fn require_prepared_service(_: &RsdHandshake, _: &str) -> Result<(), ()> {
    Ok(())
}
type Name = std::borrow::Cow<'static, str>;
#[derive(Debug)]
pub struct IdeviceError;
pub trait ReadWrite: Send {}
impl ReadWrite for () {}
trait RsdService: Sized {
    fn rsd_service_name() -> Name;
    async fn from_stream(_: Box<dyn ReadWrite>) -> Result<Self, IdeviceError> { Err(IdeviceError) }
    async fn connect_rsd(_: &mut tcp::handle::AdapterHandle, _: &mut RsdHandshake) -> Result<Self, IdeviceError> {
        Self::from_stream(Box::new(())).await
    }
}
/// Answers a browse request in two parts, as the phone does.
pub struct Idevice(usize);
impl Idevice {
    pub fn new(_: Box<dyn ReadWrite>, _: &str) -> Self { Self(0) }
    pub async fn rsd_checkin(&mut self) -> Result<(), IdeviceError> { Ok(()) }
    pub async fn send_plist(&mut self, request: plist::Value) -> Result<(), IdeviceError> {
        let command = request.as_dictionary().and_then(|r| r.get("Command")).and_then(plist::Value::as_string);
        assert_eq!(command, Some("Browse"));
        Ok(())
    }
    pub async fn read_plist(&mut self) -> Result<plist::Dictionary, IdeviceError> {
        self.0 += 1;
        let (name, id, tag, status) = if self.0 == 1 { ("Instagram", "com.burbn.instagram", "", "BrowsingApplications") }
            else { ("Secret", "com.example.hidden", "hidden", "Complete") };
        let mut app = plist::Dictionary::new();
        app.insert("CFBundleDisplayName".into(), name.into());
        app.insert("CFBundleIdentifier".into(), id.into());
        app.insert("SBAppTags".into(), plist::Value::Array(vec![tag.into()]));
        let mut reply = plist::Dictionary::new();
        reply.insert("CurrentList".into(), plist::Value::Array(vec![app.into()]));
        reply.insert("Status".into(), status.into());
        Ok(reply)
    }
}
mod core_device {
    use super::*;
    pub struct AppServiceClient;
    pub struct AppListEntry {
        pub name: String,
        pub bundle_identifier: String,
        pub is_hidden: bool,
        pub is_app_clip: bool,
    }
    impl RsdService for AppServiceClient {
        fn rsd_service_name() -> Name {
            "appservice".into()
        }
    }
    impl AppServiceClient {
        pub async fn connect_rsd(
            _: &mut tcp::handle::AdapterHandle,
            _: &mut RsdHandshake,
        ) -> Result<Self, ()> {
            CONNECTIONS.fetch_add(1, SeqCst);
            Ok(Self)
        }
        pub async fn list_apps(&mut self, _: bool, _: bool, _: bool, _: bool, _: bool)
            -> Result<Vec<AppListEntry>, ()> {
            let app = |name: &str, id: &str, is_hidden| AppListEntry {
                name: name.into(), bundle_identifier: id.into(), is_hidden, is_app_clip: false };
            Ok(vec![app("Instagram", "com.burbn.instagram", false), app("Secret", "com.example.hidden", true)])
        }
        pub async fn launch_showing(&mut self, target: &str, link: Option<String>) -> Result<(), ()> {
            if link.is_some() { LINKS.fetch_add(1, SeqCst); }
            REQUESTS.fetch_add(1, SeqCst);
            if target == "com.apple.Maps" {
                std::future::pending().await
            } else {
                Ok(())
            }
        }
    }
}
include!("quick-launch.rs");

#[tokio::test(start_paused = true)]
async fn connection_reuse_and_timeout() {
    use quick_launch::*;
    let worker = tokio::spawn(serve(tcp::handle::AdapterHandle, RsdHandshake));
    tokio::task::yield_now().await;
    // Nothing is listed until asked for.
    assert_eq!(unsafe { skydive_installed_apps(std::ptr::null_mut(), 0) }, 0);
    skydive_apps_refresh();
    tokio::task::yield_now().await;
    for target in [1, 2, 3, 1] {
        let id = skydive_launch_begin(target);
        assert_ne!(id, 0);
        tokio::task::yield_now().await;
        if target == 3 {
            assert_eq!(CONNECTIONS.load(SeqCst), 1); // the app list has its own service
            tokio::time::advance(std::time::Duration::from_secs(3)).await;
            tokio::task::yield_now().await;
        }
        assert_eq!(
            skydive_launch_poll(id, true),
            if target == 3 { -4 } else { 1 }
        );
    }
    assert_eq!(REQUESTS.load(SeqCst), 4);
    assert_eq!(CONNECTIONS.load(SeqCst), 2);
    let mut buffer = [0u8; 256];
    let length = unsafe { skydive_installed_apps(buffer.as_mut_ptr(), buffer.len()) };
    assert_eq!(&buffer[..length], b"Instagram\tcom.burbn.instagram\n");
    assert_eq!(unsafe { skydive_installed_apps(buffer.as_mut_ptr(), 4) }, length);
    for refused in [c"com.example.hidden", c"com.example.missing"] {
        assert_eq!(unsafe { skydive_launch_installed(refused.as_ptr(), std::ptr::null()) }, 0);
    }
    assert_eq!(unsafe { skydive_launch_installed(std::ptr::null(), std::ptr::null()) }, 0);
    let id = unsafe { skydive_launch_installed(c"com.burbn.instagram".as_ptr(), std::ptr::null()) };
    assert_ne!(id, 0);
    tokio::task::yield_now().await;
    assert_eq!(skydive_launch_poll(id, true), 1);
    assert_eq!(LINKS.load(SeqCst), 0);
    // Links that act, or that carry spaces or control characters, never leave the app.
    for refused in [c"tel:123", c"sms:123", c"shortcuts://run-shortcut?name=x", c"https://a.com/b c", c"https://a.com/\n"] {
        assert_eq!(unsafe { skydive_launch_installed(c"com.burbn.instagram".as_ptr(), refused.as_ptr()) }, 0);
    }
    let id = unsafe { skydive_launch_installed(c"com.burbn.instagram".as_ptr(), c"https://example.com/?q=a%20b".as_ptr()) };
    assert_ne!(id, 0);
    tokio::task::yield_now().await;
    assert_eq!(skydive_launch_poll(id, true), 1);
    assert_eq!(LINKS.load(SeqCst), 1);
    worker.abort();
    let _ = worker.await;
    assert!(!skydive_launch_available());
    assert_eq!(unsafe { skydive_installed_apps(std::ptr::null_mut(), 0) }, 0);
}
