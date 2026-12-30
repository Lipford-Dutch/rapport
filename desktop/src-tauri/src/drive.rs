//! Lets `scripts/desktop-window.py` use the app's own window in CI. Only built
//! with `--features drive`, which no released app is.

use std::io::{stdin, BufRead};
use std::sync::mpsc::channel;
use std::time::Duration;
use tauri::{AppHandle, Manager};

/// Runs each line of standard input as JavaScript in the page, and prints what
/// it gives as a line of JSON: `null` if a page that is changing gives nothing.
pub fn start(app: AppHandle) {
    std::thread::spawn(move || {
        for line in stdin().lock().lines().map_while(Result::ok) {
            let window = app.get_webview_window("main").expect("no main window");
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
