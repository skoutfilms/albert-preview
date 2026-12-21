import Foundation
import Testing
@testable import AlbertCore

@Suite("Buy link: the person's own link to where they buy an item")
struct BuyLinkTests {
    @Test func aPastedAddressBecomesAWebLink() {
        #expect(BuyLink.normalize("https://example.com/zinc")?.absoluteString == "https://example.com/zinc")
        #expect(BuyLink.normalize("  example.com/zinc?ref=1 ")?.absoluteString == "https://example.com/zinc?ref=1")
        #expect(BuyLink.normalize("http://shop.example.org")?.absoluteString == "http://shop.example.org")
        #expect(BuyLink.normalize("HTTPS://Example.com/a")?.host?.lowercased() == "example.com")
    }

    @Test func onlyOrdinaryWebPagesAreKept() {
        for bad in ["", "   ", "zinc", "example", "javascript:alert(1)", "file:///etc/hosts", "ftp://example.com",
                    "mailto:a@example.com", "tel:5551234", "data:text/html,hi", "example .com", "https://localhost",
                    "https://.example.com", "custom-app://open"] {
            #expect(BuyLink.normalize(bad) == nil, "\(bad)")
        }
    }

    @Test func theButtonSaysTheLabelOrTheSite() {
        let url = BuyLink.normalize("https://www.example.com/dp/123")!
        #expect(BuyLink.site(url) == "example.com")
        #expect(BuyLink.title(label: "", url: url) == "Buy again · example.com")
        #expect(BuyLink.title(label: " Example Shop ", url: url) == "Buy again · Example Shop")
    }

    @Test func linksTravelInBackupsOnlyWithTheirItemAndNeverOverOneKeptHere() throws {
        let itemID = UUID(), otherID = UUID()
        func item(_ id: UUID, _ name: String) -> BackupFile.SupplementItem {
            .init(id: id, name: name, category: .supplement, amount: "1", unit: "capsules", schedule: .daily([]), notes: "",
                  createdAt: Date(timeIntervalSince1970: 1), archivedAt: nil, sortOrder: 0)
        }
        let link = BackupFile.SupplementLink(id: UUID(), itemID: itemID, url: "https://example.com/zinc", label: "Example Shop",
                                             updatedAt: Date(timeIntervalSince1970: 5))
        let orphan = BackupFile.SupplementLink(id: UUID(), itemID: UUID(), url: "https://example.com/x", label: "",
                                               updatedAt: Date(timeIntervalSince1970: 5))
        let unsafe = BackupFile.SupplementLink(id: UUID(), itemID: otherID, url: "javascript:alert(1)", label: "",
                                               updatedAt: Date(timeIntervalSince1970: 5))
        var file = BackupFile(exportedAt: Date(timeIntervalSince1970: 0), compounds: [], sites: [], plans: [], logs: [])
        file.supplementItems = [item(itemID, "Sample Zinc"), item(otherID, "Sample Multi")]
        file.extras = .init(supplementLinks: [link, orphan, unsafe])
        let back = try BackupCodec.decode(try BackupCodec.encode(file))
        #expect(back.extras?.supplementLinks == [link, orphan, unsafe])
        // Only the link whose item comes along, and that is a web page, comes in.
        #expect(BackupMerge.plan(back, existing: ExistingRecords()).supplementLinks == [link])
        // A link already kept here for that item is never replaced.
        var kept = ExistingRecords()
        kept.supplementItems = [itemID, otherID]; kept.itemsWithLinks = [itemID]
        #expect(BackupMerge.plan(back, existing: kept).supplementLinks.isEmpty)
    }

    @Test func noWordAdvises() {
        let text = BuyLink.title(label: "", url: BuyLink.normalize("example.com")!).lowercased()
        for word in ["should", "low", "running out", "time to", "reorder now", "recommend", "deal", "save"] {
            #expect(!text.contains(word))
        }
    }
}
