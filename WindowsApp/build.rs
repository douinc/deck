//! Embeds the app icon, the application manifest (per-monitor v2 DPI
//! awareness, asInvoker, Windows 10+) and version info into Deck.exe.
//!
//! Needs a Windows resource compiler, so it only runs when building on
//! Windows for Windows. Cross-checking from macOS/Linux skips it: the exe
//! still works, it just has the default icon, no version info and falls
//! back to setting DPI awareness at runtime.

use std::env;
use std::fs;
use std::path::PathBuf;

fn main() {
    println!("cargo:rerun-if-changed=build.rs");
    println!("cargo:rerun-if-changed=assets/deck.ico");

    let target_windows = env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("windows");
    if !target_windows {
        return;
    }
    if !cfg!(windows) {
        println!("cargo:warning=Not building on Windows: skipping icon, manifest and version resources");
        return;
    }

    let manifest_dir = PathBuf::from(env::var("CARGO_MANIFEST_DIR").unwrap());
    let out_dir = PathBuf::from(env::var("OUT_DIR").unwrap());
    let version = env::var("CARGO_PKG_VERSION").unwrap();
    let mut parts: Vec<u16> = version.split('.').map(|p| p.parse().unwrap_or(0)).collect();
    parts.resize(4, 0);
    let (major, minor, patch, build) = (parts[0], parts[1], parts[2], parts[3]);

    let manifest = format!(
        r#"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<assembly xmlns="urn:schemas-microsoft-com:asm.v1" manifestVersion="1.0">
  <assemblyIdentity type="win32" name="com.dou.deck.windows" version="{major}.{minor}.{patch}.{build}"/>
  <description>Deck</description>
  <trustInfo xmlns="urn:schemas-microsoft-com:asm.v3">
    <security>
      <requestedPrivileges>
        <requestedExecutionLevel level="asInvoker" uiAccess="false"/>
      </requestedPrivileges>
    </security>
  </trustInfo>
  <compatibility xmlns="urn:schemas-microsoft-com:compatibility.v1">
    <application>
      <supportedOS Id="{{8e0f7a12-bfb3-4fe8-b9a5-48fd50a15a9a}}"/>
    </application>
  </compatibility>
  <application xmlns="urn:schemas-microsoft-com:asm.v3">
    <windowsSettings>
      <dpiAware xmlns="http://schemas.microsoft.com/SMI/2005/WindowsSettings">true/pm</dpiAware>
      <dpiAwareness xmlns="http://schemas.microsoft.com/SMI/2016/WindowsSettings">PerMonitorV2, PerMonitor</dpiAwareness>
    </windowsSettings>
  </application>
  <dependency>
    <dependentAssembly>
      <assemblyIdentity type="win32" name="Microsoft.Windows.Common-Controls" version="6.0.0.0"
        processorArchitecture="*" publicKeyToken="6595b64144ccf1df" language="*"/>
    </dependentAssembly>
  </dependency>
</assembly>
"#
    );
    let manifest_path = out_dir.join("deck.manifest");
    fs::write(&manifest_path, manifest).unwrap();

    let rc_path_str = |p: &PathBuf| p.display().to_string().replace('\\', "\\\\");
    let icon_path = manifest_dir.join("assets").join("deck.ico");
    let rc = format!(
        r#"#pragma code_page(65001)
1 ICON "{icon}"
1 24 "{manifest}"
1 VERSIONINFO
FILEVERSION {major},{minor},{patch},{build}
PRODUCTVERSION {major},{minor},{patch},{build}
FILEFLAGSMASK 0x3fL
FILEFLAGS 0x0L
FILEOS 0x40004L
FILETYPE 0x1L
FILESUBTYPE 0x0L
BEGIN
  BLOCK "StringFileInfo"
  BEGIN
    BLOCK "040904b0"
    BEGIN
      VALUE "CompanyName", "DOU Inc."
      VALUE "FileDescription", "Deck"
      VALUE "FileVersion", "{version}"
      VALUE "InternalName", "Deck"
      VALUE "LegalCopyright", "Copyright (C) DOU Inc."
      VALUE "OriginalFilename", "Deck.exe"
      VALUE "ProductName", "Deck"
      VALUE "ProductVersion", "{version}"
    END
  END
  BLOCK "VarFileInfo"
  BEGIN
    VALUE "Translation", 0x409, 1200
  END
END
"#,
        icon = rc_path_str(&icon_path),
        manifest = rc_path_str(&manifest_path),
    );
    let rc_path = out_dir.join("deck.rc");
    fs::write(&rc_path, rc).unwrap();

    embed_resource::compile(&rc_path, embed_resource::NONE)
        .manifest_required()
        .expect("compile Windows resources (icon, manifest, version)");
}
