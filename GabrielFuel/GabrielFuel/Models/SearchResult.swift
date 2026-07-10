import Foundation

/// One row in the seamless merged results list. The UI renders all cases
/// identically (no source badge); the case only drives selection routing + icon.
enum SearchResult: Identifiable, Equatable {
    case generic(GenericFood)
    case local(FoodItem)
    case off(OFFProduct)

    var id: String {
        switch self {
        case .generic(let g): return "g:\(g.id)"
        case .local(let f):   return "l:\(f.id.uuidString)"
        case .off(let p):     return "o:\(p.offId ?? p.barcode ?? p.name)"
        }
    }

    var displayName: String {
        switch self {
        case .generic(let g): return g.name
        case .local(let f):   return f.name
        case .off(let p):     return p.displayName
        }
    }

    var baseUnit: String {
        switch self {
        case .generic(let g): return g.baseUnit
        case .local(let f):   return f.baseUnit
        case .off(let p):     return PortionSource.parseServing(p.servingSize).baseUnit
        }
    }

    static func == (a: SearchResult, b: SearchResult) -> Bool { a.id == b.id }
}
