import Foundation

/// Common carriers by home MCC+MNC. iOS names its built-in entries the same way.
/// The list only supplies names; whether a bundle exists is checked on the device.
struct CarrierPreset {
    let code: String
    let name: String
    let region: String

    var regionName: String {
        Locale.current.localizedString(forRegionCode: region) ?? region
    }

    var path: String { "\(CSSystemCarrierBundlesPath)/\(code)" }

    static let all: [CarrierPreset] = [
        .init(code: "46001", name: "China Unicom", region: "CN"),
        .init(code: "46011", name: "China Telecom", region: "CN"),
        .init(code: "45400", name: "csl", region: "HK"),
        .init(code: "45403", name: "3 HK", region: "HK"),
        .init(code: "45406", name: "SmarTone", region: "HK"),
        .init(code: "46692", name: "Chunghwa Telecom", region: "TW"),
        .init(code: "46601", name: "Far EasTone", region: "TW"),
        .init(code: "46697", name: "Taiwan Mobile", region: "TW"),
        .init(code: "52501", name: "Singtel", region: "SG"),
        .init(code: "52503", name: "M1", region: "SG"),
        .init(code: "52505", name: "StarHub", region: "SG"),
        .init(code: "23410", name: "O2 / giffgaff", region: "GB"),
        .init(code: "23415", name: "Vodafone UK", region: "GB"),
        .init(code: "23420", name: "Three UK", region: "GB"),
        .init(code: "23430", name: "EE", region: "GB"),
        .init(code: "310260", name: "T-Mobile US", region: "US"),
        .init(code: "310410", name: "AT&T", region: "US"),
        .init(code: "311480", name: "Verizon", region: "US"),
        .init(code: "44010", name: "NTT docomo", region: "JP"),
        .init(code: "44020", name: "SoftBank", region: "JP"),
        .init(code: "45005", name: "SK Telecom", region: "KR"),
        .init(code: "45006", name: "LG U+", region: "KR"),
        .init(code: "45008", name: "KT", region: "KR"),
    ]

    static func named(_ entry: String) -> CarrierPreset? {
        all.first { $0.code == entry }
    }
}
