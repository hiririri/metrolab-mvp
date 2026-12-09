struct RegionalFleet {
    enum Cab {
        case mi09, mi79, z2n, rerNG
        case citadis, translohr, dualis
    }

    let model: String
    let cab: Cab

    // Representative types in service in December 2026. A line can run several models.
    // RER A: IDFM's 100% double-deck fleet announcement. RER B: IDFM's MI20 unveiling.
    // RER C–D: IDFM's rolling stock access report and April 2025 RER NG order.
    // RER E: IDFM's November 2026 end-of-service notice for the MI2N.
    // Trams: IDFM's 2025 accessibility report, Alstom's T1/T7/T8 service releases,
    // and Transilien's publications on the Dualis fleets for the tram-train lines.
    static let lines: [String: Self] = [
        "RER A": .init(model: "MI 09", cab: .mi09),
        "RER B": .init(model: "MI 79", cab: .mi79),
        "RER C": .init(model: "Z 20900", cab: .z2n),
        "RER D": .init(model: "RER NG", cab: .rerNG),
        "RER E": .init(model: "RER NG", cab: .rerNG),
        "T1": .init(model: "TW20", cab: .citadis),
        "T2": .init(model: "Citadis 302", cab: .citadis),
        "T3a": .init(model: "Citadis 402", cab: .citadis),
        "T3b": .init(model: "Citadis 402", cab: .citadis),
        "T4": .init(model: "Citadis Dualis", cab: .dualis),
        "T5": .init(model: "Translohr STE3", cab: .translohr),
        "T6": .init(model: "Translohr STE6", cab: .translohr),
        "T7": .init(model: "Citadis 302", cab: .citadis),
        "T8": .init(model: "Citadis 302", cab: .citadis),
        "T9": .init(model: "Citadis 405", cab: .citadis),
        "T10": .init(model: "Citadis 405", cab: .citadis),
        "T11": .init(model: "Citadis Dualis", cab: .dualis),
        "T12": .init(model: "Citadis Dualis", cab: .dualis),
        "T13": .init(model: "Citadis Dualis", cab: .dualis),
        "T14": .init(model: "Citadis Dualis", cab: .dualis),
    ]
}
