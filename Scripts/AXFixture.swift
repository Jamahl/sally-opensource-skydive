import AppKit
import ApplicationServices
// Give the same synthetic window different host applications without changing
// production bundle detection or ever sending input to the real frontmost app.
struct NSRunningApplication {
    static var testBundle: String?
    var bundleIdentifier: String? { Self.testBundle }
    var localizedName: String? { nil }
    var bundleURL: URL? { nil }
    init?(processIdentifier: pid_t) { guard processIdentifier == 99999999 else { return nil } }
}
var attrs = [AXUIElement:[String:Any]]()
var pressed = [AXUIElement]()
var secure = false
var failedFocus = false
var turnsSecure = false
var cancelBeforeWrite = false
var changingRank: AXUIElement?
var switchTabOnWrite = false
let app = AXUIElementCreateApplication(99999999)
func add(_ attributes: [String:Any]) -> AXUIElement {
    let node = AXUIElementCreateApplication(Int32(80000000 + attrs.count))
    attrs[node] = attributes
    return node
}
let lbl = add(["AXRole":"AXStaticText", "AXValue":"E-mail :"])
let siteSearch = add(["AXRole":"AXTextField","AXPlaceholderValue":"Search this site"])
let userField = add(["AXRole":"AXTextField","AXDescription":"Username or email"])
let email = add(["AXRole":"AXTextField","AXTitleUIElement":lbl])
let note = add(["AXRole":"AXTextArea", "AXDescription":"Notes"])
let password = add(["AXRole":"AXTextField","AXSubrole":"AXSecureTextField","AXTitle":"PIN"])
let hidden = add(["AXRole":"AXTextField","AXProtectedContent":true,"AXTitle":"Hidden"])
let disabled = add(["AXRole":"AXButton","AXEnabled":false,"AXTitle":"Disabled"])
let insecure = add(["AXRole":"AXTextField","AXPlaceholderValue":"Your pass code"])
let click = add(["AXRole":"AXButton","AXTitle":"Tap this"])
var point = CGPoint(x:50,y:90)
var size = CGSize(width:75,height:30)
attrs[click]!["AXPosition"] = AXValueCreate(.cgPoint,&point)!
attrs[click]!["AXSize"] = AXValueCreate(.cgSize,&size)!
let window = add(["AXRole":"AXWindow","AXDocument":"https://example.invalid","AXTitle":"sample","AXChildren":[email,note,password,hidden,disabled,insecure,click]])
attrs[app] = ["AXFrontmost":true,"AXFocusedWindow":window,"AXFocusedUIElement":note]
func AXIsProcessTrusted() -> Bool { true }
func IsSecureEventInputEnabled() -> Bool { secure }
func AXUIElementCopyAttributeValue(_ e: AXUIElement, _ name: CFString, _ out: UnsafeMutablePointer<CFTypeRef?>) -> AXError {
    guard let entry = attrs[e]?[name as String] else { return .noValue }
    if name as String == "AXValue" && e != lbl {
        assert(["AXStaticText","AXListMarker","AXHeading","AXCheckBox"].contains(attrs[e]?["AXRole"] as? String ?? "") ||
               e == email || e == siteSearch || e == address || e == userField || attrs[e]?["AXSubrole"] as? String == "AXSwitch")
        if e == changingRank { attrs[e]!["AXValue"] = "99." }
    }
    out.pointee = entry as AnyObject
    return .success
}
func AXUIElementCopyMultipleAttributeValues(_ e: AXUIElement, _ names: CFArray, _ options: AXCopyMultipleAttributeOptions, _ out: UnsafeMutablePointer<CFArray?>) -> AXError {
    let names = names as! [String]
    assert(!names.contains("AXValue"))
    var error = AXError.noValue
    let sentinel = AXValueCreate(.axError, &error)!
    out.pointee = names.map { attrs[e]?[$0] ?? sentinel } as CFArray
    return .success
}
func AXUIElementCopyActionNames(_ e: AXUIElement, _ out: UnsafeMutablePointer<CFArray?>) -> AXError {
    out.pointee = (attrs[e]?["actions"] as? [String] ?? []) as CFArray
    return .success
}
func AXUIElementPerformAction(_ e: AXUIElement, _ name: CFString) -> AXError {
    assert(name as String == "AXPress")
    if attrs[e]?["AXSubrole"] as? String == "AXSwitch" {
        attrs[e]!["AXValue"] = (attrs[e]!["AXValue"] as! Int) == 0 ? 1 : 0
    }
    pressed.append(e)
    return .success
}
@discardableResult func AXUIElementSetAttributeValue(_ e: AXUIElement, _ name: CFString, _ val: CFTypeRef) -> AXError {
    if name as String == "AXFocused" {
        if !failedFocus { attrs[app]!["AXFocusedUIElement"] = e }
        if turnsSecure { attrs[e]!["AXSubrole"] = "AXSecureTextField" }
        if cancelBeforeWrite { withUnsafeCurrentTask { $0?.cancel() } }
    } else if name as String == "AXValue" || name as String == "AXSelectedTextRange" {
        attrs[e]![name as String] = val
        if switchTabOnWrite { attrs[window]!["AXDocument"] = "https://different.invalid" }
    } else { fatalError("Unexpected mutation") }
    return .success
}
func shouldFail(_ f: () throws -> Void) {
    do { try f(); fatalError("Expected rejection") }
    catch { print("Rejected", error.localizedDescription) }
}
let controller = MacControls(pid: 99999999)
let expected = try controller.windowIdentity()
let labels = try controller.discover()
print(labels)
assert(labels.map(\.name) == ["E-mail :", "Notes", "Tap this"])
assert(labels.last?.frame == CGRect(origin: point, size: size))
try controller.checkTypingTarget()
try controller.click("Tap this")
assert(pressed == [click])
try controller.focus("e mail")
try controller.fill("email", with:"alpha@example.invalid")
assert(attrs[email]!["AXValue"] as? String == "alpha@example.invalid")
shouldFail { try controller.focus("mail") }
// Sally hands a request to Muse on this error alone, so nothing may have been touched.
do { try controller.fill("reminder", with: "call mum"); fatalError("Expected rejection") }
catch is ControlNotFound { assert(attrs[email]!["AXValue"] as? String == "alpha@example.invalid") }
shouldFail { try controller.fill("tap this", with:"wrong") }
shouldFail { try controller.fill("PIN",with:"wrong") }
secure = true
shouldFail { try controller.checkTypingTarget() }
shouldFail { try controller.fill("email",with:"wrong") }
secure = false
failedFocus = true
attrs[app]!["AXFocusedUIElement"] = password
shouldFail { try controller.checkTypingTarget() }
shouldFail { try controller.fill("email",with:"wrong") }
let duplicate = add(["AXRole":"AXTextField","AXTitle":"email"])
attrs[window]!["AXChildren"] = [duplicate,email]
shouldFail { try controller.fill("email",with:"wrong") }
let guarded = MacControls(pid:99999999, expected:expected)
attrs[window]!["AXDocument"] = "new doc"
shouldFail { try guarded.focus("email") }
attrs[app]!["AXFrontmost"] = false
shouldFail { try controller.focus("email") }
assert(attrs[email]!["AXValue"] as? String == "alpha@example.invalid")
attrs[app]!["AXFrontmost"] = true
attrs[window]!["AXChildren"] = [email,click]
failedFocus = false
turnsSecure = true
shouldFail { try controller.fill("email", with:"wrong") }
attrs[email]!["AXSubrole"] = nil
turnsSecure = false
attrs[app]!["AXFocusedUIElement"] = note
cancelBeforeWrite = true
let finished = DispatchSemaphore(value: 0)
Task.detached {
    defer { finished.signal() }
    do { try controller.fill("email", with:"wrong"); fatalError("Expected cancellation") }
    catch is CancellationError { print("Cancelled before write") }
    catch { fatalError("Expected cancellation") }
}
func waitForCancellation() {
    guard finished.wait(timeout: .now() + 3) == .success else { fatalError("Timeout") }
    cancelBeforeWrite = false
}
waitForCancellation()
assert(attrs[email]!["AXValue"] as? String == "alpha@example.invalid")
let tabItem = add(["AXTitle": "New Tab", "AXEnabled": true])
let fileMenu = add(["AXChildren": [tabItem]])
let fileItem = add(["AXTitle": "File", "AXChildren": [fileMenu]])
let bar = add(["AXChildren": [fileItem]])
attrs[app]!["AXMenuBar"] = bar
pressed = []
let dispatched = try controller.pressFileCommand("command t")
assert(dispatched && pressed == [tabItem])
attrs[tabItem]!["AXEnabled"] = false
shouldFail { _ = try controller.pressFileCommand("command t") }
let missing = try controller.pressFileCommand("command n")
assert(!missing && pressed == [tabItem])
print("Passed AX and browser menu fixtures")

// Simulate a scrolled news page with long headlines, duplicate links and noisy chrome.
let originalChildren = attrs[window]!["AXChildren"]
func pageNode(_ role: String, _ y: Int, _ name: String, _ url: String, classes: [String] = []) -> AXUIElement {
    var pos = CGPoint(x: 40, y: y)
    var extent = CGSize(width: 490, height: role == "AXWebArea" ? 600 : 35)
    return add(["AXRole":role, "AXTitle":name, "AXURL":URL(string: url)!, "AXDOMClassList":classes,
                "AXPosition": AXValueCreate(.cgPoint, &pos)!, "AXSize":AXValueCreate(.cgSize, &extent)!])
}
let page = pageNode("AXWebArea", 50, "News", "https://www.techmeme.com/")
let nav = pageNode("AXLink", 60, "About", "https://www.techmeme.com/about")
let one = pageNode("AXLink", 120, String(repeating:"A",count:156), "https://news.example/one", classes:["ourh"])
let two = pageNode("AXLink", 450, String(repeating:"B",count:170), "https://news.example/two", classes:["ourh"])
let duplicateLink = pageNode("AXLink", 130, String(repeating:"A",count:156), "https://news.example/one", classes:["ourh"])
let tweet = pageNode("AXLink", 250, String(repeating:"T",count:200), "https://x.com/test")
let ad = pageNode("AXLink", 320, "Sponsor Techmeme", "https://www.techmeme.com/about#aot")
let sidebarStory = pageNode("AXLink", 143, "An unrelated story in the news sidebar", "https://example.org/side", classes:["nfdl","ourh"])
let offscreen = pageNode("AXLink", -95, String(repeating:"C",count:152), "https://news.example/old", classes:["ourh"])
attrs[window]!["AXChildren"] = [click, page]
attrs[page]!["AXChildren"] = [nav, two, ad, offscreen, tweet, duplicateLink, one, sidebarStory]
pressed = []
try controller.clickLink(2, all: false)
assert(pressed == [two])
shouldFail { try controller.clickLink(3, all: false) }
try controller.clickLink(2, all: true)
assert(pressed == [two, one])
attrs[window]!["AXChildren"] = originalChildren
print("Passed visible headline and page-order checks")

func checkNamedSections() throws {
    let saved = attrs
    defer { attrs = saved }
    let newest = pageNode("AXHeading", 80, "Newest", "https://www.techmeme.com/")
    let find = pageNode("AXLink", 180, "Find", "https://www.techmeme.com/#1", classes: ["ii"])
    let copy = pageNode("AXLink", 210, "The same story again", "https://example.org/side", classes: ["nfdl", "ourh"])
    let next = pageNode("AXLink", 260, "Another sidebar story", "https://example.org/another", classes: ["nfdl", "ourh"])
    let other = pageNode("AXHeading", 350, "Other news", "https://www.techmeme.com/")
    let sidebar = add(["AXRole":"AXGroup", "AXSubrole":"AXLandmarkComplementary",
                       "AXChildren":[newest, nav, sidebarStory, find, copy, next, other, two]])
    attrs[window]!["AXChildren"] = [page]
    attrs[page]!["AXChildren"] = [one, sidebar]
    pressed = []
    try controller.clickLink(1, all: false, section: "newest")
    try controller.clickLink(2, all: false, section: "Newest")
    shouldFail { try controller.clickLink(3, all: false, section: "newest") }
    shouldFail { try controller.clickLink(1, all: false, section: "missing") }
    attrs[other]!["AXTitle"] = "Newest"
    shouldFail { try controller.clickLink(1, all: false, section: "newest") }
    assert(pressed == [sidebarStory, next])
    attrs[page]!["AXURL"] = URL(string: "https://feed.example/")!
    attrs[newest]!["AXTitle"] = ""
    attrs[newest]!["AXChildren"] = [add(["AXRole":"AXStaticText","AXValue":"Latest News"])]
    let short = pageNode("AXLink", 195, "Markets", "https://feed.example/markets")
    attrs[sidebar]!["AXChildren"] = [newest, add(["AXRole":"AXHeading", "AXChildren":[short]])]
    try controller.clickLink(1, all: false, section: "latest news")
    shouldFail { try controller.clickLink(2, all: false, section: "latest news") }
    assert(pressed == [sidebarStory, next, short])
    print("Passed named section, boundaries, duplicate destinations, ambiguity and sidebar checks")
}
try checkNamedSections()

func checkUnfamiliarFeed() throws {
    let feed = pageNode("AXWebArea", 50, "Index", "https://feed.example/")
    let main = add(["AXRole":"AXGroup", "AXSubrole":"AXLandmarkMain"])
    let byline = pageNode("AXLink", 105, "Author", "https://feed.example/author")
    let headline = pageNode("AXLink", 150, "Short", "https://feed.example/a")
    let second = pageNode("AXLink", 350, "Next", "https://feed.example/b")
    let firstCard = add(["AXRole":"AXGroup","AXSubrole":"AXDocumentArticle",
                         "AXChildren":[byline,add(["AXRole":"AXHeading","AXChildren":[headline]]),tweet]])
    let secondCard = add(["AXRole":"AXGroup","AXDOMClassList":["card"],"AXChildren":[nav,second]])
    attrs[second]!["AXChildren"] = [add(["AXRole":"AXHeading"])]
    let promo = add(["AXRole":"AXHeading","AXDOMClassList":["sponsored"],"AXChildren":[ad]])
    let sidebar = add(["AXRole":"AXGroup","AXSubrole":"AXLandmarkComplementary","AXChildren":[sidebarStory]])
    attrs[main]!["AXChildren"] = [firstCard,promo,secondCard,sidebar]
    attrs[feed]!["AXChildren"] = [nav,main]
    attrs[window]!["AXChildren"] = [feed]
    defer { attrs[window]!["AXChildren"] = originalChildren }
    pressed = []
    try controller.clickLink(2, all: false)
    assert(pressed == [second])
    attrs[second]!["AXChildren"] = []
    attrs[main]!["AXChildren"] = [second,headline]
    try controller.clickLink(1, all: false)
    try controller.clickLink(2, all: false)
    assert(pressed == [second,headline,second])
    attrs[main]!["AXChildren"] = [byline, one, ad, two]
    attrs[ad]!["AXDOMClassList"] = ["sponsored"]
    try controller.clickLink(2, all: false)
    attrs[ad]!["AXDOMClassList"] = []
    assert(pressed.last == two)

    // A higher title in the right column must not displace the lead story.
    // Menus and the breadcrumb are also list items but have no headline.
    let crumb = add(["AXRole":"AXListItem","AXChildren":[nav]])
    let lead = add(["AXRole":"AXListItem","AXChildren":[add(["AXRole":"AXHeading","AXChildren":[second]])]])
    attrs[main]!["AXChildren"] = [crumb,lead,firstCard]
    pressed = []
    try controller.clickLink(1, all: false)
    try controller.clickLink(2, all: false)
    assert(pressed == [second,headline])

    // A browser may clip an entire offscreen subtree to a zero-height edge.
    let clipped = pageNode("AXGroup",650,"","https://feed.example/hidden")
    var clippedSize = CGSize(width: 200, height: 0)
    attrs[clipped]!["AXSize"] = AXValueCreate(.cgSize,&clippedSize)!
    attrs[clipped]!["AXChildren"] = (0..<2100).map { _ in add(["AXRole":"AXStaticText"]) }
    attrs[main]!["AXChildren"] = [clipped,firstCard,lead]
    try controller.clickLink(2, all: false)
    assert(pressed.last == second)

    // Related links embedded in the body of an editorial card do not replace it.
    let feature = pageNode("AXLink", 215, "The main destination for a feature card", "https://feed.example/feature")
    var featureSize = CGSize(width: 490,height: 130)
    attrs[feature]!["AXSize"] = AXValueCreate(.cgSize,&featureSize)!
    let related = pageNode("AXLink", 310, "A related headline nested inside the card", "https://feed.example/extra")
    let wrap = add(["AXRole":"AXGroup","AXSubrole":"AXDocumentArticle",
                    "AXChildren":[feature,add(["AXRole":"AXHeading","AXChildren":[related]])]])
    attrs[main]!["AXChildren"] = [one, wrap, two]
    try controller.clickLink(2, all: false)
    assert(pressed.last == feature)
}
try checkUnfamiliarFeed()
print("Passed independent article cards, nested headings, sidebar, byline, sponsored and flat link checks")

// Chromium exposes Hacker News as table rows with a static rank and separate
// vote, title and domain links. The next row contains the byline and discussion.
func rankedNode(_ role: String, _ x: Int, _ y: Int, _ width: Int,
                _ name: String, _ url: String = "https://news.ycombinator.com/") -> AXUIElement {
    let item = pageNode(role, y, name, url)
    var pt = CGPoint(x: x, y: y), extent = CGSize(width: width, height: 17)
    attrs[item]!["AXPosition"] = AXValueCreate(.cgPoint, &pt)!
    attrs[item]!["AXSize"] = AXValueCreate(.cgSize, &extent)!
    if role == "AXStaticText" || role == "AXListMarker" { attrs[item]!["AXValue"] = name }
    return item
}

func checkRankedLinks() throws {
    let home = "https://news.ycombinator.com/"
    let feed = pageNode("AXWebArea", 50, "Hacker News", home)
    let table = add(["AXRole":"AXTable"])
    let heading = rankedNode("AXLink", 70, 64, 39, "new", home + "newest")
    let first = rankedNode("AXLink", 90, 101, 32, "Tiny", "https://example.org/repeat")
    let second = rankedNode("AXLink", 90, 151, 88, "Ask HN", home + "item?id=2")
    let third = rankedNode("AXLink", 90, 201, 60, "Repeated", "https://example.org/repeat")
    let n1 = rankedNode("AXStaticText", 61, 100, 14, "1.")
    let n2 = rankedNode("AXStaticText", 61, 150, 14, "2.")
    let n3 = rankedNode("AXStaticText", 61, 200, 14, "3.")
    let vote = rankedNode("AXLink", 75, 152, 12, "Upvote", home + "vote?id=2")
    let domain = rankedNode("AXLink", 127, 102, 94, "example.org", home + "from?site=example.org")
    let user = rankedNode("AXLink", 90, 121, 32, "Ada", home + "user?id=ada")
    let comments = rankedNode("AXLink", 153, 121, 83, "2 comments", home + "item?id=1")
    let r1 = add(["AXRole":"AXRow", "AXChildren":[n1,first,domain]])
    let r2 = add(["AXRole":"AXRow", "AXDOMClassList":["athing","submission"], "AXChildren":[n2,vote,second]])
    let r3 = add(["AXRole":"AXRow", "AXChildren":[n3,third]])
    attrs[table]!["AXChildren"] = [r3, r1, user, comments, r2]
    attrs[feed]!["AXChildren"] = [heading,table]
    attrs[window]!["AXChildren"] = [feed]
    defer { attrs[window]!["AXChildren"] = originalChildren }
    pressed = []
    try controller.clickLink(2, all: false)
    try controller.clickLink(3, all: false)
    try controller.clickLink(2, all: true)
    assert(pressed == [second,third,first])
    let redirected = try controller.pageReady(URL(string:"https://hackernews.com/")!)
    assert(redirected)
    attrs[table]!["AXChildren"] = [r2,r3]
    pressed = []
    try controller.clickLink(2, all: false)
    try controller.clickLink(2, all: false, visible: true)
    assert(pressed == [second,third])
    func noGuess(_ position: Int) {
        do { try controller.clickLink(position, all: false); fatalError("Picked an unrelated link") }
        catch is VisualLookup { fatalError("A missing rank must not fall through to visual guessing") }
        catch { assert(pressed == [second,third]) }
    }
    noGuess(1)
    changingRank = n2
    noGuess(2)
    changingRank = nil
    attrs[n2]!["AXValue"] = "3."
    noGuess(3)
    attrs[n2]!["AXValue"] = "2."
    attrs[r2]!["AXChildren"] = [n2, vote]
    noGuess(2)
    attrs[table]!["AXChildren"] = [heading,user,comments]
    noGuess(2)
    // Ordinary HTML ordered lists use AXListMarker, with no Hacker News classes.
    attrs[feed]!["AXURL"] = URL(string:"https://example.org/results")!
    attrs[table]!["AXRole"] = "AXList"
    attrs[n1]!["AXRole"] = "AXListMarker"
    attrs[n2]!["AXRole"] = "AXListMarker"
    attrs[table]!["AXChildren"] = [n1,first,domain,user,comments,n2,second]
    pressed = []
    try controller.clickLink(2, all: false)
    assert(pressed == [second])
}
try checkRankedLinks()
print("Passed numbered stories, repeated destinations, scrolled ranks, changing lists and ordinary ordered lists")

let address = add(["AXRole":"AXTextField","AXSubrole":"AXSearchField","AXTitle":"Address and search bar"])
let protected = add(["AXRole":"AXTextField","AXSubrole":"AXSecureTextField","AXPlaceholderValue":"Username"])
let readOnly = add(["AXRole":"AXTextField","AXTitle":"Search","AXReadOnly":true])
let secondSearch = add(["AXRole":"AXSearchField","AXTitle":"Products"])
attrs[window]!["AXChildren"] = [address, page]
attrs[page]!["AXChildren"] = [siteSearch, userField, protected, readOnly, email]
try controller.fill("search", with: "local AI")
try controller.fill("username", with: "sam_lee")
assert(attrs[siteSearch]!["AXValue"] as? String == "local AI")
assert(attrs[userField]!["AXValue"] as? String == "sam_lee")
assert(attrs[address]!["AXValue"] == nil && attrs[protected]!["AXValue"] == nil)
attrs[page]!["AXChildren"] = [siteSearch, add(["AXRole":"AXTextField","AXTitle":"Search products"])]
shouldFail { try controller.fill("search", with: "wrong") }
attrs[page]!["AXChildren"] = [secondSearch]
try controller.focus("search")
assert(attrs[app]!["AXFocusedUIElement"] as! AXUIElement == secondSearch)
attrs[page]!["AXChildren"] = []
shouldFail { try controller.fill("search", with: "wrong") }
assert(attrs[address]!["AXValue"] == nil)
attrs[window]!["AXChildren"] = originalChildren
print("Passed browser search and username checks")

func checkBrowserSearch() throws {
    let original = attrs
    defer { attrs = original; NSRunningApplication.testBundle = nil }
    NSRunningApplication.testBundle = "com.google.Chrome"
    let browser = MacControls(pid: 99999999)
    let toolbar = add(["AXRole":"AXToolbar", "AXParent":window])
    attrs[address]!["AXParent"] = toolbar
    attrs[app]!["AXEnhancedUserInterface"] = true
    attrs[app]!["AXFocusedUIElement"] = address
    var keys = [String]()
    let query = "the best decision models"
    try browser.search(query) { keys.append($0) }
    assert(keys == ["return"] && attrs[address]!["AXValue"] as? String == query)
    attrs[siteSearch]!["AXTitle"] = "Address and search bar"
    attrs[siteSearch]!["AXParent"] = page
    attrs[page]!["AXParent"] = toolbar
    attrs[app]!["AXFocusedUIElement"] = siteSearch
    keys.removeAll()
    try browser.search("example.com?x=C++&a=1") { key in
        keys.append(key)
        if key == "command l" { attrs[app]!["AXFocusedUIElement"] = address }
    }
    assert(keys == ["command l", "return"] && attrs[siteSearch]!["AXValue"] as? String == "local AI")
    assert(attrs[address]!["AXValue"] as? String == "https://www.google.com/search?q=example.com?x%3DC%2B%2B%26a%3D1")
    keys.removeAll()
    switchTabOnWrite = true
    shouldFail { try browser.search(query) { keys.append($0) } }
    switchTabOnWrite = false
    assert(keys.isEmpty)
    attrs[app]!["AXFocusedUIElement"] = siteSearch
    shouldFail { try browser.search(query) { keys.append($0) } }
    assert(keys == ["command l"] && attrs[siteSearch]!["AXValue"] as? String == "local AI")
    let results = "https://www.google.com/search?q=the+best+decision+models&source=chrome"
    attrs[window]!["AXDocument"] = results
    attrs[window]!["AXChildren"] = [page]
    attrs[page]!["AXChildren"] = [siteSearch]
    let stale = try browser.searchReady(query)
    attrs[page]!["AXURL"] = results
    let loaded = try browser.searchReady(query)
    let different = try browser.searchReady("other query")
    assert(!stale && loaded && !different)
    print("Passed address bar, page impersonation, tab change and results checks")
}
try checkBrowserSearch()

let topNav = add(["AXRole":"AXGroup", "AXSubrole":"AXLandmarkNavigation", "AXChildren":[nav]])
attrs[nav]!["AXTitle"] = "Leaderboard"
attrs[page]!["AXChildren"] = [topNav, one, two]
attrs[window]!["AXChildren"] = [page]
pressed = []
try controller.click("letter boards")
try controller.clickLink(1, all: false)
assert(pressed == [nav, one])
attrs[two]!["AXTitle"] = "Leaderboard"
try controller.click("Leaderboard")
assert(pressed.last == nav)
attrs[page]!["AXChildren"] = [nav, two]
shouldFail { try controller.click("Leaderboards") }
let btSwitch = add(["AXRole":"AXCheckBox", "AXSubrole":"AXSwitch", "AXTitle":"Bluetooth", "AXValue":1])
attrs[window]!["AXChildren"] = [btSwitch]
pressed = []
let didChange = try controller.setBluetooth(false)
let noChange = try controller.setBluetooth(false)
assert(didChange && noChange && pressed == [btSwitch])
try controller.click("Bluetooth")
assert(pressed == [btSwitch, btSwitch])
let stuck = add(["AXRole":"AXCheckBox", "AXTitle":"Stuck", "AXValue":0])
attrs[window]!["AXChildren"] = [stuck]
shouldFail { try controller.click("Stuck") }
assert(pressed.filter { $0 == stuck }.count == 1)
attrs[window]!["AXChildren"] = originalChildren
print("Passed main link, navigation, ambiguous label and Bluetooth checks")

// A long page must not discard its visible controls or count a truncated list.
var hitElement: AXUIElement?
func AXUIElementCopyElementAtPosition(_ app: AXUIElement, _ x: Float, _ y: Float,
                                     _ out: UnsafeMutablePointer<AXUIElement?>) -> AXError {
    out.pointee = hitElement
    return hitElement == nil ? .noValue : .success
}
do {
    let original = attrs
    defer { attrs = original; hitElement = nil; pressed = [] }
    let header = pageNode("AXGroup", 60, "", "https://theguardian.com/")
    attrs[header]!["AXSubrole"] = "AXLandmarkBanner"
    let logo = pageNode("AXLink", 60, "The Guardian - Back to home The Guardian", "https://www.theguardian.com/")
    let mention = pageNode("AXLink", 140, "Guardian", "https://www.theguardian.com/story")
    attrs[window]!["AXChildren"] = [page]
    attrs[page]!["AXChildren"] = [header, mention]
    attrs[header]!["AXChildren"] = [logo]
    hitElement = logo
    pressed = []
    var snapshot = try controller.snapshot()
    snapshot.prefetched = true
    try MacControls(pid: 99999999, cached: snapshot).click("Guardian logo")
    assert(pressed == [logo])
    hitElement = mention
    shouldFail { try controller.click("Guardian logo") }
    let captions = [(text: "The Guardian", frame: CGRect(x: 50,y: 142,width: 90,height: 22))]
    let wrong = try controller.visibleControls(at: captions, named: "Guardian logo")
    assert(wrong.isEmpty && pressed.count == 1)
    hitElement = logo
    attrs[logo]!["AXTitle"] = "Home"
    attrs[logo]!["AXURL"] = URL(string: "https://www.example.com/")!
    try controller.click("Example logo")
    assert(pressed == [logo, logo])
    shouldFail { try controller.click("Guardian logo") }
    attrs[logo]!["AXTitle"] = "Blue River – Homepage"
    try controller.click("Blue River wordmark")
    assert(pressed.count == 3)
    print("Passed live header, logo, decoy text and covered target checks")
}
do {
    let original = attrs
    defer { attrs = original; hitElement = nil; pressed = [] }
    attrs[window]!["AXChildren"] = [page]
    let byline = pageNode("AXStaticText", 90, "Satya Nadella / ", "https://example.org/")
    let item = pageNode("AXGroup", 90, "", "https://example.org/", classes: ["item"])
    attrs[item]!["AXChildren"] = [byline, one]
    attrs[page]!["AXChildren"] = [nav, item, two]
    hitElement = one
    pressed = []
    try controller.click("article by Satya")
    assert(pressed == [one])
    shouldFail { try controller.click("article by Sat") }
    let cell = CGRect(x: 420, y: 115, width: 180, height: 90)
    try controller.clickInside(cell, role: "link") { _ in }
    assert(pressed == [one, one])
    shouldFail { try controller.clickInside(.infinite, role: "link") { _ in } }
    hitElement = nav
    shouldFail { try controller.clickInside(cell, role: "link") { _ in } }
    assert(pressed.count == 2)
    attrs[page]!["AXURL"] = URL(string: "https://x.com/home")!
    let profile = pageNode("AXLink", 85, "Marc Andreessen", "https://x.com/pmarca")
    let post = pageNode("AXLink", 85, "1h", "https://x.com/pmarca/status/123")
    let other = pageNode("AXLink", 85, "2h", "https://x.com/other/status/567")
    attrs[item]!["AXSubrole"] = "AXDocumentArticle"
    attrs[item]!["AXChildren"] = [profile, other, post]
    attrs[page]!["AXChildren"] = [item]
    hitElement = post
    try controller.click("tweet by Marc")
    assert(pressed.last == post)
    attrs[other]!["AXURL"] = URL(string: "https://x.com/pmarca/status/567")!
    shouldFail { try controller.click("tweet by Marc") }
    assert(pressed.count == 3)
    print("Passed author, grid, covered target and ambiguity checks")
}
let noise = (0..<2400).map { _ in add(["AXRole":"AXStaticText"]) }
let below = pageNode("AXGroup", 900, "Below viewport", "https://news.example/")
attrs[below]!["AXChildren"] = noise
attrs[window]!["AXChildren"] = [page]
attrs[page]!["AXChildren"] = [below, topNav, siteSearch, one]
pressed = []
let visibleSnapshot = try controller.snapshot()
assert(visibleSnapshot.complete)
try controller.click("Leaderboards")
try controller.fill("search", with: "visible")
try controller.clickLink(1, all: false)
assert(pressed == [nav, one])
attrs[page]!["AXChildren"] = [topNav, one] + noise + [siteSearch]
let partialSnapshot = try controller.snapshot()
assert(!partialSnapshot.complete && partialSnapshot.targets.count == 2)
let cachedController = MacControls(pid: 99999999, cached: partialSnapshot)
let planning = try cachedController.discover()
assert(planning.count == 2)
hitElement = nav
pressed = []
try cachedController.click("Leaderboards")
hitElement = one
shouldFail { try cachedController.click("Leaderboards") }
shouldFail { try controller.clickLink(1, all: false) }
assert(pressed == [nav])
attrs[siteSearch]!["AXPosition"] = attrs[click]!["AXPosition"]
attrs[siteSearch]!["AXSize"] = attrs[click]!["AXSize"]
hitElement = siteSearch
let line = CGRect(x: 60, y: 95, width: 70, height: 16)
try controller.resolveField("search", text: "recovered", lines: [line])
assert(attrs[siteSearch]!["AXValue"] as? String == "recovered")
attrs[siteSearch]!["AXSubrole"] = "AXSecureTextField"
shouldFail { try controller.resolveField("search", text: "wrong", lines: [line]) }
assert(attrs[siteSearch]!["AXValue"] as? String == "recovered")
attrs[siteSearch]!["AXSubrole"] = nil
attrs[window]!["AXChildren"] = originalChildren
print("Passed 2,400-node viewport, partial planning, hit-testing and protected-field checks")

attrs[window]!["AXChildren"] = [page]
let destinationURL = URL(string:"https://techmeme.com")!
attrs[page]!["AXLoaded"] = false
let loading = try controller.pageReady(destinationURL)
attrs[page]!["AXLoaded"] = true
let wrongPage = try controller.pageReady(URL(string:"https://techmeme.com/other")!)
let readyPage = try controller.pageReady(destinationURL)
assert(!loading && !wrongPage && readyPage)
attrs[window]!["AXChildren"] = originalChildren
print("Passed dependent navigation readiness checks")

// Cursor lookup must not depend on page order or scan through the entire window.
attrs[one]!["AXWindow"] = window
let linkText = add(["AXRole":"AXStaticText", "AXParent":one])
hitElement = linkText
let hoverPoint = CGPoint(x: 100, y: 126)
pressed = []
try controller.clickCursorLink { hoverPoint }
assert(pressed == [one])
hitElement = click
shouldFail { try controller.clickCursorLink { CGPoint(x: 60, y: 98) } }
hitElement = one
attrs[one]!["AXWindow"] = page
shouldFail { try controller.clickCursorLink { hoverPoint } }
attrs[one]!["AXWindow"] = window
var hitCount = 0
shouldFail {
    try controller.clickCursorLink {
        hitCount += 1
        if hitCount == 2 { hitElement = two }
        return hoverPoint
    }
}
assert(pressed == [one])
print("Passed cursor link, nested text, non-link, wrong window and movement checks")

attrs[window]!["AXChildren"] = [page]
attrs[page]!["AXChildren"] = [siteSearch, userField]
attrs[app]!["AXFocusedUIElement"] = siteSearch
let selectedInput = try controller.prepareInput(named: nil, point: nil)
try controller.verifyInput(selectedInput)
attrs[app]!["AXFocusedUIElement"] = address
hitElement = userField
let focusedBar = try controller.prepareInput(named: nil, point: CGPoint(x: 60, y: 98))
try controller.verifyInput(focusedBar)
assert(asElement(app.read("AXFocusedUIElement")) == address)
attrs[app]!["AXFocusedUIElement"] = userField
shouldFail { try controller.verifyInput(focusedBar) }
shouldFail { try controller.verifyInput(selectedInput) }
attrs[app]!["AXFocusedUIElement"] = password
shouldFail { _ = try controller.prepareInput(named: nil, point: nil) }
attrs[app]!["AXFocusedUIElement"] = click
shouldFail { _ = try controller.prepareInput(named: nil, point: nil) }
attrs[siteSearch]!["AXWindow"] = window
hitElement = siteSearch
let pointedInput = try controller.prepareInput(named: nil, point: CGPoint(x: 60, y: 98))
try controller.verifyInput(pointedInput)
assert(pointedInput.name == selectedInput.name)
attrs[app]!["AXFocusedUIElement"] = click
attrs[page]!["AXChildren"] = [userField]
let onlyInput = try controller.prepareInput(named: nil, point: nil)
try controller.verifyInput(onlyInput)
assert(onlyInput.name != selectedInput.name)
attrs[window]!["AXChildren"] = originalChildren
print("Passed focused, ambiguous, protected, pointed, unique and changed input checks")

let paragraph = "🍏 We met today. Bring blue shoes."
attrs[app]!["AXFocusedUIElement"] = siteSearch
attrs[siteSearch]!["AXValue"] = paragraph
var caret = CFRange(location: paragraph.utf16.count, length: 0)
attrs[siteSearch]!["AXSelectedTextRange"] = AXValueCreate(.cfRange, &caret)!
try controller.selectText("the last three words")
try controller.selectText("this sentence")
try controller.selectText("the phrase blue shoes")
var chosen = CFRange()
assert(AXValueGetValue(attrs[siteSearch]!["AXSelectedTextRange"] as! AXValue, .cfRange, &chosen))
assert((paragraph as NSString).substring(with: NSRange(location: chosen.location, length: chosen.length)) == "blue shoes")
let editorText = "\n🍏 The opening.\n\n  \nThe next paragraph.\n"
attrs[siteSearch]!["AXValue"] = editorText
attrs[siteSearch]!["AXSelectedTextRange"] = nil
for (index, expectedText) in [(1,"🍏 The opening."),(2,"The next paragraph."),(-1,"The next paragraph.")] {
    try controller.selectParagraph(index, pageOnly: false)
    assert(AXValueGetValue(attrs[siteSearch]!["AXSelectedTextRange"] as! AXValue, .cfRange, &chosen))
    assert((editorText as NSString).substring(with:NSRange(location:chosen.location,length:chosen.length)) == expectedText)
}
shouldFail { try controller.selectParagraph(3, pageOnly:false) }
shouldFail { try controller.selectText("not present") }
attrs[siteSearch]!["AXValue"] = "blue blue"
shouldFail { try controller.selectText("blue") }
attrs[app]!["AXFocusedUIElement"] = password
shouldFail { try controller.selectText("this word") }
shouldFail { try controller.selectParagraph(1, pageOnly:false) }
attrs[app]!["AXFocusedUIElement"] = note
attrs[tabItem]!["AXEnabled"] = true
let pickedMenu = try controller.pressMenu("file", title: "new tab")
assert(pickedMenu && pressed.last == tabItem)
print("Passed UTF-16 selection, repeated phrases, protected text and app menus")

let bodyFirst = pageNode("AXGroup", 125, "", "https://example.org")
let lead = pageNode("AXStaticText", 125, "This story begins with", "https://example.org")
let inline = pageNode("AXLink", 126, "a link", "https://example.org")
let inlineText = pageNode("AXStaticText", 126, "a link.", "https://example.org")
attrs[inline]!["AXChildren"] = [inlineText]
attrs[bodyFirst]!["AXChildren"] = [lead, inline]
let later = pageNode("AXStaticText", 220, "The second paragraph contains a separate thought.", "https://example.org")
let header = pageNode("AXHeading", 60, "", "https://example.org")
let ignored = pageNode("AXStaticText", 70, "This heading must never be copied as a paragraph.", "https://example.org")
attrs[header]!["AXChildren"] = [ignored]
let outside = pageNode("AXStaticText", 880, "This paragraph is not visible yet.", "https://example.org")
attrs[window]!["AXChildren"] = [page]
attrs[page]!["AXChildren"] = [header, later, bodyFirst, outside, password]
let firstText = try controller.pageParagraph(1)
let secondText = try controller.pageParagraph(2)
let lastText = try controller.pageParagraph(-1)
assert(firstText == "This story begins with a link." && secondText == lastText && lastText.hasPrefix("The second"))
shouldFail { _ = try controller.pageParagraph(3) }
attrs[page]!["AXChildren"] = [bodyFirst]
attrs[bodyFirst]!["AXChildren"] = [lead, inline, later]
let flattened = try controller.pageParagraph(2)
assert(flattened == secondText)
func checkArticleParagraphs() throws {
    let original = attrs
    defer { attrs = original; NSRunningApplication.testBundle = nil }
    NSRunningApplication.testBundle = "com.google.Chrome"
    attrs[app]!["AXEnhancedUserInterface"] = true
    let browser = MacControls(pid: 99999999)
    func line(_ y: Int, _ text: String, _ style: String = "") -> AXUIElement {
        let run = pageNode("AXStaticText", y, text, "https://example.org")
        return add(["AXRole":"AXGroup", "AXDOMClassList":[style], "AXChildren":[run]])
    }
    attrs[header]!["AXValue"] = 1
    let digest = add(["AXRole":"AXHeading", "AXValue":2, "AXChildren":[add(["AXRole":"AXStaticText","AXValue":"In short:"])]])
    let opening = line(330, "Rain returns", "p_body__1")
    let strong = add(["AXRole":"AXGroup", "AXSubrole":"AXStrongStyleGroup","AXChildren":[inlineText]])
    attrs[bodyFirst]!["AXChildren"] = [lead, strong]
    for element in [lead,inlineText] {
        var position = CGPoint(x: 42, y: 411)
        attrs[element]!["AXPosition"] = AXValueCreate(.cgPoint, &position)!
    }
    let article = add(["AXRole":"AXGroup", "AXSubrole":"AXDocumentArticle", "AXChildren":[
        line(61, "An unlabelled lead image caption."), header,
        line(93, "By science reporter Ada Sample"), line(131, "Yesterday at noon", "Title_meta__a12"),
        line(169, "A picture of the mountains.", "Figure_caption__3a"), digest,
        line(220, "The summary comes first.", "p_short__2"), opening, bodyFirst
    ]])
    attrs[page]!["AXChildren"] = [article]
    let first = try browser.pageParagraph(1)
    let second = try browser.pageParagraph(2)
    assert(first == "Rain returns" && second == firstText)
    let earlier = add(["AXRole":"AXGroup", "AXSubrole":"AXDocumentArticle", "AXChildren":[
        line(55, "First article."), digest, add(["AXRole":"AXList"]), line(90, "After the list.", "p_body__1")
    ]])
    attrs[page]!["AXChildren"] = [earlier, article]
    let previousArticle = try browser.pageParagraph(1)
    let afterList = try browser.pageParagraph(2)
    assert(previousArticle == "First article." && afterList == "After the list.")
    attrs[header]!["AXValue"] = ""
    func linkedLine(_ y: Int, _ text: String) -> AXUIElement {
        let link = line(y, text)
        attrs[link]!["AXRole"] = "AXLink"
        return add(["AXRole":"AXGroup", "AXChildren":[link]])
    }
    attrs[page]!["AXChildren"] = [article]
    attrs[article]!["AXChildren"] = [line(55, "Front page photograph."), header, line(115, "Introductory summary."),
                                   linkedLine(168, "Sam Lee"), linkedLine(210, "Share"), opening]
    let withoutLevel = try browser.pageParagraph(1)
    assert(withoutLevel == "Rain returns")
    let deck = add(["AXRole":"AXHeading", "AXDOMClassList":["story-dek"]])
    let secondStory = line(411, "The crew returned to shore.")
    attrs[article]!["AXChildren"] = [header, line(90, "Watch the evening report.", "video-player"),
                                   line(112, "Photograph courtesy of the club."), deck,
                                   opening, line(375, "A photo credit.", "image-credit"), secondStory]
    let afterCredits = try browser.pageParagraph(2)
    assert(afterCredits == "The crew returned to shore.")
    attrs[article]!["AXChildren"] = [opening, header, bodyFirst]
    let withSubtitle = try browser.pageParagraph(1)
    assert(withSubtitle == "Rain returns")
    attrs[app]!["AXFocusedUIElement"] = siteSearch
    attrs[siteSearch]!["AXParent"] = page
    attrs[siteSearch]!["AXValue"] = editorText
    attrs[siteSearch]!["AXSelectedTextRange"] = nil
    // No real hit target exists in this simulation. A single-line search
    // field must be untouched even when it has a value and focus.
    attrs[page]!["AXChildren"] = []
    shouldFail { try browser.selectParagraph(1, pageOnly: false) }
    assert(attrs[siteSearch]!["AXSelectedTextRange"] == nil)
    attrs[siteSearch]!["AXRole"] = "AXTextArea"
    try browser.selectParagraph(1, pageOnly: false)
    assert(AXValueGetValue(attrs[siteSearch]!["AXSelectedTextRange"] as! AXValue, .cfRange, &chosen))
    assert(chosen.location == 1 && chosen.length == "🍏 The opening.".utf16.count)
    let story = "First.\n\nSecond.\nThere was a storm. The 🌊 waves settled. The sky cleared."
    attrs[siteSearch]!["AXValue"] = story
    for (phrase, expected) in [
        ("the second sentence in the third paragraph", "The 🌊 waves settled."),
        ("the 2nd sentence of paragraph 3", "The 🌊 waves settled."),
        ("the last sentence in the last paragraph", "The sky cleared."),
        ("from waves to settled in the second sentence of the third paragraph", "waves settled"),
        ("from “a storm” through “waves settled”", "a storm. The 🌊 waves settled")
    ] {
        try browser.selectText(phrase)
        assert(AXValueGetValue(attrs[siteSearch]!["AXSelectedTextRange"] as! AXValue, .cfRange, &chosen))
        assert((story as NSString).substring(with: NSRange(location: chosen.location, length: chosen.length)) == expected)
    }
    shouldFail { try browser.selectText("from the to settled") }
    shouldFail { try browser.selectText("from cleared to waves") }
    shouldFail { try browser.selectText("the fourth sentence in the third paragraph") }
    shouldFail { try browser.selectParagraph(1, pageOnly: true) }
    attrs[app]!["AXFocusedUIElement"] = password
    shouldFail { try browser.selectParagraph(1, pageOnly: true) }
}
try checkArticleParagraphs()
attrs[window]!["AXChildren"] = originalChildren
print("Passed visible paragraph order, inline links, headings and offscreen checks")

let details = pageNode("AXButton", 160, "View item details", "https://example.org")
attrs[details]!["AXDescription"] = "More information"
let storyLink = pageNode("AXLink", 230, "New electric trains start running next week", "https://example.org")
let numberedTab = pageNode("AXTab", 95, "Notifications (3)", "https://example.org")
attrs[window]!["AXChildren"] = [page]
attrs[page]!["AXChildren"] = [details, storyLink, numberedTab, nav, two]
pressed = []
try controller.click("More information")
try controller.click("electric trains")
try controller.click("Notifications tab")
try controller.click("Leaderboard at the bottom")
assert(pressed == [details, storyLink, numberedTab, two])
shouldFail { try controller.click("trains") }
hitElement = details
let printed = CGRect(x: 80, y: 165, width: 120, height: 18)
let matches = try controller.visibleControls(at: [("Learn More", printed)], named: "Learn More")
assert(matches.count == 1)
try controller.pressVerified(matches[0])
assert(pressed.last == details)
hitElement = one
shouldFail { try controller.pressVerified(matches[0]) }
attrs[window]!["AXChildren"] = originalChildren
print("Passed spoken aliases, partial headlines, positions, visible labels and moved targets")

func checkDisclosures() throws {
    let menu = pageNode("AXButton", 65, "More", "https://example.org/test")
    let article = pageNode("AXLink", 210, "Stories that show more details", "https://example.org/story")
    let overview = pageNode("AXButton", 165, "Show more AI Overview", "https://example.org/test")
    let clipped = pageNode("AXButton", 649, "Show more", "https://example.org/test")
    var strip = CGSize(width: 320, height: 1)
    attrs[clipped]!["AXSize"] = AXValueCreate(.cgSize, &strip)!
    attrs[window]!["AXChildren"] = [page]
    attrs[page]!["AXChildren"] = [menu, overview, article, clipped]
    pressed = []
    try controller.click("show more")
    assert(pressed == [overview])
    let other = pageNode("AXButton", 270, "Show more results", "https://example.org/test")
    attrs[page]!["AXChildren"] = [menu, overview, article, other]
    shouldFail { try controller.click("Show more") }
    try controller.click("Show more at the bottom")
    assert(pressed == [overview, other])
    attrs[page]!["AXChildren"] = [menu, article]
    shouldFail { try controller.click("Show more") }
    let text = add(["AXRole":"AXStaticText", "AXValue":"Show more"])
    let wrapper = pageNode("AXGroup", 165, "", "https://example.org/test")
    attrs[wrapper]!["AXChildren"] = [text]
    attrs[text]!["AXParent"] = wrapper
    hitElement = text
    let line = [("Show more v", CGRect(x: 180, y: 174, width: 110, height: 15))]
    let passive = try controller.visibleControls(at: line, named: "Show more")
    assert(passive.isEmpty)
    attrs[wrapper]!["actions"] = ["AXPress"]
    let visible = try controller.visibleControls(at: line, named: "Show more")
    assert(visible.count == 1 && visible.first?.label.name == "Show more")
    try controller.pressVerified(visible[0])
    attrs[text]!["AXValue"] = "Show less"
    shouldFail { try controller.pressVerified(visible[0]) }
    assert(pressed == [overview, other, wrapper])
    assert(ControlLabel.printedMatch("Show morev", requested: "show more"))
    assert(!ControlLabel.printedMatch("More", requested: "Show more"))
    assert(!ControlLabel.printedMatch("Show more videos", requested: "Show more"))
    assert(!ControlLabel.printedMatch("Pay v", requested: "Pay"))
    attrs[window]!["AXChildren"] = originalChildren
    hitElement = nil
    print("Passed disclosure labels, clipped decoys, ambiguity, chevrons, clickable groups and changed captions")
}
try checkDisclosures()
let closeButton = add(["AXRole":"AXButton", "AXEnabled":true])
attrs[window]!["AXCloseButton"] = closeButton
try controller.closeWindow()
assert(pressed.last == closeButton)
attrs[closeButton]!["AXEnabled"] = false
shouldFail { try controller.closeWindow() }
print("Passed active window close and disabled button checks")
shouldFail { _ = try controller.closeTabUsingMenu() }
let closeTabItem = add(["AXTitle":"Close Tab", "AXEnabled":true])
attrs[fileMenu]!["AXChildren"] = [tabItem, closeTabItem]
let closedTab = try controller.closeTabUsingMenu()
assert(closedTab && pressed.last == closeTabItem)
attrs[closeTabItem]!["AXEnabled"] = false
shouldFail { _ = try controller.closeTabUsingMenu() }
print("Passed Close Tab dispatch and unavailable menu checks")

let media = pageNode("AXButton", 220, "Play (k)", "https://example.org")
attrs[window]!["AXChildren"] = [page]
attrs[page]!["AXChildren"] = [media, password]
pressed = []
try controller.run(.playback(playing: false)) { _ in fatalError("Unexpected media key") }
assert(pressed.isEmpty)
try controller.run(.playback(playing: true)) { _ in fatalError("Unexpected media key") }
attrs[media]!["AXTitle"] = "Pause video"
try controller.run(.playback(playing: true)) { _ in fatalError("Unexpected media key") }
assert(pressed == [media])
try controller.run(.playback(playing: false)) { _ in fatalError("Unexpected media key") }
assert(pressed == [media, media])
attrs[page]!["AXChildren"] = [media, add(["AXRole":"AXButton","AXTitle":"Play"])]
shouldFail { try controller.run(.playback(playing: true)) { _ in fatalError("Unexpected media key") } }
attrs[page]!["AXChildren"] = [siteSearch]
shouldFail { try controller.run(.playback(playing: true)) { _ in fatalError("Unexpected media key") } }
assert(pressed == [media, media])
attrs[app]!["AXFocusedUIElement"] = click
shouldFail { _ = try controller.prepareInput(named: nil, point: nil, preferred: "Full name") }
let nameField = add(["AXRole":"AXTextField", "AXTitle":"Name"])
attrs[page]!["AXChildren"] = [siteSearch, nameField]
let selectedName = try controller.prepareInput(named: nil, point: nil, preferred: "Full name")
assert(selectedName.name == "Name")
attrs[window]!["AXChildren"] = originalChildren
attrs[app]!["AXFocusedUIElement"] = note
print("Passed player state, ambiguity, no player and context destination checks")

func checkAppCommands() throws {
    let original = attrs, previousActions = pressed
    defer {
        attrs = original
        pressed = previousActions
        NSRunningApplication.testBundle = nil
    }
    func host(_ id: String) -> MacControls {
        NSRunningApplication.testBundle = id
        return MacControls(pid: 99999999)
    }
    let stremio = host("com.westbridge.stremio5-mac")
    let browser = host("com.apple.Safari")
    let native = host("test.video.player")
    let back = AppCommand.history(forward: false), forward = AppCommand.history(forward: true)
    let pause = AppCommand.playback(playing: false), play = AppCommand.playback(playing: true)
    var keys = [String]()
    func run(_ controls: MacControls, _ command: AppCommand) throws {
        try controls.run(command) { key in
            keys.append(key)
            if key == "space" {
                attrs[icon]!["AXHelp"] = command == play ? "Pause" : "Play"
            }
        }
    }
    let icon = pageNode("AXGroup", 230, "", "https://example.org")
    attrs[icon]!["actions"] = ["AXPress"]
    attrs[icon]!["AXHelp"] = "Pause"
    attrs[window]!["AXChildren"] = [page]
    attrs[app]!["AXFocusedUIElement"] = page
    attrs[page]!["AXURL"] = URL(string: "http://localhost/#/player/fixture")!
    attrs[page]!["AXChildren"] = [icon]
    pressed = []
    try run(browser, back)
    try run(browser, forward)
    try run(stremio, back)
    try run(stremio, play) // Already playing.
    try run(stremio, pause)
    assert(pressed.isEmpty && keys == ["command [", "command ]", "escape", "space"])
    keys = []
    try run(stremio, pause)
    assert(keys.isEmpty && pressed.isEmpty)
    try run(stremio, play)
    assert(keys == ["space"])
    shouldFail { try stremio.run(pause) { keys.append($0) } }
    assert(keys == ["space", "space"], "An unverified toggle must never be repeated")
    attrs[icon]!["AXHelp"] = "Play"
    keys = []
    attrs[app]!["AXFocusedUIElement"] = siteSearch
    try run(stremio, play)
    shouldFail { try run(stremio, back) }
    assert(keys.isEmpty && pressed == [icon])
    attrs[app]!["AXFocusedUIElement"] = page
    attrs[page]!["AXURL"] = URL(string: "http://localhost/#/library")!
    try run(stremio, play)
    try run(native, play)
    assert(keys.isEmpty && pressed == [icon, icon, icon])
    attrs[icon]!["actions"] = []
    shouldFail { try run(stremio, play) }
    shouldFail { try run(native, back) }
    attrs[icon]!["actions"] = ["AXPress"]
    attrs[icon]!["AXHelp"] = "Go back"
    try run(native, back)
    assert(pressed.count == 4 && pressed.last == icon)
    attrs[icon]!["AXHelp"] = "Back 10 seconds"
    shouldFail { try run(native, back) }
    attrs[icon]!["AXHelp"] = "Play/Pause"
    shouldFail { try run(native, pause) }
    attrs[icon]!["AXValueDescription"] = "Playing"
    try run(native, pause)
    attrs[icon]!["AXValueDescription"] = "Paused"
    try run(native, pause)
    assert(pressed.count == 5 && pressed.last == icon)
    attrs[icon]!["AXValueDescription"] = nil
    let menuBack = add(["AXTitle":"Back","AXEnabled":true])
    let menuPause = add(["AXTitle":"Pause","AXEnabled":true])
    let go = add(["AXTitle":"Go","AXChildren":[add(["AXChildren":[menuBack]])]])
    let transport = add(["AXTitle":"Playback","AXChildren":[add(["AXChildren":[menuPause]])]])
    attrs[bar]!["AXChildren"] = [go, transport]
    try run(native, back)
    try run(native, pause)
    assert(pressed.suffix(2) == [menuBack, menuPause])
    attrs[menuPause]!["AXEnabled"] = false
    shouldFail { try run(native, pause) }
    attrs[page]!["AXChildren"] = [add(["AXRole":"AXSheet"])]
    shouldFail { try run(stremio, back) }
    attrs[app]!["AXFrontmost"] = false
    shouldFail { try run(browser, back) }
    assert(keys.isEmpty && pressed.count == 7)
    print("Passed app history, native menus, tooltip buttons, player-only keys, focus and no duplicate toggles")
}
try checkAppCommands()

func checkScreenRegions() throws {
    let originalPage = attrs[page]
    let originalWindow = attrs[window]
    let originalFocus = attrs[app]
    defer {
        attrs[page] = originalPage
        attrs[window] = originalWindow
        attrs[app] = originalFocus
        hitElement = nil
    }
    func attach(_ parent: AXUIElement, _ children: [AXUIElement]) {
        attrs[parent]!["AXChildren"] = children
        for child in children { attrs[child]!["AXParent"] = parent }
    }
    func reject(_ phrase: String) throws {
        let before = pressed
        do { try controller.click(phrase); fatalError("Pressed outside the requested area") }
        catch where error is ControlError || error is ControlNotFound { assert(pressed == before) } // no window-wide OCR retry
    }
    let main = add(["AXRole":"AXGroup", "AXSubrole":"AXLandmarkMain"])
    let aside = add(["AXRole":"AXGroup", "AXSubrole":"AXLandmarkComplementary"])
    let toolbar = add(["AXRole":"AXToolbar"])
    let dialog = add(["AXRole":"AXGroup", "AXSubrole":"AXApplicationDialog"])
    let list = add(["AXRole":"AXList", "AXSubrole":"AXListBox"])
    let a = pageNode("AXButton", 120, "Show more", "https://example.org")
    let b = pageNode("AXButton", 220, "Show more", "https://example.org")
    let c = pageNode("AXButton", 65, "Show more", "https://example.org")
    attach(window, [toolbar, page])
    attach(toolbar, [c])
    attach(page, [main, aside])
    attach(main, [a])
    attach(aside, [b])
    pressed = []
    hitElement = b
    try controller.click("Show more in the sidebar")
    hitElement = a
    try controller.click("Show more in the main content")
    hitElement = c
    try controller.click("Show more in the toolbar")
    assert(pressed == [b, a, c])
    do {
        try controller.click("Show more")
        fatalError("An ambiguous caption must not press either option")
    } catch let choices as ClickChoices {
        assert(choices.options.count == 2 && choices.localizedDescription.contains("sidebar"))
        // Each reply the notch offers has to pick its own button.
        let offered = try choices.answers.map { try choices.answer($0.reply)?.reference }
        assert(offered.count == 2 && offered.allSatisfy { $0 != nil } && offered[0] != offered[1])
        let sidebar = try choices.answer("The one in the side bar, please")!
        for phrase in ["second", "Click on the second one.", "the 2nd one", "number 2", "bottom", "the sidebar one", "the last one"] {
            let option = try choices.answer(phrase)
            assert(option?.reference == sidebar.reference)
        }
        for phrase in ["cancel", "open Safari", "type second", "second then delete", "click the second link in Safari"] {
            let option = try choices.answer(phrase)
            assert(option == nil)
        }
        shouldFail { _ = try choices.answer("right") }
        shouldFail { _ = try choices.answer("third") }
        shouldFail { try controller.click("Show more", reply: sidebar) } // toolbar covers it
        hitElement = b
        let stale = try controller.snapshot()
        attach(aside, [])
        shouldFail { try MacControls(pid: 99999999, cached: stale).click("Show more", reply: sidebar) }
        let replacement = pageNode("AXButton", 220, "Show more", "https://example.org")
        attach(aside, [replacement])
        hitElement = replacement
        shouldFail { try controller.click("Show more", reply: sidebar) }
        attach(aside, [b])
        hitElement = b
        attach(page, [main, aside, dialog])
        shouldFail { try controller.click("Show more", reply: sidebar) }
        attach(page, [main, aside])
        shouldFail { try controller.click("Show more", reply: sidebar) { _ in throw ControlError("Needs review") } }
        assert(pressed == [b, a, c])
        try controller.click("Show more", reply: sidebar)
        assert(pressed.removeLast() == b)
        hitElement = c
        print("Passed two-turn clicks, stale results, duplicate replacement, overlay, cancellation and approval")
    }
    try reject("Show more in the sidebar")
    try reject("Show more in the dialog")
    try reject("Show more in the footer")
    hitElement = b
    shouldFail {
        try controller.click("Show more in the sidebar") { _ in attrs[b]!["AXParent"] = main }
    }
    attach(aside, [b])
    let cancel = pageNode("AXButton", 320, "Cancel", "https://example.org")
    attrs[a]!["AXTitle"] = "Cancel"
    let beforeDialog = try controller.snapshot()
    attach(dialog, [cancel])
    attach(page, [main, aside, dialog])
    hitElement = cancel
    try MacControls(pid: 99999999, cached: beforeDialog).click("Cancel")
    try controller.click("Cancel in the pop-up")
    try reject("Cancel on the page")
    try reject("Show more")
    let contact = pageNode("AXTextField", 360, "Email", "https://example.org")
    let behind = pageNode("AXTextField", 400, "Email", "https://example.org")
    attach(dialog, [cancel, contact])
    attach(main, [a, behind])
    hitElement = contact
    try controller.focus("Email in the dialog")
    assert(asElement(app.read("AXFocusedUIElement")) == contact)
    try reject("Email on the page")
    attach(dialog, [])
    try reject("Cancel")
    attach(page, [main, list])
    attach(list, [b, cancel])
    hitElement = cancel
    try controller.click("second suggestion")
    try reject("third suggestion")
    try reject("Cancel in the sidebar")
    attach(list, [b, cancel, add(["AXRole":"AXButton","AXTitle":"other"])])
    try reject("second suggestion")
    assert(pressed == [b, a, c, cancel, cancel, cancel])
    let rowA = add(["AXRole":"AXRow"])
    let rowB = add(["AXRole":"AXListItem"])
    let fileA = pageNode("AXStaticText", 120, "Agenda.pdf", "https://example.org")
    let fileB = pageNode("AXStaticText", 220, "Invoice.pdf", "https://example.org")
    attach(page, [main])
    attach(main, [rowA, rowB])
    attach(rowA, [a, fileA])
    attach(rowB, [b, fileB])
    attrs[a]!["AXTitle"] = "Download"
    attrs[b]!["AXTitle"] = "Download"
    hitElement = b
    try controller.click("Download next to Invoice.pdf")
    try reject("Download beside Missing.pdf")
    shouldFail {
        try controller.click("Download beside Invoice.pdf") { _ in attrs[fileB]!["AXTitle"] = "Budget.pdf" }
    }
    attrs[fileA]!["AXTitle"] = "Budget.pdf"
    try reject("Download beside Budget.pdf")
    assert(pressed.count == 7 && pressed.last == b)
    // Some lists are groups of buttons and labels without AXRow semantics.
    var buttonSize = CGSize(width: 100, height: 35)
    var labelSize = CGSize(width: 160, height: 35)
    for (row, button, caption, y) in [(rowA, a, fileA, 120), (rowB, b, fileB, 220)] {
        var point = CGPoint(x: 420, y: y)
        attrs[row]!["AXRole"] = "AXGroup"
        attrs[row]!["AXPosition"] = attrs[caption]!["AXPosition"]
        attrs[row]!["AXSize"] = attrs[caption]!["AXSize"]
        attrs[button]!["AXPosition"] = AXValueCreate(.cgPoint, &point)!
        attrs[button]!["AXSize"] = AXValueCreate(.cgSize, &buttonSize)!
        attrs[caption]!["AXSize"] = AXValueCreate(.cgSize, &labelSize)!
    }
    attrs[fileB]!["AXTitle"] = "Invoice.pdf"
    try controller.click("Download next to Invoice.pdf")
    do {
        try controller.click("Download")
        fatalError("A repeated button needs a target")
    } catch let choices as ClickChoices {
        let offered = try choices.answers.map { try choices.answer($0.reply)?.reference }
        assert(offered.count == choices.options.count && offered.allSatisfy { $0 != nil } && offered[0] != offered[1])
        let reply = try choices.answer("the one next to Invoice.pdf")!
        try controller.click("Download", reply: reply)
        attrs[fileA]!["AXTitle"] = "Invoice.pdf"
        shouldFail { try controller.click("Download", reply: reply) }
        attrs[fileA]!["AXTitle"] = "Budget.pdf"
        attrs[fileB]!["AXPosition"] = attrs[fileA]!["AXPosition"]
        shouldFail { try controller.click("Download", reply: reply) }
    }
    try reject("Download next to Invoice.pdf")
    assert(pressed.count == 9 && pressed.suffix(2) == [b, b])
    print("Passed grouped row buttons, follow-up selection, duplicate labels and alignment checks")
    print("Passed scoped controls, modal priority, stale parent, coverage, missing and ambiguous list checks")
}
try checkScreenRegions()

func checkSpatialControls() throws {
    let original = attrs, originalPressed = pressed, oldHit = hitElement
    defer { attrs = original; pressed = originalPressed; hitElement = oldHit }
    func button(_ name: String, _ x: Int, _ y: Int) -> AXUIElement {
        var p = CGPoint(x: x, y: y), size = CGSize(width: 44, height: 44)
        return add(["AXRole":"AXButton", "AXTitle":name, "AXParent":window, "AXWindow":window,
                    "AXPosition":AXValueCreate(.cgPoint, &p)!, "AXSize":AXValueCreate(.cgSize, &size)!,
                    "actions":["AXPress"]])
    }
    let start = button("Start", 40, 10), below = button("Below", 40, 70), far = button("Other", 40, 150)
    let adjacent = button("Next", 100, 70), impostor = button("Start", 40, 10), twin = button("Duplicate", 42, 71)
    let set = [far, adjacent, start, below]
    attrs[window]!["AXChildren"] = set
    pressed = []
    let reference = try controller.click("Start")
    hitElement = below
    let fresh = try controller.snapshot()
    let spatialState = SpatialClick("button just below my mouse")!
    let mouseIndex = try spatialState.select(in: fresh, previous: nil, pointer: { start })
    assert(fresh.targets[mouseIndex].element == below)
    let follow = SpatialClick("one immediately underneath the one I selected")!
    let lastIndex = try follow.select(in: fresh, previous: reference, pointer: { nil })
    assert(fresh.targets[lastIndex].element == below)
    // An unrelated new control keeps the prepared list. A focus change, like a new dialog, rescans.
    var kept = fresh
    kept.prefetched = true
    let focus = attrs[app]!["AXFocusedUIElement"]
    kept.focused = asElement(controller.app.read("AXFocusedUIElement"))
    attrs[window]!["AXChildren"] = set + [button("Start", 40, 230)]
    hitElement = start
    try MacControls(pid: 99999999, cached: kept).click("Start")
    assert(pressed == [start, start])
    pressed.removeLast()
    attrs[app]!["AXFocusedUIElement"] = below
    shouldFail { try MacControls(pid: 99999999, cached: kept).click("Start") }
    assert(pressed == [start])
    attrs[app]!["AXFocusedUIElement"] = focus
    var old = fresh
    old.prefetched = true
    attrs[window]!["AXChildren"] = [impostor, below]
    hitElement = impostor
    try MacControls(pid: 99999999, cached: old).click("Start")
    assert(pressed == [start, impostor])
    pressed.removeLast()
    attrs[window]!["AXChildren"] = set
    hitElement = below
    let second = try controller.click("one underneath that", after: reference)
    hitElement = adjacent
    try controller.click("one to the right of it", after: second)
    hitElement = below
    try controller.click("button below Start")
    assert(pressed == [start, below, adjacent, below])
    shouldFail { try controller.click("one underneath that") }
    shouldFail { try controller.click("one below that", after: reference) { _ in throw ControlError("Needs review") } }
    attrs[window]!["AXChildren"] = set + [twin]
    shouldFail { try controller.click("one below that", after: reference) }
    attrs[window]!["AXChildren"] = [impostor, below]
    shouldFail { try controller.click("one below that", after: reference) }
    attrs[window]!["AXChildren"] = set
    attrs[start]!["AXPosition"] = attrs[far]!["AXPosition"]
    shouldFail { try controller.click("one below that", after: reference) }
    attrs[start]!["AXPosition"] = attrs[impostor]!["AXPosition"]
    attrs[window]!["AXChildren"] = set + [add(["AXRole":"AXSheet"])]
    shouldFail { try controller.click("one below that", after: reference) }
    assert(pressed.count == 4)
    let preview = button("Preview", 40, 70), other = button("Preview", 40, 200)
    attrs[window]!["AXChildren"] = [other, preview, start]
    do {
        try controller.click("Preview")
        fatalError("Duplicate buttons need a reply")
    } catch let choices as ClickChoices {
        let reply = try choices.answer("the one underneath that")!
        hitElement = preview
        try controller.click("Preview", reply: reply, after: reference)
        assert(pressed.removeLast() == preview)
        attrs[window]!["AXChildren"] = [other, start]
        shouldFail { try controller.click("Preview", reply: reply, after: reference) }
    }

    let picture = button("", 200, 10), icon = button("", 260, 10)
    attrs[window]!["AXChildren"] = [start, button("", 40, 70), far]
    hitElement = far
    shouldFail { try controller.click("one below that", after: reference) }
    attrs[picture]!["AXChildren"] = [add(["AXRole":"AXImage", "AXDescription":"Settings"])]
    attrs[window]!["AXChildren"] = [picture, icon]
    try controller.click("gear")
    assert(pressed.last == picture)
    do {
        try controller.click("magnifying glass")
        fatalError("Unnamed icon was pressed without visual evidence")
    } catch let lookup as IconLookup {
        assert(lookup.indices == [0] && lookup.glyph == .search)
        let state = try controller.snapshot()
        hitElement = picture
        shouldFail { _ = try controller.pressIcon(lookup, index: 0, state: state, validate: { _ in }) }
        hitElement = icon
        attrs[icon]!["AXEnabled"] = false
        shouldFail { _ = try controller.pressIcon(lookup, index: 0, state: state, validate: { _ in }) }
        attrs[icon]!["AXEnabled"] = true
        attrs[icon]!["AXTitle"] = "Delete"
        shouldFail { _ = try controller.pressIcon(lookup, index: 0, state: state, validate: { _ in }) }
        assert(pressed.count == 5)
    }
    print("Passed live directional references, stale anchors, ambiguity, image aliases and covered icons")
}
try checkSpatialControls()
