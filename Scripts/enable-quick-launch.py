# Copyright © 2026 Hemal Modi. All rights reserved.

"""Patch only the disposable glide-pairing build tree."""
from pathlib import Path

src = Path('Rust/DeviceHubFFI/src')
protocol = src / 'protocol.rs'
text = protocol.read_text()
anchor = """    let mut screen = open_screenshot_service(readiness, adapter, handshake).await?;
    let result = 'probe: loop {"""
insert = """    let mut screen = open_screenshot_service(readiness, adapter, handshake).await?;
    // An adapter clone shares the authenticated tunnel. Keep the launch future
    // pinned across screenshots and drop it with the input loop on disconnect.
    let launches = quick_launch::serve(adapter.clone(), handshake.clone());
    tokio::pin!(launches);
    let result = 'probe: loop {"""
select = "                _ = cancellation.changed() => break 'probe Ok(()),"
if text.count(anchor) != 1 or text.count(select) != 1:
    raise SystemExit('Unexpected screenshot loop')
text = text.replace(anchor, insert).replace(select, select + """
                _ = &mut launches => unreachable!("launch worker never completes"),""")
(src / 'quick_launch.rs').write_bytes((Path(__file__).resolve().parents[1] / 'Patches/quick-launch.rs').read_bytes())
protocol.write_text(text + '\ninclude!("quick_launch.rs");\n')

# The app list speaks to an older phone service, which needs these two calls.
lib = Path('Vendor/idevice/idevice/src/lib.rs')
text = lib.read_text()
for call in ('    async fn send_plist(&mut self, message', '    async fn read_plist(&mut self) -> Result<plist::Dictionary'):
    if text.count(call) != 1:
        raise SystemExit('Unexpected idevice call: ' + call.strip())
    text = text.replace(call, call.replace('    async', '    pub async'))
lib.write_text(text)
