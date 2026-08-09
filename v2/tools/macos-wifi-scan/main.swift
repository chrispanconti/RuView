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
import CoreBluetooth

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

// MARK: - BLE advertisement scan (ADR-022-style pseudo-subcarriers over BLE)
//
// Passively collects BLE advertisements for a short window and emits one
// JSON line per advertiser in the same schema as the WiFi lines. Each
// device becomes a distinct pseudo-subcarrier: ssid "ble-<uuid8>[ name]"
// hashes to a stable synthetic MAC on the Rust side. RSSI only — no
// connections, no payloads. Degrades silently (emits nothing) when
// Bluetooth is off or permission is denied.
final class BleAdvertisementScanner: NSObject, CBCentralManagerDelegate {
    private var central: CBCentralManager!
    private var results: [String: (rssi: Int, name: String?)] = [:]
    private var poweredOn = false

    func scan(window: TimeInterval, powerOnBudget: TimeInterval) -> [(ssid: String, rssi: Int)] {
        central = CBCentralManager(delegate: self, queue: nil)
        let powerDeadline = Date().addingTimeInterval(powerOnBudget)
        while !poweredOn && Date() < powerDeadline {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        }
        guard poweredOn else { return [] }

        let deadline = Date().addingTimeInterval(window)
        while Date() < deadline {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        }
        central.stopScan()

        return results.map { (uuid, entry) in
            let short = String(uuid.replacingOccurrences(of: "-", with: "").prefix(8)).lowercased()
            let label = entry.name.map { " \($0)" } ?? ""
            return (ssid: "ble-\(short)\(label)", rssi: entry.rssi)
        }.sorted { $0.rssi > $1.rssi }
    }

    func centralManagerDidUpdateState(_ c: CBCentralManager) {
        if c.state == .poweredOn {
            poweredOn = true
            c.scanForPeripherals(withServices: nil,
                                 options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        }
    }

    func centralManager(_ c: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let rssi = RSSI.intValue
        // 127 = "unavailable" sentinel; drop absurd values.
        guard rssi != 127, rssi > -100, rssi < 0 else { return }
        results[peripheral.identifier.uuidString] = (rssi, peripheral.name)
    }
}

func emitBleObservations(noise: Int) {
    let devices = BleAdvertisementScanner().scan(window: 1.4, powerOnBudget: 0.8)
    // Cap so WiFi APs always keep registry room (Rust registry max is 32).
    for d in devices.prefix(24) {
        // All BLE advertisers report as channel 1 (2.4 GHz band); identity
        // diversity comes from the per-device ssid hash, not the channel.
        emit(ssid: d.ssid, bssid: "00:00:00:00:00:00", rssi: d.rssi,
             noise: noise, channel: 1, band: "2.4GHz")
    }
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

    // BLE advertisement fusion (Tier 1): extra pseudo-subcarriers from
    // ambient BLE advertisers. Opt out with --no-ble or MAC_WIFI_NO_BLE=1.
    let bleDisabled = args.contains("--no-ble")
        || ProcessInfo.processInfo.environment["MAC_WIFI_NO_BLE"] == "1"
    if !bleDisabled {
        emitBleObservations(noise: noise)
    }
}

main()
