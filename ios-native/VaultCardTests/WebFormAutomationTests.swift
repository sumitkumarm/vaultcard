import WebKit
import XCTest
@testable import VaultCard

@MainActor
final class WebFormAutomationTests: XCTestCase {
    private var webViews: [WKWebView] = []
    private let credentials = CardCredentials(cardNumber: "4111111111111111", expiry: "09/29", cvv: "123", pin: "")

    override func tearDown() {
        webViews.forEach { $0.stopLoading(); $0.removeFromSuperview() }
        webViews.removeAll()
        super.tearDown()
    }

    func testCardFormSubmitsOnceAfterValidationEnablesButton() async throws {
        let web = try await fixture(cardForm(disabled: true))
        let script = GiftCardMallBridge.autofillScript(credentials: credentials)
        try await web.evaluateJavaScript(script)
        try await web.evaluateJavaScript("setTimeout(() => document.querySelector('#submit').disabled = false, 1800); undefined;")
        try await waitFor(web, "document.body.dataset.submissions === '1'")
        try await web.evaluateJavaScript(script)
        try await Task.sleep(for: .milliseconds(350))
        let result = try await web.evaluateJavaScript("[document.body.dataset.submissions, document.querySelector('#credit-card-number').value, document.body.dataset.cancelled || '0']") as? [String]
        XCTAssertEqual(result, ["1", credentials.cardNumber, "0"])
    }

    func testCardFormDoesNotSubmitMissingCVVOrInvalidForm() async throws {
        let web = try await fixture(cardForm(extra: "<input required name='verification' value=''>"))
        try await web.evaluateJavaScript(GiftCardMallBridge.autofillScript(credentials: credentials))
        try await Task.sleep(for: .milliseconds(450))
        let submitted = try await web.evaluateJavaScript("document.body.dataset.submissions || '0'") as? String
        XCTAssertEqual(submitted, "0")
        let incomplete = CardCredentials(cardNumber: credentials.cardNumber, expiry: credentials.expiry, cvv: "", pin: "")
        let missing = try await fixture(cardForm())
        try await missing.evaluateJavaScript(GiftCardMallBridge.autofillScript(credentials: incomplete))
        try await Task.sleep(for: .milliseconds(450))
        let incompleteSubmitted = try await missing.evaluateJavaScript("document.body.dataset.submissions || '0'") as? String
        XCTAssertEqual(incompleteSubmitted, "0")
    }

    func testTransactionDateAppliesToLateFormAndSearchesOnce() async throws {
        let web = try await fixture("<div id='pending'>Loading history</div>")
        let calendar = Calendar(identifier: .gregorian)
        let date = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 1, day: 1)))
        let script = GiftCardMallBridge.transactionDateScript(fromDate: date, calendar: calendar)
        try await web.evaluateJavaScript(script)
        let formJSON = String(data: try JSONEncoder().encode(transactionForm), encoding: .utf8)!
        try await web.evaluateJavaScript("document.body.insertAdjacentHTML('beforeend', \(formJSON)); document.querySelector('form').addEventListener('submit', e => { e.preventDefault(); document.body.dataset.submissions = String(+(document.body.dataset.submissions || 0) + 1); }); undefined;")
        try await waitFor(web, "document.body.dataset.submissions === '1'")
        try await web.evaluateJavaScript(script)
        try await Task.sleep(for: .milliseconds(350))
        let result = try await web.evaluateJavaScript("[document.querySelector('#startDate').value, document.querySelector('#End').value, document.body.dataset.submissions]") as? [String]
        XCTAssertEqual(result, ["01/01/2026", "10/24/2026", "1"])
    }

    func testTransactionDateActivatesInactiveTransactionsTabAndSearches() async throws {
        let web = try await fixture("""
        <div role="tablist">
          <button id="personal-tab" type="button" role="tab" aria-selected="true" aria-controls="personal-panel">Personal Info</button>
          <button id="transactions-tab" type="button" role="tab" aria-selected="false" aria-controls="transactions-panel">Transactions</button>
        </div>
        <section id="personal-panel">Personal information</section>
        <section id="transactions-panel" style="display:none"></section>
        """)
        let formJSON = try javaScriptString(transactionForm)
        try await web.evaluateJavaScript("""
        window.transactionTabClicks = 0;
        const tab = document.querySelector('#transactions-tab');
        const panel = document.querySelector('#transactions-panel');
        tab.addEventListener('click', () => {
          window.transactionTabClicks++;
          tab.setAttribute('aria-selected', 'true');
          document.querySelector('#personal-tab').setAttribute('aria-selected', 'false');
          panel.style.display = '';
          panel.innerHTML = \(formJSON);
          panel.querySelector('form').addEventListener('submit', event => {
            event.preventDefault();
            document.body.dataset.submissions = String(+(document.body.dataset.submissions || 0) + 1);
          });
        });
        undefined;
        """)
        let calendar = Calendar(identifier: .gregorian)
        let date = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 1, day: 1)))
        try await web.evaluateJavaScript(GiftCardMallBridge.transactionDateScript(fromDate: date, calendar: calendar))

        try await waitFor(web, "document.body.dataset.submissions === '1'")
        let result = try await web.evaluateJavaScript("[String(window.transactionTabClicks), document.querySelector('#transactions-tab').getAttribute('aria-selected'), document.querySelector('#startDate').value, document.body.dataset.submissions]") as? [String]
        XCTAssertEqual(result, ["1", "true", "01/01/2026", "1"])
    }

    func testTransactionDateDoesNotReclickAlreadySelectedTransactionsTab() async throws {
        let web = try await fixture("""
        <div role="tablist">
          <button id="transactions-tab" type="button" role="tab" aria-selected="true" aria-controls="transactions-panel">Transactions</button>
        </div>
        <section id="transactions-panel"><div id="pending">Loading transactions</div></section>
        """)
        let formJSON = try javaScriptString(transactionForm)
        try await web.evaluateJavaScript("window.transactionTabClicks = 0; document.querySelector('#transactions-tab').addEventListener('click', () => window.transactionTabClicks++); undefined;")
        let calendar = Calendar(identifier: .gregorian)
        let date = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 1, day: 1)))
        try await web.evaluateJavaScript(GiftCardMallBridge.transactionDateScript(fromDate: date, calendar: calendar))
        try await web.evaluateJavaScript("""
        setTimeout(() => {
          const panel = document.querySelector('#transactions-panel');
          panel.innerHTML = \(formJSON);
          panel.querySelector('form').addEventListener('submit', event => {
            event.preventDefault();
            document.body.dataset.submissions = String(+(document.body.dataset.submissions || 0) + 1);
          });
        }, 200);
        undefined;
        """)

        try await waitFor(web, "document.body.dataset.submissions === '1'")
        let result = try await web.evaluateJavaScript("[String(window.transactionTabClicks), document.querySelector('#startDate').value, document.body.dataset.submissions]") as? [String]
        XCTAssertEqual(result, ["0", "01/01/2026", "1"])
    }

    func testTransactionDateActivatesTransactionsTabInsertedAfterLogin() async throws {
        let web = try await fixture("<div id='late-tabs'></div>")
        let formJSON = try javaScriptString(transactionForm)
        let calendar = Calendar(identifier: .gregorian)
        let date = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 1, day: 1)))
        try await web.evaluateJavaScript(GiftCardMallBridge.transactionDateScript(fromDate: date, calendar: calendar))
        try await web.evaluateJavaScript("""
        setTimeout(() => {
          document.querySelector('#late-tabs').innerHTML = `
            <div role="tablist">
              <button id="transactions-tab" type="button" role="tab" aria-selected="false" aria-controls="transactions-panel">Transactions</button>
            </div>
            <section id="transactions-panel" style="display:none"></section>`;
          const tab = document.querySelector('#transactions-tab');
          const panel = document.querySelector('#transactions-panel');
          window.transactionTabClicks = 0;
          tab.addEventListener('click', () => {
            window.transactionTabClicks++;
            tab.setAttribute('aria-selected', 'true');
            panel.style.display = '';
            panel.innerHTML = \(formJSON);
            panel.querySelector('form').addEventListener('submit', event => {
              event.preventDefault();
              document.body.dataset.submissions = String(+(document.body.dataset.submissions || 0) + 1);
            });
          });
        }, 200);
        undefined;
        """)

        try await waitFor(web, "document.body.dataset.submissions === '1'")
        let result = try await web.evaluateJavaScript("[String(window.transactionTabClicks), document.querySelector('#startDate').value, document.body.dataset.submissions]") as? [String]
        XCTAssertEqual(result, ["1", "01/01/2026", "1"])
    }

    func testTransactionDatePreservesTrustedPersonalInfoTabSelection() async throws {
        let web = try await fixture("""
        <div id="tabs" role="tablist">
          <button id="personal-tab" type="button" role="tab" aria-selected="true" aria-controls="personal-panel">Personal Info</button>
        </div>
        <section id="personal-panel">Personal information</section>
        """)
        let calendar = Calendar(identifier: .gregorian)
        let date = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 1, day: 1)))
        // WKWebView cannot create a real trusted user gesture in this unit fixture.
        let fixtureScript = GiftCardMallBridge.transactionDateScript(fromDate: date, calendar: calendar)
            .replacingOccurrences(of: "event.isTrusted", with: "(event.isTrusted || event.__fixtureTrusted === true)")
        try await web.evaluateJavaScript(fixtureScript)
        try await web.evaluateJavaScript("""
        const event = new MouseEvent('click', { bubbles: true });
        event.__fixtureTrusted = true;
        document.querySelector('#personal-tab').dispatchEvent(event);
        setTimeout(() => {
          document.querySelector('#tabs').insertAdjacentHTML('beforeend',
            '<button id="transactions-tab" type="button" role="tab" aria-selected="false" aria-controls="transactions-panel">Transactions</button>' +
            '<section id="transactions-panel" style="display:none"></section>');
          window.transactionTabClicks = 0;
          document.querySelector('#transactions-tab').addEventListener('click', () => window.transactionTabClicks++);
        }, 200);
        undefined;
        """)
        try await Task.sleep(for: .milliseconds(450))
        let result = try await web.evaluateJavaScript("[String(window.transactionTabClicks || 0), String(!!document.querySelector('#startDate'))]") as? [String]
        XCTAssertEqual(result, ["0", "false"])
    }

    func testTransactionDatePreservesTrustedDateChange() async throws {
        let web = try await fixture(transactionForm)
        try await web.evaluateJavaScript("document.querySelector('form').addEventListener('submit', event => { event.preventDefault(); document.body.dataset.submissions = '1'; }); undefined;")
        let calendar = Calendar(identifier: .gregorian)
        let date = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 1, day: 1)))
        // Restrict the trust marker to this fixture script; production still uses browser isTrusted.
        let fixtureScript = GiftCardMallBridge.transactionDateScript(fromDate: date, calendar: calendar)
            .replacingOccurrences(of: "event.isTrusted", with: "(event.isTrusted || event.__fixtureTrusted === true)")
        try await web.evaluateJavaScript(fixtureScript)
        try await web.evaluateJavaScript("""
        const field = document.querySelector('#startDate');
        field.value = '05/02/2026';
        const event = new Event('input', { bubbles: true });
        event.__fixtureTrusted = true;
        field.dispatchEvent(event);
        undefined;
        """)
        try await Task.sleep(for: .milliseconds(400))
        let result = try await web.evaluateJavaScript("[document.querySelector('#startDate').value, document.body.dataset.submissions || '0']") as? [String]
        XCTAssertEqual(result, ["05/02/2026", "0"])
    }

    func testCardSubmissionWaitsForIssuerInitializationAndForwardsCallback() async throws {
        let web = try await fixture(cardForm() + """
        <script>
        window.RMSWidget = class {
            constructor(options) { window.fixtureInitialize = options.onInitialization; }
            initialize() { return 'original-result'; }
        };
        const widget = new window.RMSWidget({ onInitialization: function(response) {
            document.body.dataset.callbackCount = String(+(document.body.dataset.callbackCount || 0) + 1);
            document.body.dataset.callbackThis = this.marker;
            return 'callback-result';
        }});
        document.body.dataset.initializeResult = widget.initialize();
        </script>
        """)
        try await web.evaluateJavaScript(GiftCardMallBridge.autofillScript(credentials: credentials))
        try await Task.sleep(for: .milliseconds(450))
        let beforeReady = try await web.evaluateJavaScript("document.body.dataset.submissions || '0'") as? String
        XCTAssertEqual(beforeReady, "0")
        let callbackResult = try await web.evaluateJavaScript("fixtureInitialize.call({marker:'preserved'}, {status:201,rmsId:'fixture-session'});") as? String
        XCTAssertEqual(callbackResult, "callback-result")
        try await waitFor(web, "document.body.dataset.submissions === '1'")
        let forwarded = try await web.evaluateJavaScript("[document.body.dataset.callbackCount,document.body.dataset.callbackThis,document.body.dataset.initializeResult]") as? [String]
        XCTAssertEqual(forwarded, ["1", "preserved", "original-result"])
    }

    func testIssuerInitializationFailureDoesNotSubmitCard() async throws {
        let web = try await fixture(cardForm() + """
        <script>
        window.RMSWidget = class { constructor(options) { window.fixtureInitialize = options.onInitialization; } };
        new window.RMSWidget({onInitialization: function() {}});
        </script>
        """)
        try await web.evaluateJavaScript(GiftCardMallBridge.autofillScript(credentials: credentials))
        try await web.evaluateJavaScript("fixtureInitialize({status:500,rmsId:''}); undefined;")
        try await Task.sleep(for: .milliseconds(450))
        let submissions = try await web.evaluateJavaScript("document.body.dataset.submissions || '0'") as? String
        XCTAssertEqual(submissions, "0")
    }

    func testIssuerVerificationResponsesAreRenderedOnlyOnTrustedRoutes() {
        let visa = GiftCardMallBridge.balanceURL(for: .visa)
        XCTAssertTrue(GiftCardMallBridge.canDisplayBalanceResponse(url: visa, statusCode: 403, mimeType: "text/html"))
        XCTAssertTrue(GiftCardMallBridge.canDisplayBalanceResponse(url: visa, statusCode: 429, mimeType: "text/html"))
        XCTAssertFalse(GiftCardMallBridge.canDisplayBalanceResponse(url: visa, statusCode: 403, mimeType: "application/json"))
        XCTAssertFalse(GiftCardMallBridge.canDisplayBalanceResponse(url: visa, statusCode: 500, mimeType: "text/html"))
        XCTAssertFalse(GiftCardMallBridge.canDisplayBalanceResponse(url: URL(string: "https://example.com/"), statusCode: 403, mimeType: "text/html"))
    }

    private var transactionForm: String {
        """
        <app-date-form><form class="date-form">
        <input id="startDate" name="startDate" placeholder="MM/dd/yyyy" value="08/24/2026" required>
        <input id="End" name="endDate" value="10/24/2026" required>
        <button id="btn-search-transaction">Search</button><button type="button" id="btn-check-another-card">Check another card</button>
        </form></app-date-form>
        """
    }

    private func cardForm(disabled: Bool = false, extra: String = "") -> String {
        """
        <form onsubmit="event.preventDefault(); document.body.dataset.submissions = String(+(document.body.dataset.submissions || 0) + 1)">
        <input id="credit-card-number" name="cardNumber" required>
        <input id="expiration_month" name="expirationMonth" required>
        <input id="expiration_year" name="expirationYear" required>
        <input id="credit-card-code" name="cvv" required>
        \(extra)
        <button type="button" onclick="document.body.dataset.cancelled = '1'">Cancel</button>
        <button id="submit" \(disabled ? "disabled" : "")>Submit</button>
        </form>
        """
    }

    private func fixture(_ body: String) async throws -> WKWebView {
        let config = WKWebViewConfiguration()
        config.userContentController.addUserScript(WKUserScript(
            source: GiftCardMallBridge.cardSubmissionReadinessScript(), injectionTime: .atDocumentStart, forMainFrameOnly: true
        ))
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 800), configuration: config)
        webViews.append(web)
        let window = try XCTUnwrap(UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first { $0.isKeyWindow })
        window.addSubview(web)
        let loaded = expectation(description: "Local issuer fixture loaded")
        let delegate = FixtureNavigationDelegate(loaded: loaded)
        web.navigationDelegate = delegate
        web.loadHTMLString("<!doctype html><html><body>\(body)</body></html>", baseURL: URL(string: "https://www.mycardwallet.com/chs/mygift/"))
        await fulfillment(of: [loaded], timeout: 5)
        web.navigationDelegate = nil
        return web
    }

    private func waitFor(_ web: WKWebView, _ condition: String) async throws {
        for _ in 0..<100 {
            if try await web.evaluateJavaScript(condition) as? Bool == true { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTFail("Timed out waiting for local form automation")
    }

    private func javaScriptString(_ value: String) throws -> String {
        try XCTUnwrap(String(data: JSONEncoder().encode(value), encoding: .utf8))
    }
}

@MainActor
private final class FixtureNavigationDelegate: NSObject, WKNavigationDelegate {
    let loaded: XCTestExpectation
    init(loaded: XCTestExpectation) { self.loaded = loaded }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { loaded.fulfill() }
}
