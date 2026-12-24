import XCTest
@testable import ErdahlFamilyHub

final class RecipeSourceExtractorTests: XCTestCase {

    // MARK: - Link Classification

    func testClassifiesPinterestTikTokAndGenericLinks() throws {
        let pinterestLinks = [
            "https://www.pinterest.com/pin/skilletroasted-lemon-chicken-recipe-by-ina-garten-tasting-table--170433167134902161/",
            "https://pinterest.com/pin/237776055308897531/",
            "https://pin.it/3xYzAbC",
            "https://www.pinterest.co.uk/pin/123456/",
            "https://br.pinterest.com/pin/987654/",
        ]
        for raw in pinterestLinks {
            let url = try XCTUnwrap(URL(string: raw))
            XCTAssertEqual(RecipeLinkKind.classify(url), .pinterest, "Expected .pinterest for \(raw)")
        }

        let tiktokLinks = [
            "https://www.tiktok.com/@rachelcookswithlove/video/7538503871044406583",
            "https://vm.tiktok.com/ZM8abc123/",
            "https://vt.tiktok.com/ZS9xyz789/",
            "https://m.tiktok.com/v/7538503871044406583.html",
        ]
        for raw in tiktokLinks {
            let url = try XCTUnwrap(URL(string: raw))
            XCTAssertEqual(RecipeLinkKind.classify(url), .tiktok, "Expected .tiktok for \(raw)")
        }

        let genericLinks = [
            "https://www.tastingtable.com/cook/recipes/skillet-roasted-lemon-chicken-recipe-ina-garten",
            "https://natashaskitchen.com/2011/04/17/chicken-and-mushroom-casserole/",
            "https://www.allrecipes.com/recipe/21014/good-old-fashioned-pancakes/",
        ]
        for raw in genericLinks {
            let url = try XCTUnwrap(URL(string: raw))
            XCTAssertEqual(RecipeLinkKind.classify(url), .generic, "Expected .generic for \(raw)")
        }
    }

    // MARK: - Pinterest Source URL Extraction

    func testExtractsPinterestSourceFromOgSeeAlsoMeta() {
        // Matches real Pinterest pin streaming SSR meta tag shape (content before name/property).
        let html = """
        <html><head>
        <meta content="https://www.tastingtable.com/cook/recipes/skillet-roasted-lemon-chicken-recipe-ina-garten?utm_medium=social&amp;utm_source=pinterest&amp;utm_campaign=TTShare" data-app="true" name="og:see_also" property="og:see_also"/>
        </head><body></body></html>
        """
        let url = RecipeSourceExtractor.pinterestSourceURL(in: html)
        XCTAssertEqual(
            url?.absoluteString,
            "https://www.tastingtable.com/cook/recipes/skillet-roasted-lemon-chicken-recipe-ina-garten?utm_medium=social&utm_source=pinterest&utm_campaign=TTShare"
        )
    }

    func testExtractsPinterestSourceFromPinterestAppSourceMeta() {
        let html = """
        <html><head>
        <meta property="pinterestapp:source" content="https://sallysbakingaddiction.com/chewy-chocolate-chip-cookies/" />
        </head></html>
        """
        let url = RecipeSourceExtractor.pinterestSourceURL(in: html)
        XCTAssertEqual(url?.absoluteString, "https://sallysbakingaddiction.com/chewy-chocolate-chip-cookies/")
    }

    func testExtractsPinterestSourceFromLeafSnippetSharedContent() {
        // Matches real Pinterest leaf-snippet SocialMediaPosting JSON-LD.
        let html = #"""
        <div hidden id="S:8"><script data-test-id="leaf-snippet" type="application/ld+json">{"@type":"SocialMediaPosting","headline":"Skillet Roasted Lemon Chicken - Tasting Table","sharedContent":{"@type":"WebPage","url":"https://www.tastingtable.com/cook/recipes/skillet-roasted-lemon-chicken-recipe-ina-garten?utm_medium=social\u0026utm_source=pinterest"},"mainEntityOfPage":{"@type":"WebPage","@id":"https://www.pinterest.com/pin/170433167134902161/"}}</script></div>
        """#
        let url = RecipeSourceExtractor.pinterestSourceURL(in: html)
        XCTAssertEqual(
            url?.absoluteString,
            "https://www.tastingtable.com/cook/recipes/skillet-roasted-lemon-chicken-recipe-ina-garten?utm_medium=social&utm_source=pinterest"
        )
    }

    func testExtractsPinterestSourceFromEmbeddedJSONLinkField() {
        // Matches real Pinterest pin embedded JSON (and upgrades http to https via normalizeURL).
        let html = #"""
        <script id="__PWS_DATA__" type="application/json">{"pin":{"id":"237776055308897531","link":"http:\/\/natashaskitchen.com\/2011\/04\/17\/chicken-and-mushroom-casserole\/","image":"https:\/\/i.pinimg.com\/originals\/bf\/21\/93\/test.jpg"}}</script>
        """#
        let url = RecipeSourceExtractor.pinterestSourceURL(in: html)
        XCTAssertEqual(url?.absoluteString, "https://natashaskitchen.com/2011/04/17/chicken-and-mushroom-casserole/")
    }

    func testPinterestSourceIgnoresInternalPinterestAndPinimgURLs() {
        let html = #"""
        <script id="__PWS_DATA__" type="application/json">{"pin":{"link":"https://www.pinterest.com/pin/999/","url":"https://i.pinimg.com/originals/12/34/56.jpg"}}</script>
        """#
        XCTAssertNil(RecipeSourceExtractor.pinterestSourceURL(in: html))
    }

    func testPinterestDescriptionFallbackParsesIngredients() throws {
        let html = """
        <script data-test-id="leaf-snippet" type="application/ld+json">{"@type":"SocialMediaPosting","headline":"Easy Banana Bread","articleBody":"Ingredients:\\n3 ripe bananas\\n1/3 cup melted butter\\n1/2 cup sugar\\n1 egg\\n1 1/2 cups flour"}</script>
        """
        let info = try XCTUnwrap(RecipeSourceExtractor.pinterestDescription(in: html))
        let recipe = try XCTUnwrap(RecipeSourceExtractor.parseCaptionIngredients(info.description, fallbackTitle: info.title))
        XCTAssertEqual(recipe.name, "Easy Banana Bread")
        XCTAssertEqual(recipe.ingredients, [
            "3 ripe bananas",
            "1/3 cup melted butter",
            "1/2 cup sugar",
            "1 egg",
            "1 1/2 cups flour",
        ])
    }

    // MARK: - TikTok Caption Extraction & Parsing

    func testExtractsTikTokCaptionFromUniversalDataRehydration() {
        // Matches real mobile TikTok SSR payload (webapp.reflow.video.detail).
        let html = #"""
        <html><body>
        <script id="__UNIVERSAL_DATA_FOR_REHYDRATION__" type="application/json">{"__DEFAULT_SCOPE__":{"webapp.reflow.video.detail":{"statusCode":0,"itemInfo":{"itemStruct":{"id":"7538503871044406583","desc":"INGREDIENTS _______________ 1 lb. 80\u002F20 ground beef 1 C. Chopped onions 3\u002F4 C. diced green Bell pepper 1 Celery rib (slices) 3 large garlic cloves 1 tsp whole cumin 4 oz Fideo 14 oz diced tomatoes 7 C. Water #cooking #recipe"}}}}}</script>
        </body></html>
        """#
        let caption = RecipeSourceExtractor.tiktokCaption(in: html)
        XCTAssertNotNil(caption)
        XCTAssertTrue(caption?.contains("1 lb. 80/20 ground beef") == true)

        let recipe = RecipeSourceExtractor.parseCaptionIngredients(caption ?? "")
        XCTAssertNotNil(recipe)
        XCTAssertTrue((recipe?.ingredients.count ?? 0) >= 6)
        XCTAssertTrue(recipe?.ingredients.contains(where: { $0.contains("ground beef") }) == true)
        XCTAssertTrue(recipe?.ingredients.contains(where: { $0.contains("Chopped onions") }) == true)
        XCTAssertTrue(recipe?.ingredients.contains(where: { $0.contains("diced tomatoes") }) == true)
        // Hashtags should be stripped.
        XCTAssertFalse(recipe?.ingredients.contains(where: { $0.contains("#cooking") }) == true)
    }

    func testParsesTikTokInlineAsteriskBulletCaption() throws {
        let caption = "Not your average meatball recipe! #easydinnerideas #recipes #cooking Ingredients * 2 lbs ground beef * 1 cup Italian breadcrumbs * 2 large eggs * 1/2 cup grated parmesan * 1 tsp garlic powder"
        let recipe = try XCTUnwrap(RecipeSourceExtractor.parseCaptionIngredients(caption))
        XCTAssertEqual(recipe.name, "Not your average meatball recipe!")
        XCTAssertEqual(recipe.ingredients, [
            "2 lbs ground beef",
            "1 cup Italian breadcrumbs",
            "2 large eggs",
            "1/2 cup grated parmesan",
            "1 tsp garlic powder",
        ])
    }

    func testExtractsTikTokOEmbedTitleWhenPresentAndNilWhenOmitted() {
        let withTitle = #"{"version":"1.0","type":"video","title":"Ingredients:\n2 cups pasta\n1 cup marinara","author_name":"Home Cook"}"#.data(using: .utf8)!
        let parsedWithTitle = RecipeSourceExtractor.tiktokOEmbedCaption(from: withTitle)
        XCTAssertEqual(parsedWithTitle.title, "Ingredients:\n2 cups pasta\n1 cup marinara")
        XCTAssertEqual(parsedWithTitle.author, "Home Cook")

        let withoutTitle = #"{"version":"1.0","type":"video","provider_name":"TikTok","embed_product_id":"7538503871044406583"}"#.data(using: .utf8)!
        let parsedWithoutTitle = RecipeSourceExtractor.tiktokOEmbedCaption(from: withoutTitle)
        XCTAssertNil(parsedWithoutTitle.title)
        XCTAssertNil(parsedWithoutTitle.author)
    }

    func testRejectsTikTokCaptionWithNoIngredients() {
        let caption = "Wait till you see how crispy this turned out! Full recipe link in bio #dinnerideas #fyp #cooking"
        XCTAssertNil(RecipeSourceExtractor.parseCaptionIngredients(caption))
        XCTAssertNil(RecipeSourceExtractor.firstExternalURL(in: caption))
    }

    func testFindsExternalRecipeURLInsideTikTokCaption() {
        let caption = "Creamy Tuscan salmon! Full recipe: https://cafedelites.com/creamy-garlic-butter-tuscan-salmon/ #salmon #dinner"
        let url = RecipeSourceExtractor.firstExternalURL(in: caption)
        XCTAssertEqual(url?.absoluteString, "https://cafedelites.com/creamy-garlic-butter-tuscan-salmon/")
    }

    // MARK: - Generic Microdata & Meta Fallbacks

    func testExtractsMicrodataRecipeWhenNoJSONLD() throws {
        let html = """
        <html><body>
        <div itemscope itemtype="http://schema.org/Recipe">
          <h1 itemprop="name">Sheet Pan Fajitas</h1>
          <ul>
            <li itemprop="recipeIngredient">1.5 lbs chicken breast</li>
            <li itemprop="recipeIngredient">3 bell peppers, sliced</li>
            <li itemprop="recipeIngredient">1 yellow onion</li>
          </ul>
        </div>
        </body></html>
        """
        let recipe = try XCTUnwrap(RecipeSourceExtractor.microdataRecipe(in: html))
        XCTAssertEqual(recipe.name, "Sheet Pan Fajitas")
        XCTAssertEqual(recipe.ingredients, [
            "1.5 lbs chicken breast",
            "3 bell peppers, sliced",
            "1 yellow onion",
        ])
    }

    func testMetaDescriptionFallbackSkipsMarketingBlurbs() {
        let blurbHTML = """
        <html><head>
        <meta property="og:title" content="Best Chocolate Cake" />
        <meta property="og:description" content="This rich chocolate cake is our family favorite for birthdays and weekends." />
        </head></html>
        """
        XCTAssertNil(RecipeSourceExtractor.metaDescriptionRecipe(in: blurbHTML))
    }

    // MARK: - Shared Recipe Handoff & Deep Link

    func testSharedRecipeStoreRoundTripAndExpiry() {
        let suiteName = "test.brightdoor.sharedrecipe.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let item = PendingSharedRecipe(kind: .url, value: "https://pin.it/abc123", createdAt: now)
        BrightDoorSharedRecipeStore.save(item, defaults: defaults)

        XCTAssertEqual(BrightDoorSharedRecipeStore.peek(defaults: defaults, now: now.addingTimeInterval(60)), item)
        XCTAssertEqual(BrightDoorSharedRecipeStore.consume(defaults: defaults, now: now.addingTimeInterval(60)), item)
        XCTAssertNil(BrightDoorSharedRecipeStore.peek(defaults: defaults, now: now.addingTimeInterval(60)))

        // Expired (>24 hours) should be discarded.
        BrightDoorSharedRecipeStore.save(item, defaults: defaults)
        XCTAssertNil(BrightDoorSharedRecipeStore.consume(defaults: defaults, now: now.addingTimeInterval(25 * 3600)))
    }

    func testExtractsURLFromSharedTextAndParsesImportDeepLink() throws {
        let sharedText = "Check out this recipe! https://vm.tiktok.com/ZM8abc123/ #dinner"
        XCTAssertEqual(
            BrightDoorSharedRecipeStore.firstHTTPURLString(in: sharedText),
            "https://vm.tiktok.com/ZM8abc123/"
        )

        let deepLink = try XCTUnwrap(BrightDoorDeepLink.importRecipeURL(urlString: "https://pin.it/3xYzAbC"))
        let parsed = BrightDoorDeepLink.parseImportRecipe(deepLink)
        XCTAssertEqual(parsed, .some("https://pin.it/3xYzAbC"))
    }
}
