# Changelog

## 1.3.0

- New separate game: A Power of Your Own. Take any of 60 countries in March 2027, with forces and an economy scaled from real figures and an invented leader. Build factories, power stations and military bases, run captured land, sign treaties, form unions, take vassals, buy land or start a war. You win with 25% or 50% of the map's economy, and there is no deadline. It has no story.
- New: any number of games side by side, in every mode. A new campaign no longer erases the old one. Each game has its own autosave, the last five weeks and saves you name yourself.
- Your attacks and defences are now ordinary Skirmish matches of Defilade, with its own rules, bases, lorries, reinforcements, tickets and panels. The enemy is led by Defilade's own Skirmish commander.
- Raids and ambushes are still short special missions with one task, without bases or purchases.
- You command every battle from the start. The officers take over only when you press the button, and you can take command back at any moment. The next battle is yours again. The card before a match also lets you choose to watch it: then you cannot take over.
- When you hand over your side, Defilade's own commander leads it, the same one that leads the enemy.
- One to one: a man on the map is a man on the field, and a tank is a tank. Whoever is lost in battle is missing from the army.
- Bigger battles: our old limit is gone. A vanguard takes the field, and you call up the rest of your armies during the battle. Everything is paid for from the stores on the map, for you and for the enemy.
- New: construction. Fortify your regions step by step, from trenches to machine-gun nests, mines and bunkers. They stand on the field when the battle comes.
- New: drone crews on both sides.
- Every region has its own field, and another one for each side of attack. Season, weather and the hour of the day reach the battle.
- A loading screen covers the way from the map to the battle and back. Defilade's own menu works in battle, and its result screen leads back to the campaign map.
- The campaign has its own line in Defilade's main menu.
- The covered withdrawal is no longer a separate battle. "Withdraw the troops" ends a match, and whoever is alive goes home.
- Campaigns started in earlier versions continue and move into the new list of saved games. Men and machines are counted anew once, so the numbers look smaller, but the strength of your armies stays the same. Update by deleting `mods\gc_campaign` and extracting the new archive. Tested on Defilade 0.1.283.

### Known weak spots

- In one of our test runs, at four times the speed, Defilade closed during the second battle in a row. We could not repeat it and do not know the cause. If it happens to you, the next start shows a file you can attach to a report.
- If you load an older game and quit before ending a turn, the next start may open another of your games. Nothing is lost: load the one you want from the list.
- Your officers can lose a hard battle. Lead the important ones yourself.

## 1.2.1

- Campaigns started in earlier versions continue in this one. Update by deleting `mods\gc_campaign` and extracting the new archive. Tested on Defilade 0.1.281.
- Attacks led by the officers against dug-in tanks: your vehicles come up side by side instead of one behind the other, and your howitzers stop when your own vehicles reach the target. In our test battles this cut the losses by more than half.
- An officers' attack that has lost its last vehicle calls new ones at once, if the reserve has them, and they go in together instead of one by one. This does not decide every battle.
- Officers call off a hopeless attack in time. With every vehicle lost, none left to call, half of the men gone and the enemy stronger, they stop sending squads in one by one.
- Every raid now brings two mortar teams instead of one. A raid that is already waiting in your save keeps the team it was planned with.
- An ambush that burns the whole convoy counts as a success, even if your group cannot hold the road afterwards. The report also says how many vehicles of the convoy were knocked out.
- Winter and desert battles in regions with a city now use the full field of 2.2 km. The field was smaller there, and squads could start beyond its edge. In a running campaign the battlefield of such a region looks different after the update.
- If Defilade closes unexpectedly, the next start shows a note with a file about what happened before. You can attach it to a report on the mod page. The names of your Windows and Steam accounts are taken out, and the mod sends nothing itself.
- The battle report says when an army has been disbanded and how many of its men went back to the reserve.
- Fixed: the battle report asked for more replacements than you had lost.
- Fixed: the card of a raid did not list the mortar team.
- Fixed: starting another campaign did not free the memory of the one before.

### Known weak spot

- Your officers can still lose a hard attack, and many men with it. It is better to lead important assaults yourself.

## 1.2.0

- Campaigns started in 1.0.0 and 1.1.0 continue in this version. Update by deleting `mods\gc_campaign` and extracting the new archive.

### New campaign and language

- Europe, the Joint Staff of the Alliance: lead one of 26 European countries of NATO together with the allies, with its own events, a staff of invented people and several endings. Smaller countries get more small battles between the big ones: saboteurs, stragglers, raids and an ambush for an ally.
- Ukrainian. It was translated with AI, and corrections are welcome. Many texts of the older campaigns were read again and corrected.

### Battles

- More room: assaults and defences start about 680 metres apart instead of 310, nearer in fog, snow and storm. Raids start farther from the camp too.
- More variety: ten places to fight around a town and five kinds of trench lines. The place changes as the fighting goes on.
- Prepare a defence yourself: five minutes to place trenches, wire and mines near your squads, three before a fighting withdrawal. Your men build them. The first ones are free, more cost supplies. "Ready: let them come" makes the clock run three times as fast.
- You are in command from the first second. One button hands the battle to the officers and takes it back.
- The two sides are closer in strength. A very weak enemy and a hopeless defence are left to the commanders, but you can always fight for your own capital.
- When the battle card promises shelling, the enemy brings the guns or mortars for it.
- Enemy vehicles attack together with their infantry and no longer rush in alone.
- Your guns wait for your order.
- Assaults: the last soldiers of a garrison surrender.
- Raids: a destroyed camp counts even if enemy reserves arrive.
- A battle that was waiting in an old save is fought on the new field. Ambushes stay as they were.
- Fixed: one faulty shot could destroy every vehicle on the field.
- The battle card shows how long you have to hold and how much of that is for digging in. The report lists the losses of vehicle crews separately.
- An ambush now has two parts: burn the column, then hold the road.

### Map

- Fixed: after switching to a peace economy a big army kept supply below zero, and there was no way to make it smaller. The Supply window now warns you and has a button, "Cut the armies". It opens "Men and machines", where you can cut the infantry of one army or of all armies by a third.
- Free game: armed movements in your own country come back once at most.
- Fixed: Marseille returns to France when the news says so.
- Landings from the sea happen only where there is a sea coast.
- Hints use the exact names of the buttons, and the first weeks are explained better.
- A link to the mod page on the first screen.

### Known weak spots

- Attacks led by the officers are unreliable and can fail even when the staff expects a win. Lead important assaults yourself. This is next on the list.
- Battles need about as much memory as Defilade's own: about 6 GB of RAM in our test, 13 GB together with the page file. PCs with 8 GB have not been tested. If a battle does not load, use AUTO-RESOLVE BATTLES on the map.

## 1.1.0

- Campaigns started in 1.0.0 continue in this version. Update by deleting `mods\gc_campaign` and extracting the new archive.
- New language: Spanish. It was translated with AI, and corrections are welcome.
- Fixed: late in the war, battles could stop for many weeks. Districts held only by militia are now taken in battle, and worn-down enemy brigades attack together.
- Fixed: a movement that has lost its last district now surrenders instead of holding on without end.
- Fixed: the operations window seemed to show only the latest operation. All of them are now listed at the top, and far more past ones are kept.
- The operations window says why no operation can be prepared, for example when there is no enemy land next to you or an armistice is in force. There is still no fighting until an armistice ends.
- The map zooms in three times closer.
- New dark theme.
- Operations: the desk now opens with a plan from your staff: target, troops and method. You can still change everything.
- Operations: after a won attack you see the chance of the next one before you decide.
- Assaults: one last tank no longer holds a town until time runs out. All your groups go after the last defenders, who surrender after two minutes.
- Raids: the game tells you when the camp is destroyed, and your men head home at once.
- Recruit level: the enemy brings at most two vehicles more than you can send.
- General Staff campaign: unrest far from the front no longer sets back the armistice talks.
- The task card stays open longer at the start of a battle.
- The offer to film strike clips now says how much disk space it needs.

## 1.0.0

- First public version: the Ukraine campaign, the Russian General Staff campaign, five kinds of battle, operations, supply, strikes and politics.
