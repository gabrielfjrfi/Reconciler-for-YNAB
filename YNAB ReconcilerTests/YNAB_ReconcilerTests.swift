import Foundation
import Networking
import Testing
import TransactionKit
@testable import YNAB_Reconciler

/// Start-date and caption rules from plans 001–001c, plus the fixture balance identity.
@MainActor
struct StartDateTests {
    /// In-memory stand-in for the Keychain.
    private final class MemoryCredentialStore: CredentialStore, @unchecked Sendable {
        private var values: [Credential: String] = [:]

        func save(_ value: String, for credential: Credential) throws {
            values[credential] = value
        }

        func value(for credential: Credential) throws -> String? {
            values[credential]
        }

        func remove(_ credential: Credential) throws {
            values[credential] = nil
        }
    }

    private let suiteName = "YNABReconcilerTests-\(UUID().uuidString)"

    private var defaults: UserDefaults {
        UserDefaults(suiteName: suiteName)!
    }

    private func makeModel() -> ReconcileViewModel {
        ReconcileViewModel(
            defaults: defaults,
            credentials: MemoryCredentialStore(),
            pushedLogStorage: MemoryPushedLogStorage()
        )
    }

    /// Same format as the caption, so the tests don't depend on the simulator's locale.
    private func formatted(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated).year())
    }

    private var monthStart: Date {
        ReconcileSettings.defaults().startDate
    }

    private var otherDate: Date {
        Calendar.current.date(byAdding: .day, value: 10, to: monthStart)!
    }

    // 1
    @Test func newModelStartsOnFirstOfMonth() {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = makeModel()
        let components = Calendar.current.dateComponents([.year, .month, .day], from: model.settings.startDate)
        let now = Calendar.current.dateComponents([.year, .month], from: Date())
        #expect(components.day == 1)
        #expect(components.year == now.year)
        #expect(components.month == now.month)
        #expect(!model.isStartDateCustom)
    }

    // 2
    @Test func legacyStoredStartDateIsRemovedAndIgnored() {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let legacy = Calendar.current.date(byAdding: .month, value: -2, to: monthStart)!
        defaults.set(legacy, forKey: "reconcileStartDate")

        let model = makeModel()

        #expect(defaults.object(forKey: "reconcileStartDate") == nil)
        #expect(Calendar.current.isDate(model.settings.startDate, inSameDayAs: monthStart))
        #expect(!model.isStartDateCustom)
    }

    // 3
    @Test func changingTheDateMakesItCustomUntilReset() {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = makeModel()

        model.settings.startDate = otherDate
        #expect(model.isStartDateCustom)

        model.useAutomaticStartDate()
        #expect(!model.isStartDateCustom)
        #expect(Calendar.current.isDate(model.settings.startDate, inSameDayAs: monthStart))
    }

    // 4
    @Test func savingSettingsDoesNotPersistTheStartDate() {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = makeModel()
        model.settings.startDate = otherDate
        #expect(model.saveSettings())

        let relaunched = makeModel()

        #expect(Calendar.current.isDate(relaunched.settings.startDate, inSameDayAs: monthStart))
        #expect(!relaunched.isStartDateCustom)
    }

    // 5
    @Test func emptyStateHasNoCaptionAndShowsDateOnTheCard() {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = makeModel()
        #expect(model.reconciliation == nil)
        #expect(model.startDateCaption == nil)
        #expect(model.openingDateLine == "From \(formatted(monthStart))")
    }

    @Test func cardDateLineFollowsSettingsInEmptyState() {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = makeModel()
        model.settings.startDate = otherDate
        #expect(model.openingDateLine == "From \(formatted(otherDate))")
        #expect(model.startDateCaption == nil)
    }

    // 6
    @Test func captionSaysReconciledOnceResultsAreInstalled() throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = makeModel()
        try model.installEdgeFixtures()
        #expect(model.reconciliation != nil)
        #expect(model.startDateCaption == "Reconciled from \(formatted(monthStart))")
    }

    // 7
    @Test func captionKeepsTheOldDateWhenSettingsChange() throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = makeModel()
        try model.installEdgeFixtures()

        model.settings.startDate = otherDate

        #expect(model.isStartDateCustom)
        #expect(model.startDateCaption == "Reconciled from \(formatted(monthStart))")
    }

    // 8
    @Test func failedRefreshDropsTheCaptionButKeepsResults() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }

        // Empty state: no tokens, so the refresh stops before fetching.
        let empty = makeModel()
        await empty.refresh()
        #expect(empty.startDateCaption == nil)
        #expect(empty.reconciledStartDate == nil)
        #expect(empty.statusMessage != nil)

        // Results on screen: they stay, the caption goes.
        let loaded = makeModel()
        try loaded.installEdgeFixtures()
        #expect(loaded.startDateCaption != nil)
        await loaded.refresh()
        #expect(loaded.reconciliation != nil)
        #expect(loaded.reconciledStartDate == nil)
        #expect(loaded.startDateCaption == nil)
        #expect(loaded.statusMessage != nil)
    }

    @Test func captionReturnsAfterTheNextSuccessfulRefresh() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = makeModel()
        try model.installEdgeFixtures()
        await model.refresh()
        #expect(model.startDateCaption == nil)

        try model.installEdgeFixtures()
        #expect(model.startDateCaption == "Reconciled from \(formatted(monthStart))")
    }

    // 9
    @Test func edgeFixturesSatisfyTheBalanceIdentity() throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = makeModel()
        try model.installEdgeFixtures()
        #expect(model.reconciliation?.totals.identityHolds == true)
        #expect(model.balanceWarning == nil)
    }
}

/// Links shown on the About screen (plan 004).
@MainActor
struct AppLinksTests {
    @Test func privacyAndSupportURLs() {
        #expect(AppLinks.privacy.absoluteString == "https://gabrielfjrfi.github.io/Reconciler-for-YNAB/privacy")
        #expect(AppLinks.support.absoluteString == "https://github.com/gabrielfjrfi/Reconciler-for-YNAB/issues")
    }
}

/// YNAB OAuth sign-in (plan 005) and staying signed in through the relay (plan 009).
@MainActor
struct YNABSignInTests {
    private final class MemoryCredentialStore: CredentialStore, @unchecked Sendable {
        private var values: [Credential: String] = [:]

        func save(_ value: String, for credential: Credential) throws {
            values[credential] = value
        }

        func value(for credential: Credential) throws -> String? {
            values[credential]
        }

        func remove(_ credential: Credential) throws {
            values[credential] = nil
        }
    }

    /// Records requests. YNAB requests get `ynabStatusCode`, or `ynabStatusForToken` when set;
    /// Up requests get an empty 200 page.
    private final class RecordingTransport: HTTPTransport, @unchecked Sendable {
        private let lock = NSLock()
        private var hosts: [String] = []
        private var tokens: [String] = []
        let ynabStatusCode: Int
        let ynabStatusForToken: (@Sendable (String) -> Int)?

        init(ynabStatusCode: Int, ynabStatusForToken: (@Sendable (String) -> Int)? = nil) {
            self.ynabStatusCode = ynabStatusCode
            self.ynabStatusForToken = ynabStatusForToken
        }

        var requestedHosts: [String] {
            lock.withLock { hosts }
        }

        /// The bearer tokens sent to YNAB, in order.
        var ynabTokens: [String] {
            lock.withLock { tokens }
        }

        func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            let host = request.url?.host() ?? ""
            let token = (request.value(forHTTPHeaderField: "Authorization") ?? "")
                .replacingOccurrences(of: "Bearer ", with: "")
            lock.withLock {
                hosts.append(host)
                if host == "api.ynab.com" { tokens.append(token) }
            }
            let ynabStatus = ynabStatusForToken?(token) ?? ynabStatusCode
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: host == "api.ynab.com" ? ynabStatus : 200,
                httpVersion: nil,
                headerFields: nil
            )!
            return (Data(#"{"data":[]}"#.utf8), response)
        }
    }

    private struct FakeAuthenticator: YNABAuthenticating {
        let result: Result<YNABTokens, YNABAuthError>

        func signIn() async throws -> YNABTokens {
            try result.get()
        }
    }

    /// Counts renewals. With `isHeld`, each renewal waits until `release()`.
    private final class FakeRelay: YNABTokenRelaying, @unchecked Sendable {
        private let lock = NSLock()
        private var calls: [String] = []
        private var isHeld: Bool
        private var waiters: [CheckedContinuation<Void, Never>] = []
        let result: Result<YNABTokens, YNABRelayError>

        init(result: Result<YNABTokens, YNABRelayError>, isHeld: Bool = false) {
            self.result = result
            self.isHeld = isHeld
        }

        /// The refresh tokens passed to `refresh`, in order.
        var refreshCalls: [String] {
            lock.withLock { calls }
        }

        func release() {
            let waiting = lock.withLock {
                isHeld = false
                defer { waiters = [] }
                return waiters
            }
            waiting.forEach { $0.resume() }
        }

        func exchange(code: String, codeVerifier: String) async throws(YNABRelayError) -> YNABTokens {
            try result.get()
        }

        func refresh(refreshToken: String) async throws(YNABRelayError) -> YNABTokens {
            lock.withLock { calls.append(refreshToken) }
            await withCheckedContinuation { continuation in
                let mustWait = lock.withLock {
                    if isHeld { waiters.append(continuation) }
                    return isHeld
                }
                if !mustWait { continuation.resume() }
            }
            return try result.get()
        }
    }

    /// Answers YNAB list requests for one token and rejects every other token.
    nonisolated private struct TokenCheckingYNABClient: YNABClientProtocol {
        struct NotUsed: Error {}
        let token: String
        let acceptedToken: String

        func fetchPlans() async throws -> [YNABPlanSummary] {
            guard token == acceptedToken else { throw NetworkError.invalidToken }
            return [YNABPlanSummary(id: "plan", name: "Plan", lastModifiedOn: nil)]
        }
        func fetchAccounts(planID: String) async throws -> [YNABAccountSummary] { throw NotUsed() }
        func fetchBalanceCents(planID: String, accountID: String) async throws -> Int { throw NotUsed() }
        func fetchTransactions(planID: String, accountID: String, since: LocalDate) async throws -> [YNABTransaction] {
            throw NotUsed()
        }
        func fetchCategories(planID: String) async throws -> YNABCategoryList { throw NotUsed() }
        func fetchCategoryBalances(planID: String, month: LocalDate) async throws -> [String: YNABCategoryBalance] { throw NotUsed() }
        func fetchPayees(planID: String) async throws -> [String] { throw NotUsed() }
        func createTransactions(planID: String, request: YNABCreateRequest) async throws -> YNABCreateResult {
            throw NotUsed()
        }
        func markCleared(planID: String, transactionIDs: [String]) async throws { throw NotUsed() }
    }

    private static let renewed = YNABTokens(
        accessToken: "new-access",
        refreshToken: "new-refresh",
        expiresAt: Date(timeIntervalSinceNow: 7200)
    )

    private let suiteName = "YNABSignInTests-\(UUID().uuidString)"

    private var defaults: UserDefaults {
        UserDefaults(suiteName: suiteName)!
    }

    private func makeModel(
        credentials: MemoryCredentialStore = MemoryCredentialStore(),
        transport: any HTTPTransport = RecordingTransport(ynabStatusCode: 500),
        authenticator: any YNABAuthenticating = FakeAuthenticator(result: .failure(.failed)),
        relay: any YNABTokenRelaying = FakeRelay(result: .failure(.unavailable)),
        pushedLogStorage: any PushedLogStorage = MemoryPushedLogStorage(),
        makeYNABClient: (@Sendable (String) -> any YNABClientProtocol)? = nil,
        fixtureRefresh: (@MainActor () -> Void)? = nil
    ) -> ReconcileViewModel {
        ReconcileViewModel(
            defaults: defaults,
            credentials: credentials,
            pushedLogStorage: pushedLogStorage,
            transport: transport,
            authenticator: authenticator,
            tokenRelay: relay,
            confirmOwner: { true },
            makeYNABClient: makeYNABClient,
            fixtureRefresh: fixtureRefresh
        )
    }

    /// Credentials for a renewable session whose access token expired a minute ago.
    private func expiredRenewableSession() throws -> MemoryCredentialStore {
        defaults.set(Date(timeIntervalSinceNow: -60), forKey: "ynabTokenExpiresAt")
        let credentials = MemoryCredentialStore()
        try credentials.save("old-access", for: .ynabToken)
        try credentials.save("old-refresh", for: .ynabRefreshToken)
        return credentials
    }

    /// A model with both tokens, plan and account, ready for a real refresh.
    private func configure(_ model: ReconcileViewModel) {
        model.upToken = "up-placeholder"
        model.ynabToken = "ynab-placeholder"
        model.settings.ynabPlanID = "plan"
        model.settings.ynabAccountID = "account"
    }

    // MARK: Authorize URL

    // Criterion 1
    @Test func authorizeURLHasCodeGrantPKCEParametersAndNoScope() throws {
        let url = YNABAuthenticator.authorizeURL(
            clientID: OAuthConfig.ynabClientID,
            redirectURI: OAuthConfig.ynabRedirectURI,
            state: "abc123",
            codeChallenge: "challenge-xyz"
        )
        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        let items = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value) })

        #expect(components.scheme == "https")
        #expect(components.host == "app.ynab.com")
        #expect(components.path == "/oauth/authorize")
        #expect(items["client_id"] == OAuthConfig.ynabClientID)
        #expect(items["redirect_uri"] == "reconciler-oauth://ynab-callback")
        #expect(items["response_type"] == "code")
        #expect(items["code_challenge"] == "challenge-xyz")
        #expect(items["code_challenge_method"] == "S256")
        #expect(items["state"] == "abc123")
        #expect(!url.absoluteString.contains("response_type=token"))
        #expect(items["scope"] == nil)
        #expect(url.absoluteString.contains("redirect_uri=reconciler-oauth%3A%2F%2Fynab-callback"))
    }

    @Test func eachSignInUsesANewState() {
        let first = YNABAuthenticator.makeState()
        #expect(!first.isEmpty)
        #expect(first != YNABAuthenticator.makeState())
    }

    // Criterion 2
    @Test func codeChallengeMatchesRFC7636AppendixB() {
        #expect(
            YNABAuthenticator.codeChallenge(for: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")
                == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM"
        )
    }

    @Test func codeVerifierIs43Base64URLCharactersAndNewEachTime() {
        let verifier = YNABAuthenticator.makeCodeVerifier()
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")
        #expect(verifier.count == 43)
        #expect(verifier.unicodeScalars.allSatisfy(allowed.contains))
        #expect(verifier != YNABAuthenticator.makeCodeVerifier())
    }

    // MARK: Callback query

    @Test func callbackWithMatchingStateGivesTheCode() throws {
        let url = URL(string: "reconciler-oauth://ynab-callback?code=abc-123&state=s1")!
        #expect(try YNABAuthenticator.parseCallback(url, expectedState: "s1") == "abc-123")
    }

    @Test func callbackWithAnotherStateIsRejected() {
        let url = URL(string: "reconciler-oauth://ynab-callback?code=abc&state=other")!
        #expect(throws: YNABAuthError.stateMismatch) {
            try YNABAuthenticator.parseCallback(url, expectedState: "s1")
        }
    }

    @Test func callbackWithAccessDeniedIsRejected() {
        let url = URL(string: "reconciler-oauth://ynab-callback?error=access_denied&state=s1")!
        #expect(throws: YNABAuthError.denied("access_denied")) {
            try YNABAuthenticator.parseCallback(url, expectedState: "s1")
        }
    }

    @Test func callbackWithoutACodeIsRejected() {
        for url in [
            URL(string: "reconciler-oauth://ynab-callback?state=s1")!,
            URL(string: "reconciler-oauth://ynab-callback?code=&state=s1")!,
            // The implicit grant's fragment is no longer read.
            URL(string: "reconciler-oauth://ynab-callback?state=s1#code=abc")!
        ] {
            #expect(throws: YNABAuthError.invalidCallback) {
                try YNABAuthenticator.parseCallback(url, expectedState: "s1")
            }
        }
    }

    // MARK: State and storage

    @Test func stateIsSignedInBeforeExpiryAndExpiredAfter() {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = makeModel()
        #expect(model.ynabSignInState == .signedOut)

        let future = Date(timeIntervalSinceNow: 3600)
        defaults.set(future, forKey: "ynabTokenExpiresAt")
        let credentials = MemoryCredentialStore()
        try? credentials.save("tok", for: .ynabToken)
        #expect(makeModel(credentials: credentials).ynabSignInState == .signedIn(expiresAt: future))

        defaults.set(Date(timeIntervalSinceNow: -1), forKey: "ynabTokenExpiresAt")
        #expect(makeModel(credentials: credentials).ynabSignInState == .expired)
    }

    // Criterion 3
    @Test func signInSavesBothTokensAndExpiry() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let credentials = MemoryCredentialStore()
        let expiry = Date(timeIntervalSinceNow: 7200)
        let model = makeModel(
            credentials: credentials,
            authenticator: FakeAuthenticator(result: .success(YNABTokens(
                accessToken: "tok",
                refreshToken: "refresh",
                expiresAt: expiry
            )))
        )
        model.statusMessage = "Old message"

        await model.signInToYNAB()

        #expect(try credentials.value(for: .ynabToken) == "tok")
        #expect(try credentials.value(for: .ynabRefreshToken) == "refresh")
        #expect(defaults.object(forKey: "ynabTokenExpiresAt") as? Date == expiry)
        #expect(defaults.dictionaryRepresentation().values.contains { $0 as? String == "refresh" } == false)
        #expect(model.hasYNABRefreshToken)
        #expect(model.ynabSignInState == .signedIn(expiresAt: expiry))
        #expect(model.statusMessage == nil)
    }

    @Test func cancelledSignInIsSilentAndOtherFailuresSayTryAgain() async {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let cancelled = makeModel(authenticator: FakeAuthenticator(result: .failure(.cancelled)))
        await cancelled.signInToYNAB()
        #expect(cancelled.statusMessage == nil)
        #expect(cancelled.ynabSignInState == .signedOut)

        let mismatch = makeModel(authenticator: FakeAuthenticator(result: .failure(.stateMismatch)))
        await mismatch.signInToYNAB()
        #expect(mismatch.statusMessage == "YNAB sign-in didn't complete. Try again.")
        #expect(mismatch.ynabSignInState == .signedOut)
    }

    // Criterion 8
    @Test func signOutRemovesBothTokensAndExpiryAndKeepsIDs() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let credentials = MemoryCredentialStore()
        let model = makeModel(
            credentials: credentials,
            authenticator: FakeAuthenticator(result: .success(YNABTokens(
                accessToken: "tok",
                refreshToken: "refresh",
                expiresAt: Date(timeIntervalSinceNow: 7200)
            )))
        )
        model.settings.ynabPlanID = "plan"
        model.settings.ynabAccountID = "account"
        #expect(model.saveSettings())
        await model.signInToYNAB()

        model.signOutOfYNAB()

        #expect(try credentials.value(for: .ynabToken) == nil)
        #expect(try credentials.value(for: .ynabRefreshToken) == nil)
        #expect(defaults.object(forKey: "ynabTokenExpiresAt") == nil)
        #expect(model.ynabSignInState == .signedOut)
        #expect(!model.hasYNABRefreshToken)
        let relaunched = makeModel(credentials: credentials)
        #expect(relaunched.settings.ynabPlanID == "plan")
        #expect(relaunched.settings.ynabAccountID == "account")
    }

    @Test func personalAccessTokenIsSignedInWithNoExpiry() throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(Date(timeIntervalSinceNow: -60), forKey: "ynabTokenExpiresAt")
        let credentials = MemoryCredentialStore()
        try credentials.save("expired-oauth", for: .ynabToken)
        let model = makeModel(credentials: credentials)
        #expect(model.ynabSignInState == .expired)

        model.ynabToken = "personal-token"
        #expect(model.saveSettings())

        #expect(model.ynabSignInState == .signedIn(expiresAt: nil))
        #expect(defaults.object(forKey: "ynabTokenExpiresAt") == nil)
    }

    // MARK: Refresh

    @Test func refreshWithAnExpiredSessionMakesNoRequest() async {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(Date(timeIntervalSinceNow: -60), forKey: "ynabTokenExpiresAt")
        let transport = RecordingTransport(ynabStatusCode: 500)
        let model = makeModel(transport: transport)
        configure(model)
        #expect(model.ynabSignInState == .expired)

        await model.refresh()

        #expect(transport.requestedHosts.isEmpty)
        #expect(model.statusMessage == "Sign in to YNAB to continue.")
    }

    @Test func refreshWhenSignedOutMakesNoRequest() async {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let transport = RecordingTransport(ynabStatusCode: 500)
        let model = makeModel(transport: transport)
        configure(model)
        model.ynabToken = ""

        await model.refresh()

        #expect(transport.requestedHosts.isEmpty)
        #expect(model.statusMessage == "Sign in to YNAB to continue.")
    }

    @Test func invalidTokenFromYNABExpiresTheSession() async {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(Date(timeIntervalSinceNow: 3600), forKey: "ynabTokenExpiresAt")
        let transport = RecordingTransport(ynabStatusCode: 401)
        let model = makeModel(transport: transport)
        configure(model)
        #expect(model.ynabSignInState == .signedIn(expiresAt: defaults.object(forKey: "ynabTokenExpiresAt") as? Date))

        await model.refresh()

        #expect(transport.requestedHosts.contains("api.ynab.com"))
        #expect(model.ynabSignInState == .expired)
        #expect(model.statusMessage == "Sign in to YNAB to continue.")
    }

    // MARK: Staying signed in (plan 009)

    @Test func refreshTokenKeepsAnExpiredSessionSignedIn() throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let credentials = try expiredRenewableSession()
        let model = makeModel(credentials: credentials)
        guard case .signedIn = model.ynabSignInState else {
            Issue.record("Expected signed in, got \(model.ynabSignInState)")
            return
        }
        #expect(model.hasYNABRefreshToken)
    }

    // Criterion 4
    @Test func expiredTokenIsRenewedBeforeRefreshWithNoSignInPrompt() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let credentials = try expiredRenewableSession()
        let relay = FakeRelay(result: .success(Self.renewed))
        var refreshed = false
        let model = makeModel(credentials: credentials, relay: relay, fixtureRefresh: { refreshed = true })

        await model.refresh()

        #expect(refreshed)
        #expect(relay.refreshCalls == ["old-refresh"])
        #expect(model.statusMessage == nil)
        #expect(try credentials.value(for: .ynabToken) == "new-access")
        #expect(try credentials.value(for: .ynabRefreshToken) == "new-refresh")
        #expect(defaults.object(forKey: "ynabTokenExpiresAt") as? Date == Self.renewed.expiresAt)
        #expect(model.ynabSignInState == .signedIn(expiresAt: Self.renewed.expiresAt))
    }

    @Test func realRefreshSendsTheRenewedTokenToYNAB() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let credentials = try expiredRenewableSession()
        let relay = FakeRelay(result: .success(Self.renewed))
        // 404 ends the refresh without retries, after YNAB has seen the token.
        let transport = RecordingTransport(ynabStatusCode: 404)
        let model = makeModel(credentials: credentials, transport: transport, relay: relay)
        model.upToken = "up-placeholder"
        model.settings.ynabPlanID = "plan"
        model.settings.ynabAccountID = "account"

        await model.refresh()

        #expect(relay.refreshCalls.count == 1)
        #expect(!transport.ynabTokens.isEmpty)
        #expect(transport.ynabTokens.allSatisfy { $0 == "new-access" })
    }

    @Test func tokenWithMoreThanAMinuteLeftIsNotRenewed() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let credentials = try expiredRenewableSession()
        defaults.set(Date(timeIntervalSinceNow: 600), forKey: "ynabTokenExpiresAt")
        let relay = FakeRelay(result: .success(Self.renewed))
        let model = makeModel(credentials: credentials, relay: relay, fixtureRefresh: {})

        await model.refresh()

        #expect(relay.refreshCalls.isEmpty)
        #expect(model.ynabToken == "old-access")
    }

    @Test func tokenWithUnderAMinuteLeftIsRenewed() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let credentials = try expiredRenewableSession()
        defaults.set(Date(timeIntervalSinceNow: 30), forKey: "ynabTokenExpiresAt")
        let relay = FakeRelay(result: .success(Self.renewed))
        let model = makeModel(credentials: credentials, relay: relay, fixtureRefresh: {})

        await model.refresh()

        #expect(relay.refreshCalls.count == 1)
        #expect(model.ynabToken == "new-access")
    }

    // Criterion 5
    @Test func rejectedRenewalRemovesTheRefreshTokenAndAsksToSignIn() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let credentials = try expiredRenewableSession()
        var refreshed = false
        let model = makeModel(
            credentials: credentials,
            relay: FakeRelay(result: .failure(.rejected)),
            fixtureRefresh: { refreshed = true }
        )

        await model.refresh()

        #expect(!refreshed)
        #expect(try credentials.value(for: .ynabRefreshToken) == nil)
        #expect(!model.hasYNABRefreshToken)
        #expect(model.ynabSignInState == .expired)
        #expect(model.statusMessage == "Sign in to YNAB to continue.")
        #expect(model.statusMessage == ReconcileViewModel.signInRequiredMessage)
    }

    // Criterion 6
    @Test func unavailableRelayKeepsTheRefreshToken() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let credentials = try expiredRenewableSession()
        let model = makeModel(credentials: credentials, relay: FakeRelay(result: .failure(.unavailable)), fixtureRefresh: {})

        await model.refresh()

        #expect(try credentials.value(for: .ynabRefreshToken) == "old-refresh")
        #expect(try credentials.value(for: .ynabToken) == "old-access")
        #expect(model.hasYNABRefreshToken)
        #expect(model.statusMessage == "Couldn't renew the YNAB sign-in. Check your connection and try again.")
    }

    // Criterion 7
    @Test func overlappingCallsShareOneRenewal() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let credentials = try expiredRenewableSession()
        let relay = FakeRelay(result: .success(Self.renewed), isHeld: true)
        let model = makeModel(
            credentials: credentials,
            relay: relay,
            makeYNABClient: { TokenCheckingYNABClient(token: $0, acceptedToken: "new-access") }
        )

        let first = Task { try await model.pickerOptions(for: .ynabPlan) }
        let second = Task { try await model.pickerOptions(for: .ynabPlan) }
        // Let both calls reach the point where they wait for a token.
        while relay.refreshCalls.isEmpty { await Task.yield() }
        for _ in 0..<50 { await Task.yield() }
        relay.release()

        #expect(try await first.value.map(\.id) == ["plan"])
        #expect(try await second.value.map(\.id) == ["plan"])
        #expect(relay.refreshCalls.count == 1)
    }

    // Criterion 9
    @Test func sessionWithoutARefreshTokenBehavesAsBefore() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(Date(timeIntervalSinceNow: -60), forKey: "ynabTokenExpiresAt")
        let credentials = MemoryCredentialStore()
        try credentials.save("old-access", for: .ynabToken)
        let relay = FakeRelay(result: .success(Self.renewed))
        let transport = RecordingTransport(ynabStatusCode: 401)
        let model = makeModel(credentials: credentials, transport: transport, relay: relay)
        configure(model)
        model.ynabToken = "old-access"
        #expect(model.ynabSignInState == .expired)

        await model.refresh()
        #expect(model.statusMessage == "Sign in to YNAB to continue.")

        // A pasted token with no expiry is used as it is; a 401 still asks to sign in.
        model.ynabToken = "personal-token"
        #expect(model.saveSettings())
        #expect(model.ynabSignInState == .signedIn(expiresAt: nil))
        await model.refresh()

        #expect(relay.refreshCalls.isEmpty)
        #expect(transport.ynabTokens.allSatisfy { $0 == "personal-token" })
        #expect(model.ynabSignInState == .expired)
        #expect(model.statusMessage == "Sign in to YNAB to continue.")
    }

    @Test func unauthorizedYNABRequestRenewsOnceAndRetries() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        // The access token has not expired yet, but YNAB rejects it.
        let credentials = try expiredRenewableSession()
        defaults.set(Date(timeIntervalSinceNow: 3600), forKey: "ynabTokenExpiresAt")
        let relay = FakeRelay(result: .success(Self.renewed))
        let model = makeModel(
            credentials: credentials,
            relay: relay,
            makeYNABClient: { TokenCheckingYNABClient(token: $0, acceptedToken: "new-access") }
        )

        let options = try await model.pickerOptions(for: .ynabPlan)

        #expect(options.map(\.id) == ["plan"])
        #expect(relay.refreshCalls.count == 1)
        #expect(try credentials.value(for: .ynabToken) == "new-access")
    }

    @Test func unauthorizedRefreshRenewsOnceAndRetries() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let credentials = try expiredRenewableSession()
        defaults.set(Date(timeIntervalSinceNow: 3600), forKey: "ynabTokenExpiresAt")
        let relay = FakeRelay(result: .success(Self.renewed))
        // The old token gets 401; the renewed one reaches YNAB and gets 404, ending the refresh.
        let transport = RecordingTransport(ynabStatusCode: 404) { $0 == "old-access" ? 401 : 404 }
        let model = makeModel(credentials: credentials, transport: transport, relay: relay)
        model.upToken = "up-placeholder"
        model.settings.ynabPlanID = "plan"
        model.settings.ynabAccountID = "account"

        await model.refresh()

        #expect(relay.refreshCalls.count == 1)
        #expect(transport.ynabTokens.contains("old-access"))
        #expect(transport.ynabTokens.contains("new-access"))
        #expect(model.statusMessage == "The YNAB plan or account could not be found. Check Settings.")
        #expect(model.hasYNABRefreshToken)
    }

    @Test func secondUnauthorizedAfterRenewalAsksToSignIn() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let credentials = try expiredRenewableSession()
        defaults.set(Date(timeIntervalSinceNow: 3600), forKey: "ynabTokenExpiresAt")
        let relay = FakeRelay(result: .success(Self.renewed))
        let model = makeModel(
            credentials: credentials,
            relay: relay,
            makeYNABClient: { TokenCheckingYNABClient(token: $0, acceptedToken: "never") }
        )

        await #expect(throws: SetupError(message: "Sign in to YNAB to continue.", isRetryable: false)) {
            try await model.pickerOptions(for: .ynabPlan)
        }
        #expect(relay.refreshCalls.count == 1)
        #expect(model.ynabSignInState == .expired)
    }

    @Test func unauthorizedSendIsNotRetriedAndLeavesThePushedLogAlone() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let credentials = try expiredRenewableSession()
        defaults.set(Date(timeIntervalSinceNow: 3600), forKey: "ynabTokenExpiresAt")
        let relay = FakeRelay(result: .success(Self.renewed))
        let transport = RecordingTransport(ynabStatusCode: 401)
        let pushedLog = MemoryPushedLogStorage()
        let model = makeModel(credentials: credentials, transport: transport, relay: relay, pushedLogStorage: pushedLog)
        model.installSampleData()
        let row = try #require(model.actionGroups.flatMap(\.rows).first { $0.isSendable })
        let category = try #require(model.categories.flatMap(\.categories).first)
        model.setCategory(category, for: row)
        model.prepareReview()
        #expect(model.review != nil)
        #expect(!model.settings.dryRun)

        await model.confirmSend()

        // The entries and, unless they failed first, what the categories have left: once each.
        #expect((1...2).contains(transport.ynabTokens.count))
        #expect(transport.ynabTokens.allSatisfy { $0 == "old-access" })
        #expect(relay.refreshCalls.isEmpty)
        #expect(model.sendResultMessage == "YNAB sign-in needed renewing. Nothing was sent. Try again.")
        #expect(model.pushedLog.isEmpty)
        // The next attempt renews first.
        guard case .signedIn = model.ynabSignInState else {
            Issue.record("A renewable session should stay signed in")
            return
        }
        #expect(model.ynabTokenExpiresAt == .distantPast)
    }

    // MARK: Relay client

    /// Answers every request with one status and body, and records the request.
    private final class StubTransport: HTTPTransport, @unchecked Sendable {
        private let lock = NSLock()
        private var requests: [URLRequest] = []
        let statusCode: Int
        let body: String

        init(statusCode: Int, body: String = "{}") {
            self.statusCode = statusCode
            self.body = body
        }

        var lastRequest: URLRequest? {
            lock.withLock { requests.last }
        }

        func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            lock.withLock { requests.append(request) }
            let response = HTTPURLResponse(url: request.url!, statusCode: statusCode, httpVersion: nil, headerFields: nil)!
            return (Data(body.utf8), response)
        }
    }

    private struct FailingTransport: HTTPTransport {
        func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            throw URLError(.notConnectedToInternet)
        }
    }

    @Test func relayPostsJSONAndReadsTokens() async throws {
        let transport = StubTransport(
            statusCode: 200,
            body: #"{"access_token":"a","refresh_token":"r","expires_in":7200}"#
        )
        let relay = YNABTokenRelay(baseURL: URL(string: "https://relay.example")!, transport: transport)
        let before = Date()

        let tokens = try await relay.refresh(refreshToken: "r0")

        #expect(tokens.accessToken == "a")
        #expect(tokens.refreshToken == "r")
        #expect(tokens.expiresAt >= before.addingTimeInterval(7200))
        let request = try #require(transport.lastRequest)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.absoluteString == "https://relay.example/refresh")
        let body = try JSONDecoder().decode([String: String].self, from: try #require(request.httpBody))
        #expect(body == ["refresh_token": "r0"])

        _ = try await relay.exchange(code: "c", codeVerifier: "v")
        let exchange = try #require(transport.lastRequest)
        #expect(exchange.url?.absoluteString == "https://relay.example/token")
        let exchangeBody = try JSONDecoder().decode([String: String].self, from: try #require(exchange.httpBody))
        #expect(exchangeBody == ["code": "c", "code_verifier": "v"])
    }

    @Test func relayMapsFailures() async {
        let base = URL(string: "https://relay.example")!
        for status in [400, 401] {
            let relay = YNABTokenRelay(baseURL: base, transport: StubTransport(statusCode: status))
            await #expect(throws: YNABRelayError.rejected) { try await relay.refresh(refreshToken: "r") }
        }
        for status in [403, 500, 502] {
            let relay = YNABTokenRelay(baseURL: base, transport: StubTransport(statusCode: status))
            await #expect(throws: YNABRelayError.unavailable) { try await relay.refresh(refreshToken: "r") }
        }
        for body in [
            "not json",
            #"{"access_token":"","refresh_token":"r","expires_in":7200}"#,
            #"{"access_token":"a","expires_in":7200}"#,
            #"{"access_token":"a","refresh_token":"r","expires_in":0}"#
        ] {
            let relay = YNABTokenRelay(baseURL: base, transport: StubTransport(statusCode: 200, body: body))
            await #expect(throws: YNABRelayError.unavailable) { try await relay.refresh(refreshToken: "r") }
        }
        let offline = YNABTokenRelay(baseURL: base, transport: FailingTransport())
        await #expect(throws: YNABRelayError.unavailable) { try await offline.exchange(code: "c", codeVerifier: "v") }
    }
}

/// Guided setup (plan 006).
@MainActor
struct GuidedSetupTests {
    private final class MemoryCredentialStore: CredentialStore, @unchecked Sendable {
        private var values: [Credential: String] = [:]

        func save(_ value: String, for credential: Credential) throws {
            values[credential] = value
        }

        func value(for credential: Credential) throws -> String? {
            values[credential]
        }

        func remove(_ credential: Credential) throws {
            values[credential] = nil
        }
    }

    private struct NotUsed: Error {}

    nonisolated private struct FakeUpClient: UpClientProtocol {
        let token: String
        var accounts: [UpAccountSummary] = []

        func ping() async throws {
            guard token == "up:yeah:good" else { throw NetworkError.invalidToken }
        }

        func fetchAccounts() async throws -> [UpAccountSummary] { accounts }
        func fetchBalanceCents(accountID: String?) async throws -> Int { throw NotUsed() }
        func fetchTransactions(
            since: LocalDate,
            timeZone: TimeZone,
            accountID: String?,
            progress: (@concurrent @Sendable (UpFetchProgress) async -> Void)?
        ) async throws -> [UpTransaction] {
            throw NotUsed()
        }
    }

    nonisolated private struct FakeYNABClient: YNABClientProtocol {
        var plans: [YNABPlanSummary] = []

        func fetchPlans() async throws -> [YNABPlanSummary] { plans }
        func fetchAccounts(planID: String) async throws -> [YNABAccountSummary] { [] }
        func fetchBalanceCents(planID: String, accountID: String) async throws -> Int { throw NotUsed() }
        func fetchTransactions(planID: String, accountID: String, since: LocalDate) async throws -> [YNABTransaction] {
            throw NotUsed()
        }
        func fetchCategories(planID: String) async throws -> YNABCategoryList { throw NotUsed() }
        func fetchCategoryBalances(planID: String, month: LocalDate) async throws -> [String: YNABCategoryBalance] { throw NotUsed() }
        func fetchPayees(planID: String) async throws -> [String] { throw NotUsed() }
        func createTransactions(planID: String, request: YNABCreateRequest) async throws -> YNABCreateResult {
            throw NotUsed()
        }
        func markCleared(planID: String, transactionIDs: [String]) async throws { throw NotUsed() }
    }

    private let suiteName = "GuidedSetupTests-\(UUID().uuidString)"

    private var defaults: UserDefaults {
        UserDefaults(suiteName: suiteName)!
    }

    private func makeModel(
        credentials: MemoryCredentialStore = MemoryCredentialStore(),
        upAccounts: [UpAccountSummary] = [],
        plans: [YNABPlanSummary] = []
    ) -> ReconcileViewModel {
        ReconcileViewModel(
            defaults: defaults,
            credentials: credentials,
            pushedLogStorage: MemoryPushedLogStorage(),
            makeUpClient: { FakeUpClient(token: $0, accounts: upAccounts) },
            makeYNABClient: { _ in FakeYNABClient(plans: plans) }
        )
    }

    private func option(_ id: String, type: String? = nil) -> PickerOption {
        PickerOption(id: id, name: "Name \(id)", balanceCents: 0, upAccountType: type)
    }

    // MARK: needsSetup

    @Test func freshInstallNeedsSetupAndStartsOnWelcome() {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = makeModel()
        #expect(model.needsSetup)
        #expect(model.setupResumeStep == .welcome)
    }

    @Test func needsSetupUntilTokensPlanAndAccountAreSet() {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = makeModel()
        model.upToken = "up:yeah:good"
        #expect(model.needsSetup)
        model.ynabToken = "ynab"
        #expect(model.needsSetup)
        model.select(option("plan"), for: .ynabPlan)
        #expect(model.needsSetup)
        model.select(option("account"), for: .ynabAccount)
        #expect(!model.needsSetup)
    }

    @Test func expiredYNABSessionDoesNotReopenSetup() throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(Date(timeIntervalSinceNow: -60), forKey: "ynabTokenExpiresAt")
        defaults.set("plan", forKey: "ynabPlanID")
        defaults.set("account", forKey: "ynabAccountID")
        let credentials = MemoryCredentialStore()
        try credentials.save("up:yeah:good", for: .upToken)
        try credentials.save("ynab", for: .ynabToken)
        let model = makeModel(credentials: credentials)
        #expect(model.ynabSignInState == .expired)
        #expect(!model.needsSetup)
    }

    // MARK: Resume step

    @Test func resumeStepFollowsSavedProgressAcrossRelaunches() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let credentials = MemoryCredentialStore()
        let model = makeModel(credentials: credentials)

        model.completeSetupWelcome()
        #expect(makeModel(credentials: credentials).setupResumeStep == .up)

        try await model.verifyAndSaveUpToken("up:yeah:good")
        #expect(makeModel(credentials: credentials).setupResumeStep == .ynab)

        defaults.set(Date(timeIntervalSinceNow: 7200), forKey: "ynabTokenExpiresAt")
        try credentials.save("ynab", for: .ynabToken)
        #expect(makeModel(credentials: credentials).setupResumeStep == .ynabPlan)

        model.select(option("plan"), for: .ynabPlan)
        // Quitting here, at step 5, resumes at step 5.
        #expect(makeModel(credentials: credentials).setupResumeStep == .ynabAccount)

        model.select(option("account"), for: .ynabAccount)
        #expect(makeModel(credentials: credentials).setupResumeStep == .upAccount)

        model.select(option(PickerOption.allUpAccountsID), for: .upAccount)
        let relaunched = makeModel(credentials: credentials)
        #expect(relaunched.setupResumeStep == .done)
        #expect(relaunched.settings.upAccountID.isEmpty)
        #expect(relaunched.selectedOptionID(for: .upAccount) == PickerOption.allUpAccountsID)
    }

    @Test func quittingAtTheUpAccountStepStillOpensSetup() throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let credentials = MemoryCredentialStore()
        try credentials.save("up:yeah:good", for: .upToken)
        try credentials.save("ynab", for: .ynabToken)
        let model = makeModel(credentials: credentials)
        model.completeSetupWelcome()
        model.select(option("plan"), for: .ynabPlan)
        model.select(option("account"), for: .ynabAccount)

        let relaunched = makeModel(credentials: credentials)
        #expect(!relaunched.needsSetup)
        #expect(relaunched.showsSetupAtLaunch)
        #expect(relaunched.setupResumeStep == .upAccount)

        relaunched.select(option(PickerOption.allUpAccountsID), for: .upAccount)
        #expect(!makeModel(credentials: credentials).showsSetupAtLaunch)
    }

    @Test func idsFromBeforeGuidedSetupGoStraightToTheTabs() throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set("plan", forKey: "ynabPlanID")
        defaults.set("account", forKey: "ynabAccountID")
        let credentials = MemoryCredentialStore()
        try credentials.save("up:yeah:good", for: .upToken)
        try credentials.save("ynab", for: .ynabToken)
        #expect(!makeModel(credentials: credentials).showsSetupAtLaunch)
    }

    // MARK: Up token

    @Test func rejectedUpTokenIsNotSaved() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let credentials = MemoryCredentialStore()
        let model = makeModel(credentials: credentials)

        await #expect(throws: SetupError(message: "Up didn't accept that token.", isRetryable: false)) {
            try await model.verifyAndSaveUpToken("up:yeah:bad")
        }
        #expect(try credentials.value(for: .upToken) == nil)
        #expect(model.upToken.isEmpty)

        try await model.verifyAndSaveUpToken(" up:yeah:good ")
        #expect(try credentials.value(for: .upToken) == "up:yeah:good")
    }

    // MARK: Selections

    @Test func changingThePlanClearsTheYNABAccount() {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = makeModel()
        model.select(option("plan-a"), for: .ynabPlan)
        model.select(option("account"), for: .ynabAccount)

        model.select(option("plan-a"), for: .ynabPlan)
        #expect(model.settings.ynabAccountID == "account")

        model.select(option("plan-b"), for: .ynabPlan)
        #expect(model.settings.ynabAccountID.isEmpty)
        #expect(model.selectionDisplayName(for: .ynabAccount) == "Not selected")
        #expect(makeModel().settings.ynabAccountID.isEmpty)
        #expect(makeModel().settings.ynabPlanID == "plan-b")
    }

    @Test func settingsShowNamesAndNeverRawIDs() {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set("legacy-plan-id", forKey: "ynabPlanID")
        let model = makeModel()
        #expect(model.selectionDisplayName(for: .ynabPlan) == "Selected")
        #expect(model.selectionDisplayName(for: .upAccount) == "All accounts")

        model.select(PickerOption(id: "p", name: "Household", balanceCents: nil), for: .ynabPlan)
        model.select(PickerOption(id: "u", name: "Spending", balanceCents: 10), for: .upAccount)
        let relaunched = makeModel()
        #expect(relaunched.selectionDisplayName(for: .ynabPlan) == "Household")
        #expect(relaunched.selectionDisplayName(for: .upAccount) == "Spending")
    }

    @Test func singleOptionsArePreselected() {
        let kind = ReconcileViewModel.self
        #expect(kind.singleOptionID(for: .ynabPlan, in: [option("only")]) == "only")
        #expect(kind.singleOptionID(for: .ynabPlan, in: [option("a"), option("b")]) == nil)
        #expect(kind.singleOptionID(for: .ynabAccount, in: [option("only")]) == nil)

        let all = option(PickerOption.allUpAccountsID)
        #expect(kind.singleOptionID(
            for: .upAccount,
            in: [all, option("spend", type: "TRANSACTIONAL"), option("save", type: "SAVER")]
        ) == "spend")
        #expect(kind.singleOptionID(
            for: .upAccount,
            in: [all, option("one", type: "TRANSACTIONAL"), option("two", type: "TRANSACTIONAL")]
        ) == nil)
    }

    @Test func plansAreMostRecentlyModifiedFirst() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = makeModel(plans: [
            YNABPlanSummary(id: "old", name: "Old", lastModifiedOn: Date(timeIntervalSince1970: 100)),
            YNABPlanSummary(id: "never", name: "Never", lastModifiedOn: nil),
            YNABPlanSummary(id: "new", name: "New", lastModifiedOn: Date(timeIntervalSince1970: 200))
        ])
        model.ynabToken = "ynab"

        let options = try await model.pickerOptions(for: .ynabPlan)

        #expect(options.map(\.id) == ["new", "old", "never"])
    }

    @Test func upListStartsWithAllAccounts() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = makeModel(upAccounts: [
            UpAccountSummary(id: "spend", displayName: "Spending", accountType: "TRANSACTIONAL", balanceCents: 500)
        ])
        model.upToken = "up:yeah:good"

        let options = try await model.pickerOptions(for: .upAccount)

        #expect(options.map(\.id) == [PickerOption.allUpAccountsID, "spend"])
        #expect(model.preselectedOptionID(for: .upAccount, in: options) == "spend")
    }
}

/// "Try with sample data" (plan 007).
@MainActor
struct SampleModeTests {
    /// Gives the first sendable row a category, which also selects it.
    private func selectARow(in model: ReconcileViewModel) throws {
        let rows = model.actionGroups.flatMap(\.rows).filter(\.isSendable)
        let row = try #require(rows.first)
        let categories = model.categories.flatMap(\.categories)
        let category = try #require(categories.first)
        model.setCategory(category, for: row)
        #expect(model.selectedSendCount == 1)
    }

    @Test func sampleModeInstallsResultsWithTheBalanceIdentityHolding() {
        let model = ReconcileViewModel.sampleMode()
        #expect(model.isSampleMode)
        #expect(model.reconciliation != nil)
        #expect(model.reconciliation?.totals.identityHolds == true)
        #expect(model.balanceWarning == nil)
        #expect(model.statusMessage == nil)
    }

    @Test func sampleModeForcesDryRun() {
        let model = ReconcileViewModel.sampleMode()
        #expect(model.settings.dryRun)
    }

    @Test func confirmSendSendsNothing() async throws {
        let model = ReconcileViewModel.sampleMode()
        // Even with the toggle forced off, sample mode stays a dry run.
        model.settings.dryRun = false
        try selectARow(in: model)
        model.prepareReview()
        #expect(model.review != nil)

        await model.confirmSend()

        #expect(model.sendResultMessage == "Dry run complete. Nothing was sent or added to the pushed log.")
        #expect(model.pushedLog.isEmpty)
        #expect(model.review != nil)
    }

    @Test func refreshReloadsTheSameSampleResults() async {
        let model = ReconcileViewModel.sampleMode()
        let before = model.actionGroups.map(\.rows.count)
        await model.refresh()
        #expect(model.reconciliation != nil)
        #expect(model.actionGroups.map(\.rows.count) == before)
        #expect(model.statusMessage == nil)
    }

    @Test func aSampleSessionAddsNoKeysToTheStandardDefaults() async throws {
        let before = Set(UserDefaults.standard.dictionaryRepresentation().keys)

        let model = ReconcileViewModel.sampleMode()
        await model.refresh()
        try selectARow(in: model)
        model.prepareReview()
        await model.confirmSend()
        #expect(model.saveSettings())

        let after = Set(UserDefaults.standard.dictionaryRepresentation().keys)
        #expect(after.subtracting(before).isEmpty)
    }
}

/// Sample files that read like real data, and the review and amount wording (plan 008).
@MainActor
struct SampleDataPolishTests {
    /// Same format as the caption, so the tests don't depend on the simulator's locale.
    private func formatted(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated).year())
    }

    /// Gives the first `count` sendable rows a category, which also selects them.
    private func selectRows(_ count: Int, in model: ReconcileViewModel) throws {
        let rows = model.actionGroups.flatMap(\.rows).filter(\.isSendable)
        try #require(rows.count >= count)
        let category = try #require(model.categories.flatMap(\.categories).first)
        for row in rows.prefix(count) {
            model.setCategory(category, for: row)
        }
        #expect(model.selectedSendCount == count)
    }

    @Test func sampleFilesReconcileLikeTheEdgeFixtures() throws {
        let sample = ReconcileViewModel.sampleMode()
        let edge = ReconcileViewModel.sampleMode()
        try edge.installEdgeFixtures()

        let sampleResult = try #require(sample.reconciliation)
        let edgeResult = try #require(edge.reconciliation)
        #expect(sampleResult.totals == edgeResult.totals)
        #expect(sample.actionGroups.map(\.id) == edge.actionGroups.map(\.id))
        #expect(sample.actionGroups.map(\.rows.count) == edge.actionGroups.map(\.rows.count))

        let samplePicks = Dictionary(uniqueKeysWithValues: sampleResult.shareBlocks.map { ($0.depositID, $0.chosenPurchaseID) })
        let edgePicks = Dictionary(uniqueKeysWithValues: edgeResult.shareBlocks.map { ($0.depositID, $0.chosenPurchaseID) })
        #expect(!samplePicks.isEmpty)
        #expect(samplePicks == edgePicks)
    }

    @Test func sampleFilesHaveNoPlaceholderNames() throws {
        for name in ["sample_up", "sample_ynab"] {
            let url = try #require(Bundle.main.url(forResource: name, withExtension: "json"))
            let text = try String(contentsOf: url, encoding: .utf8)
            for placeholder in ["Merchant", "Payee ", "Category 0", "partner_handle"] {
                #expect(!text.contains(placeholder), "\(name).json contains \(placeholder)")
            }
        }
    }

    @Test func sampleModeStartsOnTheFirstOfTheSampleMonth() throws {
        let model = ReconcileViewModel.sampleMode()
        let october = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 1)))
        #expect(Calendar.current.isDate(model.settings.startDate, inSameDayAs: october))
        #expect(model.startDateCaption == "Reconciled from \(formatted(october))")
        #expect(model.settings.partnerHandles == "Sam Taylor")
    }

    @Test func realModelDefaultStartDateIsUnaffected() {
        _ = ReconcileViewModel.sampleMode()
        let suiteName = "YNABReconcilerTests-\(UUID().uuidString)"
        defer { UserDefaults().removePersistentDomain(forName: suiteName) }
        let model = ReconcileViewModel(
            defaults: UserDefaults(suiteName: suiteName)!,
            credentials: NoCredentialStore(),
            pushedLogStorage: MemoryPushedLogStorage()
        )
        #expect(Calendar.current.isDate(model.settings.startDate, inSameDayAs: ReconcileSettings.defaults().startDate))
        #expect(!model.isStartDateCustom)
    }

    @Test func sampleCategoryPickerShowsTheEverydayGroup() {
        let model = ReconcileViewModel.sampleMode()
        #expect(model.categories.map(\.name) == ["Everyday"])
        let categories = model.categories.flatMap(\.categories)
        #expect(categories.map(\.name) == ["Everyday spending", "Groceries", "Eating out", "Transport", "Bills", "Fun"])
        #expect(Array(categories.map(\.id).dropFirst()) == [
            "sample-groceries", "sample-eating-out", "sample-transport", "sample-bills", "sample-fun"
        ])
    }

    @Test func edgeFixturesKeepTheirCategoryGroupAndPartner() throws {
        let model = ReconcileViewModel.sampleMode()
        try model.installEdgeFixtures()
        #expect(model.categories.map(\.name) == ["Fixture categories"])
        #expect(model.settings.partnerHandles == "$partner_handle")
    }

    @Test func fixtureDataRefreshStillInstallsTheEdgeFixtures() async {
        let model = ReconcileViewModel.fixtureLaunch(refreshFails: false)
        let startDate = model.settings.startDate
        await model.refresh()
        #expect(model.categories.map(\.name) == ["Fixture categories"])
        #expect(model.settings.partnerHandles == "$partner_handle")
        #expect(model.actionGroups.flatMap(\.rows).contains { $0.title.hasPrefix("Merchant") })
        #expect(model.settings.startDate == startDate)
    }

    @Test func reviewCountSaysTransactionForOneRow() throws {
        let one = ReconcileViewModel.sampleMode()
        try selectRows(1, in: one)
        one.prepareReview()
        #expect(one.review?.countLabel == "1 transaction")

        let two = ReconcileViewModel.sampleMode()
        try selectRows(2, in: two)
        two.prepareReview()
        #expect(two.review?.countLabel == "2 transactions")
    }

    @Test func dollarsPutsTheSignBeforeTheDollarSign() {
        #expect(Money(cents: -32050).dollars == "-$320.50")
        #expect(Money(cents: 32050).dollars == "$320.50")
        #expect(Money(cents: 0).dollars == "$0.00")
    }

    /// The real model needs a credential store; this one is always empty.
    private struct NoCredentialStore: CredentialStore {
        func save(_ value: String, for credential: Credential) throws {}
        func value(for credential: Credential) throws -> String? { nil }
        func remove(_ credential: Credential) throws {}
    }
}

/// Amend rows for a partner repayment of a bill entered at full price (plan 010).
@MainActor
struct RepaidAmendRowTests {
    @Test func fullRepaymentBecomesRepaidInFull() throws {
        let row = try amendRow(billCents: -2399, repaymentCents: 2399)
        guard case let .repaidInFull(repayment)? = row.amend?.cause else {
            Issue.record("Expected .repaidInFull, got \(String(describing: row.amend?.cause))")
            return
        }
        #expect(repayment.cents == 2399)
        #expect(row.detail == "Partner repaid in full")
        #expect(row.amend?.correctedCents == 0)
        #expect(row.balanceEffectCents == 2399)
        #expect(!row.isSendable)
    }

    @Test func halfRepaymentStaysRepaidHalf() throws {
        let row = try amendRow(billCents: -3050, repaymentCents: 1525)
        guard case .repaidHalf? = row.amend?.cause else {
            Issue.record("Expected .repaidHalf, got \(String(describing: row.amend?.cause))")
            return
        }
        #expect(row.detail == "Partner repaid half")
        #expect(row.amend?.correctedCents == -1525)
    }

    /// Reconciles one entered bill and one partner repayment, and returns the amend row.
    private func amendRow(billCents: Int, repaymentCents: Int) throws -> ActionRow {
        let upJSON = #"{"data":[{"id":"bill","attributes":{"status":"SETTLED","description":"Online Shop","rawText":null,"transactionType":"Purchase","createdAt":"2026-11-05T12:00:00+11:00","amount":{"valueInBaseUnits":\#(billCents)}}},{"id":"repay","attributes":{"status":"SETTLED","description":"$partner_handle","rawText":null,"transactionType":"Deposit","createdAt":"2026-11-09T12:00:00+11:00","amount":{"valueInBaseUnits":\#(repaymentCents)}}}]}"#
        let ynabJSON = #"{"data":{"transactions":[{"id":"y-bill","date":"2026-11-05","amount":\#(billCents * 10),"payee_name":"Online Shop","cleared":"cleared","deleted":false}]}}"#
        let up = try JSONDecoder().decode(UpResponse.self, from: Data(upJSON.utf8)).data
        let ynab = try JSONDecoder().decode(YNABResponse.self, from: Data(ynabJSON.utf8)).normalizedTransactions().values

        let model = ReconcileViewModel.sampleMode()
        model.installFixture(up: up, ynab: ynab, categories: [], payees: [])
        #expect(model.reconciliation?.totals.identityHolds == true)
        let rows = model.actionGroups.first { $0.id == .amend }?.rows ?? []
        #expect(rows.count == 1)
        return try #require(rows.first)
    }
}

/// Corrections on purchases the app entered itself are never treated as already sent.
@MainActor
struct SentPurchaseCorrectionTests {
    @Test func fullRepaymentOfASentBillIsACorrection() throws {
        let model = try model(billCents: -2399, repaymentCents: 2399, ynabCents: -2399)
        let row = try #require(rows(.amend, in: model).first)
        #expect(!model.isLocked(row))
        #expect(rows(.sent, in: model).isEmpty)
        #expect(model.hasRowsNeedingAction)
        #expect(plain(row.amend?.shortInstruction) == "Delete it in YNAB, or set it to $0.00")
        #expect(plain(row.whatHappened) == "$partner_handle repaid $23.99 on \(try LocalDate(isoDate: "2026-11-09").fullText), the full price of Online Shop. It cost you nothing in the end, but YNAB still has -$23.99.")
        #expect(plain(row.whatToDo) == "In YNAB, delete the Web Store entry dated \(try LocalDate(isoDate: "2026-11-06").fullText) for -$23.99, or change its amount to $0.00.")
    }

    @Test func halfRepaymentOfASentBillIsACorrection() throws {
        let model = try model(billCents: -3050, repaymentCents: 1525, ynabCents: -3050)
        let row = try #require(rows(.amend, in: model).first)
        #expect(rows(.sent, in: model).isEmpty)
        #expect(plain(row.amend?.shortInstruction) == "Change -$30.50 to -$15.25 in YNAB")
        #expect(plain(row.whatHappened) == "$partner_handle repaid $15.25 on \(try LocalDate(isoDate: "2026-11-09").fullText), half of Online Shop. Your half is -$15.25, but YNAB still has the full -$30.50.")
        #expect(plain(row.whatToDo) == "In YNAB, change the amount of the Web Store entry dated \(try LocalDate(isoDate: "2026-11-06").fullText) from -$30.50 to -$15.25.")
    }

    @Test func sentPurchaseSettledForAnotherAmountIsACorrection() throws {
        let model = try model(billCents: -1450, heldCents: -1200, ynabCents: -1200)
        let row = try #require(rows(.amend, in: model).first)
        #expect(rows(.sent, in: model).isEmpty)
        #expect(plain(row.whatHappened) == "Online Shop was pending at -$12.00, then settled at -$14.50. YNAB still has -$12.00.")
    }

    @Test func typoOnASentPurchaseIsACorrection() throws {
        let model = try model(billCents: -1040, ynabCents: -1004)
        let row = try #require(rows(.amend, in: model).first)
        #expect(rows(.sent, in: model).isEmpty)
        #expect(plain(row.whatHappened) == "Up has -$10.40 for Online Shop, but YNAB has -$10.04. It's probably a typo.")
    }

    @Test(arguments: [nil, 0] as [Int?])
    func fixingARepaidBillInYNABClearsTheRow(ynabCents: Int?) throws {
        let model = try model(billCents: -2399, repaymentCents: 2399, ynabCents: ynabCents)
        #expect(model.actionGroups.allSatisfy { $0.rows.isEmpty })
        #expect(model.reconciliation?.totals.gapCents == 0)
        #expect(model.hasNoDiscrepancies)
    }

    @Test func sentPurchaseMissingFromYNABStaysLocked() throws {
        let model = try model(billCents: -2399, ynabCents: nil)
        #expect(rows(.add, in: model).isEmpty)
        let row = try #require(rows(.sent, in: model).first)
        #expect(row.id == "bill")
        #expect(model.isLocked(row))

        model.setCategory(YNABCategory(id: "c", name: "Shopping"), for: row)
        model.toggleSelection(for: row)
        #expect(model.selectedSendCount == 0)
    }

    @Test func minusSignStaysWithItsAmountInText() {
        #expect(Money(cents: -1525).dollarsInText == "-\u{2060}$15.25")
        #expect(Money(cents: 1525).dollarsInText == "$15.25")
    }

    /// The text without the invisible word joiners.
    private func plain(_ text: String?) -> String? {
        text?.replacingOccurrences(of: "\u{2060}", with: "")
    }

    private func rows(_ group: ActionGroup.ID, in model: ReconcileViewModel) -> [ActionRow] {
        model.actionGroups.first { $0.id == group }?.rows ?? []
    }

    /// One purchase that is in the pushed log, with an optional repayment and YNAB entry.
    private func model(
        billCents: Int,
        heldCents: Int? = nil,
        repaymentCents: Int? = nil,
        ynabCents: Int?
    ) throws -> ReconcileViewModel {
        let hold = heldCents.map { #","holdInfo":{"amount":{"valueInBaseUnits":\#($0)}}"# } ?? ""
        let repayment = repaymentCents.map {
            #",{"id":"repay","attributes":{"status":"SETTLED","description":"$partner_handle","rawText":null,"transactionType":"Deposit","createdAt":"2026-11-09T12:00:00+11:00","amount":{"valueInBaseUnits":\#($0)}}}"#
        } ?? ""
        let upJSON = #"{"data":[{"id":"bill","attributes":{"status":"SETTLED","description":"Online Shop","rawText":null,"transactionType":"Purchase","createdAt":"2026-11-05T12:00:00+11:00","amount":{"valueInBaseUnits":\#(billCents)}\#(hold)}}\#(repayment)]}"#
        let entry = ynabCents.map {
            #"{"id":"y-bill","date":"2026-11-06","amount":\#($0 * 10),"payee_name":"Web Store","cleared":"cleared","deleted":false}"#
        } ?? ""
        let ynabJSON = #"{"data":{"transactions":[\#(entry)]}}"#

        let model = ReconcileViewModel.sampleMode()
        model.pushedLog = ["bill": Date()]
        model.installFixture(
            up: try JSONDecoder().decode(UpResponse.self, from: Data(upJSON.utf8)).data,
            ynab: try JSONDecoder().decode(YNABResponse.self, from: Data(ynabJSON.utf8)).normalizedTransactions().values,
            categories: [],
            payees: []
        )
        #expect(model.reconciliation?.totals.identityHolds == true)
        return model
    }
}

/// When the main screen asks for a YNAB sign-in (plan 011).
@MainActor
struct SignInPromptTests {
    private final class Store: CredentialStore, @unchecked Sendable {
        private var values: [Credential: String] = [:]
        func save(_ value: String, for credential: Credential) throws { values[credential] = value }
        func value(for credential: Credential) throws -> String? { values[credential] }
        func remove(_ credential: Credential) throws { values[credential] = nil }
    }

    private let suiteName = "SignInPromptTests-\(UUID().uuidString)"

    private var defaults: UserDefaults {
        UserDefaults(suiteName: suiteName)!
    }

    /// Setup complete; the YNAB token expires at `expiresAt`, renewable when `refreshToken` is set.
    /// With `signedOut`, no YNAB token is saved.
    private func makeModel(
        expiresAt: Date,
        refreshToken: Bool = false,
        signedOut: Bool = false,
        planID: String = "plan",
        isSampleMode: Bool = false
    ) throws -> ReconcileViewModel {
        defaults.set(expiresAt, forKey: "ynabTokenExpiresAt")
        defaults.set(planID, forKey: "ynabPlanID")
        defaults.set("account", forKey: "ynabAccountID")
        let credentials = Store()
        try credentials.save("up:yeah:good", for: .upToken)
        if !signedOut {
            try credentials.save("ynab", for: .ynabToken)
        }
        if refreshToken {
            try credentials.save("refresh", for: .ynabRefreshToken)
        }
        return ReconcileViewModel(
            defaults: defaults,
            credentials: credentials,
            pushedLogStorage: MemoryPushedLogStorage(),
            isSampleMode: isSampleMode
        )
    }

    @Test func expiredSessionWithSetupCompleteShowsThePrompt() throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = try makeModel(expiresAt: Date(timeIntervalSinceNow: -60))
        #expect(model.ynabSignInState == .expired)
        #expect(!model.needsSetup)
        #expect(model.showsYNABSignInPrompt)
    }

    @Test func signedInSessionShowsNoPrompt() throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = try makeModel(expiresAt: Date(timeIntervalSinceNow: 3600))
        #expect(!model.showsYNABSignInPrompt)
    }

    @Test func sampleModeShowsNoPrompt() throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = try makeModel(expiresAt: Date(timeIntervalSinceNow: -60), isSampleMode: true)
        #expect(!model.showsYNABSignInPrompt)
    }

    @Test func expiredSessionWithIncompleteSetupShowsThePrompt() throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = try makeModel(expiresAt: Date(timeIntervalSinceNow: -60), planID: "")
        #expect(model.needsSetup)
        #expect(model.ynabSignInState == .expired)
        #expect(model.showsYNABSignInPrompt)
    }

    @Test func signedOutWithoutMessageShowsNoPrompt() throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = try makeModel(expiresAt: Date(timeIntervalSinceNow: 3600), signedOut: true)
        #expect(model.ynabSignInState == .signedOut)
        #expect(model.statusMessage == nil)
        #expect(!model.showsYNABSignInPrompt)
    }

    @Test func signedOutWithSignInMessageShowsThePrompt() throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = try makeModel(expiresAt: Date(timeIntervalSinceNow: 3600), signedOut: true)
        model.statusMessage = ReconcileViewModel.signInRequiredMessage
        #expect(model.ynabSignInState == .signedOut)
        #expect(model.showsYNABSignInPrompt)
    }

    @Test func signInMessageShowsThePrompt() throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = try makeModel(expiresAt: Date(timeIntervalSinceNow: 3600))
        model.statusMessage = ReconcileViewModel.signInRequiredMessage
        #expect(model.showsYNABSignInPrompt)
    }

    @Test func renewableSessionShowsNoPrompt() throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = try makeModel(expiresAt: Date(timeIntervalSinceNow: -60), refreshToken: true)
        #expect(!model.showsYNABSignInPrompt)
    }
}

/// The App Review token and its demo Up data (plan 014).
@MainActor
struct ReviewDemoTests {
    private final class MemoryCredentialStore: CredentialStore, @unchecked Sendable {
        private var values: [Credential: String] = [:]

        func save(_ value: String, for credential: Credential) throws {
            values[credential] = value
        }

        func value(for credential: Credential) throws -> String? {
            values[credential]
        }

        func remove(_ credential: Credential) throws {
            values[credential] = nil
        }
    }

    /// Fails every request, so any network call shows up as an error.
    private struct FailingTransport: HTTPTransport {
        func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            throw URLError(.notConnectedToInternet)
        }
    }

    /// Answers YNAB with an empty plan (zero balance, no transactions, categories or payees)
    /// and fails anything else, including every Up request. Records the hosts asked for.
    private final class EmptyYNABTransport: HTTPTransport, @unchecked Sendable {
        private let lock = NSLock()
        private var hosts: [String] = []

        var requestedHosts: [String] {
            lock.withLock { hosts }
        }

        func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            guard let url = request.url else { throw URLError(.badURL) }
            let host = url.host() ?? ""
            lock.withLock { hosts.append(host) }
            guard host == "api.ynab.com" else { throw URLError(.notConnectedToInternet) }
            let path = url.path()
            let body: String
            if path.hasSuffix("/transactions") {
                body = #"{"data":{"transactions":[]}}"#
            } else if path.hasSuffix("/categories") {
                body = #"{"data":{"category_groups":[]}}"#
            } else if path.hasSuffix("/payees") {
                body = #"{"data":{"payees":[]}}"#
            } else if path.hasSuffix("/accounts") {
                body = #"{"data":{"accounts":[]}}"#
            } else {
                body = #"{"data":{"account":{"balance":0}}}"#
            }
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (Data(body.utf8), response)
        }
    }

    private let suiteName = "ReviewDemoTests-\(UUID().uuidString)"

    private var defaults: UserDefaults {
        UserDefaults(suiteName: suiteName)!
    }

    private func makeModel(
        credentials: MemoryCredentialStore = MemoryCredentialStore(),
        transport: any HTTPTransport
    ) -> ReconcileViewModel {
        ReconcileViewModel(
            defaults: defaults,
            credentials: credentials,
            pushedLogStorage: MemoryPushedLogStorage(),
            transport: transport,
            confirmOwner: { true }
        )
    }

    private var today: LocalDate {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        return try! LocalDate(year: parts.year!, month: parts.month!, day: parts.day!)
    }

    private var firstOfMonth: LocalDate {
        try! LocalDate(year: today.year, month: today.month, day: 1)
    }

    @Test func recognisesOnlyTheReviewToken() {
        #expect(ReviewDemo.isReviewToken("reconciler-app-review-demo"))
        #expect(ReviewDemo.isReviewToken("  reconciler-app-review-demo  "))
        #expect(ReviewDemo.isReviewToken("reconciler-app-review-demo\n"))
        #expect(!ReviewDemo.isReviewToken(""))
        #expect(!ReviewDemo.isReviewToken("Reconciler-App-Review-Demo"))
        #expect(!ReviewDemo.isReviewToken("up:yeah:abc"))
    }

    @Test func demoRowsFallFromFirstOfMonthToTodayWithStableIDs() async throws {
        let client = ReviewUpClient()
        let first = try await client.fetchTransactions(
            since: firstOfMonth, timeZone: .current, accountID: nil, progress: nil
        )
        let second = try await client.fetchTransactions(
            since: firstOfMonth, timeZone: .current, accountID: "anything", progress: nil
        )

        #expect(first.count == 8)
        #expect(first.allSatisfy { $0.date >= firstOfMonth && $0.date <= today })
        #expect(first.allSatisfy { $0.status == "SETTLED" })
        #expect(first.map(\.id) == (1...8).map { "review-up-\($0)" })
        #expect(first.map(\.id) == second.map(\.id))
        #expect(first.map(\.money.cents) == [-6_420, -450, -680, -1_200, -3_895, -12_900, -2_740, 250_000])
    }

    @Test func demoRowsAreAllTodayWhenSinceIsToday() async throws {
        let progress = ProgressBox()
        let rows = try await ReviewUpClient().fetchTransactions(
            since: today, timeZone: .current, accountID: nil
        ) { value in
            await progress.record(value)
        }

        #expect(rows.count == 8)
        #expect(rows.allSatisfy { $0.date == today })
        #expect(await progress.values == [UpFetchProgress(pagesFetched: 1, transactionsFetched: 8)])
    }

    @Test func demoAccountIsSpendingWithFixedBalance() async throws {
        let client = ReviewUpClient()
        let accounts = try await client.fetchAccounts()
        #expect(accounts == [
            UpAccountSummary(id: "review-spending", displayName: "Spending", accountType: "TRANSACTIONAL", balanceCents: 123_456, ownershipType: "INDIVIDUAL")
        ])
        #expect(try await client.fetchBalanceCents(accountID: nil) == 123_456)
    }

    // Criterion 1: no Up network call is made for the review token.
    @Test func reviewTokenPassesSetupWithoutNetwork() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let credentials = MemoryCredentialStore()
        let model = makeModel(credentials: credentials, transport: FailingTransport())

        try await model.verifyAndSaveUpToken(" reconciler-app-review-demo\n")

        #expect(model.isUsingReviewDemo)
        #expect(model.upToken == ReviewDemo.upToken)
        #expect(try credentials.value(for: .upToken) == ReviewDemo.upToken)
    }

    // Criterion 3: any other token still goes to the real Up client.
    @Test func otherTokensStillCallUp() async {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = makeModel(transport: FailingTransport())

        await #expect(throws: SetupError.self) {
            try await model.verifyAndSaveUpToken("up:yeah:abc")
        }
        #expect(!model.isUsingReviewDemo)
        #expect(model.upToken.isEmpty)
    }

    // Criterion 2: a refresh with the review token shows the 8 demo rows; YNAB stays real.
    @Test func refreshWithReviewTokenShowsDemoRows() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let credentials = MemoryCredentialStore()
        try credentials.save(ReviewDemo.upToken, for: .upToken)
        try credentials.save("ynab-placeholder", for: .ynabToken)
        let transport = EmptyYNABTransport()
        let model = makeModel(credentials: credentials, transport: transport)
        model.settings.ynabPlanID = "plan"
        model.settings.ynabAccountID = "account"

        await model.refresh()

        #expect(model.statusMessage == nil)
        #expect(model.isUsingReviewDemo)
        let addRows = model.actionGroups.first { $0.id == .add }?.rows ?? []
        #expect(Set(addRows.map(\.id)) == Set((1...8).map { "review-up-\($0)" }))
        #expect(!transport.requestedHosts.isEmpty)
        #expect(transport.requestedHosts.allSatisfy { $0 == "api.ynab.com" })
    }

    private actor ProgressBox {
        private(set) var values: [UpFetchProgress] = []

        func record(_ value: UpFetchProgress) {
            values.append(value)
        }
    }
}

/// Choosing the purchase for a repayment with nothing selected (plan 015).
@MainActor
struct UnmatchedRepaymentTests {
    private let tiedDepositID = "d24d7cf8-08dd-5091-9498-793708427e2d"
    private let unbandedDepositID = "c32921fc-1d56-5346-9002-a12960b96770"

    private func edgeModel() throws -> ReconcileViewModel {
        let model = ReconcileViewModel.sampleMode()
        try model.installEdgeFixtures()
        return model
    }

    private func rows(_ group: ActionGroup.ID, in model: ReconcileViewModel) -> [ActionRow] {
        model.actionGroups.first { $0.id == group }?.rows ?? []
    }

    @Test func tiedBlockAsksToChooseOneOfTwo() throws {
        let model = try edgeModel()
        let row = try #require(rows(.share, in: model).first { $0.id == tiedDepositID })
        #expect(row.kind == .share)
        #expect(!row.isSendable)
        #expect(row.balanceEffectCents == 2500)
        #expect(row.detail == "Two purchases fit equally. Choose one.")
    }

    @Test func unbandedBlockAsksToChooseThePurchase() throws {
        let model = try edgeModel()
        let block = try #require(model.splitBlock(depositID: unbandedDepositID))
        #expect(block.chosenPurchaseID == nil)
        #expect(!block.tied)
        let row = try #require(rows(.share, in: model).first { $0.id == unbandedDepositID })
        #expect(!row.isSendable)
        #expect(row.detail == "What was this for?")
    }

    @Test func choosingACandidateMakesTheRowSendable() throws {
        let model = try edgeModel()
        let block = try #require(model.splitBlock(depositID: tiedDepositID))
        let jointBest = block.candidates.filter(\.jointBest)
        #expect(jointBest.count == 2)
        let candidate = try #require(jointBest.last)
        let purchase = try #require(model.transaction(upID: candidate.purchaseID))

        model.selectCandidate(depositID: tiedDepositID, purchaseID: candidate.purchaseID)

        let row = try #require(rows(.share, in: model).first { $0.id == tiedDepositID })
        #expect(row.isSendable)
        #expect(row.title == purchase.description)
        // The candidate's share is a size; the row's balance effect is an outflow.
        #expect(row.balanceEffectCents == -candidate.yourShareCents)
        #expect(model.splitBlock(depositID: tiedDepositID)?.chosenPurchaseID == candidate.purchaseID)
        #expect(model.reconciliation?.totals.identityHolds == true)
        #expect(model.balanceWarning == nil)
    }

    @Test func notASplitReturnsBothAsSeparateRows() throws {
        let model = try edgeModel()
        let block = try #require(model.splitBlock(depositID: tiedDepositID))
        let candidateIDs = Set(block.candidates.map(\.purchaseID))

        model.rejectSplit(depositID: tiedDepositID)

        #expect(!rows(.share, in: model).contains { $0.id == tiedDepositID })
        let addIDs = Set(rows(.add, in: model).map(\.id))
        #expect(addIDs.contains(tiedDepositID))
        // Both joint-best purchases are unclaimed, so both return as separate rows.
        #expect(candidateIDs.isSubset(of: addIDs))
        #expect(model.reconciliation?.totals.identityHolds == true)
        #expect(model.balanceWarning == nil)
    }
}

@MainActor
struct WelcomeTourTests {
    @Test func pagesAreInOrder() {
        #expect(WelcomeTourPage.allCases == [.welcome, .findsGaps, .addsForYou, .whatYouNeed])
    }

    @Test func nextStopsAtLastPage() {
        #expect(WelcomeTourPage.welcome.next == .findsGaps)
        #expect(WelcomeTourPage.findsGaps.next == .addsForYou)
        #expect(WelcomeTourPage.addsForYou.next == .whatYouNeed)
        #expect(WelcomeTourPage.whatYouNeed.next == nil)
        #expect(WelcomeTourPage.allCases.filter(\.isLast) == [.whatYouNeed])
    }
}
