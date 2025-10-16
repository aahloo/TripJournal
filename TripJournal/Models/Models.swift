import Foundation
import MapKit

/// Represents  a token that is returns when the user authenticates.
// Added Codable conformance to Token struct for JSON serialization/deserialization with API
struct Token: Codable {
    let accessToken: String
    let tokenType: String
    
    // Added CodingKeys to handle snake_case to camelCase conversion for API compatibility
    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case tokenType = "token_type"
    }
}

/// Represents a trip.
// Added Codable conformance to Trip struct for JSON serialization/deserialization with API
struct Trip: Identifiable, Sendable, Hashable, Codable {
    var id: Int
    var name: String
    var startDate: Date
    var endDate: Date
    var events: [Event]
    
    // Added CodingKeys to handle snake_case to camelCase conversion for API compatibility
    enum CodingKeys: String, CodingKey {
        case id, name, events
        case startDate = "start_date"
        case endDate = "end_date"
    }
}

/// Represents an event in a trip.
// Added Codable conformance to Event struct for JSON serialization/deserialization with API
struct Event: Identifiable, Sendable, Hashable, Codable {
    var id: Int
    var name: String
    var note: String?
    var date: Date
    var location: Location?
    var medias: [Media]
    var transitionFromPrevious: String?
    
    // Added CodingKeys to handle snake_case to camelCase conversion for API compatibility
    enum CodingKeys: String, CodingKey {
        case id, name, note, date, location, medias
        case transitionFromPrevious = "transition_from_previous"
    }
}

/// Represents a location.
// Added Codable conformance to Location struct for JSON serialization/deserialization with API
struct Location: Sendable, Hashable, Codable {
    var latitude: Double
    var longitude: Double
    var address: String?
    
    // CLLocationCoordinate2D computed property excluded from JSON encoding/decoding automatically
    var coordinate: CLLocationCoordinate2D {
        return .init(latitude: latitude, longitude: longitude)
    }
}

/// Represents a media with a URL.
// Added Codable conformance to Media struct for JSON serialization/deserialization with API
struct Media: Identifiable, Sendable, Hashable, Codable {
    var id: Int
    var url: URL?
}
