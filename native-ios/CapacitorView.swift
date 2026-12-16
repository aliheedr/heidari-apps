import SwiftUI
import Capacitor

public struct CapacitorView: UIViewControllerRepresentable {
    public func makeUIViewController(context: Context) -> CAPBridgeViewController {
        let vc = CAPBridgeViewController()
        vc.overrideUserInterfaceStyle = .light // Keeps iOS status bar text dark & readable on light clinic UI
        ClinicNativeExperience.shared.attach(to: vc)
        return vc
    }

    public func updateUIViewController(_ vc: CAPBridgeViewController, context: Context) {}
}
