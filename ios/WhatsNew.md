# What's new in Setpoint

The release notes AltStore and SideStore show under What's New, newest first. The top heading is the version the next
release ships as (`ci/version.sh` reads it): add each change that people will notice as one line under it, written for
them, like an App Store What's New. Start each version with one short summary line (no dash): AltStore folds the notes
after a few lines, so that line is what most people read. Once that version is out (it's listed in `sidestore.json`), start a new heading for
the next one: a new feature bumps the middle number (1.1.0), fixes only bump the last one (1.0.1), and a big redesign
bumps the first (2.0.0). Each release still gets its own build number (the commit count), so two releases of the same
version are told apart.

## 1.5.0
Your photos are now inside every camera: your plate, a nutrition label and a barcode.

- Snap your plate, Scan a nutrition label and Scan barcode each have a button to choose a photo you already have, so the separate "Plate from your photos" is gone from the menu.
- A barcode can be read from a photo, at any angle.
- The camera for plates and labels is Setpoint's own now, with the flash one tap away.

## 1.4.0
Snap your plate is all new: it knows what's on the plate, and how much.

- Take a photo of your meal, or choose one, and Google's Gemini names each food and judges its weight, Egyptian dishes too. If the food is on a kitchen scale, it uses the weight on the display.
- The calories and macros come from Setpoint's own food list, as when you log it yourself.
- Check it before it's added: each food has its number on the photo, its amount to change in a tap, and what else it could be.
- Tell it what a photo can't show, like "fried in ghee" or "I ate half", and it looks again.
- It's off until you turn it on, with a free key from Google. The app shows you where the photos go first, and the Privacy Policy is updated.

## 1.3.1
Scanning a nutrition label works now, instead of crashing.

- Photographing a nutrition label no longer closes the app. That was a bug in how the text was read, on every label.
- It reads far more of the label: calories, protein, carbs and fat, plus saturated fat, sugars, fiber, sodium, vitamins and minerals, from English, Arabic and European labels, tilted, dim or far away.
- When a label has both a serving and 100 g, pick the one you want.
- It checks that the numbers agree with each other. Anything it couldn't read or that doesn't add up is outlined, beside the label's photo, instead of being saved wrong.
- Saving a scanned label goes straight on to its amount, and if you came from a barcode that wasn't found, scanning it next time finds your food.

## 1.3.0
Faster everywhere, and swiping a page down never loses your changes.

- Swipe a page down with something changed on it (a meal, a recipe, a food's amount, a saved day, your plan…) and Setpoint asks whether to save it, instead of throwing it away. Nothing changed? It closes as before.
- The app does much less work behind each food, weigh-in and water you log, so scrolling and typing stay smooth, most of all with months of food in your diary.
- Search answers sooner, your lists in Add food update in one go, and Weight factors and Nutrition open quicker.
- Reading a day off the weight chart follows your finger more smoothly, and progress photos scroll without waiting for each picture.
- An ingredient added to a saved recipe stays when you come back to the recipe. It used to disappear before you could save it.
- A food added while the app was still syncing can't be overwritten by the older copy.
- Days are saved right on iPhones set to the Islamic, Buddhist or Japanese calendar.

## 1.2.1
Smoother search in Foods, and a tick fix.
- The search box in Foods and in each of its lists is the same glass bar everywhere, stays put when you go back, and no longer makes the page jump when you leave it.
- A planned food you had ticked and then planned again showed as ticked until you reopened the app. Its circle is empty again now.

## 1.2.0
Search your foods, and changes reach everywhere you used them.

- Search on the Foods page finds your foods, recipes, meals and saved days in one go, by name or by what's in them. My foods, Recipes, Meals and Saved days each have their own search too.
- Change one of your foods, a recipe or a meal and Setpoint asks whether to update where it's used, and says how many: today and the days ahead, earlier days, meals, saved days and foods on repeat. Pick which ones, and undo it from the Diary if you change your mind.

## 1.1.1
Sliding along the tab bar opens the tab you meant.

- Let go anywhere while sliding along the tab bar and the nearest tab opens, even when your finger has drifted above the bar or onto the +, instead of the highlight going back to where you started.

## 1.1.0
A new tab bar, made for Setpoint.

- The tab bar is Setpoint's own now: the same Liquid Glass, with the big green + built into it, so the + can't flicker, jump or go missing any more.
- Press the bar and the highlight comes to your finger; slide along it and let go on the tab you want.
- The highlight springs across as you switch tabs.
- Tapping the tab you're on scrolls its page back to the top.
- Settings › Tab bar check is gone: there's nothing left for it to catch.

## 1.0.5
The tab bar stays put.

- Fixed: near the top of a page the tab bar could shrink and grow straight back, again and again.

## 1.0.4
A calmer tab bar, and a way to check it.

- The tab bar changes size once as you scroll, instead of shrinking and growing back over and over.
- Settings › Tab bar check counts, on your iPhone, any moment the green + went missing or out of place, or the bar flickered in size.

## 1.0.3
A steadier + button.

- Fixed: the green + jumped to the top of the screen for a moment when you switched to a tab with a screen open in it, like Foods › Saved days.

## 1.0.2
No more flicker, and one Add food everywhere.

- Adding a food to a saved day, a meal, a recipe or a repeat uses the same Add food as the green +: its tabs, favorites, saved meals, barcode and voice search.
- It opens on the same screen with a back button, instead of another layer on top.
- Meals in a saved day show the meal icon.
- Fixed: the green + in the tab bar flickered for a moment when you tapped a tab.

## 1.0.1
A smoother tab bar and cleaner saved days.

- Fixed: the green + in the tab bar could still flicker for a moment.
- Saved days: a meal or recipe opens on the same screen, with a back button, instead of as another layer on top.

## 1.0.0
Log from anywhere in Foods, and edit meals inside saved days.

- Log from your lists: a round + on every food, recipe, meal and saved day in Foods puts it in your diary without leaving the list.
- Saved days: open a meal or recipe inside a saved day to change what's in it, just like in the Diary.
- Plan my day: Save day keeps a planned day in Foods › Saved days, and the tab bar now stays on screen while you plan.
- A calmer Foods tab: one short line under each card, and lists no longer repeat their own title.
- Fixed: going back from Plan my day could freeze the app.
- Fixed: the green + in the tab bar could flicker while switching tabs.
