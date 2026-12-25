#if os(iOS) || os(watchOS)
import HealthKit

/// Every kind of data in section 9 of `docs/protocol.md`. The raw value is the field name used there and in the log.
/// Rings are read from activity summaries, which carry no time, so their source samples are listed instead.
public enum ProbedHealthType: String, CaseIterable, Identifiable, Sendable {
    case heartRate = "hr"
    case restingHeartRate = "rhr"
    case heartRateVariabilityRMSSD = "hrv.rmssd"
    case heartRateVariabilitySDNN = "hrv.sdnn"
    case oxygenSaturation = "spo2"
    case respiratoryRate = "resp"
    case wristTemperature = "temp"
    case sleep
    case steps
    case moveEnergy = "rings.move"
    case exerciseTime = "rings.ex"
    case standHours = "rings.stand"
    case noise
    case daylight = "light"

    public var id: String { rawValue }

    var sampleType: HKSampleType {
        switch self {
        case .heartRate: HKQuantityType(.heartRate)
        case .restingHeartRate: HKQuantityType(.restingHeartRate)
        case .heartRateVariabilityRMSSD: HKQuantityType(.heartRateVariabilityRMSSD)
        case .heartRateVariabilitySDNN: HKQuantityType(.heartRateVariabilitySDNN)
        case .oxygenSaturation: HKQuantityType(.oxygenSaturation)
        case .respiratoryRate: HKQuantityType(.respiratoryRate)
        case .wristTemperature: HKQuantityType(.appleSleepingWristTemperature)
        case .sleep: HKCategoryType(.sleepAnalysis)
        case .steps: HKQuantityType(.stepCount)
        case .moveEnergy: HKQuantityType(.activeEnergyBurned)
        case .exerciseTime: HKQuantityType(.appleExerciseTime)
        case .standHours: HKCategoryType(.appleStandHour)
        case .noise: HKQuantityType(.environmentalAudioExposure)
        case .daylight: HKQuantityType(.timeInDaylight)
        }
    }
}
#endif
