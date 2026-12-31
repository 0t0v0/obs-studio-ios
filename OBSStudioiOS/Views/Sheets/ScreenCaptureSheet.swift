import ReplayKit
import SwiftUI
import UIKit

/// Native iOS ReplayKit System Broadcast Picker wrapped for SwiftUI.
struct SystemBroadcastPickerRepresentable: UIViewRepresentable {
    func makeUIView(context: Context) -> RPSystemBroadcastPickerView {
        let picker = RPSystemBroadcastPickerView(frame: CGRect(x: 0, y: 0, width: 64, height: 64))
        // Dynamically compute extension bundle ID so it still matches after AltStore/Sideloadly/ESign resigning
        if let mainBundleID = Bundle.main.bundleIdentifier {
            picker.preferredExtension = "\(mainBundleID).BroadcastExtension"
        } else {
            picker.preferredExtension = "com.obsstudio.ios.app.BroadcastExtension"
        }
        picker.showsMicrophoneButton = true

        // Style the internal UIButton so it looks sharp on OBS dark Yami theme
        for subview in picker.subviews {
            if let button = subview as? UIButton {
                button.imageView?.tintColor = UIColor.white
            }
        }
        return picker
    }

    func updateUIView(_ uiView: RPSystemBroadcastPickerView, context: Context) {}
}

struct ScreenCaptureSheet: View {
    @ObservedObject var engine: OBSStudioEngine
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    // Status Card
                    HStack(spacing: 12) {
                        Circle()
                            .fill(engine.isScreenCapturing ? OBSYami.red : OBSYami.grey1)
                            .frame(width: 12, height: 12)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(engine.isScreenCapturing ? "Screen Capture Active" : "Ready to Capture iPhone Screen")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(OBSYami.text)
                            Text(engine.statusMessage)
                                .font(.system(size: 11))
                                .foregroundColor(OBSYami.textMuted)
                                .lineLimit(2)
                        }
                        Spacer()
                    }
                    .padding(12)
                    .background(OBSYami.bgBase)
                    .cornerRadius(OBSYami.radiusLarge)
                    .overlay(
                        RoundedRectangle(cornerRadius: OBSYami.radiusLarge)
                            .stroke(engine.isScreenCapturing ? OBSYami.red.opacity(0.7) : OBSYami.border, lineWidth: 1)
                    )

                    // Primary: Full-Device System Broadcast (captures Games & Other Apps!)
                    VStack(spacing: 12) {
                        Text("Full iPhone Screen Capture (Games & Apps)")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(OBSYami.text)

                        Text("اضغط على زر البث أدناه ثم اختر (بدء البث / Start Broadcast) لتصوير شاشة الآيفون بالكامل مع الألعاب والتطبيقات الأخرى.")
                            .font(.system(size: 12))
                            .foregroundColor(OBSYami.textSecondary)
                            .multilineTextAlignment(.center)

                        ZStack {
                            Circle()
                                .fill(engine.isScreenCapturing ? OBSYami.redDark : OBSYami.primary)
                                .frame(width: 76, height: 76)
                                .overlay(
                                    Circle()
                                        .stroke(OBSYami.text.opacity(0.25), lineWidth: 2)
                                )

                            SystemBroadcastPickerRepresentable()
                                .frame(width: 64, height: 64)
                        }
                        .padding(.vertical, 6)

                        Text(engine.isScreenCapturing ? "Tap again to Stop System Broadcast" : "Tap icon above to Start System Broadcast")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(OBSYami.primaryLighter)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity)
                    .background(OBSYami.bgBase)
                    .cornerRadius(OBSYami.radiusLarge)
                    .overlay(
                        RoundedRectangle(cornerRadius: OBSYami.radiusLarge)
                            .stroke(OBSYami.border, lineWidth: 1)
                    )

                    // Ensure Display Capture source is visible
                    Button {
                        engine.ensureScreenCaptureSourceVisible()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "rectangle.inset.filled.and.person.filled")
                            Text("Switch Canvas to Display Capture Source")
                        }
                    }
                    .buttonStyle(OBSButtonStyle(isActive: false))

                    // Fallback: In-App ReplayKit Capture (works even if extension was stripped during sideloading)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Alternative: In-App ReplayKit Capture")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(OBSYami.textSecondary)
                        Text("إذا لم تظهر إضافة البث بسبب أداة التوقيع، استخدم التصوير المباشر داخل التطبيق:")
                            .font(.system(size: 11))
                            .foregroundColor(OBSYami.textMuted)

                        Button {
                            engine.toggleInAppScreenCapture()
                        } label: {
                            Text(engine.isInAppScreenCapturing ? "Stop In-App Capture" : "Start In-App Capture")
                        }
                        .buttonStyle(OBSButtonStyle(isActive: engine.isInAppScreenCapturing))
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(OBSYami.bgBase)
                    .cornerRadius(OBSYami.radiusLarge)
                    .overlay(
                        RoundedRectangle(cornerRadius: OBSYami.radiusLarge)
                            .stroke(OBSYami.border, lineWidth: 1)
                    )

                    // Quick Tip for Recording / Streaming while in Games
                    VStack(alignment: .leading, spacing: 6) {
                        Label("Tip for Recording / Streaming Games", systemImage: "info.circle.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(OBSYami.teal)
                        Text("1. ابدأ System Broadcast من الزر أعلاه.\n2. اضغط Start Recording أو Start Streaming في OBS.\n3. اخرج إلى الشاشة الرئيسية أو افتح أي لعبة — سيستمر OBS بالعمل في الخلفية وتصوير الشاشة بالكامل.")
                            .font(.system(size: 11))
                            .foregroundColor(OBSYami.textMuted)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(OBSYami.bgWindow)
                    .cornerRadius(OBSYami.radiusMedium)
                    .overlay(
                        RoundedRectangle(cornerRadius: OBSYami.radiusMedium)
                            .stroke(OBSYami.border, lineWidth: 1)
                    )
                }
                .padding(16)
            }
            .background(OBSYami.bgWindow.ignoresSafeArea())
            .navigationTitle("Screen Capture (ReplayKit)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            engine.prepareForScreenBroadcast()
        }
    }
}
