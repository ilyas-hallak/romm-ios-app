import Testing
@testable import romm

struct SetupRepositoryErrorTests {

    @Test func unauthorizedMapsToInvalidCredentials() {
        let error = SetupRepositoryError.error(forTokenStatusCode: 401)
        #expect(error.errorDescription == "Invalid username or password")
    }

    @Test(arguments: [403, 404, 500, 503])
    func otherStatusCodesKeepTheirExistingMessage(statusCode: Int) {
        let error = SetupRepositoryError.error(forTokenStatusCode: statusCode)
        switch statusCode {
        case 403:
            #expect(error.errorDescription == "Invalid setup data")
        case 404:
            #expect(error.errorDescription == "Setup data not found")
        default:
            #expect(error.errorDescription == "Setup data not found")
        }
    }
}
