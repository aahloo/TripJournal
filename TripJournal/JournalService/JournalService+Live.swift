import Combine
import Foundation

/// Replaces MockJournalService with real networking operations using async/await and proper session management
class LiveJournalService: JournalService {
    
    // MARK: - Properties
    
    // URLSession configured for optimal network performance with proper timeouts
    private let session: URLSession
    
    // Base URL for all API endpoints - configure for local API server
    private let baseURL = URL(string: "http://localhost:8000")!
    
    // Published token for authentication state management and automatic UI updates
    @Published private var token: Token?
    
    // JSON encoder/decoder configured for consistent date formatting across all requests
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    
    // MARK: - Initialization & Lifecycle
    
    // Initialize with properly configured URLSession and JSON coding strategies
    init() {
        // Configure URLSession for optimal performance and timeout handling
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30.0
        config.timeoutIntervalForResource = 60.0
        config.httpMaximumConnectionsPerHost = 5
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        
        self.session = URLSession(configuration: config)
                
        self.encoder = JSONEncoder()
        self.decoder = JSONDecoder()
        
        encoder.dateEncodingStrategy = .iso8601
        decoder.dateDecodingStrategy = .iso8601
    }
    
    // Proper session cleanup to prevent memory leaks
    deinit {
        session.invalidateAndCancel()
    }
    
    // MARK: - JournalService Protocol
    
    // Published authentication state for reactive UI updates
    var isAuthenticated: AnyPublisher<Bool, Never> {
        $token
            .map { $0 != nil }
            .eraseToAnyPublisher()
    }
    
    // MARK: - Network Helper Methods
    
    // Parse API error response to extract user-friendly error messages
    private func parseAPIError(from data: Data) -> String? {
        do {
            let errorResponse = try decoder.decode(APIErrorResponse.self, from: data)
            let detail = errorResponse.detail
            
            // Map common API error messages to more user-friendly versions
            switch detail.lowercased() {
            case let msg where msg.contains("username already registered"):
                return "This username is already taken. Please choose a different one."
            case let msg where msg.contains("incorrect username or password"):
                return "Invalid username or password. Please check your login information."
            case let msg where msg.contains("invalid credentials"):
                return "Invalid username or password. Please check your login information."
            case let msg where msg.contains("user not found"):
                return "No account found with this username. Please check your username or create a new account."
            case let msg where msg.contains("validation error"):
                return "Please check your input and try again."
            case let msg where msg.contains("unauthorized"):
                return "Your session has expired. Please log in again."
            default:
                // Return the original API message if it's already user-friendly
                return detail
            }
        } catch {
            return nil
        }
    }
    
    // Centralized URLRequest creation with proper HTTP methods, headers, and token injection
    private func makeURLRequest(
        endpoint: String,
        method: HTTPMethod,
        body: Data? = nil
    ) -> URLRequest {
        let url = baseURL.appendingPathComponent(endpoint)
        var request = URLRequest(url: url)
        
        // Set HTTP method
        request.httpMethod = method.rawValue
        
        // Set standard headers
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("TripJournal-iOS/1.0", forHTTPHeaderField: "User-Agent")
        
        // Add authorization header if token exists
        if let token = token {
            // Ensure Bearer token format matches API expectations (capitalize Bearer)
            request.setValue("Bearer \(token.accessToken)", forHTTPHeaderField: "Authorization")
        }
        
        // Set request body for POST/PUT requests
        request.httpBody = body
        
        return request
    }
    
    // Generic network request handler with proper error handling and JSON decoding
    private func performRequest<T: Codable>(
        endpoint: String,
        method: HTTPMethod,
        body: (any Codable)? = nil,
        responseType: T.Type
    ) async throws -> T {
        
        // Encode request body if provided
        let bodyData: Data?
        if let body = body {
            bodyData = try encoder.encode(body)
        } else {
            bodyData = nil
        }
        
        // Create and execute request
        let request = makeURLRequest(endpoint: endpoint, method: method, body: bodyData)
        
        let (data, response) = try await session.data(for: request)
        
        // Handle HTTP response validation
        guard let httpResponse = response as? HTTPURLResponse else {
            throw NetworkError.invalidResponse
        }
        
        // Handle different HTTP status codes
        switch httpResponse.statusCode {
        case 200...299:
            // Success - decode response
            return try decoder.decode(responseType, from: data)
        case 400:
            // Parse API error response for user-friendly error messages
            let apiErrorMessage = parseAPIError(from: data)
            throw NetworkError.badRequest(apiErrorMessage)
        case 401:
            // Clear token on unauthorized response
            await MainActor.run { self.token = nil }
            throw NetworkError.unauthorized
        case 403:
            throw NetworkError.forbidden
        case 404:
            throw NetworkError.notFound
        case 500...599:
            throw NetworkError.serverError
        default:
            throw NetworkError.unknown
        }
    }
    
    // Specialized method for requests with no response body (DELETE operations)
    private func performRequestWithoutResponse(
        endpoint: String,
        method: HTTPMethod,
        body: (any Codable)? = nil
    ) async throws {
        
        let bodyData: Data?
        if let body = body {
            bodyData = try encoder.encode(body)
        } else {
            bodyData = nil
        }
        
        let request = makeURLRequest(endpoint: endpoint, method: method, body: bodyData)
        let (data, response) = try await session.data(for: request)
        
        guard let httpResponse = response as? HTTPURLResponse else {
            throw NetworkError.invalidResponse
        }
        
        switch httpResponse.statusCode {
        case 200...299:
            return // Success
        case 400:
            // Parse API error response for user-friendly error messages
            let apiErrorMessage = parseAPIError(from: data)
            throw NetworkError.badRequest(apiErrorMessage)
        case 401:
            await MainActor.run { self.token = nil }
            throw NetworkError.unauthorized
        case 403:
            throw NetworkError.forbidden
        case 404:
            throw NetworkError.notFound
        case 500...599:
            throw NetworkError.serverError
        default:
            throw NetworkError.unknown
        }
    }
    
    // MARK: - Authentication Endpoints
    
    // User registration with proper token storage and main thread UI updates
    func register(username: String, password: String) async throws -> Token {
        let credentials = LoginCredentials(username: username, password: password)
        let token = try await performRequest(
            endpoint: "register",
            method: .POST,
            body: credentials,
            responseType: Token.self
        )
        
        // Update token on main thread for UI reactivity
        await MainActor.run {
            self.token = token
        }
        
        return token
    }
    
    // User login with proper token storage and main thread UI updates
    func logIn(username: String, password: String) async throws -> Token { // /token endpoint with form-urlencoded data per README
        // Create form-urlencoded request data as required by API
        let formData = "grant_type=&username=\(username)&password=\(password)"
        guard let bodyData = formData.data(using: .utf8) else {
            throw NetworkError.badRequest(nil)
        }
        
        // Create custom request for form-urlencoded content
        let url = baseURL.appendingPathComponent("token")
        var request = URLRequest(url: url)
        request.httpMethod = HTTPMethod.POST.rawValue
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("TripJournal-iOS/1.0", forHTTPHeaderField: "User-Agent")
        request.httpBody = bodyData
        
        // Execute request and handle response
        let (data, response) = try await session.data(for: request)
        
        guard let httpResponse = response as? HTTPURLResponse else {
            throw NetworkError.invalidResponse
        }
        
        switch httpResponse.statusCode {
        case 200...299:
            let token = try decoder.decode(Token.self, from: data)
            // Update token on main thread for UI reactivity
            await MainActor.run {
                self.token = token
            }
            return token
        case 400:
            // Parse API error response for user-friendly login error messages
            let apiErrorMessage = parseAPIError(from: data)
            throw NetworkError.badRequest(apiErrorMessage)
        case 401:
            // Parse API error response for 401 to handle invalid credentials case
            let apiErrorMessage = parseAPIError(from: data)
            if let message = apiErrorMessage {
                throw NetworkError.badRequest(message)
            }
            throw NetworkError.unauthorized
        case 403:
            throw NetworkError.forbidden
        case 404:
            throw NetworkError.notFound
        case 500...599:
            throw NetworkError.serverError
        default:
            throw NetworkError.unknown
        }
    }
    
    // User logout with token cleanup on main thread
    func logOut() {
        Task { @MainActor in
            self.token = nil
        }
    }
    
    // MARK: - Trip Management Endpoints
    
    // Create trip with proper HTTP POST method and JSON encoding
    func createTrip(with request: TripCreate) async throws -> Trip {
        return try await performRequest(
            endpoint: "trips",
            method: .POST,
            body: request,
            responseType: Trip.self
        )
    }
    
    // Get all trips with proper HTTP GET method and JSON decoding
    func getTrips() async throws -> [Trip] {
        return try await performRequest(
            endpoint: "trips",
            method: .GET,
            responseType: [Trip].self
        )
    }
    
    // Get specific trip by ID with proper HTTP GET method and URL path construction
    func getTrip(withId tripId: Trip.ID) async throws -> Trip {
        return try await performRequest(
            endpoint: "trips/\(tripId)",
            method: .GET,
            responseType: Trip.self
        )
    }
    
    // Update trip with proper HTTP PUT method and JSON encoding
    func updateTrip(withId tripId: Trip.ID, and request: TripUpdate) async throws -> Trip {
        return try await performRequest(
            endpoint: "trips/\(tripId)",
            method: .PUT,
            body: request,
            responseType: Trip.self
        )
    }
    
    // Delete trip with proper HTTP DELETE method and no response body
    func deleteTrip(withId tripId: Trip.ID) async throws {
        try await performRequestWithoutResponse(
            endpoint: "trips/\(tripId)",
            method: .DELETE
        )
    }
    
    // MARK: - Event Management Endpoints
    
    // Create event with proper HTTP POST method and JSON encoding
    func createEvent(with request: EventCreate) async throws -> Event {
        return try await performRequest(
            endpoint: "events",
            method: .POST,
            body: request,
            responseType: Event.self
        )
    }
    
    // Update event with proper HTTP PUT method and JSON encoding
    func updateEvent(withId eventId: Event.ID, and request: EventUpdate) async throws -> Event {
        return try await performRequest(
            endpoint: "events/\(eventId)",
            method: .PUT,
            body: request,
            responseType: Event.self
        )
    }
    
    // Delete event with proper HTTP DELETE method and no response body
    func deleteEvent(withId eventId: Event.ID) async throws {
        try await performRequestWithoutResponse(
            endpoint: "events/\(eventId)",
            method: .DELETE
        )
    }
    
    // MARK: - Media Management Endpoints
    
    // Create media with proper HTTP POST method and base64 data encoding
    func createMedia(with request: MediaCreate) async throws -> Media {
        return try await performRequest(
            endpoint: "media",
            method: .POST,
            body: request,
            responseType: Media.self
        )
    }
    
    // Delete media with proper HTTP DELETE method and no response body
    func deleteMedia(withId mediaId: Media.ID) async throws {
        try await performRequestWithoutResponse(
            endpoint: "media/\(mediaId)",
            method: .DELETE
        )
    }
}

// MARK: - Supporting Types

// HTTP method enumeration for type-safe request method specification
private enum HTTPMethod: String {
    case GET = "GET"
    case POST = "POST"
    case PUT = "PUT"
    case DELETE = "DELETE"
}

// Login credentials structure for authentication requests
private struct LoginCredentials: Codable {
    let username: String
    let password: String
}

// Network error enumeration for comprehensive error handling
enum NetworkError: Error, LocalizedError {
    case invalidResponse
    case badRequest(String?)
    case unauthorized
    case forbidden
    case notFound
    case serverError
    case unknown
    case customMessage(String)
    
    // Enhanced error handling with custom messages and API error parsing
    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "Unable to connect to the server. Please check your internet connection."
        case .badRequest(let message):
            return message ?? "There was an issue with your request. Please try again."
        case .unauthorized:
            return "Your session has expired. Please log in again."
        case .forbidden:
            return "You don't have permission to perform this action."
        case .notFound:
            return "The requested information could not be found."
        case .serverError:
            return "The server is currently unavailable. Please try again later."
        case .unknown:
            return "An unexpected error occurred. Please try again."
        case .customMessage(let message):
            return message
        }
    }
}

// Structure to parse API error responses
private struct APIErrorResponse: Codable {
    let detail: String
}
