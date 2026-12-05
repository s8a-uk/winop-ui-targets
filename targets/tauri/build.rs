// tauri-build: reads tauri.conf.json, embeds the Windows resource (icons\icon.ico, version info, app.manifest) and
// prepares what tauri::generate_context!() embeds (shared\web, the frontendDist)
fn main() {
    let windows = tauri_build::WindowsAttributes::new().app_manifest(include_str!("app.manifest"));
    tauri_build::try_build(tauri_build::Attributes::new().windows_attributes(windows)).expect("tauri-build failed");
}
