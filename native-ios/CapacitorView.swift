import SwiftUI
import Capacitor

public struct CapacitorView: UIViewControllerRepresentable {
    public func makeUIViewController(context: Context) -> CAPBridgeViewController {
        let vc = CAPBridgeViewController()
        ClinicNativeExperience.shared.attach(to: vc)
        return vc
    }

    public func updateUIViewController(_ vc: CAPBridgeViewController, context: Context) {}
}
