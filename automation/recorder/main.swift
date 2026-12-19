// iPhone 화면 녹화기 (USB 연결, macOS AVFoundation).
// QuickTime 과 같은 방식: CoreMediaIO 의 "화면 캡처 장치 허용" 속성을 켜면 iPhone 이 muxed 캡처 장치로 나타난다.
//
//   recorder list
//   recorder record <out.mov> [--seconds N] [--stop-file PATH]
//
// 녹화 시작·종료 시각(Mac 벽시계, Unix epoch)을 <out>.json 에 남긴다. 기기 로그와의 정밀 동기화는
// 영상 속 스위치 전환 시점으로 맞춘다(analysis/sync.py).
import AVFoundation
import CoreMediaIO
import Foundation

func enableScreenCaptureDevices() {
    var prop = CMIOObjectPropertyAddress(
        mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyAllowScreenCaptureDevices),
        mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
        mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
    var allow: UInt32 = 1
    CMIOObjectSetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &prop, 0, nil, UInt32(MemoryLayout<UInt32>.size), &allow)
}

func iPhoneDevices(wait: TimeInterval = 8) -> [AVCaptureDevice] {
    let deadline = Date().addingTimeInterval(wait)
    while Date() < deadline {
        let s = AVCaptureDevice.DiscoverySession(deviceTypes: [.external], mediaType: .muxed, position: .unspecified)
        let found = s.devices.filter { $0.modelID.contains("iOS") || $0.localizedName.lowercased().contains("iphone") }
        if !found.isEmpty { return found }
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
    }
    return []
}

final class Recorder: NSObject, AVCaptureFileOutputRecordingDelegate {
    let session = AVCaptureSession()
    let output = AVCaptureMovieFileOutput()
    var startedAt: Double = 0
    var finished = false
    var error: Error?

    func fileOutput(_ o: AVCaptureFileOutput, didStartRecordingTo url: URL, from c: [AVCaptureConnection]) {
        startedAt = Date().timeIntervalSince1970
        print("RECORDING_STARTED \(startedAt)")
        fflush(stdout)
    }
    func fileOutput(_ o: AVCaptureFileOutput, didFinishRecordingTo url: URL, from c: [AVCaptureConnection], error: Error?) {
        self.error = error
        finished = true
    }
}

let args = CommandLine.arguments
guard args.count >= 2 else { print("usage: recorder list | record <out.mov> [--seconds N] [--stop-file PATH]"); exit(2) }

if args[1] == "permission" {
    // 앱 번들(Info.plist 의 NSCameraUsageDescription)로 실행해야 권한 창이 뜬다. 응답을 최대 30분 기다린다.
    let sem = DispatchSemaphore(value: 0)
    var ok = false
    AVCaptureDevice.requestAccess(for: .video) { g in ok = g; sem.signal() }
    _ = sem.wait(timeout: .now() + 1800)
    print("PERMISSION granted=\(ok) status=\(AVCaptureDevice.authorizationStatus(for: .video).rawValue)")
    exit(ok ? 0 : 3)
}

switch AVCaptureDevice.authorizationStatus(for: .video) {
case .authorized: break
case .notDetermined:
    print("ERROR camera_permission_not_determined: 먼저 'permission' 모드로 권한을 받아야 함")
    exit(3)
default:
    print("ERROR camera_permission_denied: 시스템 설정 > 개인정보 보호 및 보안 > 카메라 에서 이 프로그램을 실행한 앱을 허용해야 함")
    exit(3)
}

enableScreenCaptureDevices()
let devices = iPhoneDevices()

if args[1] == "list" {
    if devices.isEmpty { print("NO_DEVICE") }
    for d in devices {
        print("DEVICE \(d.uniqueID) | \(d.localizedName) | \(d.modelID)")
        for f in d.formats.prefix(5) {
            let dim = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
            let rates = f.videoSupportedFrameRateRanges.map { "\($0.minFrameRate)-\($0.maxFrameRate)" }
            print("  format \(dim.width)x\(dim.height) fps \(rates)")
        }
    }
    exit(devices.isEmpty ? 1 : 0)
}

guard args[1] == "record", args.count >= 3 else { print("usage error"); exit(2) }
guard let device = devices.first else { print("ERROR no_iphone_capture_device"); exit(1) }
let out = URL(fileURLWithPath: args[2])
var seconds: Double? = nil
var stopFile: String? = nil
var i = 3
while i < args.count {
    if args[i] == "--seconds", i + 1 < args.count { seconds = Double(args[i + 1]); i += 2 }
    else if args[i] == "--stop-file", i + 1 < args.count { stopFile = args[i + 1]; i += 2 }
    else { i += 1 }
}

let rec = Recorder()
do {
    let input = try AVCaptureDeviceInput(device: device)
    rec.session.beginConfiguration()
    guard rec.session.canAddInput(input), rec.session.canAddOutput(rec.output) else { print("ERROR cannot_add_io"); exit(1) }
    rec.session.addInput(input)
    rec.session.addOutput(rec.output)
    rec.session.commitConfiguration()
} catch { print("ERROR input \(error)"); exit(1) }

try? FileManager.default.removeItem(at: out)
rec.session.startRunning()
// iPhone 화면 스트림이 실제로 흐르기 시작할 때까지(연결 활성 + 해상도 확정) 기다린 뒤 녹화 시작
let warm = Date()
while Date().timeIntervalSince(warm) < 3 {
    // 이 장치는 activeFormat 해상도가 0x0 으로 남아 있어도 녹화된다(2026-12-18 확인) → 연결 활성만 본다
    if rec.output.connections.contains(where: { $0.isActive && $0.isEnabled }) { break }
    RunLoop.current.run(until: Date().addingTimeInterval(0.2))
}
RunLoop.current.run(until: Date().addingTimeInterval(1.0))
let dimNow = CMVideoFormatDescriptionGetDimensions(device.activeFormat.formatDescription)
print("STREAM \(dimNow.width)x\(dimNow.height) warmup=\(String(format: "%.1f", Date().timeIntervalSince(warm)))s")
var attempt = 0
repeat {
    rec.finished = false; rec.error = nil
    rec.output.startRecording(to: out, recordingDelegate: rec)
    let t = Date()
    while rec.startedAt == 0 && !rec.finished && Date().timeIntervalSince(t) < 5 {
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
    }
    attempt += 1
    if rec.startedAt == 0 { print("RETRY start attempt=\(attempt) error=\(rec.error.map { "\($0)" } ?? "timeout")"); RunLoop.current.run(until: Date().addingTimeInterval(1.5)) }
} while rec.startedAt == 0 && attempt < 5
guard rec.startedAt > 0 else { print("ERROR could_not_start_recording"); exit(1) }

var stopRequested = false
signal(SIGINT, SIG_IGN); signal(SIGTERM, SIG_IGN)
let sigs = [SIGINT, SIGTERM].map { sig -> DispatchSourceSignal in
    let s = DispatchSource.makeSignalSource(signal: sig, queue: .main)
    s.setEventHandler { stopRequested = true }
    s.resume(); return s
}
_ = sigs
let t0 = Date()
while !stopRequested {
    RunLoop.current.run(until: Date().addingTimeInterval(0.2))
    if let s = seconds, Date().timeIntervalSince(t0) >= s { break }
    if let f = stopFile, FileManager.default.fileExists(atPath: f) { break }
    if rec.finished { break }   // 장치 분리 등
}
let stoppedAt = Date().timeIntervalSince1970
rec.output.stopRecording()
while !rec.finished { RunLoop.current.run(until: Date().addingTimeInterval(0.1)) }
rec.session.stopRunning()

let meta: [String: Any] = ["file": out.path, "device": device.localizedName, "started_wall": rec.startedAt,
                           "stop_requested_wall": stoppedAt, "error": rec.error.map { "\($0)" } ?? NSNull()]
let data = try! JSONSerialization.data(withJSONObject: meta, options: [.prettyPrinted, .sortedKeys])
try! data.write(to: out.appendingPathExtension("json"))
print("RECORDING_DONE \(out.path) error=\(rec.error.map { "\($0)" } ?? "none")")
