//! The icon of the Notepad installed on this PC, read when the app runs.
//! Nothing of it is stored in this program.

use crate::{dialogs, wide};
use windows_sys::Win32::Storage::Packaging::Appx::{GetPackagePathByFullName, GetPackagesByPackageFamily};
use windows_sys::Win32::UI::WindowsAndMessaging::{LoadImageW, PrivateExtractIconsW, HICON, IMAGE_ICON, LR_DEFAULTCOLOR};

/// The folder of the Windows 11 Notepad package, if it is installed.
fn package_dir() -> Option<String> {
    let family = wide("Microsoft.WindowsNotepad_8wekyb3d8bbwe");
    let mut names = [std::ptr::null_mut::<u16>(); 8];
    let mut count = names.len() as u32;
    let mut text = [0u16; 1024];
    let mut len = text.len() as u32;
    let mut path = [0u16; 520];
    let mut path_len = path.len() as u32;
    unsafe {
        if GetPackagesByPackageFamily(family.as_ptr(), &mut count, names.as_mut_ptr(), &mut len, text.as_mut_ptr()) != 0 || count == 0 {
            return None;
        }
        if GetPackagePathByFullName(names[0], &mut path_len, path.as_mut_ptr()) != 0 {
            return None;
        }
    }
    Some(String::from_utf16_lossy(&path[..(path_len as usize).saturating_sub(1)]))
}

fn extract(file: &str, px: i32) -> HICON {
    let file = wide(file);
    let mut icon: HICON = std::ptr::null_mut();
    let mut id = 0u32;
    let n = unsafe { PrivateExtractIconsW(file.as_ptr(), 0, px, px, &mut icon, &mut id, 1, 0) };
    if n == 1 {
        icon
    } else {
        std::ptr::null_mut()
    }
}

/// A new icon of `px` pixels: the Store Notepad's, else notepad.exe's, else our own.
pub fn load(px: i32) -> HICON {
    if let Some(dir) = package_dir() {
        let icon = extract(&format!(r"{dir}\Notepad\Notepad.exe"), px);
        if !icon.is_null() {
            return icon;
        }
    }
    let root = std::env::var("SystemRoot").unwrap_or_else(|_| r"C:\Windows".into());
    let icon = extract(&format!(r"{root}\System32\notepad.exe"), px);
    if !icon.is_null() {
        return icon;
    }
    unsafe { LoadImageW(dialogs::hinstance(), 1 as _, IMAGE_ICON, px, px, LR_DEFAULTCOLOR) as HICON }
}
