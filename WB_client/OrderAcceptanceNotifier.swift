import AudioToolbox

enum OrderAcceptanceNotifier {
    private static let acceptedOrderSoundID: SystemSoundID = 1005

    static func playSuccessSound() {
        AudioServicesPlayAlertSound(acceptedOrderSoundID)
    }
}
