#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

//! The Rapport desktop app: what is Rapport's own. The rest is the shell in
//! Lipford-Dutch/goc-desktop-kit.

mod dialogs;
#[cfg(feature = "drive")]
mod drive;
mod items;
mod local_server;

use goc_desktop::{HttpPolicy, Look, PortFile, Shell};

/// The local workspace's port, so its address stays the same.
const PORT_FILE: PortFile = PortFile::Plain("local-port");
/// Where installed copies already keep the server's output.
const LOG_FILE: &str = "logs/desktop.log";

fn shell() -> Shell {
    let look = Look {
        name: "Rapport",
        logo_svg: include_str!("look/logo.svg"),
        theme_css: include_str!("look/theme.css"),
        intro:
            "Use the local workspace on this computer, or connect to a self-hosted Rapport server.",
        example_url: "https://rapport.example.org",
        example_name: "Team CRM",
    };
    Shell {
        http: HttpPolicy::PrivateNetworks,
        menu: items::menu(),
        #[cfg(feature = "drive")]
        extend: |builder| builder.plugin(drive::plugin()),
        ..Shell::new(look, local_server::Rapport, PORT_FILE, LOG_FILE)
    }
}

fn main() {
    goc_desktop::run(tauri::generate_context!(), shell()).expect("Rapport could not start");
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Installed copies find their data, and updates find the installed copy,
    /// by these. They must never change.
    #[test]
    fn the_names_an_update_depends_on_are_the_ones_released() {
        let config: serde_json::Value =
            serde_json::from_str(include_str!("../tauri.conf.json")).unwrap();
        assert_eq!(config["identifier"], "com.lipforddutch.rapport");
        assert_eq!(config["productName"], "Rapport");
        assert_eq!(env!("CARGO_PKG_NAME"), "rapport-desktop");
        assert_eq!(LOG_FILE, "logs/desktop.log");
    }

    #[test]
    fn servers_on_a_private_network_still_work_over_http() {
        assert_eq!(shell().http, HttpPolicy::PrivateNetworks);
    }

    #[test]
    fn a_server_s_pages_never_get_the_app_s_commands() {
        let capability: serde_json::Value =
            serde_json::from_str(include_str!("../capabilities/default.json")).unwrap();
        assert_eq!(capability["local"], true);
        assert!(capability.get("remote").is_none());
    }
}
