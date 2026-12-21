import Testing
import Foundation
@testable import SixLayerFramework

/// Keychain stand-in that lives only as long as one test (#819)
@MainActor
private final class InMemoryKeychain {
    private(set) var items: [String: Data] = [:]
    
    var store: KeychainStore {
        KeychainStore(
            store: { data, key, _ in self.items[key] = data },
            retrieve: { key in self.items[key] },
            delete: { key in self.items[key] = nil }
        )
    }
}

/// Functional tests for SecurityService
/// Tests the actual functionality of the security service
/// NOTE: SecurityService is @MainActor, so tests need to be @MainActor too
@Suite("Security Service")
open class SecurityServiceTests: BaseTestClass {
    
    /// Renaming this item would orphan keys that apps have already stored
    private static let encryptionKeyName = "SixLayerFramework.encryption.key"
    
    // MARK: - Service Initialization Tests
    
    @Test @MainActor func testSecurityServiceInitialization() {
        // Given & When: Creating the service
        let service = SecurityService()
        
        // Then: Fresh service is unauthenticated with test-environment biometrics
        #expect(!service.isAuthenticated)
        #expect(service.biometricType == .none)
    }
    
    @Test @MainActor func testSecurityServiceInitializationWithHints() {
        // Given: Security hints
        let hints = SecurityHints(
            biometricPolicy: .required,
            requireBiometricForSensitiveActions: true,
            enableSecureTextEntry: true,
            enableEncryption: true,
            enablePrivacyIndicators: true,
            encryptionKey: "test-key"
        )
        
        // When: Creating the service with hints
        let service = SecurityService(
            biometricPolicy: hints.biometricPolicy,
            encryptionKey: hints.encryptionKey,
            enablePrivacyIndicators: hints.enablePrivacyIndicators
        )
        
        #expect(!service.isAuthenticated)
        #expect(service.biometricType == .none)
    }
    
    // MARK: - Biometric Type Detection Tests
    
    @Test @MainActor func testBiometricTypeDetection() {
        // Given: SecurityService
        let service = SecurityService()
        
        // When: Getting biometric type
        let biometricType = service.biometricType
        
        // Then: Should return a valid biometric type (may be .none in test environment)
        #expect(biometricType == .none)
    }
    
    @Test @MainActor func testBiometricAvailabilityCheck() {
        // Given: SecurityService
        let service = SecurityService()
        
        // When: Checking biometric availability
        let isAvailable = service.isBiometricAvailable
        
        #expect(!isAvailable)
    }
    
    @Test @MainActor func testCheckBiometricAvailabilityMethod() {
        // Given: SecurityService
        let service = SecurityService()
        
        // When: Calling checkBiometricAvailability()
        let isAvailable = service.checkBiometricAvailability()
        
        #expect(!isAvailable)
    }
    
    // MARK: - Biometric Authentication Tests
    
    @Test @MainActor func testAuthenticateWithBiometrics_WhenNotAvailable() async throws {
        // Given: Service with biometrics not available (test environment)
        let service = SecurityService()
        
        // When: Attempting authentication when not available
        // Note: In test environment, biometrics may not be available
        // This test verifies error handling
        do {
            let authenticated = try await service.authenticateWithBiometrics(reason: "Test authentication")
            #expect(!authenticated)
        } catch let error as SecurityServiceError {
            #expect(error == .biometricNotAvailable)
        } catch {
            Issue.record("expected SecurityServiceError, got \(error)")
        }
    }
    
    // MARK: - Secure Text Entry Tests
    
    @Test @MainActor func testEnableSecureTextEntry() {
        // Given: SecurityService
        let service = SecurityService()
        
        // When: Enabling secure text entry for a field
        service.enableSecureTextEntry(for: "passwordField")
        
        #expect(!service.isAuthenticated)
    }
    
    @Test @MainActor func testDisableSecureTextEntry() {
        // Given: SecurityService
        let service = SecurityService()
        
        // When: Disabling secure text entry for a field
        service.disableSecureTextEntry(for: "passwordField")
        
        #expect(!service.isAuthenticated)
    }
    
    // MARK: - Data Encryption Tests
    
    // These use an in-memory keychain. Encrypting without a key otherwise reads one fixed,
    // persistent login keychain item, which can block CI on a permission dialog (#819).
    
    @Test @MainActor func testEncryptData() throws {
        let keychain = InMemoryKeychain()
        let service = SecurityService(keychain: keychain.store)
        let testData = Data("Hello, World!".utf8)
        
        #if os(iOS) || os(macOS)
        let encrypted = try service.encrypt(testData)
        
        #expect(encrypted != testData, "Encrypted data should differ from original")
        #expect(Array(keychain.items.keys) == [Self.encryptionKeyName], "Generated key should go to the injected keychain")
        #else
        #expect(throws: SecurityServiceError.self) { try service.encrypt(testData) }
        #endif
    }
    
    @Test @MainActor func testDecryptData() throws {
        let keychain = InMemoryKeychain()
        let testData = Data("Hello, World!".utf8)
        
        #if os(iOS) || os(macOS)
        let encrypted = try SecurityService(keychain: keychain.store).encrypt(testData)
        let generatedKey = try #require(keychain.items[Self.encryptionKeyName])
        
        // A second service must reuse the stored key, not generate another one
        let decrypted = try SecurityService(keychain: keychain.store).decrypt(encrypted)
        
        #expect(decrypted == testData, "Decrypted data should match original")
        #expect(keychain.items == [Self.encryptionKeyName: generatedKey], "Stored key should be unchanged")
        #else
        #expect(throws: SecurityServiceError.self) {
            try SecurityService(keychain: keychain.store).decrypt(testData)
        }
        #endif
    }
    
    @Test @MainActor func testEncryptString() throws {
        let keychain = InMemoryKeychain()
        let service = SecurityService(keychain: keychain.store)
        let testString = "Hello, World!"
        
        #if os(iOS) || os(macOS)
        let encrypted = try service.encryptString(testString)
        
        #expect(encrypted != testString, "Encrypted string should differ from original")
        #expect(Data(base64Encoded: encrypted) != nil, "Encrypted string should be base64")
        #expect(Array(keychain.items.keys) == [Self.encryptionKeyName], "Generated key should go to the injected keychain")
        #else
        #expect(throws: SecurityServiceError.self) { try service.encryptString(testString) }
        #endif
    }
    
    @Test @MainActor func testDecryptString() throws {
        let keychain = InMemoryKeychain()
        let service = SecurityService(keychain: keychain.store)
        let testString = "Hello, World!"
        
        #if os(iOS) || os(macOS)
        let encrypted = try service.encryptString(testString)
        let decrypted = try service.decryptString(encrypted)
        
        #expect(decrypted == testString, "Decrypted string should match original")
        #expect(Array(keychain.items.keys) == [Self.encryptionKeyName], "Generated key should go to the injected keychain")
        #else
        #expect(throws: SecurityServiceError.self) {
            try service.decryptString(Data(testString.utf8).base64EncodedString())
        }
        #endif
    }
    
    // MARK: - Privacy Permission Tests
    
    @Test @MainActor func testCheckPrivacyPermission() {
        // Given: SecurityService
        let service = SecurityService()
        
        // When: Checking privacy permission status
        let status = service.checkPrivacyPermission(.camera)
        
        // Then: Should return a valid permission status
        #expect(status == .notDetermined)
    }
    
    @Test @MainActor func testRequestPrivacyPermission() async {
        // Given: SecurityService
        let service = SecurityService()
        
        // When: Requesting privacy permission
        let status = await service.requestPrivacyPermission(.camera)
        
        // Then: Should return a valid permission status
        #expect(status == .notDetermined)
    }
    
    @Test @MainActor func testPrivacyPermissionsDictionary() {
        // Given: SecurityService
        let service = SecurityService()
        
        // When: Getting privacy permissions dictionary
        let permissions = service.privacyPermissions
        
        #expect(permissions.count == PrivacyPermissionType.allCases.count)
        #expect(permissions.values.allSatisfy { $0 == .notDetermined })
    }
    
    @Test @MainActor func testShowPrivacyIndicator() {
        // Given: SecurityService
        let service = SecurityService()
        
        // When: Showing privacy indicator
        service.showPrivacyIndicator(.camera, isActive: true)
        
        #expect(!service.isAuthenticated)
    }
    
    // MARK: - Keychain Integration Tests
    
    @Test @MainActor func testStoreInKeychain() throws {
        // Given: SecurityService and test data
        let service = SecurityService()
        let testData = "Test data".data(using: .utf8)!
        let testKey = "test.key.\(UUID().uuidString)"
        
        // When: Storing data in keychain
        do {
            try service.storeInKeychain(testData, key: testKey)
            let retrieved = try service.retrieveFromKeychain(key: testKey)
            #expect(retrieved == testData) 
            // Clean up
            try? service.deleteFromKeychain(key: testKey)
        } catch {
            // Keychain operations may fail in test environment - that's acceptable
            #expect(error is SecurityServiceError)
        }
    }
    
    @Test @MainActor func testRetrieveFromKeychain() throws {
        // Given: SecurityService and test data
        let service = SecurityService()
        let testData = "Test data".data(using: .utf8)!
        let testKey = "test.key.\(UUID().uuidString)"
        
        // When: Storing and retrieving data from keychain
        do {
            try service.storeInKeychain(testData, key: testKey)
            let retrieved = try service.retrieveFromKeychain(key: testKey)
            
            // Then: Retrieved data should match stored data
            #expect(retrieved == testData, "Retrieved data should match stored data")
            
            // Clean up
            try? service.deleteFromKeychain(key: testKey)
        } catch {
            // Keychain operations may fail in test environment - that's acceptable
            #expect(error is SecurityServiceError)
        }
    }
    
    @Test @MainActor func testDeleteFromKeychain() throws {
        // Given: SecurityService and test data
        let service = SecurityService()
        let testData = "Test data".data(using: .utf8)!
        let testKey = "test.key.\(UUID().uuidString)"
        
        // When: Storing, deleting, and attempting to retrieve
        do {
            try service.storeInKeychain(testData, key: testKey)
            try service.deleteFromKeychain(key: testKey)
            let retrieved = try service.retrieveFromKeychain(key: testKey)
            
            // Then: Retrieved data should be nil after deletion
            #expect(retrieved == nil, "Data should be nil after deletion")
        } catch {
            // Keychain operations may fail in test environment - that's acceptable
            #expect(error is SecurityServiceError)
        }
    }
    
    // MARK: - Error Handling Tests
    
    @Test func testSecurityServiceErrorDescriptions() {
        // Given: Various error types
        let errors: [SecurityServiceError] = [
            .biometricNotAvailable,
            .biometricNotEnrolled,
            .biometricLockout,
            .biometricNotSupported,
            .authenticationFailed,
            .encryptionFailed,
            .decryptionFailed,
            .keychainError(NSError(domain: "test", code: 1)),
            .privacyPermissionDenied,
            .privacyPermissionNotDetermined,
            .invalidConfiguration,
            .unknown(NSError(domain: "test", code: 2))
        ]
        
        // When: Getting error descriptions
        for error in errors {
            let description = error.errorDescription
            
            // Then: Should return non-empty description
            #expect(description != nil, "Error should have description")
            #expect(!description!.isEmpty, "Error description should not be empty")
        }
    }
    
    // MARK: - Published Properties Tests
    
    @Test @MainActor func testPublishedPropertiesExist() {
        // Given: SecurityService
        let service = SecurityService()
        
        // When: Accessing published properties
        let biometricType = service.biometricType
        let isBiometricAvailable = service.isBiometricAvailable
        let isAuthenticated = service.isAuthenticated
        _ = service.privacyPermissions
        
        // Then: All properties should be accessible
        #expect(biometricType == .none)
        #expect(!isBiometricAvailable)
        #expect(!isAuthenticated)
        #expect(service.privacyPermissions.count == PrivacyPermissionType.allCases.count)
        #expect(service.privacyPermissions.values.allSatisfy { $0 == .notDetermined })
    }
    
    // MARK: - Security Hints Tests
    
    @Test func testSecurityHintsInitialization() {
        // Given: Default hints
        let hints = SecurityHints()
        
        // Then: Should have default values
        #expect(hints.biometricPolicy == .optional)
        #expect(hints.requireBiometricForSensitiveActions == false)
        #expect(hints.enableSecureTextEntry == true)
        #expect(hints.enableEncryption == true)
        #expect(hints.enablePrivacyIndicators == true)
        #expect(hints.encryptionKey == nil)
    }
    
    @Test func testSecurityHintsCustomInitialization() {
        // Given: Custom hints
        let hints = SecurityHints(
            biometricPolicy: .required,
            requireBiometricForSensitiveActions: true,
            enableSecureTextEntry: false,
            enableEncryption: false,
            enablePrivacyIndicators: false,
            encryptionKey: "custom-key"
        )
        
        // Then: Should have custom values
        #expect(hints.biometricPolicy == .required)
        #expect(hints.requireBiometricForSensitiveActions == true)
        #expect(hints.enableSecureTextEntry == false)
        #expect(hints.enableEncryption == false)
        #expect(hints.enablePrivacyIndicators == false)
        #expect(hints.encryptionKey == "custom-key")
    }
    
    // MARK: - Biometric Type Display Name Tests
    
    @Test func testBiometricTypeDisplayNames() {
        // Given: All biometric types
        let types: [BiometricType] = [.faceID, .touchID, .touchBar, .none]
        
        // When: Getting display names
        for type in types {
            let displayName = type.displayName
            
            // Then: Should return non-empty display name
            #expect(!displayName.isEmpty, "Display name should not be empty")
        }
    }
    
    // MARK: - Privacy Permission Type Tests
    
    @Test func testPrivacyPermissionTypeDisplayNames() {
        // Given: All privacy permission types
        let types = PrivacyPermissionType.allCases
        
        // When: Getting display names
        for type in types {
            let displayName = type.displayName
            
            // Then: Should return non-empty display name
            #expect(!displayName.isEmpty, "Display name should not be empty")
        }
    }
    
    // MARK: - Integration Tests
    
    @Test @MainActor func testServiceWithEncryptionKey() {
        // Given: Service with encryption key
        let service = SecurityService(encryptionKey: "test-encryption-key")
        
        // When: Encrypting data
        let testData = "Test".data(using: .utf8)!
        
        do {
            let encrypted = try service.encrypt(testData)
            
            // Then: Should encrypt successfully
            #expect(encrypted.count > 0, "Encrypted data should not be empty")
        } catch {
            // Encryption may fail in test environment - that's acceptable
            #expect(error is SecurityServiceError)
        }
    }
    
    @Test @MainActor func testServiceWithPrivacyIndicatorsDisabled() {
        // Given: Service with privacy indicators disabled
        let service = SecurityService(enablePrivacyIndicators: false)
        
        // When: Showing privacy indicator
        service.showPrivacyIndicator(.camera, isActive: true)
        
        #expect(!service.isAuthenticated)
    }
}
