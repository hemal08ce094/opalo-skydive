#!/bin/bash
# Copyright © 2026 Hemal Modi. All rights reserved.
# Includes small parts by Anand Agarawala, Apache License 2.0.
# Work on a private build copy. Keep DeviceHub's pinned checkout and verification intact.
set -euo pipefail
project_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$project_root/.build/devicehub"
python3 BuildSupport/bootstrap_idevice.py
out="$PWD/../glide-pairing"
mkdir -p "$out"/{Rust,Vendor}
cp -R Scripts BuildSupport "$out/"
rsync -a --exclude=.git Vendor/idevice/ "$out/Vendor/idevice/"
cp -R Rust/{Cargo.toml,Cargo.lock,DeviceHubFFI} "$out/Rust/"
cd "$out"
python3 - "$project_root" <<'PY'
import hashlib
import json
from pathlib import Path
import subprocess
import sys

project = Path(sys.argv[1])
lock = Path('Rust/Cargo.lock')
lock_spec = json.loads((project / 'dependencies.json').read_text())['deviceHub']['rustLockPatch']
lock_patch = project / lock_spec['path']
if hashlib.sha256(lock.read_bytes()).hexdigest() != lock_spec['before']:
    raise SystemExit('Pinned Device Hub Cargo.lock checksum differs.')
if hashlib.sha256(lock_patch.read_bytes()).hexdigest() != lock_spec['sha256']:
    raise SystemExit('Device Hub Cargo.lock patch checksum differs.')
subprocess.run(['patch', '--batch', '--forward', '-F', '0', str(lock), str(lock_patch)], check=True)
if hashlib.sha256(lock.read_bytes()).hexdigest() != lock_spec['after']:
    raise SystemExit('Patched Device Hub Cargo.lock checksum differs.')

def patch(path, changes):
    p = Path(path)
    s = p.read_text()
    for before,after in changes:
        assert s.count(before)==1, before
        s = s.replace(before,after)
    p.write_text(s)
patch('Vendor/idevice/idevice/Cargo.toml', [
('rsa = { version = "0.9", optional = true, features = ["sha2"] }',
 'rsa = { version = "0.9", optional = true, features = ["sha2"] }\nrand_core = { version = "0.6", optional = true, features = ["getrandom"] }'),
('  "dep:sha2",\n  "dep:rsa",\n]\nrestore = [', '  "dep:sha2",\n  "dep:rand_core",\n]\nrestore = [')])
# Remote pairing uses Ed25519. Import its signing trait and the OS RNG directly.
patch('Vendor/idevice/idevice/src/remote_pairing/mod.rs', [
('use ed25519_dalek::{Signature, VerifyingKey};', 'use ed25519_dalek::{Signature, Signer, VerifyingKey};'),
('use rsa::{rand_core::OsRng, signature::SignerMut};', 'use rand_core::OsRng;')])
patch('Vendor/idevice/idevice/src/remote_pairing/rp_pairing_file.rs', [
('use rsa::rand_core::OsRng;', 'use rand_core::OsRng;')])
patch('Vendor/idevice/idevice/src/remote_pairing/responder.rs', [
('use rsa::signature::SignerMut as _;', 'use ed25519_dalek::Signer as _;'),
('    inner: R,\n    host_info: PairableHostInfo,','    inner: R,\n    pending_code: Option<Zeroizing<String>>,\n    host_info: PairableHostInfo,'),
('            sequence_number: 0,','            pending_code: None,\n            sequence_number: 0,'),
('    pub fn new(inner: R, host_info: PairableHostInfo) -> Self {','''    pub fn new_code() -> Zeroizing<String> {
        Zeroizing::new(format!("{:06}", rand::rng().random_range(0..1_000_000)))
    }

    pub fn with_code(mut self, code: Zeroizing<String>) -> Self {
        self.pending_code = Some(code);
        self
    }

    pub fn new(inner: R, host_info: PairableHostInfo) -> Self {'''),
('let pin = format!("{:06}", rand::rng().random_range(0..1_000_000));','let pin = self.pending_code.take().unwrap_or_else(Self::new_code);'),
('deliver_pin_before_m2(pin, pin_callback,','deliver_pin_before_m2(pin.to_string(), pin_callback,')])
# iOS 27.1 refuses to list apps without these keys.
patch('Vendor/idevice/idevice/src/services/core_device/app_service.rs', [
('            "includeDefaultApps": default_apps,\n', '            "includeDefaultApps": default_apps,\n            "requireContainerAccess": false,\n            "includeAppGroupIdentifiers": false,\n            "includeContainerPaths": false,\n'),
# Quick launch may hand the app one link to show.
('    pub async fn launch_application(\n','''    pub async fn launch_showing(&mut self, bundle_id: &str, link: Option<String>) -> Result<LaunchResponse, IdeviceError> {
        self.launch_with(bundle_id.to_string(), &[], false, false, None, None, None, link).await
    }

    pub async fn launch_application(
        &mut self,
        bundle_id: impl Into<String>,
        arguments: &[&str],
        kill_existing: bool,
        start_suspended: bool,
        environment: Option<plist::Dictionary>,
        platform_options: Option<plist::Dictionary>,
        stdio_uuid: Option<uuid::Uuid>,
    ) -> Result<LaunchResponse, IdeviceError> {
        self.launch_with(bundle_id.into(), arguments, kill_existing, start_suspended, environment, platform_options, stdio_uuid, None).await
    }

    #[allow(clippy::too_many_arguments)]
    async fn launch_with(
'''),
('        stdio_uuid: Option<uuid::Uuid>,\n    ) -> Result<LaunchResponse, IdeviceError> {\n        let bundle_id = bundle_id.into();\n\n        let req = crate::plist!({',
'''        stdio_uuid: Option<uuid::Uuid>,
        link: Option<String>,
    ) -> Result<LaunchResponse, IdeviceError> {
        let mut req = crate::plist!({'''),
('                "platformSpecificOptions": plist::Value::Data(plist_to_xml_bytes(&platform_options.unwrap_or_default())),\n            },\n        });\n',
'''                "platformSpecificOptions": plist::Value::Data(plist_to_xml_bytes(&platform_options.unwrap_or_default())),
            },
        });
        if let Some(link) = link {
            if let Some(options) = req.as_dictionary_mut().and_then(|r| r.get_mut("options")).and_then(|o| o.as_dictionary_mut()) {
                options.insert("payloadURL".into(), crate::plist!({ "relative": link }));
            }
        }
'''),
('        bundle_id: impl Into<String>,\n        arguments: &[&str],\n        kill_existing: bool,\n        start_suspended: bool,\n        environment: Option<plist::Dictionary>,\n        platform_options: Option<plist::Dictionary>,\n        stdio_uuid: Option<uuid::Uuid>,\n        link:',
'''        bundle_id: String,
        arguments: &[&str],
        kill_existing: bool,
        start_suspended: bool,
        environment: Option<plist::Dictionary>,
        platform_options: Option<plist::Dictionary>,
        stdio_uuid: Option<uuid::Uuid>,
        link:''')])
patch('Rust/DeviceHubFFI/src/protocol.rs',[
('    let deadline = tokio::time::sleep(Duration::from_secs(120));\n    tokio::pin!(deadline);\n',''),
("                _ = &mut deadline => break 'probe Ok(()),\n",""),
('            tokio::time::sleep(Duration::from_secs(1)).await;\n            Ok::<(), PublicFailure>(())','            tokio::time::sleep(Duration::from_millis(65)).await;\n            Ok::<(), PublicFailure>(())'),
('                     ControlCommand::ReleaseAllInput)','''                     ControlCommand::HardwareButton(crate::model::HardwareButtonIntent {
                         button: DhHardwareButton::Home | DhHardwareButton::Lock | DhHardwareButton::VolumeUp | DhHardwareButton::VolumeDown, phase: DhButtonPhase::Tap
                     }) | ControlCommand::ReleaseAllInput)'''),
('        KeyboardIntent::Tap { usage, modifiers } => {\n            if next.insert(usage, modifiers).is_some() {\n                return Err(invalid_keyboard_transition());\n            }\n','''        KeyboardIntent::Tap { usage, modifiers } => {
            if next.insert(usage, modifiers).is_some() {
                return Err(invalid_keyboard_transition());
            }
            if modifiers != 0 {
                // iOS reads the key before a modifier that arrives with it, so Command-V types a v.
                let mut held = keyboard_usages(&next)?;
                if !previous.contains_key(&usage) {
                    let key = KeyboardUsage::new(usage).map_err(|error| classify_hid_error(error.into(), "keyboard_input"))?;
                    held.remove(&key);
                }
                cleanup.pressed_keys = next.clone();
                sink.replace(held)
                    .await
                    .map_err(|error| classify_hid_error(error, "keyboard_input"))?;
                tokio::time::sleep(INPUT_TAP_HOLD).await;
            }
'''),
('    let screenshot = stage(\n        SCREENSHOT_TIMEOUT,','''    read_probe_frame(&mut screenshot_client, emitter).await
}

async fn read_probe_frame(
    screenshot_client: &mut ScreenCaptureServiceClient<Box<dyn idevice::ReadWrite>>,
    emitter: &EventEmitter,
) -> Result<crate::png::PngDimensions, PublicFailure> {
    let screenshot = stage(
        SCREENSHOT_TIMEOUT,'''),
("    let result = 'probe: loop {", """    let mut screen = open_screenshot_service(readiness, adapter, handshake).await?;
    let result = 'probe: loop {"""),
('            let dimensions = capture_screenshot(readiness, adapter, handshake, emitter).await?;', '''            // Reuse the service between frames. Reconnect if iOS closes it.
            let dimensions = match read_probe_frame(&mut screen, emitter).await {
                Ok(frame) => frame,
                Err(_) => {
                    screen = open_screenshot_service(readiness, adapter, handshake).await?;
                    read_probe_frame(&mut screen, emitter).await?
                }
            };'''),
('    emitter.listener_ready(port)?;', '''    emitter.listener_ready(port)?;
    let code = PairableHost::<RpPairingSocket<TcpStream>>::new_code();
    emitter.pairing_code(code.to_string())?;'''),
('let mut host = PairableHost::new(socket, host_info);','let mut host = PairableHost::new(socket, host_info).with_code(code);')])
# The dependency in this build directory is the verified snapshot with the change above.
p=Path('Scripts/build-protocol-xcframework.sh')
s=p.read_text().replace('python3 "$REPOSITORY_ROOT/BuildSupport/bootstrap_idevice.py"','')
p.write_text(s)
PY
# iOS can compress repeated strings in its pairing record (jkcoxson/idevice@6fb49aeb).
patch --batch --forward -F 0 -p1 -d Vendor/idevice < "$project_root/Patches/idevice-opack-backrefs.patch"
python3 ../../Scripts/enable-quick-launch.py
python3 ../../Scripts/follow-active-display.py
python3 ../../Scripts/trim-peer-name.py
bash Scripts/build-protocol-xcframework.sh
rsync -a Rust/Artifacts/DeviceHubFFI.xcframework/ ../devicehub/Rust/Artifacts/DeviceHubFFI.xcframework/
