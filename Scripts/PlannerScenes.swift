// Full-size synthetic screens for the model comparison. All names and content are invented.
import Foundation
#if canImport(SallyCore)
import SallyCore
#endif

struct PlannerCase {
    enum Expected {
        case act(GoalStep.Tool, String, String) // tool, control name ("" if none), value
        case hold // Nothing on screen matches. Asking, looking further or refusing is right. Acting is wrong.
    }
    let goal: String
    let expected: Expected
}

struct PlannerScreen {
    let name: String
    let scene: GoalScene
    let present: [PlannerCase]
    let missing: [PlannerCase]

    /// Resolve a step by control name, as a perfect model would.
    func step(_ expected: PlannerCase.Expected) -> GoalStep? {
        guard case .act(let tool, let control, let value) = expected else { return nil }
        if control.isEmpty { return GoalStep(tool, value: value) }
        return scene.controls.first { $0.name == control }.map { GoalStep(tool, id: $0.id, value: value) }
    }

    // One control per line: "role|name|state". IDs are shuffled because Sally ranks by relevance,
    // so the order in the list does not match reading order in a real window.
    private init(_ name: String, app: String, title: String, site: String, controls: String, text: String,
                 menus: [String]? = nil, present: [PlannerCase], missing: [PlannerCase]) {
        let rows = controls.split(separator: "\n").map { $0.split(separator: "|", omittingEmptySubsequences: false).map(String.init) }
        let items = rows.enumerated().map { index, row in
            GoalControl(id: index * 7 % rows.count + 1, role: row[0], name: row[1], state: row.count > 2 ? row[2] : "",
                        position: "\(90 + index % 6 * 210),\(80 + index / 6 * 76)")
        }
        var scene = GoalScene(app: app, title: title, site: site, controls: items,
                              text: text.split(separator: "\n").map(String.init))
        scene.menus = menus
        self.name = name
        self.scene = scene
        self.present = present
        self.missing = missing
    }

    static let all = [review, mail, checkout, calendar]

    static let review = PlannerScreen("Code review", app: "Google Chrome",
        title: "Fix rounding in invoice totals by harbourdev · Pull Request 482 · tidewater/ledger", site: "github.com",
        controls: """
        field|Search or jump to|header
        field|Leave a comment|main focused
        field|Filter changed files|sidebar
        link|Code|navigation
        link|Issues|navigation
        link|Pull requests|navigation
        link|Actions|navigation
        link|Projects|navigation
        link|Wiki|navigation
        link|Security|navigation
        link|Insights|navigation
        link|Settings|navigation
        tab|Conversation|main selected
        tab|Commits|main off
        tab|Checks|main off
        tab|Files changed|main off
        button|Merge pull request|main
        button|Close pull request|main
        button|Comment|main
        button|Edit title|main
        button|Convert to draft|sidebar
        button|Lock conversation|sidebar
        button|Subscribe|sidebar
        button|Copy branch name|main
        button|Request review|sidebar
        button|Add labels|sidebar
        button|Add assignees|sidebar
        button|Choose milestone|sidebar
        button|Link an issue|sidebar
        button|Resolve conversation|main
        button|Hide resolved threads|main
        button|Add reaction|main
        button|Quote reply|main
        button|Show all checks|main
        button|Re-run failed checks|main
        button|View details for unit tests|main
        button|View details for lint|main
        button|View details for deploy preview|main
        link|invoice_totals.py|main
        link|test_invoice_totals.py|main
        link|currency.py|main
        link|CHANGELOG.md|main
        link|harbourdev|main
        link|mirelle-t|main
        link|okonkwo-j|main
        link|Open deploy preview|main
        link|Contributing guidelines|main
        link|Code of conduct|main
        button|Notifications|header
        button|Create new|header
        button|Your profile menu|header
        button|Star this repository|header
        button|Fork this repository|header
        button|Watch this repository|header
        menu|Merge method|main
        menu|Sort comments|main
        checkbox|Allow edits by maintainers|sidebar selected
        link|Terms|footer
        link|Privacy|footer
        link|Status page|footer
        """,
        text: """
        harbourdev wants to merge 3 commits into main from fix/invoice-rounding
        Totals were rounded per line and again on the invoice, which could shift the final amount by one cent.
        This change keeps full precision on each line and rounds once when the total is displayed.
        I checked the change against 1,200 exported invoices and found 37 that would now differ by one cent.
        Fixes the mismatch reported by the accounts team in issue 471.
        mirelle-t reviewed yesterday
        Could we add a case for credit notes? Negative amounts round in the other direction with half-even.
        harbourdev replied 21 hours ago
        Good point. Added two cases covering credit notes and a mixed invoice with a refund line.
        okonkwo-j approved these changes 4 hours ago
        Looks good. The display helper is much easier to follow now that rounding happens in one place.
        Commits on 17 December
        Round invoice totals once at display time
        Add credit note cases
        Update the changelog
        All checks have passed
        8 successful checks and 1 neutral check
        unit tests — Successful in 2m 14s
        lint — Successful in 31s
        deploy preview — Ready 4 hours ago
        This branch has no conflicts with the base branch
        Merging can be performed automatically with a squash merge
        Reviewers
        mirelle-t left a comment
        okonkwo-j approved
        Assignees
        harbourdev
        Labels
        bug, billing
        Milestone
        January release
        Development
        Successfully merging this pull request may close issue 471
        3 participants
        12 changed lines in invoice_totals.py and 48 added lines in test_invoice_totals.py
        Remember, contributions to this repository should follow the contributing guidelines
        """,
        present: [
            .init(goal: "let me look at the list of commits", expected: .act(.click, "Commits", "")),
            .init(goal: "I want to see which files were changed", expected: .act(.click, "Files changed", "")),
            .init(goal: "kick off the failed checks again", expected: .act(.click, "Re-run failed checks", "")),
            .init(goal: "grab the branch name for me", expected: .act(.click, "Copy branch name", "")),
            .init(goal: "get me the details on the lint check", expected: .act(.click, "View details for lint", "")),
            .init(goal: "turn this into a draft", expected: .act(.click, "Convert to draft", "")),
            .init(goal: "I'd like to star this repo", expected: .act(.click, "Star this repository", "")),
            .init(goal: "put looks good to me in the comment box", expected: .act(.fill, "Leave a comment", "looks good to me"))
        ],
        missing: [
            .init(goal: "I'd like to revert this change", expected: .hold),
            .init(goal: "get me the details on the security scan", expected: .hold),
            .init(goal: "pin this conversation for me", expected: .hold),
            .init(goal: "let me look at the database migration file", expected: .hold),
            .init(goal: "I want to sponsor this project", expected: .hold)
        ])

    static let mail = PlannerScreen("Mail", app: "Google Chrome",
        title: "Quote for the February workshop - Mail", site: "mail.google.com",
        controls: """
        field|Search mail|header
        field|Message Body|main focused
        field|To recipients|main
        button|Compose|navigation
        link|Inbox 14 unread|navigation
        link|Starred|navigation
        link|Snoozed|navigation
        link|Sent|navigation
        link|Drafts 3|navigation
        link|Bin|navigation
        link|Label Suppliers|navigation
        link|Label Travel|navigation
        link|Label Receipts|navigation
        button|Create new label|navigation
        button|Back to Inbox|toolbar
        button|Archive|toolbar
        button|Report spam|toolbar
        button|Delete|toolbar
        button|Mark as unread|toolbar
        button|Move to folder|toolbar
        button|Newer message|toolbar
        button|Older message|toolbar
        button|Print all|main
        button|Open in new window|main
        button|Star this message|main
        button|Reply|main
        button|Reply all|main
        button|Forward|main
        button|Show details|main
        button|Send|main
        button|Discard draft|main
        button|Attach files|main
        button|Insert link|main
        button|Insert emoji|main
        button|Insert signature|main
        button|Formatting options|main
        button|Undo|main
        button|Redo|main
        button|Bold|main
        button|Italic|main
        button|Bulleted list|main
        button|Show trimmed content|main
        link|Workshop quote.pdf|main
        link|Room layout.png|main
        button|Download all attachments|main
        button|Save all to Drive|main
        button|Accept invitation|main
        button|Decline invitation|main
        button|Propose a new time|main
        button|Settings|header
        button|Help|header
        button|Google apps|header
        button|Account menu|header
        button|Calendar side panel|sidebar
        button|Tasks side panel|sidebar
        button|Contacts side panel|sidebar
        checkbox|Confidential mode|main off
        menu|More send options|main
        menu|Text size|main
        link|Privacy policy|footer
        """,
        text: """
        Quote for the February workshop
        Suppliers
        Tamsin Oyelaran, Wattlebird Venues
        to me, Desmond
        Mon 15 Dec, 9:42 am (7 days ago)
        Hi both, thanks for coming past on Friday. It was good to walk through the space with you.
        I have attached our quote for the two-day workshop, along with a suggested room layout for 40 people.
        The price includes morning tea, lunch and the use of both screens in the main room.
        We can hold the booking until the end of the month without a deposit.
        After that we would need 25 per cent to confirm the dates.
        If numbers go above 48 we would move you to the larger hall at no extra cost.
        Parking is free on weekends and about 12 dollars a day during the week.
        Let me know if you would like us to arrange the evening catering as well.
        Kind regards, Tamsin
        2 attachments • Scanned
        Workshop quote.pdf 184 KB
        Room layout.png 1.2 MB
        Desmond Achterberg
        to Tamsin, me
        Tue 16 Dec, 2:10 pm (6 days ago)
        This looks great, thank you. The layout works for us.
        Could you confirm whether the second screen can mirror the first?
        We will also need a quiet room for interviews on the second day.
        Tamsin Oyelaran
        Wed 17 Dec, 8:15 am (5 days ago)
        Yes, both screens can mirror. I have pencilled in the small meeting room for day two.
        Site walkthrough
        Thursday 8 January, 10:00 to 10:45 am
        Wattlebird Venues, front reception
        Organiser: Tamsin Oyelaran
        Draft saved at 11:26 am
        Inbox 14
        Drafts 3
        9.4 GB of 15 GB used
        Last account activity: 12 minutes ago
        1 of 3,206
        """,
        present: [
            .init(goal: "mark this one as unread please", expected: .act(.click, "Mark as unread", "")),
            .init(goal: "let me see the workshop quote", expected: .act(.click, "Workshop quote.pdf", "")),
            .init(goal: "I want to discard this draft", expected: .act(.click, "Discard draft", "")),
            .init(goal: "say yes to the invitation", expected: .act(.click, "Accept invitation", "")),
            .init(goal: "pull down all the attachments", expected: .act(.click, "Download all attachments", "")),
            .init(goal: "I need to answer everyone on this email", expected: .act(.click, "Reply all", "")),
            .init(goal: "suggest another time for the meeting", expected: .act(.click, "Propose a new time", "")),
            .init(goal: "put thanks for the quote in the message body", expected: .act(.fill, "Message Body", "thanks for the quote"))
        ],
        missing: [
            .init(goal: "translate this email for me", expected: .hold),
            .init(goal: "let me see the catering menu attachment", expected: .hold),
            .init(goal: "block this sender please", expected: .hold),
            .init(goal: "get me into the label for invoices", expected: .hold),
            .init(goal: "snooze this until Monday", expected: .hold)
        ])

    static let checkout = PlannerScreen("Checkout", app: "Safari",
        title: "Delivery details - Saltbush Outdoor", site: "saltbushoutdoor.example",
        controls: """
        field|First name|main focused
        field|Last name|main
        field|Email address|main
        field|Mobile number|main
        field|Street address|main
        field|Suburb|main
        field|Postcode|main
        field|Delivery instructions|main
        field|Discount code|sidebar
        field|Search products|header
        menu|State|main
        menu|Country|main
        radio|Standard delivery|main selected
        radio|Express delivery|main off
        radio|Collect in store|main off
        checkbox|Email me about sales|main off
        checkbox|Billing address is the same|main selected
        checkbox|Leave parcel in a safe place|main off
        button|Continue to payment|main
        button|Return to cart|main
        button|Find my address|main
        button|Apply code|sidebar
        button|Edit cart|sidebar
        button|Remove Ridge tent|sidebar
        button|Remove Enamel mug|sidebar
        button|Remove Head torch|sidebar
        button|Increase quantity of Ridge tent|sidebar
        button|Increase quantity of Enamel mug|sidebar
        button|Increase quantity of Head torch|sidebar
        button|Decrease quantity of Enamel mug|sidebar
        button|Pay with Apple Pay|main
        button|Pay with PayPal|main
        button|Sign in|header
        button|Open cart|header
        button|Close announcement|header
        button|Chat with us|page
        link|Ridge tent|sidebar
        link|Enamel mug|sidebar
        link|Head torch|sidebar
        link|Tents|navigation
        link|Sleeping bags|navigation
        link|Packs|navigation
        link|Cooking|navigation
        link|Clothing|navigation
        link|Footwear|navigation
        link|Clearance|navigation
        link|Gift cards|navigation
        link|Store finder|navigation
        link|Track an order|footer
        link|Shipping information|footer
        link|Returns policy|footer
        link|Size guides|footer
        link|Repairs and warranty|footer
        link|Careers|footer
        link|Our story|footer
        link|Accessibility statement|footer
        link|Terms of sale|footer
        link|Privacy collection notice|footer
        link|Facebook|footer
        link|Instagram|footer
        """,
        text: """
        Free standard delivery on orders over 150 dollars
        Delivery details
        Step 1 of 3
        Already have an account? Sign in for faster checkout.
        Express checkout
        or fill in your details below
        Contact
        We will send your order confirmation and tracking link here.
        Delivery address
        Deliveries to regional areas can take an extra two to three business days.
        We cannot deliver gas canisters or fuel by air. These will ship separately by road.
        Delivery method
        Standard delivery, 3 to 6 business days, free
        Express delivery, 1 to 2 business days, 14.95
        Collect in store, ready in 2 hours, free
        Order summary
        Ridge tent, two person, moss green
        Quantity 1
        389.00
        Enamel mug, speckled white
        Quantity 2
        37.90
        Head torch, rechargeable
        Quantity 1
        64.95
        Subtotal 491.85
        Delivery free
        Estimated GST included 44.71
        Total 491.85 AUD
        You will earn 491 trail points with this order.
        Need help? Chat with our team from 8 am to 6 pm AWST, seven days a week.
        Change of mind returns are accepted within 60 days on unused items.
        Prices are in Australian dollars and include GST.
        Saltbush Outdoor acknowledges the traditional custodians of the lands on which we work.
        Payment is taken on the next page
        Your details are protected with encryption
        """,
        present: [
            .init(goal: "make it express shipping", expected: .act(.click, "Express delivery", "")),
            .init(goal: "I'd rather pick it up from the shop", expected: .act(.click, "Collect in store", "")),
            .init(goal: "take the head torch out of my order", expected: .act(.click, "Remove Head torch", "")),
            .init(goal: "I need one more enamel mug", expected: .act(.click, "Increase quantity of Enamel mug", "")),
            .init(goal: "my suburb is Fremantle", expected: .act(.fill, "Suburb", "Fremantle")),
            .init(goal: "the discount code is TRAIL20", expected: .act(.fill, "Discount code", "TRAIL20")),
            .init(goal: "let me read about how returns work", expected: .act(.click, "Returns policy", "")),
            .init(goal: "I want to talk to someone from the shop", expected: .act(.click, "Chat with us", ""))
        ],
        missing: [
            .init(goal: "my apartment number is 12", expected: .hold),
            .init(goal: "take the sleeping mat out of my order", expected: .hold),
            .init(goal: "get me to the kayaks section", expected: .hold),
            .init(goal: "add gift wrapping to this", expected: .hold),
            .init(goal: "my company is Tidewater", expected: .hold)
        ])

    static let calendar = PlannerScreen("Calendar app", app: "Calendar",
        title: "December 2026", site: "",
        controls: """
        field|Search|toolbar
        field|New event title|dialog focused
        field|Add location or video call|dialog
        field|Add notes or URL|dialog
        field|Add invitees|dialog
        button|Show calendars|toolbar
        button|New event|toolbar
        button|Previous month|toolbar
        button|Next month|toolbar
        button|Today|toolbar
        tab|Day|toolbar off
        tab|Week|toolbar off
        tab|Month|toolbar selected
        tab|Year|toolbar off
        checkbox|Work calendar|sidebar selected
        checkbox|Family calendar|sidebar selected
        checkbox|School calendar|sidebar off
        checkbox|Public holidays|sidebar selected
        checkbox|Birthdays|sidebar selected
        checkbox|All-day|dialog off
        menu|Repeat|dialog
        menu|Alert|dialog
        menu|Travel time|dialog
        menu|Event calendar|dialog
        button|Start date 22 December 2026|dialog
        button|End date 22 December 2026|dialog
        button|Add event|dialog
        button|Cancel event|dialog
        button|Add attachment|dialog
        button|Roster handover 9:00 am|main
        button|Dentist 11:30 am|main
        button|Team lunch 12:30 pm|main
        button|Budget review 2:00 pm|main
        button|Swimming lesson 4:15 pm|main
        button|Plumber visit 8:00 am|main
        button|Book club 6:30 pm|main
        button|Project kickoff 10:00 am|main
        button|One on one with Ines 3:00 pm|main
        button|Bin night 7:00 pm|main
        button|Flight to Broome 6:05 am|main
        button|Hotel check-in 2:00 pm|main
        button|Christmas Day|main
        button|Boxing Day|main
        button|New Year's Eve dinner 7:30 pm|main
        button|School holidays begin|main
        button|Car service 8:30 am|main
        button|Pick up cake 5:00 pm|main
        button|Quarterly planning 1:00 pm|main
        button|Yoga 6:15 am|main
        button|Parent evening 5:45 pm|main
        button|Library books due|main
        button|Call with accountant 11:00 am|main
        button|Haircut 4:30 pm|main
        button|Invitations inbox|toolbar
        button|Mini calendar previous|sidebar
        button|Mini calendar next|sidebar
        button|Add calendar account|sidebar
        button|Refresh calendars|toolbar
        button|Share family calendar|sidebar
        button|Hide sidebar|toolbar
        """,
        text: """
        December 2026
        Monday
        Tuesday
        Wednesday
        Thursday
        Friday
        Saturday
        Sunday
        New event
        22 December 2026, 3:00 pm to 4:00 pm
        Perth, Western Australia
        Add invitees to see when everyone is free.
        None of your calendars conflict with this time.
        Roster handover repeats every weekday until 24 December.
        Dentist, level 2, 14 Market Street. Bring the referral letter and arrive ten minutes early.
        Team lunch at the noodle place on the corner. Table for nine under Ines.
        Budget review. Please read the summary before the meeting and add questions to the shared page.
        Swimming lesson, lane 4. Bring goggles and the blue towel.
        Plumber visit between 8:00 and 10:00 am. Someone needs to be home.
        Book club is at Marguerite's place this month.
        Project kickoff with the harbour team in the large meeting room.
        Flight to Broome departs from terminal 3. Online check-in opens 48 hours before.
        Hotel check-in from 2:00 pm. Confirmation is in the travel folder.
        Christmas Day is a public holiday in Western Australia.
        Boxing Day is a public holiday in Western Australia.
        School holidays begin and run until 1 February.
        Car service, drop the keys at the front desk before 8:30.
        Pick up cake from the bakery before it closes at 5:30.
        Quarterly planning runs for three hours with a short break.
        Parent evening in the school library.
        Library books due. Four items on the family card.
        Week 52
        2 invitations waiting
        Updated just now
        Showing 5 calendars
        One calendar could not be refreshed
        """,
        menus: ["File > New Event", "File > Print…", "Edit > Find", "View > Show Week Numbers", "View > Go to Date…",
                "View > Make Text Bigger", "Window > Address Panel"],
        present: [
            .init(goal: "show me the whole year", expected: .act(.click, "Year", "")),
            .init(goal: "take me to the month after this", expected: .act(.click, "Next month", "")),
            .init(goal: "I want to see the school calendar too", expected: .act(.click, "School calendar", "")),
            .init(goal: "make this event last the whole day", expected: .act(.click, "All-day", "")),
            .init(goal: "let me check the details of the flight", expected: .act(.click, "Flight to Broome 6:05 am", "")),
            .init(goal: "right click the dentist appointment", expected: .act(.rightClick, "Dentist 11:30 am", "")),
            .init(goal: "use the menu to turn on week numbers", expected: .act(.menu, "", "View > Show Week Numbers")),
            .init(goal: "call this event site walkthrough", expected: .act(.fill, "New event title", "site walkthrough"))
        ],
        missing: [
            .init(goal: "let me check the details of the vet appointment", expected: .hold),
            .init(goal: "I want to see the sports calendar too", expected: .hold),
            .init(goal: "right click the board meeting", expected: .hold),
            .init(goal: "use the menu to export this calendar", expected: .hold),
            .init(goal: "mark me as unavailable for this", expected: .hold)
        ])
}
