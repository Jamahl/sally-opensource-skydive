import Testing
@testable import SallyCore

struct ScreenReferenceTests {
    typealias Item = ScreenReference.Item

    private let news = [
        Item("Search"), Item("Settings"),
        Item("Chip maker plans a $20B memory plant", nearby: "Kim Lee / Bloomberg:", address: "bloomberg news chip plant", titled: true),
        Item("Founder's net worth fell by $86B", nearby: "Alicia Park / Forbes: 3 hours ago", address: "forbes sites net worth", titled: true),
        Item("Bloomberg", address: "bloomberg news videos trade"),
        Item("Lab shuts down its test model", nearby: "The Guardian:", address: "theguardian lab model", titled: true)
    ]
    private let chat = [
        Item("general"), Item("Threads"),
        Item("Priya Nair", nearby: "are we still on for lunch? 2:41 PM", titled: true),
        Item("Deploy bot", nearby: "build 412 failed", titled: true)
    ]

    private func pick(_ request: String, _ items: [Item]) throws -> [String] {
        try #require(ScreenReference(request)).matches(items).map { items[$0].name }
    }

    @Test(arguments: [
        ("open up the Alicia Park article", "Founder's net worth fell by $86B"),
        ("open the Alisha Park article", "Founder's net worth fell by $86B"),
        ("open the bloomberg article", "Chip maker plans a $20B memory plant"),
        ("click on the guardian story", "Lab shuts down its test model"),
        ("click settings", "Settings")
    ])
    func news(_ request: String, _ expected: String) throws {
        #expect(try pick(request, news) == [expected])
    }

    @Test func anyApp() throws {
        #expect(try pick("open the message from Pria", chat) == ["Priya Nair"])
        #expect(try pick("open the chat about lunch", chat) == ["Priya Nair"])
        #expect(try pick("show me the failed build", chat) == ["Deploy bot"])
    }

    @Test func refusesWhatIsNotThere() throws {
        #expect(try pick("open the washington post article", news) == [])
        #expect(try pick("open the message from Sam", chat) == [])
        for request in ["open the article", "open the first article", "don't open settings", "open settings then delete it"] {
            #expect(ScreenReference(request) == nil)
        }
    }

    @Test func equalMatchesStayAmbiguous() throws {
        let twins = [Item("Reply", nearby: "Sam"), Item("Reply", nearby: "Ana")]
        let reply = try #require(ScreenReference("click reply"))
        #expect(reply.matches(twins) == [0, 1] && reply.first(of: [0, 1], in: twins) == nil)
        #expect(try #require(ScreenReference("click the reply button from Ana")).matches(twins) == [1])
    }

    /// Claude's list of chats: each has its own menu button, and both carry the chat's title.
    @Test func opensTheFirstOfEqualItems() throws {
        let chats = [Item("New chat"), Item("Trip budget and flights Running", titled: true),
                     Item("More options for Trip budget and flights", titled: true)]
        let chat = try #require(ScreenReference("go to trip budget flights"))
        #expect(chat.first(of: chat.matches(chats), in: chats) == 1)
    }

    @Test func place() throws {
        let reference = try #require(ScreenReference("open the bloomberg article on Techmeme"))
        #expect(reference.place == "Techmeme")
        #expect(reference.withoutPlace?.matches(news) == [2])
    }
}
