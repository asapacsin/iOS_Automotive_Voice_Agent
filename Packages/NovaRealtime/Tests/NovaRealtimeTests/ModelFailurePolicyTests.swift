import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
import NovaPorts
@testable import NovaRealtime

@Suite("T-046zl vendor policy")
struct ModelFailurePolicyTests {
    @Test("T-046zl §7 row 6: a transport error is offline only when the phone has no network; a timeout is slow; anything else is the server's")
    func transport() {
        #expect(ModelFailure.transport(URLError(.notConnectedToInternet)) == .offline)
        #expect(ModelFailure.transport(URLError(.dataNotAllowed)) == .offline)
        #expect(ModelFailure.transport(URLError(.timedOut)) == .tooSlow)
        #expect(ModelFailure.transport(URLError(.cannotFindHost)) == .serverError)
        #expect(ModelFailure.transport(NSError(domain: "x", code: 1)) == .serverError)
        #expect(ModelFailure.transport(URLError(.cancelled)).effect == .cooldown, "a cancelled send is not the user's fault")
    }
}
