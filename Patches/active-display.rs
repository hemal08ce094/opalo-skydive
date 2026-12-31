// Copyright © 2026 Hemal Modi. All rights reserved.

// An iPhone Duo has two screens and lights one at a time. Pictures must come
// from the lit one, and touches must use its own, unrotated coordinates.
mod active_display {
    use std::sync::Mutex;
    use std::time::Duration;

    use idevice::core_device::{CoreDeviceServiceClient, HidSurface};
    use plist::Value;

    #[derive(Clone, Debug, Default, PartialEq)]
    pub(super) struct Shown {
        /// `None` on a phone with one screen.
        pub(super) id: Option<String>,
        /// Clockwise quarter turns from the panel's own upright position.
        pub(super) turns: u8,
    }

    /// The screen in the latest picture. Touches answer that picture.
    static SHOWN: Mutex<Shown> = Mutex::new(Shown { id: None, turns: 0 });
    /// Screen and touch surface names, for diagnostics. No screen content.
    static NOTE: Mutex<(String, String)> = Mutex::new((String::new(), String::new()));

    /// Each screen’s ID and the number of its touch surface.
    static SURFACES: Mutex<Vec<(String, u64)>> = Mutex::new(Vec::new());

    /// The touch surface of the screen in the latest picture. Phones with one screen use the main one.
    pub(super) fn surface() -> u64 {
        let id = shown().id;
        SURFACES.lock().ok().and_then(|all| all.iter().find(|(screen, _)| Some(screen) == id.as_ref()).map(|(_, surface)| *surface))
            .unwrap_or(idevice::core_device::DIGITIZER_SURFACE_MAIN_TOUCHSCREEN)
    }

    /// The phone names them “CoreDevice touchscreen(<screen ID>)”.
    pub(super) fn screen_of(product: &str) -> Option<&str> {
        product.split_once("touchscreen(")?.1.strip_suffix(')').filter(|id| !id.is_empty() && *id != "nil")
    }

    pub(super) fn shown() -> Shown { SHOWN.lock().map(|s| s.clone()).unwrap_or_default() }
    pub(super) fn set(next: &Shown) { if let Ok(mut s) = SHOWN.lock() { s.clone_from(next); } }

    pub(super) struct Service(CoreDeviceServiceClient<Box<dyn idevice::ReadWrite>>);
    impl idevice::RsdService for Service {
        fn rsd_service_name() -> std::borrow::Cow<'static, str> { "com.apple.coredevice.deviceinfo".into() }
        async fn from_stream(stream: Box<dyn idevice::ReadWrite>) -> Result<Self, idevice::IdeviceError> {
            Ok(Self(CoreDeviceServiceClient::new(stream).await?))
        }
    }

    /// The displays, or nothing when this phone does not answer.
    pub(super) struct Watcher { service: Option<Service>, asked: tokio::time::Instant, plain: bool, quick: bool }
    impl Watcher {
        pub(super) async fn open(adapter: &mut super::tcp::handle::AdapterHandle, handshake: &mut super::RsdHandshake) -> Self {
            use idevice::RsdService as _;
            set(&Shown::default());
            let service = tokio::time::timeout(Duration::from_secs(4), Service::connect_rsd(adapter, handshake)).await;
            let service = match service {
                Ok(Ok(service)) => Some(service),
                _ => { note("display service did not connect"); None }
            };
            let mut watcher = Self { service, asked: tokio::time::Instant::now(), plain: false, quick: false };
            // One screen can never change, so ask that phone only once.
            if let Some(first) = watcher.ask().await {
                if first.id.is_none() { watcher.service = None; }
                set(&first);
            }
            watcher
        }

        async fn ask(&mut self) -> Option<Shown> {
            let service = self.service.as_mut()?;
            self.asked = tokio::time::Instant::now();
            let answer = tokio::time::timeout(Duration::from_secs(2),
                service.0.invoke_with_plist("com.apple.coredevice.feature.getdisplayinfo", plist::Dictionary::new())).await;
            match answer {
                Ok(Ok(value)) => { note(&summary(&value)); Some(lit(&value)) }
                Ok(Err(error)) => { note(&format!("{error:?}")); None }
                Err(_) => { note("display info timed out"); None }
            }
        }

        /// The lit screen now. Keeps the last answer when the phone skips one.
        pub(super) async fn current(&mut self) -> Shown {
            if self.service.is_none() || self.asked.elapsed() < Duration::from_millis(400) { return shown(); }
            self.ask().await.unwrap_or_else(shown)
        }

        /// The inner screen is a 15 MB PNG that takes seconds. JPEG is quick.
        pub(super) fn format(&self, lit: &Shown) -> super::ImageFormat {
            if lit.id.is_some() && !self.plain { super::ImageFormat::Jpeg } else { super::ImageFormat::Png }
        }
        pub(super) fn arrived(&mut self) { self.quick = !self.plain; }
        /// Stop asking a phone that never sent a JPEG. One that has is only turning or folding.
        pub(super) fn missed(&mut self) { if !self.quick { self.plain = true; } }
    }

    /// Size of a PNG, or of a JPEG from its frame header.
    pub(super) fn measure(bytes: &[u8]) -> Option<crate::png::PngDimensions> {
        if !bytes.starts_with(&[0xFF, 0xD8, 0xFF]) { return super::validate_png(bytes).ok(); }
        if bytes.len() > 64 * 1024 * 1024 || !bytes.ends_with(&[0xFF, 0xD9]) { return None; }
        let mut at = 2;
        loop {
            let head = bytes.get(at..at + 4)?;
            if head[0] != 0xFF { return None; }
            if head[1] == 0xFF { at += 1; continue; }
            let length = usize::from(u16::from_be_bytes([head[2], head[3]]));
            // C4, C8 and CC share the range of frame headers but are tables.
            if matches!(head[1], 0xC0..=0xCF) && !matches!(head[1], 0xC4 | 0xC8 | 0xCC) {
                let size = bytes.get(at + 5..at + 9)?;
                let height = u32::from(u16::from_be_bytes([size[0], size[1]]));
                let width = u32::from(u16::from_be_bytes([size[2], size[3]]));
                return (1..=16_384).contains(&width).then_some(())
                    .filter(|()| (1..=16_384).contains(&height))
                    .map(|()| crate::png::PngDimensions { width, height });
            }
            if length < 2 || head[1] == 0xDA { return None; }
            at += 2 + length;
        }
    }

    fn note(text: &str) { if let Ok(mut n) = NOTE.lock() { n.0 = text.chars().take(1500).collect(); } }
    pub(super) fn note_surfaces(surfaces: &[HidSurface]) {
        let text: Vec<String> = surfaces.iter().map(|s| format!("{} {:?} {:?}/{:?}", s.service_id, s.product, s.primary_usage_page, s.primary_usage)).collect();
        if let Ok(mut n) = NOTE.lock() { n.1 = text.join("; "); }
        if let Ok(mut all) = SURFACES.lock() {
            *all = surfaces.iter().filter_map(|s| Some((screen_of(s.product.as_deref()?)?.to_owned(), s.service_id))).collect();
        }
    }

    fn displays(value: &Value) -> Vec<&plist::Dictionary> {
        value.as_dictionary().and_then(|d| d.get("displays")).and_then(Value::as_array)
            .into_iter().flatten().filter_map(Value::as_dictionary).collect()
    }

    fn summary(value: &Value) -> String {
        let all = displays(value);
        if all.is_empty() { return format!("no displays in {:?}", value.as_dictionary().map(|d| d.keys().collect::<Vec<_>>())); }
        all.iter().map(|d| ["uniqueId", "active", "primary", "currentOrientation", "backlightState"]
            .map(|k| format!("{k}={:?}", d.get(k))).join(" ")).collect::<Vec<_>>().join("; ")
    }

    pub(super) fn lit(value: &Value) -> Shown {
        let all = displays(value);
        // A screen plugged into the phone is not one a person can touch.
        let own: Vec<_> = all.into_iter().filter(|d| d.get("type").and_then(Value::as_dictionary).is_none_or(|t| t.contains_key("integrated")))
            .filter(|d| d.get("uniqueId").and_then(Value::as_string).is_some()).collect();
        if own.len() < 2 { return Shown::default(); }
        let truth = |d: &plist::Dictionary, key: &str| d.get(key).and_then(Value::as_boolean).unwrap_or(false);
        let Some(on) = own.iter().find(|d| truth(d, "active")).or_else(|| own.iter().find(|d| truth(d, "primary"))) else { return Shown::default() };
        Shown {
            id: on.get("uniqueId").and_then(Value::as_string).map(str::to_owned),
            turns: match on.get("currentOrientation").and_then(Value::as_string) {
                Some("rot90") => 1, Some("rot180") => 2, Some("rot270") => 3, _ => 0,
            },
        }
    }

    /// From a place in the upright picture to the same place on the panel.
    pub(super) fn on_panel(x: u16, y: u16, turns: u8) -> (u16, u16) {
        match turns {
            1 => (y, u16::MAX - x),
            2 => (u16::MAX - x, u16::MAX - y),
            3 => (u16::MAX - y, x),
            _ => (x, y),
        }
    }

    pub(super) fn aim(intent: super::TouchIntent) -> super::TouchIntent {
        use super::TouchIntent as T;
        let turns = shown().turns;
        let at = |x, y| on_panel(x, y, turns);
        match intent {
            T::Tap { x, y } => { let (x, y) = at(x, y); T::Tap { x, y } }
            T::Down { x, y } => { let (x, y) = at(x, y); T::Down { x, y } }
            T::Move { x, y } => { let (x, y) = at(x, y); T::Move { x, y } }
            T::Up { x, y } => { let (x, y) = at(x, y); T::Up { x, y } }
            T::Cancel => T::Cancel,
        }
    }

    /// Copy the display note. Returns the bytes copied.
    ///
    /// # Safety
    /// `out` must be null or valid for `capacity` bytes.
    #[unsafe(no_mangle)]
    pub unsafe extern "C" fn skydive_display_note(out: *mut u8, capacity: usize) -> usize {
        if out.is_null() { return 0; }
        let Ok(note) = NOTE.lock() else { return 0 };
        let text = format!("shown {:?} | {} | {}", shown(), note.0, note.1);
        let length = text.len().min(capacity);
        unsafe { std::ptr::copy_nonoverlapping(text.as_ptr(), out, length) };
        length
    }

    #[cfg(test)]
    mod tests {
        use super::*;

        fn screen(id: &str, active: bool, primary: bool, turn: &str, kind: &str) -> Value {
            let mut d = plist::Dictionary::new();
            d.insert("uniqueId".into(), id.into());
            d.insert("active".into(), active.into());
            d.insert("primary".into(), primary.into());
            d.insert("currentOrientation".into(), turn.into());
            let mut t = plist::Dictionary::new();
            t.insert(kind.into(), Value::Dictionary(plist::Dictionary::new()));
            d.insert("type".into(), Value::Dictionary(t));
            Value::Dictionary(d)
        }
        fn phone(screens: Vec<Value>) -> Value {
            let mut d = plist::Dictionary::new();
            d.insert("displays".into(), Value::Array(screens));
            Value::Dictionary(d)
        }

        #[test]
        fn the_lit_screen_of_a_duo_is_used() {
            let open = phone(vec![screen("cover", false, true, "rot0", "integrated"), screen("inner", true, false, "rot90", "integrated")]);
            assert_eq!(lit(&open), Shown { id: Some("inner".into()), turns: 1 });
            let closed = phone(vec![screen("cover", true, true, "rot0", "integrated"), screen("inner", false, false, "rot90", "integrated")]);
            assert_eq!(lit(&closed), Shown { id: Some("cover".into()), turns: 0 });
            let asleep = phone(vec![screen("cover", false, true, "rot0", "integrated"), screen("inner", false, false, "rot0", "integrated")]);
            assert_eq!(lit(&asleep).id.as_deref(), Some("cover"));
        }

        #[test]
        fn one_screen_keeps_the_old_path() {
            assert_eq!(lit(&phone(vec![screen("only", true, true, "rot90", "integrated")])), Shown::default());
            assert_eq!(lit(&phone(vec![screen("only", true, true, "rot0", "integrated"), screen("tv", true, false, "rot0", "external")])), Shown::default());
            assert_eq!(lit(&phone(vec![])), Shown::default());
        }

        #[test]
        fn a_jpeg_is_measured_from_its_frame_header() {
            let mut jpeg = vec![0xFF, 0xD8, 0xFF, 0xE0, 0, 4, 1, 2, 0xFF, 0xC4, 0, 3, 9, 0xFF, 0xC0, 0, 11, 8, 0x07, 0xD7, 0x0B, 0x25, 1, 1, 0x11, 0];
            assert_eq!(measure(&jpeg), None);
            jpeg.extend([0xFF, 0xD9]);
            let size = measure(&jpeg).unwrap();
            assert_eq!((size.width, size.height), (2853, 2007));
            assert_eq!(measure(&[0xFF, 0xD8, 0xFF, 0xE0, 0xFF, 0xD9]), None);
            assert_eq!(measure(b"not a picture"), None);
        }

        #[test]
        fn a_touch_surface_names_its_screen() {
            assert_eq!(screen_of("CoreDevice touchscreen(123-456-789)"), Some("123-456-789"));
            assert_eq!(screen_of("CoreDevice touchscreen(nil)"), None);
            assert_eq!(screen_of("CoreDevice touchscreenGesture"), None);
            assert_eq!(screen_of("CoreDevice keyboard"), None);
        }

        #[test]
        fn turned_corners_stay_on_the_same_glass() {
            let m = u16::MAX;
            assert_eq!(on_panel(7, 9, 0), (7, 9));
            assert_eq!(on_panel(0, 0, 1), (0, m));
            assert_eq!(on_panel(m, 0, 1), (0, 0));
            assert_eq!(on_panel(0, 0, 2), (m, m));
            assert_eq!(on_panel(0, 0, 3), (m, 0));
        }
    }
}
