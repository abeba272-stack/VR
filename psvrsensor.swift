// psvrsensor – liest 3 Sekunden lang die Gyro-Rohdaten der PSVR (HID-Schnittstelle 4, nur lesen).
import Foundation
import IOKit.hid

func prop(_ d: IOHIDDevice, _ k: String) -> Int { (IOHIDDeviceGetProperty(d, k as CFString) as? NSNumber)?.intValue ?? -1 }
let mgr = IOHIDManagerCreate(kCFAllocatorDefault, 0)
IOHIDManagerSetDeviceMatching(mgr, [kIOHIDVendorIDKey: 0x054C, kIOHIDProductIDKey: 0x09AF] as CFDictionary)
IOHIDManagerOpen(mgr, 0)
let devs = (IOHIDManagerCopyDevices(mgr) as? Set<IOHIDDevice>) ?? []
guard let sensor = devs.first(where: { prop($0, kIOHIDMaxInputReportSizeKey) == 64 }) else { print("Sensor nicht gefunden"); exit(1) }
IOHIDDeviceOpen(sensor, 0)
let buf = UnsafeMutablePointer<UInt8>.allocate(capacity: 64)
var count = 0
func s16(_ p: UnsafePointer<UInt8>, _ o: Int) -> Int { Int(Int16(bitPattern: UInt16(p[o]) | UInt16(p[o+1]) << 8)) }
IOHIDDeviceRegisterInputReportCallback(sensor, buf, 64, { _, _, _, _, _, report, len in
    count += 1
    if count % 100 == 0 {
        // Erste IMU-Probe: Gyro bei Offset 20..25 (yaw, pitch, roll), Accel 26..31 (laut OpenHMD)
        print("Bericht \(count) Länge \(len) Gyro: \(s16(report,20)) \(s16(report,22)) \(s16(report,24))  Accel: \(s16(report,26)) \(s16(report,28)) \(s16(report,30))")
    }
}, nil)
IOHIDDeviceScheduleWithRunLoop(sensor, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
CFRunLoopRunInMode(.defaultMode, 3, false)
print("Insgesamt \(count) Berichte in 3 s")
