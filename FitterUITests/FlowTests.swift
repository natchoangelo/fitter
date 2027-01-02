import XCTest

/// Walks through the app like a person would. Made-up numbers only.
/// Set TEST_RUNNER_SHOTS to a folder to also save screenshots.
final class FlowTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() { continueAfterFailure = false }

    private func launch(_ args: [String]) {
        app = XCUIApplication()
        app.launchArguments = args
        app.launch()
    }

    private func shot(_ name: String) {
        guard let dir = ProcessInfo.processInfo.environment["SHOTS"] else { return }
        try? app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
    }

    private func tap(_ e: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(e.waitForExistence(timeout: 6), "Missing: \(e)", file: file, line: line)
        e.tap()
    }

    private func button(_ start: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch
    }

    private func text(containing t: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", t)).firstMatch
    }

    func testSetupSavesAndSurvivesRestart() {
        let store = ["-store", UUID().uuidString]
        launch(store)
        let start = app.buttons["Start"]
        XCTAssertTrue(start.waitForExistence(timeout: 6))
        XCTAssertFalse(start.isEnabled)
        XCTAssertTrue(app.switches["I go to F45 classes"].isHittable && app.buttons["Brutal"].isHittable, "Seen before you start")
        sleep(1); shot("setup-top")
        tap(app.textFields["Height"]); app.typeText("180")
        tap(app.textFields["Weight"]); app.typeText("95")
        XCTAssertTrue(text(containing: "You burn").waitForExistence(timeout: 3))
        shot("setup")
        XCTAssertTrue(start.isEnabled)
        start.tap()
        // Apple Health asks on first use.
        let deny = app.buttons["Don’t Allow"].firstMatch, deny2 = app.buttons["Don't Allow"].firstMatch
        if deny.waitForExistence(timeout: 8) { deny.tap() } else if deny2.exists { deny2.tap() }
        if app.buttons["OK"].waitForExistence(timeout: 4) { app.buttons["OK"].tap() }
        // Then the first body check, scale and tape.
        XCTAssertTrue(app.staticTexts["Body check"].waitForExistence(timeout: 8))
        sleep(1); shot("check-intro")
        tap(app.buttons["Start"])
        XCTAssertTrue(app.staticTexts["1 of 11"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.textFields["Weight"].value as? String, "95", "Already known from the setup")
        tap(app.buttons["Next"])
        for (name, cm) in [("Neck", "40"), ("Shoulders", "120"), ("Chest", "106"), ("Waist", "98"), ("Hips", "104"), ("Arm", "34"), ("Forearm", "28"), ("Wrist", "17.5"), ("Thigh", "60"), ("Calf", "38")] {
            XCTAssertTrue(app.textFields[name].waitForExistence(timeout: 4), name)
            if name == "Waist" {
                app.typeText("9")
                XCTAssertFalse(app.buttons["Next"].isEnabled, "9 cm is a typing mistake")
                app.typeText(XCUIKeyboardKey.delete.rawValue)
            }
            app.typeText(cm)
            usleep(400_000); shot("check-\(name)")
            tap(app.buttons["Next"])
        }
        XCTAssertTrue(text(containing: "body fat").waitForExistence(timeout: 4))
        sleep(1); shot("check-result")
        tap(app.buttons["Done"])
        XCTAssertTrue(app.buttons["Change today's weight"].waitForExistence(timeout: 8))
        sleep(1)
        shot("today-empty")
        app.swipeUp(); app.swipeUp(); sleep(1); shot("first-week")
        for tab in ["Food", "Body", "Train"] { app.tabBars.buttons[tab].tap(); sleep(1); shot("empty-\(tab)") }
        app.terminate()
        launch(store)
        XCTAssertTrue(text(containing: "95").waitForExistence(timeout: 6))
        XCTAssertFalse(app.staticTexts["About you"].exists)
        XCTAssertFalse(app.staticTexts["Body check"].waitForExistence(timeout: 2), "Only offered once")
        // Access was refused, and Settings says so instead of offering a button that does nothing.
        tap(app.buttons["Settings"])
        app.swipeUp()
        XCTAssertFalse(app.buttons["Connect Apple Health"].exists)
        tap(button("Apple Health"))
        XCTAssertTrue(app.alerts.buttons["Open Health"].waitForExistence(timeout: 4))
        XCTAssertTrue(text(containing: "Nothing is coming in").exists)
        sleep(1); shot("health-empty")
        tap(app.alerts.buttons["OK"])
        tap(app.buttons["Done"])
        // Close the app in the middle of a workout: the set is still there.
        app.tabBars.buttons["Train"].tap()
        tap(button("Monday"))
        tap(app.buttons["Start"])
        XCTAssertTrue(text(containing: "Start here").waitForExistence(timeout: 4))
        shot("session-first")
        tap(app.buttons["Done"])
        tap(app.buttons["3+"])
        XCTAssertTrue(text(containing: "Push for more weight").waitForExistence(timeout: 3), "8 kg was too light")
        app.terminate()
        launch(store)
        XCTAssertTrue(app.tabBars.buttons["Train"].waitForExistence(timeout: 6))
        app.tabBars.buttons["Train"].tap()
        tap(button("Monday"))
        tap(button("Goblet squat"))
        XCTAssertTrue(text(containing: "8 kg × 8").waitForExistence(timeout: 4))
    }

    func testNumbersExplainThemselves() {
        launch(["-demo", "-splash"])
        // The opening animation gets out of the way by itself.
        tap(text(containing: "kcal left to eat today"))
        XCTAssertTrue(app.staticTexts["Your food today"].waitForExistence(timeout: 4))
        XCTAssertTrue(text(containing: "since Monday").exists)
        XCTAssertTrue(text(containing: "Cut for fat loss").exists)
        shot("insight")
        app.swipeDown(velocity: .fast)
        tap(app.buttons["Weigh in"])
        tap(app.buttons["Add 0.1 kg"])
        shot("weighin")
        tap(app.buttons["Save"])
        XCTAssertTrue(app.buttons["Change today's weight"].waitForExistence(timeout: 4))
        app.swipeUp(); sleep(1); shot("today-2"); app.swipeUp(); sleep(1); shot("today-3")
    }

    func testLoggingFood() {
        launch(["-demo", "-tab", "1"])
        tap(app.buttons["Add food by hand"])
        let name = app.textFields["What did you eat?"]
        tap(name); app.typeText("Test soup")
        tap(app.textFields["Calories"]); app.typeText("321")
        shot("food-manual")
        tap(app.buttons["Save"])
        XCTAssertTrue(text(containing: "Test soup").waitForExistence(timeout: 4))
        XCTAssertTrue(text(containing: "1,216").exists, "895 + 321")
        app.swipeUp()
        sleep(1); shot("ideas")
        tap(button("Peanut banana shake"))
        XCTAssertTrue(app.staticTexts["Method"].waitForExistence(timeout: 4))
        XCTAssertTrue(text(containing: "1 thumb").exists, "15 g of peanut butter")
        sleep(1); shot("meal")
        tap(app.buttons["I ate this"])
        app.swipeDown()
        XCTAssertTrue(text(containing: "1,671").waitForExistence(timeout: 4), "1,216 + 455")
        tap(app.buttons["Snap food"])
        XCTAssertTrue(app.buttons["Choose photos"].waitForExistence(timeout: 4))
        shot("snap")
    }

    func testRecipeAndHandGuide() {
        launch(["-demo", "-tab", "1"])
        XCTAssertTrue(app.buttons["Under 15 min"].waitForExistence(timeout: 6))
        tap(app.buttons["Under 15 min"])
        let salmon = button("Salmon and green beans")
        tap(salmon)
        XCTAssertTrue(text(containing: "min cook").waitForExistence(timeout: 4))
        XCTAssertTrue(text(containing: "a bit over 1 palm").exists, "150 g of raw salmon")
        sleep(1); shot("recipe")
        app.swipeUp(); sleep(1); shot("recipe-2")
        app.swipeDown()
        // The Food tab behind the recipe has the same button.
        let guides = app.buttons.matching(identifier: "Hand guide").allElementsBoundByIndex
        guides.first { $0.isHittable }?.tap()
        XCTAssertTrue(app.staticTexts["1½ palms"].waitForExistence(timeout: 4), "150 g of chicken")
        sleep(1); shot("hands")
        app.steppers.firstMatch.buttons.element(boundBy: 1).tap()
        XCTAssertTrue(text(containing: "160 g").waitForExistence(timeout: 3))
        app.swipeUp(); sleep(1); shot("hands-2")
        tap(app.buttons["Done"])
        tap(app.buttons["Close"])
        XCTAssertTrue(salmon.waitForExistence(timeout: 4))
    }

    func testCoachChat() {
        launch(["-demo", "-tab", "4", "-fakeai"])
        XCTAssertTrue(app.buttons["What should I eat next?"].waitForExistence(timeout: 6))
        sleep(1); shot("coach-empty")
        tap(app.buttons["What should I eat next?"])
        XCTAssertTrue(text(containing: "it fits, and it covers").waitForExistence(timeout: 6))
        func say(_ s: String) {
            let p = "Ask, or tell me what you ate"
            tap(app.textViews[p].exists ? app.textViews[p] : app.textFields[p]); app.typeText(s); tap(app.buttons["Send"])
        }
        say("I ate a chicken salad")
        XCTAssertTrue(text(containing: "420 kcal, 38 g protein").waitForExistence(timeout: 6))
        XCTAssertTrue(text(containing: "a palm of fish").waitForExistence(timeout: 6))
        sleep(1); shot("coach-logged")
        say("I'm allergic to peanuts")
        XCTAssertTrue(text(containing: "Remembered").waitForExistence(timeout: 6))
        // It is really in the diary, and Undo takes it out again.
        app.tabBars.buttons["Food"].tap()
        XCTAssertTrue(button("Chicken salad").waitForExistence(timeout: 4) || text(containing: "Chicken salad").exists)
        app.tabBars.buttons["Coach"].tap()
        tap(app.buttons["Undo"].firstMatch)
        XCTAssertTrue(text(containing: "Undone").waitForExistence(timeout: 4))
        sleep(1); shot("coach-undone")
        tap(app.buttons["What I know about you"])
        XCTAssertTrue(text(containing: "Allergic to peanuts").waitForExistence(timeout: 4))
        sleep(1); shot("coach-notes")
    }

    func testHungerAndWeakSpot() {
        launch(["-demo", "-weak", "-tone", "off"])
        let card = app.buttons["weakspot"]
        XCTAssertTrue(card.waitForExistence(timeout: 6))
        sleep(1); shot("weak-today")
        tap(card)
        XCTAssertTrue(text(containing: "This is when you go over").waitForExistence(timeout: 4))
        sleep(1); shot("weak-sheet")
        XCTAssertTrue(text(containing: "6 of 6").exists, "Every one of those evenings: \(app.staticTexts.allElementsBoundByIndex.map(\.label))")
        tap(button("If I want more after dinner"))
        XCTAssertTrue(app.switches["Warn me before"].waitForExistence(timeout: 4))
        app.swipeUp(); sleep(1); shot("weak-sheet-2")
        tap(app.buttons["Done"])
        XCTAssertTrue(card.label.contains("If I want more after dinner"), card.label)
        // Logging something asks once.
        app.tabBars.buttons["Food"].tap()
        XCTAssertFalse(app.buttons["Starving"].exists)
        tap(app.buttons["Add food by hand"])
        tap(app.textFields["What did you eat?"]); app.typeText("Test soup")
        tap(app.textFields["Calories"]); app.typeText("321")
        tap(app.buttons["Save"])
        XCTAssertTrue(app.buttons["Starving"].waitForExistence(timeout: 4))
        sleep(1); shot("hunger-ask")
        tap(app.buttons["Starving"])
        XCTAssertTrue(app.buttons["Starving"].waitForNonExistence(timeout: 4))
        tap(button("Test soup"))
        XCTAssertTrue(app.buttons["Starving"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["Starving"].isSelected)
        shot("hunger-edit")
    }

    func testFoodChat() {
        launch(["-demo", "-tab", "1", "-fakeai"])
        sleep(1); shot("food")
        tap(app.buttons["What did you eat?"])
        let field = app.textViews["What did you eat?"].exists ? app.textViews["What did you eat?"] : app.textFields["What did you eat?"]
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        shot("chat-empty")
        field.tap(); app.typeText("I ate a piece of frozen salmon from Picard, a little bit of rice with spinach and some green beans")
        tap(app.buttons["Send"])
        XCTAssertTrue(app.buttons["Add"].waitForExistence(timeout: 6))
        sleep(1); shot("chat-estimate")
        XCTAssertTrue(text(containing: "a bit under 1").exists, "Grams are also shown as hands")
        XCTAssertTrue(app.staticTexts["440"].isHittable, "The total is on screen")
        tap(app.buttons["Add"])
        XCTAssertTrue(text(containing: "In your diary").waitForExistence(timeout: 4))
        shot("chat-added")
        field.tap(); app.typeText("The salmon was more like 200 g")
        tap(app.buttons["Send"])
        XCTAssertTrue(app.buttons["Update"].waitForExistence(timeout: 6))
        sleep(1); shot("chat-correction")
        tap(app.buttons["Update"])
        tap(app.buttons["Done"])
        XCTAssertTrue(text(containing: "1,485").waitForExistence(timeout: 4), "895 + 590, counted once")
        shot("chat-diary")
    }

    func testFoodChatPhotoFromLibrary() {
        launch(["-demo", "-tab", "1", "-fakeai"])
        tap(app.buttons["What did you eat?"])
        tap(app.buttons["Add photo"])
        XCTAssertTrue(app.buttons["Photo library"].waitForExistence(timeout: 4))
        sleep(1); shot("chat-menu")
        app.buttons["Photo library"].tap()
        let first = app.images.matching(NSPredicate(format: "label BEGINSWITH 'Photo'")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 15), "The library opens")
        sleep(2) // Apple's picker runs in its own process, so its photos only take taps by position.
        first.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        sleep(1); shot("chat-library")
        app.buttons["Add"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.images["Attached photo"].waitForExistence(timeout: 10))
        let field = app.textViews["What did you eat?"].exists ? app.textViews["What did you eat?"] : app.textFields["What did you eat?"]
        field.tap(); app.typeText("The frozen salmon from Picard")
        shot("chat-attached")
        tap(app.buttons["Send"])
        XCTAssertTrue(text(containing: "Got 1 photo").waitForExistence(timeout: 6), "The photo was sent")
        sleep(1); shot("chat-photo")
        tap(app.buttons["Add"])
        tap(app.buttons["Done"])
        XCTAssertTrue(text(containing: "1,335").waitForExistence(timeout: 4), "895 + 440")
        sleep(1); shot("chat-photo-diary")
    }

    /// Apple's picker runs in its own process, so its photos only take taps by position.
    private func pickPhotos(_ n: Int) {
        let all = app.images.matching(NSPredicate(format: "label BEGINSWITH 'Photo'"))
        XCTAssertTrue(all.firstMatch.waitForExistence(timeout: 15), "The library opens")
        sleep(2)
        for i in 0..<n { all.element(boundBy: i).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); usleep(500_000) }
        app.buttons["Add"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    func testSnapSeveralPhotosWithWords() {
        launch(["-demo", "-tab", "1", "-fakeai"])
        tap(app.buttons["Snap food"])
        tap(app.buttons["Choose photos"])
        pickPhotos(2)
        let photos = app.images.matching(identifier: "Attached photo")
        XCTAssertTrue(photos.element(boundBy: 1).waitForExistence(timeout: 10), "Two photos")
        XCTAssertFalse(app.staticTexts["1,200"].exists, "Nothing is sent before you say so")
        sleep(1); shot("snap-two")
        tap(app.buttons["Estimate calories"])
        XCTAssertTrue(app.staticTexts["1,200"].waitForExistence(timeout: 6))
        XCTAssertTrue(text(containing: "Biscuit from 2 photos").exists)
        let field = app.textViews["What is it, and how much did you eat?"].exists ? app.textViews["What is it, and how much did you eat?"] : app.textFields["What is it, and how much did you eat?"]
        tap(field); app.typeText("1 of the 10 in the pack")
        sleep(1); shot("snap-words")
        app.swipeUp()
        tap(app.buttons["Update estimate"])
        XCTAssertTrue(app.staticTexts["120"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["Update estimate"].exists)
        sleep(1); shot("snap-result")
        tap(app.buttons["Save"])
        XCTAssertTrue(text(containing: "1,015").waitForExistence(timeout: 4), "895 + 120")
    }

    func testBarcodeAndEatAgain() {
        launch(["-demo", "-tab", "1", "-fakeai"])
        tap(app.buttons["Scan barcode"])
        tap(app.textFields["Barcode number"]); app.typeText("3017620422004")
        XCTAssertFalse(app.buttons["Find"].isEnabled, "The check digit is wrong")
        app.typeText(XCUIKeyboardKey.delete.rawValue + "3")
        shot("scan")
        tap(app.buttons["Find"])
        XCTAssertTrue(app.staticTexts["Oat biscuits"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["120"].exists, "A tenth of 250 g at 480 kcal")
        let eaten = app.textFields["Pieces eaten"]
        XCTAssertEqual(eaten.value as? String, "1")
        XCTAssertEqual(app.textFields["Pieces in the pack"].value as? String, "10", "250 g at 25 g each")
        eaten.coordinate(withNormalizedOffset: CGVector(dx: 0.99, dy: 0.5)).tap()
        app.typeText(XCUIKeyboardKey.delete.rawValue + "2")
        XCTAssertTrue(app.staticTexts["240"].waitForExistence(timeout: 4))
        app.typeText(XCUIKeyboardKey.delete.rawValue + "1")
        XCTAssertTrue(app.staticTexts["120"].waitForExistence(timeout: 4))
        sleep(1); shot("scan-amount")
        tap(app.buttons["Save"])
        XCTAssertTrue(text(containing: "1,015").waitForExistence(timeout: 4), "895 + 120")
        sleep(1); shot("food-again")
        // One tap, and back again.
        let dinner = button("Eat again: Dinner")
        if !dinner.isHittable { app.swipeUp(velocity: .slow) }
        tap(dinner)
        XCTAssertTrue(app.buttons["Undo"].waitForExistence(timeout: 3))
        XCTAssertFalse(dinner.exists, "Already on today's list")
        shot("again-undo")
        app.buttons["Undo"].tap()
        XCTAssertTrue(dinner.waitForExistence(timeout: 4))
        XCTAssertTrue(text(containing: "1,015").exists)
    }

    func testReminders() {
        launch(["-demo"])
        tap(app.buttons["Settings"])
        let weigh = app.switches["Weigh in"]
        XCTAssertTrue(app.buttons["Brutal"].waitForExistence(timeout: 4))
        sleep(1); shot("reminders-off")
        if !weigh.exists { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(weigh.waitForExistence(timeout: 4))
        func flip() { weigh.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap() }
        if weigh.value as? String == "1" { flip(); sleep(1) }
        flip()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        if allow.waitForExistence(timeout: 4) { allow.tap() }
        XCTAssertTrue(text(containing: "Next: ").waitForExistence(timeout: 6), "iOS has one waiting")
        sleep(1); shot("reminders")
        flip()
        XCTAssertTrue(text(containing: "Next: ").waitForNonExistence(timeout: 6))
    }

    func testFoodChatWithoutKey() {
        launch(["-demo", "-tab", "1"])
        tap(app.buttons["What did you eat?"])
        XCTAssertTrue(app.buttons["Add AI key"].waitForExistence(timeout: 4))
        shot("chat-nokey")
    }

    func testStrengthSession() {
        launch(["-demo", "-tab", "3"])
        tap(button("Monday"))
        tap(button("Goblet squat"))
        XCTAssertTrue(text(containing: "Next time").waitForExistence(timeout: 4))
        XCTAssertTrue(text(containing: "8–12").exists && text(containing: "sec rest").exists, "Sets, reps and rest")
        sleep(1); shot("exercise")
        app.swipeUp()
        XCTAssertTrue(text(containing: "Your record").waitForExistence(timeout: 3))
        sleep(1); shot("exercise-2")
        app.swipeDown()
        app.swipeDown(velocity: .fast)
        tap(app.buttons["Start"])
        XCTAssertTrue(app.staticTexts["1 of 4"].waitForExistence(timeout: 4))
        shot("session")
        for i in 0..<12 {
            tap(app.buttons["Done"])
            if i == 0 || i == 2 || i == 11 {
                tap(app.buttons[i < 9 ? "1–2" : "5–10 s"])
                XCTAssertTrue(text(containing: i == 0 ? "Next set" : "Next time").waitForExistence(timeout: 3))
                sleep(1); shot(["rest", "", "rest-next"][safe: i] ?? "last-set")
            }
            if i < 11 { tap(app.buttons["Skip rest"]) }
        }
        tap(app.buttons["Finish"])
        XCTAssertTrue(app.staticTexts["12 sets"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["Next time"].exists)
        shot("summary")
        tap(app.buttons["Close"])
        XCTAssertTrue(app.staticTexts["Train"].firstMatch.waitForExistence(timeout: 4))
        // It's in the log, with every set.
        app.swipeUp()
        XCTAssertTrue(app.staticTexts["Workout log"].waitForExistence(timeout: 4))
        sleep(1); shot("log")
        tap(button("Strength A"))
        XCTAssertTrue(text(containing: "12, sets").waitForExistence(timeout: 4))
        XCTAssertTrue(text(containing: "Goblet squat").exists)
        sleep(1); shot("log-detail")
        tap(app.buttons["Done"])
        tap(button("All "))
        sleep(1); shot("log-all")
    }

    func testSwapAndWalkLog() {
        launch(["-demo", "-tab", "3"])
        let strength = app.buttons["Strength"], walk = app.buttons["Walk"]
        XCTAssertTrue(strength.waitForExistence(timeout: 6))
        strength.tap()
        XCTAssertTrue(text(containing: "each side").waitForExistence(timeout: 4) || text(containing: "3 × ").exists, "Exercises are listed")
        sleep(1); shot("swap-strength")
        walk.tap()
        XCTAssertTrue(app.staticTexts["Incline walk"].firstMatch.waitForExistence(timeout: 4))
        sleep(1); shot("swap-walk")
        // Today follows along.
        app.tabBars.buttons["Today"].tap()
        XCTAssertTrue(text(containing: "Incline walk").waitForExistence(timeout: 4))
        app.tabBars.buttons["Train"].tap()
        tap(app.buttons["Start"])
        sleep(61)
        tap(app.buttons["Finish"])
        XCTAssertTrue(app.staticTexts["Saved in your workout log"].waitForExistence(timeout: 4))
        shot("walk-done")
        tap(app.buttons["Close"])
        XCTAssertFalse(strength.waitForExistence(timeout: 2), "A finished day can't be swapped")
        app.swipeUp()
        XCTAssertTrue(text(containing: "1 min").waitForExistence(timeout: 4))
    }

    func testF45() {
        launch(["-demo", "-tab", "3"])
        tap(button("Wednesday"))
        XCTAssertTrue(text(containing: "kcal, average").waitForExistence(timeout: 4))
        sleep(1); shot("f45-card")
        tap(text(containing: "kcal, average"))
        XCTAssertTrue(text(containing: "1 kg of fat").waitForExistence(timeout: 4))
        sleep(1); shot("f45-why")
        app.swipeDown(velocity: .fast); sleep(1)
        tap(app.buttons["Log an F45 session"])
        XCTAssertTrue(app.buttons["Save"].waitForExistence(timeout: 4))
        sleep(1); shot("f45-log")
        tap(app.textFields.firstMatch); app.typeText("512")
        tap(app.buttons["Save"])
        XCTAssertTrue(text(containing: "512 kcal").waitForExistence(timeout: 4))
        sleep(1); shot("f45-saved")
        app.tabBars.buttons["Today"].tap()
        XCTAssertTrue(text(containing: "Done, 45 min").waitForExistence(timeout: 4))
    }

    func testBurnedAndEaten() {
        launch(["-demo"])
        XCTAssertTrue(text(containing: "Burned vs eaten today").waitForExistence(timeout: 6))
        XCTAssertTrue(button("Burned vs eaten today").label.contains("412 of "))
        sleep(1); shot("energy")
        tap(button("Burned vs eaten today"))
        XCTAssertTrue(text(containing: "since midnight").waitForExistence(timeout: 4))
        XCTAssertTrue(text(containing: "Still to move").exists)
        XCTAssertTrue(text(containing: "Moving, from Apple Health").waitForExistence(timeout: 4))
        sleep(1); shot("energy-why"); app.swipeUp(); sleep(1); shot("energy-why-2")
    }

    func testWeekDeficit() {
        launch(["-demo"])
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS 'this week' AND label CONTAINS 'of fat'")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 6))
        for _ in 0..<4 where !card.isHittable || card.frame.maxY > app.tabBars.firstMatch.frame.minY { app.swipeUp(velocity: .slow) }
        sleep(1); shot("week-deficit")
        card.tap()
        XCTAssertTrue(text(containing: "Your target").waitForExistence(timeout: 4))
        sleep(1); shot("week-deficit-why"); app.swipeUp(); sleep(1); shot("week-deficit-why-2")
    }

    func testWalkSession() {
        launch(["-demo", "-tab", "3"])
        tap(button("Tuesday"))
        XCTAssertTrue(button("Tuesday").isSelected)
        XCTAssertFalse(button("Thursday").isSelected, "Both are walks, only one was tapped")
        sleep(1); shot("walk-card")
        tap(app.buttons["Start"])
        XCTAssertTrue(text(containing: "Goal").waitForExistence(timeout: 4))
        tap(app.buttons["More"].firstMatch)
        XCTAssertFalse(app.buttons["Finish"].isEnabled, "Needs at least a minute")
        shot("walk")
        tap(app.buttons["Pause"])
        XCTAssertTrue(app.buttons["Resume"].waitForExistence(timeout: 3))
    }

    func testBodyScreen() {
        launch(["-demo", "-tab", "2"])
        tap(app.buttons["Compare"])
        sleep(1); shot("compare")
        tap(app.buttons["Done"])
        app.swipeUp()
        tap(app.buttons["Update"])
        tap(app.textFields.element(boundBy: 0)); app.typeText("88")
        shot("measure")
        tap(app.buttons["Save"])
        XCTAssertTrue(text(containing: "88 cm").waitForExistence(timeout: 4))
        sleep(1); shot("body-2")
        XCTAssertTrue(text(containing: "Weight at 15% fat").exists)
        tap(button("Waist, "))
        XCTAssertTrue(app.staticTexts["Waist goal"].waitForExistence(timeout: 4))
        shot("waist")
    }

    /// The video part only runs when the simulator's library has one.
    func testSeveralShotsADay() {
        launch(["-demo", "-tab", "2"])
        let add = app.buttons["Add"]
        for _ in 0..<4 where !add.isHittable { app.swipeUp(velocity: .slow) }
        tap(add); tap(app.buttons["From library"])
        let photos = app.images.matching(NSPredicate(format: "label BEGINSWITH 'Photo'")), video = app.images.matching(NSPredicate(format: "label BEGINSWITH 'Video'")).firstMatch
        XCTAssertTrue(photos.firstMatch.waitForExistence(timeout: 15), "The library opens")
        sleep(2)
        let hasVideo = video.exists, middle = CGVector(dx: 0.5, dy: 0.5)
        for i in 0..<2 { photos.element(boundBy: i).coordinate(withNormalizedOffset: middle).tap() }
        if hasVideo { video.coordinate(withNormalizedOffset: middle).tap() }
        sleep(1); shot("shots-library")
        // The library's checkmark, by position: the card behind it has an Add button too.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.905, dy: 0.165)).tap()
        let today = button(containing: hasVideo ? "2 photos, 1 video" : "2 photos")
        XCTAssertTrue(today.waitForExistence(timeout: 30), "One tile for the whole day")
        sleep(1); shot("shots-tile")
        today.tap()
        let n = hasVideo ? 3 : 2
        XCTAssertTrue(app.staticTexts["1 of \(n)"].waitForExistence(timeout: 4))
        app.swipeLeft()
        XCTAssertTrue(app.staticTexts["2 of \(n)"].waitForExistence(timeout: 4))
        tap(app.buttons["Make primary"])
        XCTAssertTrue(app.buttons["Make primary"].waitForNonExistence(timeout: 4))
        sleep(1); shot("shots-day")
        if hasVideo {
            app.swipeLeft()
            XCTAssertTrue(app.staticTexts["3 of 3"].waitForExistence(timeout: 4))
            sleep(2); shot("shots-video")
        }
        tap(app.buttons["Save"]); sleep(1); shot("shots-save")
        tap(app.buttons["Save all \(n)"])
        let ok = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        // iOS only asks the first time. After that "Saved" comes at once and is gone again in 2 seconds.
        var saved = app.buttons["Saved to Photos"].waitForExistence(timeout: 2)
        if !saved, ok.waitForExistence(timeout: 4) { ok.tap(); saved = app.buttons["Saved to Photos"].waitForExistence(timeout: 10) }
        XCTAssertTrue(saved)
        tap(app.buttons["Delete"].firstMatch); sleep(1)
        app.buttons.matching(identifier: "Delete").allElementsBoundByIndex.last?.tap()
        XCTAssertTrue(app.staticTexts["\(n - 1) of \(n - 1)"].waitForExistence(timeout: 4), "Only that one is gone")
        tap(app.buttons["Done"])
        XCTAssertTrue(button(containing: hasVideo ? ", 2 photos" : ", 1 photo").waitForExistence(timeout: 4))
    }

    private func button(containing s: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label CONTAINS %@", s)).firstMatch }

    func testTrainer() {
        launch(["-demo", "-tab", "2", "-fakeai"])
        app.swipeUp(velocity: .slow)
        tap(button("Trainer"))
        XCTAssertTrue(app.buttons["Send 1 photo"].waitForExistence(timeout: 4), "The newest photo is picked")
        XCTAssertTrue(text(containing: "to Anthropic").exists, "Says what is sent before sending")
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Photo from'")).element(boundBy: 1))
        sleep(1); shot("trainer-setup")
        tap(app.buttons["Send 2 photos"])
        XCTAssertTrue(app.staticTexts["Back"].waitForExistence(timeout: 6))
        sleep(1); shot("trainer-1")
        app.swipeUp(); sleep(1); shot("trainer-2")
        app.swipeUp(); app.swipeUp()
        tap(app.buttons["Add to my plan"])
        XCTAssertTrue(text(containing: "In your plan").waitForExistence(timeout: 3))
        shot("trainer-3")
        tap(app.buttons["Done"])
        XCTAssertTrue(text(containing: "Work on: Back").waitForExistence(timeout: 4))
        shot("trainer-body")
        app.tabBars.buttons["Train"].tap()
        tap(button("Monday"))
        XCTAssertTrue(text(containing: "+1 focus").waitForExistence(timeout: 4))
        XCTAssertTrue(text(containing: "4 × 8–12 each side").exists, "The row gets a fourth set")
        sleep(1); shot("trainer-train")
    }

    func testForecast() {
        launch(["-demo"])
        tap(app.buttons["forecast"])
        XCTAssertTrue(app.buttons["Add AI key"].waitForExistence(timeout: 4), "Maths works without a key, AI asks for one")
        app.terminate()
        launch(["-demo", "-fakeai"])
        XCTAssertTrue(app.buttons["forecast"].waitForExistence(timeout: 6))
        shot("forecast-before")
        tap(app.buttons["forecast"])
        sleep(1); shot("forecast-ask")
        tap(app.buttons["Get AI forecast"])
        XCTAssertTrue(text(containing: "What would help most").waitForExistence(timeout: 6))
        sleep(1); shot("forecast")
        app.swipeUp()
        sleep(1); shot("forecast-2")
        XCTAssertTrue(app.buttons["Update forecast"].exists)
        tap(app.buttons["Done"])
        XCTAssertTrue(text(containing: "AI forecast").waitForExistence(timeout: 4))
        sleep(1); shot("forecast-card")
    }

    func testSettings() {
        launch(["-demo"])
        tap(app.buttons["Settings"])
        tap(app.buttons["Fast"])
        XCTAssertTrue(text(containing: "0.75 kg a week").waitForExistence(timeout: 3))
        tap(app.buttons["weekDeficit-Decrement"])
        XCTAssertTrue(text(containing: "5,750 kcal").waitForExistence(timeout: 3))
        for _ in 0..<5 { app.buttons["weekDeficit-Decrement"].tap() }
        XCTAssertTrue(text(containing: "4,500 kcal").waitForExistence(timeout: 3))
        shot("settings")
        let costs = button("AI costs")
        for _ in 0..<4 where !costs.isHittable { app.swipeUp() }
        XCTAssertTrue(costs.label.contains("$2.52 this month"), costs.label)
        tap(costs)
        XCTAssertTrue(text(containing: "Coach chat").waitForExistence(timeout: 4))
        sleep(1); shot("costs")
        app.navigationBars.buttons.firstMatch.tap()
        for _ in 0..<4 where !app.buttons["Off"].isHittable { app.swipeDown() }
        tap(app.buttons["Off"])
        tap(app.buttons["Done"])
        let line = app.buttons["motivation"]
        XCTAssertTrue(line.waitForNonExistence(timeout: 4), "Off hides it")
        tap(app.buttons["Settings"]); tap(app.buttons["Brutal"]); tap(app.buttons["Done"])
        XCTAssertTrue(line.waitForExistence(timeout: 4))
        let first = line.label
        line.tap()
        XCTAssertNotEqual(line.label, first, "A tap shows another one")
        sleep(1); shot("motivation")
    }
}

private extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
