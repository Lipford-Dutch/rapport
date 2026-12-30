fn main() {
    // The release workflow sets it. src/main.rs has it in BUILT_FROM.
    println!("cargo:rerun-if-env-changed=RAPPORT_COMMIT");
    let commit = std::env::var("RAPPORT_COMMIT").unwrap_or_else(|_| "unknown".into());
    println!("cargo:rustc-env=RAPPORT_COMMIT={commit}");
    tauri_build::build()
}
