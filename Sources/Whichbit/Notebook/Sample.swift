import Foundation

extension Notebook {
    static var sample: Notebook {
        let entries = [
            ("Life in the canopy", "Field notes", "On our first morning at Elk Ridge, the canopy team marked three layers in the redwood grove. At the top, exposed crowns catch the wind and collect fog. Below them, old branches hold pockets of soil, moss and leatherleaf ferns. Near the forest floor, a carpet of redwood sorrel opens wherever light slips through.\n\nThe oldest trees have broken tops and deep forks that collect fallen needles. The team found more fern patches on these complex crowns than on the straight young trunks in the eastern plot."),
            ("The fog belt", "Research", "At Elk Ridge we placed rain gauges in a clearing and under the redwoods. During a rainless July week we measured 12 millimeters of water under the canopy and none in the clearing. Fog condensed on needles and fell as droplets, a process known as fog drip. A single week cannot tell us how much water the forest receives in a year.\n\nThe understory stayed damp until noon on foggy days. On two clear mornings the top layer of litter was dry by nine."),
            ("Roots and regeneration", "Field notes", "A fallen coast redwood along the creek opened a gap in the canopy. Light reached a ring of shoots around the old stump. Coast redwoods can sprout from dormant buds at the base of a trunk. These shoots share the parent tree's genetic material.\n\nSeedlings appeared on exposed soil by the trail. To distinguish seedlings from sprouts we mapped their distance from the stump and looked for physical connections. We left uncertain cases unclassified."),
            ("Forest floor survey", "Survey", "The team sampled six one-meter squares at Elk Ridge. Four were shaded by old crowns and two were in a recent gap. All four shaded plots contained sorrel, sword ferns and damp litter. The gap plots had more grasses and young redwood shoots.\n\nThe plots were selected for access rather than at random. Shade and soil moisture varied together, so the observations cannot isolate the effect of light."),
            ("Restoration plan", "Memo", "The Elk Ridge crew will leave fallen wood in place to retain moisture and provide habitat. In autumn the crew will close informal paths near the creek and install two fixed photo stations. In spring volunteers will count surviving sprouts and repeat the forest floor survey.\n\nA second set of rain gauges is planned on the exposed ridge to test whether fog drip differs between the ridge and the sheltered grove.")
        ]
        let sources = entries.map { Source(title: $0.0, kind: $0.1, pages: [Page(label: "Field journal", text: $0.2)]) }
        let evidence = sources.map { Evidence(source: $0.id, title: $0.title, location: "Field journal", text: $0.text) }
        let cards = [
            Item(heading: "What is fog drip?", detail: "Fog condenses on needles and falls as droplets.", citation: 2),
            Item(heading: "Where did ferns grow high in the canopy?", detail: "In soil collected in the forks of old branches.", citation: 1),
            Item(heading: "What did the gap plots contain more of?", detail: "Grasses and young redwood shoots.", citation: 4),
            Item(heading: "Why keep fallen wood in place?", detail: "To retain moisture and provide habitat.", citation: 5)
        ]
        return Notebook(title: "Redwood Forests", sources: sources, outputs: [
            Output(title: "Canopy to forest floor", format: .cards, model: "Example", items: cards, evidence: evidence),
            Output(title: "The Elk Ridge survey", format: .brief, model: "Example", items: [
                Item(heading: "Water from the air", detail: "In a rainless July week, the gauge under the trees collected 12 mm of water. The clearing gauge stayed dry.", citation: 2),
                Item(heading: "A question of shade", detail: "The six plots suggest differences in vegetation, but light and moisture varied together.", citation: 4),
                Item(heading: "Next season", detail: "New ridge gauges will help the crew compare fog drip at different elevations.", citation: 5)
            ], evidence: evidence)
        ], example: true)
    }
}
