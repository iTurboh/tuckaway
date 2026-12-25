import Foundation

var failures = 0
func check<T: Equatable>(_ name: String, _ got: T, _ want: T) {
    if got == want { print("ok   \(name)") } else { failures += 1; print("FAIL \(name)\n     got  \(got)\n     want \(want)") }
}

var calendar = Calendar(identifier: .gregorian)
calendar.timeZone = TimeZone.current
func day(_ y: Int, _ m: Int, _ d: Int) -> Date { calendar.date(from: DateComponents(year: y, month: m, day: d))! }
func money(_ text: String) -> Decimal { Decimal(string: text)! }
let us = ReceiptParser(today: day(2026, 12, 22), calendar: calendar, monthFirst: true)
let uk = ReceiptParser(today: day(2026, 12, 22), calendar: calendar, monthFirst: false)

let electronics = [
    "NORTHSIDE ELECTRONICS", "1200 Market St", "Tel 555-0134", "Date: 12/18/2026 3:42 PM",
    "8841203 WH-900 HEADPHONES  $249.99 T", "1 USB-C CABLE 2M  14.50", "SUBTOTAL  264.49", "SALES TAX  21.16",
    "TOTAL  $285.65", "VISA ****4417  285.65", "Returns accepted within 30 days", "with receipt.",
    "Headphones include a 1 year manufacturer warranty.",
]
var r = us.parse(electronics)
check("store", r.store, "Northside Electronics")
check("date", r.date, day(2026, 12, 18))
check("date is certain", r.dateNeedsCheck, false)
check("total", r.total, money("285.65"))
check("return window", r.returnTerm, .days(30))
check("warranty", r.warranty, .months(12))
check("terms are certain", r.termsNeedCheck, false)
check("items", r.items.map(\.name), ["Wh-900 Headphones", "USB-C Cable 2M"])
check("prices", r.items.map(\.price), [money("249.99"), money("14.50")])

// Dates that read two ways
check("US order", us.parse(["Date 03/04/2026"]).date, day(2026, 3, 4))
check("UK order", uk.parse(["Date 03/04/2026"]).date, day(2026, 4, 3))
check("two-way date is flagged", us.parse(["Date 03/04/2026"]).dateNeedsCheck, true)
check("one-way date is not", uk.parse(["Date 25/04/2026"]).dateNeedsCheck, false)
check("future reading is rejected", uk.parse(["Date 01/12/2026", "x"]).date, day(2026, 12, 1))
check("future flips to the other order", us.parse(["Date 12/30/2026"]).date, nil)
check("11/12 stays US", us.parse(["11/12/2026 10:31"]).date, day(2026, 11, 12))
check("swap when only one is past", ReceiptParser(today: day(2026, 6, 1), calendar: calendar, monthFirst: true).parse(["12/05/2026"]).date, day(2026, 5, 12))
check("named month", us.parse(["Purchased Dec 3, 2026"]).date, day(2026, 12, 3))
check("day then month", us.parse(["3 December 2026"]).date, day(2026, 12, 3))
check("ISO", us.parse(["2026-11-30 09:14"]).date, day(2026, 11, 30))
check("short year", us.parse(["11/28/26 18:20"]).date, day(2026, 11, 28))
check("impossible date", us.parse(["02/30/2026"]).date, nil)
check("phone number is no date", us.parse(["Tel 555-01-3426"]).date, nil)
check("no date is flagged", us.parse(["HELLO SHOP"]).dateNeedsCheck, true)

// Return wording
check("return by date", us.parse(["Date 12/01/2026", "Return by 01/31/2027"]).returnTerm, .date(day(2027, 1, 31)))
check("return date is not the purchase", us.parse(["Return by 12/15/2026", "12/01/2026"]).date, day(2026, 12, 1))
check("extended returns", us.parse(["Returns valid until January 15, 2027"]).returnTerm, .date(day(2027, 1, 15)))
check("N-day returns", us.parse(["90-day return policy"]).returnTerm, .days(90))
check("word number", us.parse(["Exchanges within thirty (30) days"]).returnTerm, .days(30))
r = us.parse(["Date 12/01/2026", "Returns within 90 days.", "Electronics: returns within 15 days."])
check("shortest return wins", r.returnTerm, .days(15))
check("several lengths are flagged", r.termsNeedCheck, true)
check("final sale", us.parse(["ALL SALES FINAL"]).noReturns, true)
check("no wording, no guess", us.parse(["Date 12/01/2026", "MUG  9.00"]).returnTerm, .none)

// Warranty wording
r = us.parse(["30 day returns. 2 year warranty."])
check("both on one line: return", r.returnTerm, .days(30))
check("both on one line: warranty", r.warranty, .months(24))
check("warranty first", us.parse(["Warranty: 36 months"]).warranty, .months(36))
check("day warranty", us.parse(["90 day limited warranty"]).warranty, .days(90))
check("5-yr guarantee", us.parse(["5-yr guarantee on motor"]).warranty, .months(60))
check("no warranty wording", us.parse(["1 YEAR MAGAZINE SUB  20.00"]).warranty, .none)

// Money
check("thousands", ReceiptParser.amounts(in: "TOTAL 1,234.56"), [money("1234.56")])
check("European", ReceiptParser.amounts(in: "1.234,56"), [money("1234.56")])
check("total skips subtotal and savings", us.parse(["SUBTOTAL 10.00", "TOTAL SAVINGS 3.00", "TOTAL 10.80"]).total, money("10.80"))
check("pounds", uk.parse(["TOTAL £12.00"]).currency, "GBP")

// Deadlines
check("30 days", CoverTerm.days(30).deadline(from: day(2026, 12, 18), calendar: calendar), day(2027, 1, 17))
check("month end", CoverTerm.months(1).deadline(from: day(2027, 1, 31), calendar: calendar), day(2027, 2, 28))
check("leap day", CoverTerm.months(12).deadline(from: day(2028, 2, 29), calendar: calendar), day(2029, 2, 28))
check("late-night purchase", CoverTerm.days(1).deadline(from: day(2026, 3, 7).addingTimeInterval(86000), calendar: calendar), day(2026, 3, 8))
check("days left", DeadlineMath.daysLeft(until: day(2027, 1, 17), today: day(2026, 12, 22), calendar: calendar), 26)
check("across the clock change", DeadlineMath.daysLeft(until: day(2026, 3, 9), today: day(2026, 3, 7), calendar: calendar), 2)
for term in [CoverTerm.none, .days(30), .months(24), .date(day(2027, 1, 31))] {
    check("stored \(term.label)", CoverTerm(stored: term.stored), term)
}

// The model can't invent facts
let bare = ["CORNER SHOP", "12/01/2026", "KETTLE  40.00", "TOTAL 40.00"]
var smart = SmartSuggestion(store: "Corner Shop", purchaseDate: "2026-11-05", returnDays: 30, warrantyMonths: 12,
                            items: [ParsedItem(name: "Electric kettle", price: money("45.00"), modelNumber: "K-100", category: .kitchen)])
r = ReceiptMerge.merge(us.parse(bare), with: smart, lines: bare, parser: us)
check("invented return ignored", r.returnTerm, .none)
check("invented warranty ignored", r.warranty, .none)
check("invented date ignored", r.date, day(2026, 12, 1))
check("invented price ignored", r.items.first?.price, nil)
check("invented model number ignored", r.items.first?.modelNumber, "")
check("better name kept", r.items.first?.name, "Electric kettle")
smart = SmartSuggestion(items: [ParsedItem(name: "Wireless headphones", price: money("249.99"), category: .electronics)])
r = ReceiptMerge.merge(us.parse(electronics), with: smart, lines: electronics, parser: us)
check("a product the model missed is kept", r.items.map(\.name), ["Wireless headphones", "USB-C Cable 2M"])
let odd = ["SHOP", "12/01/2026", "Changed your mind? Bring it back for refund, you have 21 whole days"]
smart = SmartSuggestion(returnDays: 21)
r = ReceiptMerge.merge(us.parse(odd), with: smart, lines: odd, parser: us)
check("printed length kept", r.returnTerm, .days(21))

// Categories without the model
for (name, want) in [("Wireless Headphones", ItemCategory.electronics), ("USB Cable", .electronics), ("Washing Machine", .appliances),
                     ("Office Chairs", .furniture), ("Cordless Drill", .tools), ("Pancake Mix", .other), ("Gift Card", .other)] {
    check("category of \(name)", ItemCategory.guess(from: name), want)
}

// Rows
check("name and price rejoin", RowBuilder.rows(from: [
    TextPiece(text: "9.00", x: 0.8, midY: 0.301, height: 0.02), TextPiece(text: "MUG", x: 0.1, midY: 0.300, height: 0.02),
    TextPiece(text: "TOTAL", x: 0.1, midY: 0.33, height: 0.02), TextPiece(text: "9.00", x: 0.8, midY: 0.331, height: 0.02),
]), ["MUG  9.00", "TOTAL  9.00"])

// Billing dates
func next(_ cycle: BillingCycle, _ anchor: Date, _ today: Date) -> Date { cycle.next(from: anchor, today: today, calendar: calendar) }
check("next month", next(.monthly, day(2026, 11, 5), day(2026, 12, 23)), day(2027, 1, 5))
check("due today", next(.monthly, day(2026, 11, 23), day(2026, 12, 23)), day(2026, 12, 23))
check("future start stays", next(.monthly, day(2027, 1, 9), day(2026, 12, 23)), day(2027, 1, 9))
check("31st in February", next(.monthly, day(2027, 1, 31), day(2027, 2, 10)), day(2027, 2, 28))
check("back to the 31st", next(.monthly, day(2027, 1, 31), day(2027, 3, 1)), day(2027, 3, 31))
check("weekly", next(.weekly, day(2026, 12, 1), day(2026, 12, 23)), day(2026, 12, 29))
check("yearly leap day", next(.yearly, day(2024, 2, 29), day(2026, 12, 23)), day(2027, 2, 28))
check("quarterly", next(.quarterly, day(2026, 1, 15), day(2026, 12, 23)), day(2027, 1, 15))
check("three ahead", BillingCycle.monthly.upcoming(3, from: day(2026, 12, 25), today: day(2026, 12, 23), calendar: calendar),
      [day(2026, 12, 25), day(2027, 1, 25), day(2027, 2, 25)])

// Subscriptions from text
let subs = SubscriptionParser(today: day(2026, 12, 23), calendar: calendar, monthFirst: true)
var list = subs.parse(["9:41", "Subscriptions", "Active", "Apple Music", "Individual (Monthly)", "Renews Jan 4  $10.99",
                       "Sketch Daily", "Pro (1 Year)", "Renews March 2, 2027", "$29.99", "Weather Pal", "Premium Monthly", "Expires on Dec 30",
                       "Inactive", "Old App", "Monthly", "Expired Jan 3  $4.99"])
check("page: names", list.map(\.name), ["Apple Music", "Sketch Daily", "Weather Pal"])
check("page: prices", list.map(\.price), [money("10.99"), money("29.99"), nil])
check("page: cycles", list.map(\.cycle), [.monthly, .yearly, .monthly])
check("page: dates", list.map(\.next), [day(2027, 1, 4), day(2027, 3, 2), day(2026, 12, 30)])
check("page: ending", list.map(\.isEnding), [false, false, true])
list = subs.parse(["Thanks for joining", "Netflix Standard", "$17.99/month", "Next billing date: January 12, 2027"])
check("email", list, [ParsedSubscription(name: "Netflix", price: money("17.99"), cycle: .monthly, next: day(2027, 1, 12), category: .streaming)])
list = subs.parse(["11/12 SPOTIFY USA 877-778-1161 NY  11.99", "11/20 STARBUCKS 0123  6.45", "12/03 NETFLIX.COM  17.99",
                   "12/12 SPOTIFY USA 877-778-1161 NY  11.99", "12/14 SHELL OIL  40.10"])
check("statement: names", list.map(\.name), ["Spotify", "Netflix"])
check("statement: next charge", list.map(\.next), [day(2027, 1, 12), day(2027, 1, 3)])
check("statement is marked", list.allSatisfy(\.fromStatement), true)
list = subs.parse(["Focus Timer", "7-day free trial", "Trial ends Dec 28", "$39.99 per year"])
check("trial", list, [ParsedSubscription(name: "Focus Timer", price: money("39.99"), cycle: .yearly, next: day(2026, 12, 28), isTrial: true)])
check("a shop receipt has none", subs.parse(electronics), [])
check("no part-word matches", KnownService.find(in: "CANVAS SHOES")?.name, nil)

// Tax and payment
check("tax", us.parse(electronics).tax, money("21.16"))
check("card", us.parse(electronics).paidWith, "Visa 4417")
check("tax rate is not tax", us.parse(["TAX 8.25%  2.14"]).tax, money("2.14"))
check("rate alone", us.parse(["TAX 8.25%"]).tax, nil)
check("state and city tax add up", us.parse(["STATE TAX 4.00", "CITY TAX 1.50"]).tax, money("5.50"))
check("a printed total tax wins", us.parse(["STATE TAX 4.00", "CITY TAX 1.50", "TOTAL TAX 5.50"]).tax, money("5.50"))
check("total including VAT is not tax", uk.parse(["TOTAL INCL VAT 12.00"]).tax, nil)
check("tax ID", us.parse(["TAX ID 12-3456789 10.00"]).tax, nil)
check("card amount is not a card number", us.parse(["VISA 1285.65"]).paidWith, "")
check("cash", us.parse(["CASH  20.00", "CHANGE 1.20"]).paidWith, "Cash")
check("cash back is not cash", us.parse(["CASH BACK 20.00"]).paidWith, "")

// Expense categories
check("meals", ExpenseCategory.guess(store: "Luigi's Pizza", items: []), .meals)
check("fuel", ExpenseCategory.guess(store: "Shell", items: []), .car)
check("office", ExpenseCategory.guess(store: "Office Depot", items: []), .office)
check("equipment by the main product", ExpenseCategory.guess(store: "Northside Electronics", items: [(.other, money("5")), (.electronics, money("249"))]), .equipment)
check("unknown is left to the person", ExpenseCategory.guess(store: "Smith Trading", items: [(.other, nil)]), nil)
check("part of a word doesn't count", ExpenseCategory.guess(store: "Barnes Books", items: []), nil)

// Periods
let december = ExpensePeriod(.month, containing: day(2026, 12, 24), calendar: calendar)
check("last day is in", december.contains(day(2026, 12, 31).addingTimeInterval(86000)), true)
check("next month is out", december.contains(day(2027, 1, 1)), false)
check("month forward", december.moved(by: 1, calendar: calendar).start, day(2027, 1, 1))
check("year back", ExpensePeriod(.year, containing: day(2026, 6, 1), calendar: calendar).moved(by: -1, calendar: calendar).start, day(2025, 1, 1))

// Money and spreadsheets
let sums = Money.totals([("USD", money("0.10")), ("USD", money("0.20")), ("EUR", money("5"))])
check("currencies stay apart", sums.map(\.currency), ["EUR", "USD"])
check("cents are exact", sums.map(\.amount), [money("5"), money("0.30")])
check("spreadsheet", CSV.make([[.text("Store"), .text("Paid")], [.text("Bob's \"Best\", Inc"), .number(money("12.50"))], [.date(day(2026, 12, 3)), .number(nil)]], calendar: calendar),
      "\u{FEFF}Store,Paid\r\n\"Bob's \"\"Best\"\", Inc\",12.5\r\n2026-12-03,\r\n")
check("no formulas from receipts", CSV.make([[.text("=1+1")]], calendar: calendar), "\u{FEFF}'=1+1\r\n")

// Mileage rates
let noSettings = UserDefaults(suiteName: "logic-\(UUID())")!
func rate(_ date: Date, _ unit: DistanceUnit = .miles) -> Decimal? { MileageRate.rate(on: date, unit: unit, settings: noSettings, calendar: calendar) }
check("first half of 2026", rate(day(2026, 6, 30)), money("0.725"))
check("second half of 2026", rate(day(2026, 7, 1)), money("0.76"))
check("2027 isn't known", rate(day(2027, 1, 1)), nil)
check("US rate is per mile only", rate(day(2026, 7, 1), .kilometers), nil)
noSettings.set("0.45", forKey: MileageRate.key(year: 2026))
check("own rate wins", rate(day(2026, 7, 1)), money("0.45"))
check("own rate is for that year", rate(day(2025, 7, 1)), money("0.7"))
check("rounded to cents", MileageRate.amount(money("12.7"), at: money("0.725")), money("9.21"))

// Recalls
let feed = """
[{"RecallID":1,"RecallNumber":"27-1","RecallDate":"2026-12-17T00:00:00","Description":"This recall involves Brewline electric kettles with model numbers BK-1200 and BK-1500.","URL":"https://www.cpsc.gov/Recalls/2027/a","Title":"Brewline Recalls Electric Kettles Due to Burn Hazard; Sold Exclusively at Megamart","Products":[{"Name":"Brewline Electric Kettles","Description":"","Model":"","Type":"Kettles"}],"Manufacturers":[{"Name":"Brewline Home Products Inc., of Ohio","CompanyID":""}],"Importers":[],"Distributors":[],"Retailers":[{"Name":"Megamart"}],"SoldAtLabel":null},
 {"RecallID":2,"RecallDate":null,"Title":"No address"}]
"""
let recalls = try RecallFeed.decode(Data(feed.utf8))
check("feed reads, incomplete entry skipped", recalls.map(\.id), [1])
func match(_ name: String, _ brand: String = "", _ model: String = "") -> RecallMatcher.Strength? {
    RecallMatcher.strength(name: name, brand: brand, model: model, recall: recalls[0])
}
check("model named", match("Kettle", "Brewline", "BK 1200"), .model)
check("same brand and kind", match("Electric kettle", "brewline"), .possible)
check("brand inside the name", match("Brewline Kettle"), .possible)
check("other model is only possible", match("Kettle", "Brewline", "BK-9000"), .possible)
check("same brand, other product", match("Toaster", "Brewline"), nil)
check("same product, other brand", match("Electric kettle", "Acme", "BK-1200"), nil)
check("the store isn't the maker", match("Megamart Toaster"), nil)
check("hazard words don't count", match("Burn cream", "Brewline"), nil)
check("part of a brand doesn't count", match("Kettle", "Brew"), nil)
check("nothing to go on", RecallMatcher.canCheck(brand: " ", model: ""), false)

// Claims
var letter = ClaimLetter(kind: .warranty, request: .repair, product: "Kettle", store: "Corner Shop", purchased: "December 1, 2026")
check("claim leaves a gap for the problem", letter.body.contains("[describe what's wrong"), true)
check("claim doesn't invent a warranty date", letter.body.contains("runs until"), false)
check("claim doesn't promise an attachment", letter.body.contains("attached"), false)
letter.problem = "It leaks."
letter.deadline = "December 1, 2027"
check("claim uses what is known", letter.body.contains("The problem: It leaks.") && letter.body.contains("until December 1, 2027") && letter.body.contains("a repair"), true)

print(failures == 0 ? "All logic checks passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
