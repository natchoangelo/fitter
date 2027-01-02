# Fitter

An iPhone app for getting lean: calories, weight, photos, measurements and simple training. Tap any number to see the maths behind it.

- **Today**: calories left, burned vs eaten live from Apple Watch, the week's deficit day by day, weight trend, an AI forecast from your habits, today's session, challenges, longevity markers
- **Food**: tell the chat what you ate, or send up to 4 photos with a few words ("1 of the 10 in the pack"), for an AI estimate. Correct it, save it. Scan a barcode, log a usual meal again with one tap, or enter it by hand. Plus 15 simple recipes with photos, times and steps, and a hand guide that turns grams into palms, fists and thumbs
- **Coach**: a chat with your own AI trainer and nutritionist. It knows your numbers and habits, remembers what you tell it, looks at photos, and logs food, weight, measurements and workouts or moves training days for you, each with an Undo
- **Weak spots**: one tap says how hungry you were. After 14 full days it shows when you tend to go over, what keeps you full, and warns you before the next risky moment. Worked out on the phone
- **Body**: weight chart, any number of progress photos and videos per day that you can save to Photos, comparison slider, a guided body check with scale and tape (body fat, fat and lean kilos, 10 measurements), and an AI trainer that looks at your photos and says what to work on
- **Train**: 2 strength sessions, 2 F45 classes and 2 days of short incline walks a week, gym or home, with animated demos. Swap any day between strength, F45, walk and rest. F45 sessions are logged with an average calorie burn for your weight, or the number from your Watch. Every workout is kept in a log

Built with SwiftUI, SwiftData and HealthKit. Needs Xcode 26 and iOS 18 or later. No other dependencies.

## Run it on your iPhone

1. Open `Fitter.xcodeproj` and plug in your iPhone.
2. Select the Fitter target, then Signing & Capabilities, and choose your Apple ID as the team.
3. Press Run.

With a free Apple ID the app stops opening after 7 days until you run it again from Xcode. A paid Apple Developer account removes that limit.

## AI key

Paste an Anthropic API key in Settings inside the app. It is stored in the phone's Keychain. **Never put a key in this repo.** Food photos and what you write in the food chat are sent to Anthropic for the estimate. When you ask the trainer for a review, the body photos you pick, your measurements and a training summary are sent too, and only then. When you ask for a forecast, your age, sex, height, waist and the last 4 weeks of weigh-ins, calories, meal names and workouts are sent, and only then. When you write to your coach, your message and photos, those same facts, your steps and heart numbers from Apple Health, older diary entries it looks up, and its notes about you are sent. The chat and the notes themselves are kept only on the phone. A scanned barcode number is looked up at [Open Food Facts](https://world.openfoodfacts.org) (data under the ODbL), without anything about you. Everything else stays on the phone.

Settings shows what the AI cost per month and per feature, worked out on the phone from the usage in every answer. Prices are in `Spending.swift`.

## iCloud sync (off)

Until this is on, the data exists only on the phone: deleting the app deletes it. It needs a paid Apple Developer account.

1. In Signing & Capabilities add iCloud, tick CloudKit and create a container. Add Background Modes and tick Remote notifications.
2. In `Fitter/Models/Models.swift` change `Store.cloud` from `.none` to `.automatic`.

## Tests

Press ⌘U in Xcode. Unit tests cover the maths, UI tests walk through the main flows with made-up data.

To see the app with made-up data, add the launch argument `-demo` (nothing is saved). `-fakeai` gives canned AI replies without a key. `-gallery` shows every exercise figure. `-demo` skips the opening animation, add `-splash` to see it. `-demo -weak` has a weak spot in it.

## Where things are

| Folder | What |
|---|---|
| `Fitter/Core` | Formulas, coaching logic, exercises, meals |
| `Fitter/Models` | What gets saved |
| `Fitter/Services` | Apple Health, food AI, coach |
| `Fitter/Views` | Screens |

The food and hand photos are AI-generated.

Estimates only, not medical advice.
