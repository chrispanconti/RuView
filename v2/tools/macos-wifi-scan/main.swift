// macOS CoreWLAN WiFi scan helper (ADR-025, codename ORCA).
//
// Emits one JSON object per line, matching the contract of
// `wifi-densepose-wifiscan::adapter::macos_scanner::parse_macos_scan_output`:
//   {"ssid": "...", "bssid": "aa:bb:cc:...", "rssi": -52, "noise": -90,
//    "channel": 36, "band": "5GHz"}
//
// macOS privacy redaction (Sonoma 14.4+ / Sequoia): without a Location
// Services entitlement, `CWNetwork.bssid` is nil and `ssid` may be nil.
// Redacted BSSIDs are emitted as all-zeros so the Rust adapter substitutes a
// deterministic synthetic locally-administered MAC; redacted SSIDs fall back
// to "hidden-ch<N>" so per-channel diversity is preserved.
//
// Modes:
//   --scan-once   full scan, JSON lines to stdout (used by the Rust adapter)
//   --probe       availability check: {"available": true|false}
//   --connected   connected-interface snapshot only (no scan, no permissions)

import Foundation
import CoreWLAN

func jsonEscape(_ s: String) -> String {
    var out = ""
    for c in s.unicodeScalars {
        switch c {
        case "\"": out += "\\\""
        case "\\": out += "\\\\"
        case "\n": out += "\\n"
        case "\r": out += "\\r"
        case "\t": out += "\\t"
        default:
            if c.value < 0x20 {
                out += String(format: "\\u%04x", c.value)
            } else {
                out.unicodeScalars.append(c)
            }
        }
    }
    return out
}

func bandLabel(_ band: CWChannelBand) -> String {
    switch band {
    case .band2GHz: return "2.4GHz"
    case .band5GHz: return "5GHz"
    default: return "6GHz"
    }
}

func emit(ssid: String, bssid: String, rssi: Int, noise: Int, channel: Int, band: String) {
    print("{\"ssid\": \"\(jsonEscape(ssid))\", \"bssid\": \"\(bssid)\", " +
          "\"rssi\": \(rssi), \"noise\": \(noise), \"channel\": \(channel), " +
          "\"band\": \"\(band)\"}")
}

/// Emit the connected interface as one observation. Needs no Location
/// permission, so at least one real reading is always available.
func emitConnected(_ interface: CWInterface) {
    let rssi = interface.rssiValue()
    guard rssi != 0 else { return } // 0 = not associated
    let channel = interface.wlanChannel()
    let ch = channel?.channelNumber ?? 0
    let band = channel.map { bandLabel($0.channelBand) } ?? "2.4GHz"
    let ssid = interface.ssid() ?? "connected-ch\(ch)"
    let bssid = interface.bssid() ?? "00:00:00:00:00:00"
    emit(ssid: ssid, bssid: bssid, rssi: rssi,
         noise: interface.noiseMeasurement(), channel: ch, band: band)
}

func main() {
    setbuf(stdout, nil)
    let args = CommandLine.arguments

    guard let interface = CWWiFiClient.shared().interface() else {
        fputs("{\"error\": \"No WiFi interface found\"}\n", stderr)
        exit(1)
    }

    if args.contains("--probe") {
        print("{\"available\": true, \"interface\": \"\(jsonEscape(interface.interfaceName ?? "?"))\"}")
        return
    }

    if args.contains("--connected") {
        emitConnected(interface)
        return
    }

    // Default / --scan-once: full scan plus the connected snapshot.
    emitConnected(interface)

    let noise = interface.noiseMeasurement()
    do {
        let networks = try interface.scanForNetworks(withSSID: nil)
        for network in networks {
            let ch = network.wlanChannel?.channelNumber ?? 0
            let band = network.wlanChannel.map { bandLabel($0.channelBand) } ?? "2.4GHz"
            let ssid = network.ssid ?? "hidden-ch\(ch)"
            let bssid = network.bssid ?? "00:00:00:00:00:00"
            emit(ssid: ssid, bssid: bssid, rssi: network.rssiValue,
                 noise: noise, channel: ch, band: band)
        }
    } catch {
        fputs("{\"error\": \"scan failed: \(jsonEscape(error.localizedDescription))\"}\n", stderr)
        // The connected snapshot was already emitted; exit 0 so the adapter
        // still consumes it rather than discarding the whole tick.
    }
}

main()
