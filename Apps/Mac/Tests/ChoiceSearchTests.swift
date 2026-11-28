import Testing
@testable import Scythe

@Suite("Choice search")
struct ChoiceSearchTests {
    @Test("matches every query word without case or accent sensitivity")
    func matchesWords() {
        // Arrange
        let available = ["Café Support", "Café Development", "Client Work"]

        // Act
        let results = ChoiceSearch.filter(available, query: "CAFE supp", searchText: { $0 })

        // Assert
        #expect(results == ["Café Support"])
    }

    @Test("blank queries keep available choices in their original order")
    func blankQueryPreservesChoices() {
        // Arrange
        let available = ["Support", "Programming", "Café Redesign"]

        // Act
        let results = ChoiceSearch.filter(available, query: "  \t", searchText: { $0 })

        // Assert
        #expect(results == available)
    }

    @Test("every query word must match the same available choice")
    func requiresEveryQueryWord() {
        // Arrange
        let available = ["Client Support", "Project Management", "Support"]

        // Act
        let results = ChoiceSearch.filter(available, query: "project support", searchText: { $0 })

        // Assert
        #expect(results.isEmpty)
    }
}

@Suite("Choice search ranking")
struct ChoiceSearchRankingTests {
    @Test("choices starting with the query come before word starts, then matches inside a word")
    func ranksPrefixThenWordStartThenInside() {
        // Arrange
        let available = ["Cobweb Removal", "Acme Website", "Web Design", "Webinar"]

        // Act
        let results = ChoiceSearch.filter(available, query: "web", searchText: { $0 })

        // Assert
        #expect(results == ["Web Design", "Webinar", "Acme Website", "Cobweb Removal"])
    }

    @Test("emphasises each matched word in the label, ignoring case and accents")
    func emphasisesMatches() {
        // Arrange
        let label = "Café · Support"

        // Act
        let emphasised = ChoiceSearch.emphasising("supp cafe", in: label)

        // Assert
        let strong = emphasised.runs
            .filter { $0.inlinePresentationIntent == .stronglyEmphasized }
            .map { String(emphasised[$0.range].characters) }
        #expect(strong == ["Café", "Supp"])
        #expect(String(emphasised.characters) == label)
    }

    @Test("a blank query emphasises nothing")
    func blankQueryEmphasisesNothing() {
        // Arrange
        let label = "Support"

        // Act
        let emphasised = ChoiceSearch.emphasising(" ", in: label)

        // Assert
        #expect(emphasised.runs.allSatisfy { $0.inlinePresentationIntent == nil })
    }
}
