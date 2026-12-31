# Copyright © 2026 Hemal Modi. All rights reserved.

"""Patch only the disposable glide-pairing build tree: follow the lit screen."""
from pathlib import Path

src = Path('Rust/DeviceHubFFI/src')
protocol = src / 'protocol.rs'
text = protocol.read_text()

def swap(before, after, count=1):
    global text
    if text.count(before) != count:
        raise SystemExit('Unexpected source: ' + before.strip()[:80])
    text = text.replace(before, after)

swap("""    let mut screen = open_screenshot_service(readiness, adapter, handshake).await?;
""", """    let mut screen = open_screenshot_service(readiness, adapter, handshake).await?;
    let mut lit_screen = active_display::Watcher::open(adapter, handshake).await;
    if active_display::shown().id.is_some() && let Ok(Ok(surfaces)) = tokio::time::timeout(Duration::from_secs(2), universal_hid.list_connected_services()).await {
        active_display::note_surfaces(&surfaces);
    }
""")
swap("""            let dimensions = match read_probe_frame(&mut screen, emitter).await {
                Ok(frame) => frame,
                Err(_) => {
                    screen = open_screenshot_service(readiness, adapter, handshake).await?;
                    read_probe_frame(&mut screen, emitter).await?
                }
            };""", """            let mut lit = lit_screen.current().await;
            let mut tries: u32 = 0;
            let trying = tokio::time::Instant::now();
            let dimensions = loop {
                match read_probe_frame(&mut screen, emitter, lit.id.as_deref(), lit_screen.format(&lit)).await {
                    Ok(frame) => break frame,
                    // A busy phone, or one that is turning or folding, can miss a few pictures.
                    Err(failure) if tries >= 8 || trying.elapsed() > Duration::from_secs(20) => return Err(failure),
                    Err(failure) => {
                        tries += 1;
                        if lit.id.is_some() { lit_screen.missed(); }
                        // The first retry is immediate. Later ones give the phone time to recover.
                        if tries > 1 || lit.id.is_some() { tokio::time::sleep(Duration::from_millis(150 * u64::from(tries.min(4)))).await; }
                        if lit.id.is_some() { lit = lit_screen.current().await; }
                        match open_screenshot_service(readiness, adapter, handshake).await {
                            Ok(next) => screen = next,
                            Err(_) if tries < 8 => {}
                            Err(_) => return Err(failure),
                        }
                    }
                }
            };
            lit_screen.arrived();""")
swap("read_probe_frame(&mut screenshot_client, emitter).await", "read_probe_frame(&mut screenshot_client, emitter, None, ImageFormat::Png).await")
swap("""    emitter: &EventEmitter,
) -> Result<crate::png::PngDimensions, PublicFailure> {
    let screenshot = stage(""", """    emitter: &EventEmitter,
    display: Option<&str>,
    format: ImageFormat,
) -> Result<crate::png::PngDimensions, PublicFailure> {
    let screenshot = stage(""")
swap("screenshot_client.take_screenshot(None, ImageFormat::Png)", "screenshot_client.take_screenshot(display, format)")
swap("    let dimensions = validate_png(&screenshot).map_err(|_| {", "    let dimensions = active_display::measure(&screenshot).ok_or_else(|| {")
swap("""            let mut geometry = DhDisplayGeometry {
                pixel_width: dimensions.width,""", """            active_display::set(&lit);
            let mut geometry = DhDisplayGeometry {
                pixel_width: dimensions.width,""")
swap("""                    if let Err(failure) = handle_control_command(command, None, 0,""",
"""                    let command = match command {
                        ControlCommand::Touch(intent) => {
                            universal_hid.touch_surface = active_display::surface();
                            ControlCommand::Touch(active_display::aim(intent))
                        }
                        other => other,
                    };
                    if let Err(failure) = handle_control_command(command, None, 0,""")
# Touches are aimed at the picture, which is always upright. How the phone was
# tilted when the session began says nothing about it, and swapped width and height.
swap("""    let initial_orientation = stage(INPUT_TIMEOUT, orientation_state_failed(),
        orientation.current_orientation()).await?;
    let keyboard_service_id = stage(INPUT_TIMEOUT, input_service_connection_failed(),
        universal_hid""", """    let keyboard_service_id = stage(INPUT_TIMEOUT, input_service_connection_failed(),
        universal_hid""")
swap("""            let mut geometry = DhDisplayGeometry {
                pixel_width: dimensions.width, pixel_height: dimensions.height,
                orientation: DhOrientation::Unknown as u32,
                non_flat_orientation: DhOrientation::Unknown as u32,
                orientation_locked: 0, reserved: [0; 7],
            };
            // This portrait-only experiment rejects rotated frames in the app.
            update_geometry_orientation(&mut geometry, &initial_orientation)?;
""", """            let geometry = DhDisplayGeometry {
                pixel_width: dimensions.width, pixel_height: dimensions.height,
                orientation: DhOrientation::Portrait as u32,
                non_flat_orientation: DhOrientation::Portrait as u32,
                orientation_locked: 0, reserved: [0; 7],
            };
""")
(src / 'active_display.rs').write_bytes((Path(__file__).resolve().parents[1] / 'Patches/active-display.rs').read_bytes())
protocol.write_text(text + '\ninclude!("active_display.rs");\n')

# Touches go to one numbered surface. Each screen of a Duo has its own.
hid = Path('Vendor/idevice/idevice/src/services/core_device/hid.rs')
text = hid.read_text()
swap("""    touch: TouchState,
    keyboards: BTreeMap<u64, KeyboardState>,
}""", """    touch: TouchState,
    /// The surface that receives touches.
    pub touch_surface: u64,
    keyboards: BTreeMap<u64, KeyboardState>,
}""")
swap("            touch: TouchState::default(),\n", "            touch: TouchState::default(),\n            touch_surface: DIGITIZER_SURFACE_MAIN_TOUCHSCREEN,\n", 2)
swap("            DIGITIZER_SURFACE_MAIN_TOUCHSCREEN,\n            build_touchscreen_report(sample", "            self.touch_surface,\n            build_touchscreen_report(sample")
hid.write_text(text)
