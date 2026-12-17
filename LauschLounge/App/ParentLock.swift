import LocalAuthentication
import SwiftUI
import UIKit
import LauschLoungeKit

/// The parents' own code and whether Face ID, Touch ID or the device code may stand in for it; one for the whole device.
@MainActor
@Observable
final class ParentLock {
    static let shared = ParentLock()

    private let item = KeychainItem(service: "de.godsapp.lampion.parentpin")
    // In the keychain, not the defaults: a reinstall keeps the code and so must keep its pause.
    private let attemptsItem = KeychainItem(service: "de.godsapp.lampion.parentpin.attempts")
    private(set) var pin: ParentPin?
    var allowsDevice: Bool {
        didSet { UserDefaults.standard.set(allowsDevice, forKey: "parent.allowsDevice") }
    }
    private(set) var attempts: PinAttempts {
        didSet { attemptsItem.save(attempts.stored) }
    }

    private init() {
        pin = item.value.flatMap(ParentPin.init(stored:))
        allowsDevice = UserDefaults.standard.object(forKey: "parent.allowsDevice") as? Bool ?? true
        attempts = attemptsItem.value.flatMap(PinAttempts.init(stored:)) ?? PinAttempts()
    }

    var hasPin: Bool { pin != nil }

    func setPin(_ code: String) {
        guard let made = ParentPin.make(code) else { return }
        item.save(made.stored)
        pin = made
        attempts.succeeded()
    }

    func removePin() {
        item.save("")
        pin = nil
        allowsDevice = true
        attempts = PinAttempts()
    }

    /// A right code ends the pauses; a code set before its length was kept learns it here.
    func entered(rightCode code: String) {
        attempts.succeeded()
        guard let pin, pin.length == nil else { return }
        let learned = pin.learning(code)
        item.save(learned.stored)
        self.pin = learned
    }

    func enteredWrongCode() {
        attempts.failed(at: .now)
    }

    func openedWithDevice() {
        attempts.succeeded()
    }

    /// The name of the device check, as the pad's button shows it.
    static var deviceCheckName: LocalizedStringKey {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
        switch context.biometryType {
        case .faceID: return "Use Face ID"
        case .touchID: return "Use Touch ID"
        default: return "Use Device Code"
        }
    }

    /// Asks for the own code, Face ID, Touch ID or the device code, whichever applies.
    func confirm(_ reason: String) async -> Bool {
        let context = LAContext()
        var failure: NSError?
        let available = context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &failure)
        let passcodeSet = failure?.code != LAError.Code.passcodeNotSet.rawValue
        let plan = UnlockPlan.make(pinSet: hasPin, deviceAllowed: allowsDevice, deviceAvailable: available, passcodeSet: passcodeSet)
        if plan.opens { return true }
        if plan.pin { return await askForPin(reason: reason, device: plan.device) }
        guard plan.device else { return false }
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }

    /// Shown over whatever is open, a sheet included, so the switch works from every place.
    private func askForPin(reason: String, device: Bool) async -> Bool {
        guard let top = Self.topController() else { return false }
        return await withCheckedContinuation { continuation in
            var host: UIViewController?
            var answered = false
            let finish: (Bool) -> Void = { ok in
                guard !answered else { return }
                answered = true
                host?.dismiss(animated: true)
                continuation.resume(returning: ok)
            }
            let pad = PinPad(reason: reason, offersDevice: device, finish: finish)
                .environment(self)
                .tint(Appearance.shared.accentColor)
            let controller = UIHostingController(rootView: pad)
            controller.modalPresentationStyle = .formSheet
            controller.isModalInPresentation = true
            host = controller
            top.present(controller, animated: true)
        }
    }

    private static func topController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap(\.windows).first { $0.isKeyWindow } ?? scenes.first?.windows.first
        var top = window?.rootViewController
        while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
        return top
    }
}

/// Number pad for the parents' code, with Face ID, Touch ID or the device code as the other way in.
struct PinPad: View {
    @Environment(ParentLock.self) private var lock
    let reason: String
    let offersDevice: Bool
    let finish: (Bool) -> Void
    @State private var code = ""
    @State private var wrong = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let locked = lock.attempts.isLocked(at: context.date)
            VStack(spacing: 24) {
                Image(systemName: "lock.fill").font(.largeTitle).foregroundStyle(.tint)
                Text(verbatim: reason).font(.title3.weight(.semibold)).multilineTextAlignment(.center)
                PinDots(count: code.count, total: max(lock.pin?.length ?? 4, code.count))
                Group {
                    if locked, let until = lock.attempts.lockedUntil {
                        Text("Too many tries. Try again in \(Self.remaining(until.timeIntervalSince(context.date))).")
                    } else if wrong {
                        Text("Wrong code")
                    } else {
                        Text(verbatim: " ")
                    }
                }
                .font(.footnote).foregroundStyle(.red)
                DigitPad(code: $code, maxLength: lock.pin?.length ?? ParentPin.lengths.upperBound, disabled: locked) { check() }
                HStack {
                    Button("Cancel") { finish(false) }
                    Spacer()
                    if offersDevice {
                        Button(ParentLock.deviceCheckName) { Task { await useDevice() } }
                    }
                }
                .padding(.horizontal)
            }
            .padding(24)
            .frame(maxWidth: 380)
        }
        .onChange(of: code) { old, new in
            if !new.isEmpty { wrong = false }
            guard !lock.attempts.isLocked(at: .now) else { return }
            switch PinEntry.judge(new, before: old, pin: lock.pin) {
            case .accept: accept()
            case .reject: reject()
            case .wait: break
            }
        }
    }

    private func check() {
        guard !code.isEmpty, !lock.attempts.isLocked(at: .now) else { return }
        if lock.pin?.matches(code) == true { accept() } else { reject() }
    }

    private func accept() {
        lock.entered(rightCode: code)
        finish(true)
    }

    private func reject() {
        lock.enteredWrongCode()
        wrong = true
        code = ""
    }

    /// Minutes and seconds left, so an hour's pause does not read as 3600 seconds.
    private static func remaining(_ seconds: TimeInterval) -> String {
        Duration.seconds(max(1, Int(seconds.rounded(.up)))).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated, maximumUnitCount: 2))
    }

    private func useDevice() async {
        let context = LAContext()
        if (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) == true {
            lock.openedWithDevice()
            finish(true)
        }
    }
}

/// Filled and empty dots for the digits typed so far.
struct PinDots: View {
    let count: Int
    let total: Int

    var body: some View {
        HStack(spacing: 14) {
            ForEach(0..<total, id: \.self) { index in
                Circle()
                    .fill(index < count ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary))
                    .frame(width: 14, height: 14)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(Text("\(count) digits entered"))
    }
}

/// Digits 0 to 9, delete and confirm, in the layout of a phone's keypad.
struct DigitPad: View {
    @Binding var code: String
    let maxLength: Int
    var disabled = false
    let confirm: () -> Void

    private let rows = [["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"]]

    var body: some View {
        VStack(spacing: 14) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 22) { ForEach(row, id: \.self) { digit($0) } }
            }
            HStack(spacing: 22) {
                key(systemImage: "delete.left", label: "Delete") { if !code.isEmpty { code.removeLast() } }
                    .disabled(code.isEmpty)
                digit("0")
                key(systemImage: "checkmark", label: "Confirm", action: confirm)
                    .disabled(code.count < ParentPin.lengths.lowerBound)
            }
        }
        .disabled(disabled)
    }

    private func digit(_ value: String) -> some View {
        Button {
            if code.count < maxLength { code.append(value) }
        } label: {
            Text(verbatim: value).font(.title.weight(.medium)).frame(width: 72, height: 72)
                .background(Circle().fill(.quaternary))
        }
        .buttonStyle(.plain)
    }

    private func key(systemImage: String, label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage).font(.title2).frame(width: 72, height: 72)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
    }
}

/// Sets a new code: typed twice, so a slip of the finger does not lock the parents out.
struct PinSetupView: View {
    @Environment(ParentLock.self) private var lock
    @Environment(\.dismiss) private var dismiss
    @State private var first: String?
    @State private var code = ""
    @State private var mismatch = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Text(first == nil ? LocalizedStringKey("Choose a code of 4 to 8 digits") : "Enter the code again")
                    .font(.title3.weight(.semibold))
                PinDots(count: code.count, total: max(4, code.count))
                Text(mismatch ? LocalizedStringKey("The codes differ. Start again.") : " ").font(.footnote).foregroundStyle(.red)
                DigitPad(code: $code, maxLength: ParentPin.lengths.upperBound) { next() }
            }
            .padding(24)
            .frame(maxWidth: 380)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }

    private func next() {
        guard ParentPin.isValid(code) else { return }
        if let first {
            if first == code {
                lock.setPin(code)
                dismiss()
            } else {
                mismatch = true
                self.first = nil
                code = ""
            }
        } else {
            first = code
            mismatch = false
            code = ""
        }
    }
}

/// The own code in the owner's settings: set, change, remove, and whether the device check may open too.
struct ParentPinSection: View {
    @State private var lock = ParentLock.shared
    @State private var settingUp = false

    var body: some View {
        Section {
            // On the button, not the section: a list hands a section's modifiers to every row, and three sheets close each other.
            Button(lock.hasPin ? "Change Code" : "Set Code", systemImage: "lock") { settingUp = true }
                .sheet(isPresented: $settingUp) {
                    PinSetupView().environment(lock)
                }
            if lock.hasPin {
                Toggle("Also with Face ID or Device Code", isOn: $lock.allowsDevice)
                Button("Remove Code", systemImage: "lock.open", role: .destructive) { lock.removePin() }
            }
        } header: {
            Text("Code for the Children's Profile")
        } footer: {
            if lock.hasPin {
                Text("Leaving a child's profile or opening its settings asks for this code. Switch Face ID and the device code off if the children know the device code.")
            } else {
                Text("Without an own code, Face ID, Touch ID or the device code open a child's profile.")
            }
        }
    }
}
