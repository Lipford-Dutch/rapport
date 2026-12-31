//! Lets `scripts/desktop-window.py` use the app's own window in CI. Only built
//! with `--features drive`, which no released app is.

use std::io::{stdin, BufRead};
use std::sync::mpsc::channel;
use std::time::Duration;
use tauri::plugin::{Builder, TauriPlugin};
use tauri::{AppHandle, Manager, Wry};

pub fn plugin() -> TauriPlugin<Wry> {
    Builder::new("drive")
        .setup(|app, _| {
            start(app.clone());
            Ok(())
        })
        .build()
}

/// Runs each line of standard input as JavaScript in the page, and prints what
/// it gives as a line of JSON: `null` if a page that is changing gives nothing.
fn start(app: AppHandle) {
    std::thread::spawn(move || {
        for line in stdin().lock().lines().map_while(Result::ok) {
            // A plugin starts before the window is made.
            let window = loop {
                match app.get_webview_window("main") {
                    Some(window) => break window,
                    None => std::thread::sleep(Duration::from_millis(100)),
                }
            };
            let (sender, results) = channel();
            window
                .eval_with_callback(line, move |result| drop(sender.send(result)))
                .expect("the page took no script");
            let result = results.recv_timeout(Duration::from_secs(5));
            println!("drive: {}", result.as_deref().unwrap_or("null"));
        }
        app.exit(0);
    });
}
