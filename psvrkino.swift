// psvrkino – schickt der PSVR (v1) per USB die Befehle "Brille an" und "Kinomodus".
// Kein Netzwerk, keine Bildschirmaufnahme, nur HID-Befehle an die Prozessor-Box.
// Protokoll: Befehlskopf [Befehl, 0x00, 0xAA, Länge] + Nutzdaten (siehe github.com/dylanmckay/psvr-protocol).
import Foundation
import IOKit.hid

let sonyVendor = 0x054C, psvrProduct = 0x09AF

func prop(_ d: IOHIDDevice, _ k: String) -> Int {
    (IOHIDDeviceGetProperty(d, k as CFString) as? NSNumber)?.intValue ?? -1
}

let mgr = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
IOHIDManagerSetDeviceMatching(mgr, [kIOHIDVendorIDKey: sonyVendor, kIOHIDProductIDKey: psvrProduct] as CFDictionary)
IOHIDManagerOpen(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
let devices = (IOHIDManagerCopyDevices(mgr) as? Set<IOHIDDevice>) ?? []
if devices.isEmpty { print("PSVR nicht gefunden. USB-Kabel und Strom der Box prüfen."); exit(1) }

let args = CommandLine.arguments.dropFirst()
let cmd = args.first ?? "kino"

if cmd == "liste" {
    for d in devices {
        print("UsagePage=\(prop(d, kIOHIDPrimaryUsagePageKey)) Usage=\(prop(d, kIOHIDPrimaryUsageKey)) In=\(prop(d, kIOHIDMaxInputReportSizeKey)) Out=\(prop(d, kIOHIDMaxOutputReportSizeKey)) Feature=\(prop(d, kIOHIDMaxFeatureReportSizeKey))")
    }
    exit(0)
}

// Steuer-Kandidaten: alle HID-Schnittstellen außer der Sensor-Schnittstelle (nur Input)
let controls = devices.filter { prop($0, kIOHIDMaxOutputReportSizeKey) > 0 }
if controls.isEmpty { print("Keine Steuer-Schnittstelle gefunden."); exit(2) }

func setReport(_ d: IOHIDDevice, _ bytes: [UInt8]) -> IOReturn {
    var buf = bytes
    return IOHIDDeviceSetReport(d, kIOHIDReportTypeOutput, CFIndex(bytes[0]), &buf, buf.count)
}

func send(_ id: UInt8, _ payload: [UInt8]) {
    let bytes: [UInt8] = [id, 0x00, 0xAA, UInt8(payload.count)] + payload
    for (i, d) in controls.enumerated() {
        var r = setReport(d, bytes)
        if r != kIOReturnSuccess { r = setReport(d, bytes + [UInt8](repeating: 0, count: 64 - bytes.count)) }
        print(String(format: "Befehl 0x%02X an Schnittstelle %d (UsagePage %d) -> %@", id, i, prop(d, kIOHIDPrimaryUsagePageKey),
                     r == kIOReturnSuccess ? "ok" : String(format: "Fehler 0x%08X", r)))
    }
}

switch cmd {
case "kino":
    send(0x17, [1, 0, 0, 0])      // Brille einschalten
    usleep(500_000)
    send(0x23, [0, 0, 0, 0])      // VR-Modus aus = Kinomodus
case "an":  send(0x17, [1, 0, 0, 0])
case "aus": send(0x17, [0, 0, 0, 0])
default: print("Benutzung: psvrkino [kino|an|aus|liste]")
}
