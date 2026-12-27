# Behaviour changes against upstream

Every observable difference between the e-scripts in this repository, which run
on libeo, and the same scripts in `elanthia-online/scripts`. A script that moves
onto a shared library should behave as it did; this is the list of where it does
not, so that each difference can be judged for what it is.

The differences were found by reading both sides method by method. Where a Lich
API is involved it was read in the Lich source (5.24.1). **Nothing here has been
run in the game.**

## What was compared

| Script | Upstream | Here | PRs |
|---|---|---|---|
| eloot | elanthia-online/scripts PR #2578 (3.0.0) | 3.0.7 | #52, #54, #65, #68, #72 |
| ebounty | PR #2579 (2.0.0) | 2.0.6 | #51, #56, #72 |
| ewaggle | PR #2580 (3.0.0) | 3.0.4 | #47, #55, #72 |
| eherbs | PR #2587 (3.0.0) | 3.0.7 | #49, #59, #68, #72 |
| ecleanse | PR #2588 (3.0.0) | 3.0.4 | #48, #58, #72 |
| echild | main (1.20.4) | 1.23.5 | #45, #56 |
| escortgo2 | main (1.0.5) | 1.3.1 | #46, #56 |
| ewander | main (2.1.0) | 2.4.0 | #44, #57 |

The upstream side of the first five is the open WebUI pull request for each,
since that is the version these were built from, and not the script a player
has today: see the next section for what differs from that. #72 brought in
the commits those PRs gained after the copy, and the commits after it brought in
what main and the five pull requests gained up to 2026-12-27 (eloot 2.15.0 to
2.15.2, ebounty 1.12.10 and 1.12.11, eherbs 2.2.2, ewander 2.1.0, and the pull
requests' Lich 5.28.0 floor, fixed startup floor and setup fixes). The library is libeo 0.65.17. Its own PRs
are #1-#43, #50, #53 and #60; libeo 0.46.0 to 0.51.0 arrived with #54 to #59, and this file
is #61. The fixes that came out of reviewing the stack are #62 and the PRs after it.

`EO::Brooch`, `EO::Chain`, `EO::Carry` and the coordination files are new and no
script upstream had them; they are not listed here.

## Against the scripts players run today

The five WebUI pull requests are not merged. Against `elanthia-online/scripts`
main, which is what `;repository download` gives, those five scripts differ in
two more ways that the tables below do not list, because the pull requests
have them too.

| Script | On main | Setup window | Lich floor |
|---|---|---|---|
| eloot | 2.15.2 | GTK on main; a Lich WebUI page here | 5.22.0 on main; 5.28.0 here for the window, 5.22.0 checked at start |
| ebounty | 1.12.11 | GTK on main; a Lich WebUI page here | 5.19.0 on main; 5.28.0 here for the window, 5.22.0 checked at start |
| ewaggle | 2.1.7 | GTK on main; a Lich WebUI page here | 5.9.0 on main; 5.28.0 here for the window, 5.22.0 checked at start |
| eherbs | 2.2.2 | GTK on main; a Lich WebUI page here | 5.9.0 on main; 5.28.0 here for the window, nothing checked at start |
| ecleanse | 2.3.7 | GTK on main; a Lich WebUI page here | 5.22.0 on main; 5.28.0 here for the window, 5.22.0 checked at start |

There is no GTK window to fall back to: on a Lich that does not open the WebUI
the settings are changed from the command line, where the script has one, or
in its profile file. Every fix merged to main up to 2026-12-27 is in the copies
here.

## How to read the tables

**Kind** says what sort of difference a row is:

| Kind | Meaning |
|---|---|
| fix | upstream did something wrong and this does not |
| rule | a retry count, timeout, default or condition is different |
| swap | the script's own logic is replaced by a Lich API |
| feature | something upstream did not do |
| removed | something upstream did that is gone |
| message | only what is printed differs |
| unclear | a difference in the code whose effect could not be settled by reading |

**PR** is the pull request of this stack in which the difference first appeared, found from
the history of the code that makes the row true. Where two or more are given, the first is
the library code and the later ones are the script's use of it, or a later change that
extended the difference. A row with #62, #63 or #64 is a review fix, made in the review rounds on top of the stack.

Two Lich facts sit behind many judgements. `NilClass#method_missing` returns
nil, so most places where upstream called a method on nil did nothing and did
not crash; those are not counted as fixes. `GameObj.loot` and `GameObj.npcs` are
nil when empty.

## Where the differences come from

Most rows trace back to one of eight things. They are worth reading first,
because they are the design of the library and not accidents of the move.

1. **libeo and the Lich floor.** libeo.lic, echild, escortgo2 and ewander say Lich 5.22.0
   in their headers; the other five say 5.28.0 (below). Main's floors were 5.22.0 for eloot and ecleanse already, 5.19.0 for ebounty,
   5.11.0 for ewander, 5.9.0 for ewaggle and eherbs (eherbs under the key `requires:`, which
   Lich reads as it does `required:`), and none for echild and escortgo2. The header is read
   by Lich's updater, which holds back a script whose floor is above the running Lich. Only
   a script that calls `Script.require_lich_version!` stops itself at start: eloot, ebounty,
   ewaggle and ecleanse do. eherbs, echild, escortgo2 and ewander do not, and libeo.lic
   does not when it loads, so on an older Lich nothing stops those four at start.
   With the WebUI PRs at 3.0.0 (ebounty 2.0.0), eloot, ebounty, ewaggle, eherbs and ecleanse
   say 5.28.0, the Lich that rolls out the WebUI, as the pull requests do. Lich 5.26 and 5.27
   carry an older WebUI that another script can load, so the setup windows go by
   `Lich::API.webui_page`, which only 5.28.0 loads at boot, and not by `Lich::WebUI`.
   eloot, ebounty, ewaggle and ecleanse check 5.22.0 at start, so their command line runs on
   an older Lich, as the pull requests' do since 2026-12-20 (upstream's ebounty checks
   5.19.0); eherbs checks nothing.
2. **One set of command helpers.** Each script had its own `get_command`,
   `get_res` and `wait_rt`, with its own retry rules. They are `EO.command`,
   `EO.result` and `EO.settle` now. A script's debug setting no longer shows or
   logs the commands the library sends; "Wait N sec" and the rash line are not
   retried; an error other than roundtime propagates where some scripts retried
   without end.
3. **Lich's `Bank` and `Currency`** (eloot, ebounty, eherbs). Different
   commands (`deposit all`, `deposit #id`, `withdraw N silver`), three-second
   waits, an explicit handover line needed, free-to-play notes go to the STOW
   default and not the herb sack, Pinefar waits 30 seconds for the banker.
4. **Lich's `Inventory` feed and `Stash`** (eloot, ebounty). A carried container
   is asked of the feed: OPEN only when closed, no LOOK IN, a locked one never
   tried. An item with no id is never "in hand".
5. **Lich's `Injured`, `Stance`, `Mana.pulse`, `CMan`, `Fog` and
   `Combat::Messages`.** Each differs from the script's own test in cases that
   can be named; they are in the shared table and the script tables.
6. **Where settings live.** eherbs, echild, escortgo2 and ewander move from
   CharSettings to a profile file, copied over on the first run. Every script's
   settings are kept in memory for other scripts to read (`EO::Settings.read`).
7. **Public names that are gone.** Methods, data readers and globals another
   script could call no longer exist (`$ego2_my_ambush`, `Ecleanse::Util.*`,
   `EBounty.data.*`, `EHerbs::Inventory`, `ELoot::Hoard.locker_way_in` and
   more). Each script's table has a "removed" row.
8. **Flows that changed shape.** One method became two, or reports differently:
   making mana apart from the cast loop (ewaggle), raise-and-retry in place of
   exit in the guild dialogue (ebounty), the ambush hook (escortgo2), the
   start-up disabler probe apart from the choice (echild), the sack as an object
   (eherbs), settings read once into a policy (ecleanse, eloot).

One thing upstream did is kept on purpose. In eloot every sleep and retry inside
looting was a checkpoint for the room's lease, so a `room_loot` caller could
cancel. The library's sleeps are still checkpoints for eloot: it extends the
modules it loots through with its guarded sleep.

## Known and open

| Script | What | Why it is open |
|---|---|---|
| eloot | A free-to-play withdrawal that the balance cannot cover drains what there is, then exits "Not enough silver" | The behaviour is in Lich's `Bank.withdraw_f2p` |
| eherbs | Free-to-play overflow notes go to the STOW default, not the herb sack | Lich's `Bank`; notes already in the herb sack are still found |

## Differences shared by several scripts

These recur; the script tables do not repeat the detail.

| Change | Kind | PR |
|---|---|---|
| libeo is required, and a script says how to add it when it is not installed; an older copy loaded earlier in the session is run again; `EO.require` raises on a mismatch; every e-script's profile is preloaded | feature | #1, #39 |
| In eloot, ebounty, ewaggle and ecleanse the Lich check is `Script.require_lich_version!`: a prerelease passes, an unreadable header passes, the banner is reworded, and it runs after libeo loads | swap | #54, #55, #56, #58 |
| eherbs, echild, escortgo2 and ewander have no check at start; their header floor is read only by Lich's updater | rule | #44, #45, #46, #49 |
| The version string is `Script.version`: empty, with a "could not find script" line, when the file is not found by name | swap | #53, #54, #55, #56, #58 |
| `EO.go2`: waits up to 30 s for another go2, runs up to three times until arrived, warns in an unmapped room | rule | #53 |
| `EO.at?` also accepts "1234" and "u1234"; false, not an error, in an unknown room | rule | #53 |
| READY, STORE and the guild's drags and stows end at the game's hands line (eloot 2.15.2, ebounty 1.12.11), which is matched only as a line of tags (`EO::Hands::TOOK`, `EMPTIED`): upstream's pattern takes a hand tag anywhere in a line, one quoted in room text included | rule | |
| `EO::Settings.save_profile`: creates the directory, unwraps CharSettings proxies, keeps a frozen copy for other scripts | fix + feature | #39 |
| An empty profile file falls back to defaults (not in eloot, whose own loader is upstream's) | fix | #39 |
| A profile file that cannot be read (cut short, garbled) is moved to `<name>.bad` with a warning that names it, and the script starts on its defaults; a profile is written through a temporary file and renamed | feature | #63 |
| `;<script> list` sorts a copy, not the live arrays | fix | #39 |
| `;<script> settings`: errors reworded; a decimal value accepted | message + fix | #39 |
| The setup class removes its old instance methods on each run | fix | #54, #55, #56, #58, #59 |
| `EO.stand` and `EO.kneel`: five tries, where scripts tried until it worked | rule | #29 |
| `EO.command` and `EO.result` send a command again only for the whole line "...wait N seconds." (the command did not run), with or without the tags of a vitals or experience update the game sometimes puts in front of it. Upstream also did for any "Roundtime: N sec." line, which a command that ran leaves after it, and so could send an action twice. eloot's own `get_command`, which its looting still sends through, is upstream's and still does | fix | #64 |
| `Lich::Gemstone::Mana.pulse`: `waitrt?` first, anchored patterns, 2 s | swap | #21 |
| `Injured.able_to_cast?`, against ecleanse's own test: one rank-2 arm or hand now casts; eyes totalling 3 now block; rank-1 scars are ignored; sends `_injury` when the injuries changed. Against echild's it runs the other way: one rank-2 eye no longer blocks, and arms count under 9716 | swap | #23 |
| `Stance.change('defensive')`: sends from guarded and under Frenzy; one attempt | swap | #22 |
| Messages go through `Lich::Messaging` or `EO.say`: colour and prefix differ | message | #26, #53 |

## eloot

### Settings, setup, utilities, bank, travel

| # | Change | Kind | PR |
|---|---|---|---|
| 1 | `EO.command` is not `get_command`: no debug echo, errors propagate | rule + message | #53, #54 |
| 2 | `EO.result` no longer retries on "Wait N sec" or the rash line (the gauntlet in decurse) | rule | #53, #54 |
| 3 | Debug lines dropped from Region, `silver_check`, `find_worker` | message | #52, #54 |
| 4 | Changing `debug` itself prints no debug lines | rule | #39, #54 |
| 5 | Setup window: `disabled` omitted when off; every control recorded in `@refs` (not proven identical) | unclear | #39, #54 |
| 6 | `fwi_return` no longer exits when a return room is set without a trinket | fix | #54 |
| 7 | `Region.furrier` / `gemshop`: the first matching town; an empty town name matches no town (upstream crashed) | rule + fix | #54 |
| 8 | `silver_check` is `Currency.silver(refresh: true)`: sends `wealth`, a stale value on a miss | swap | #54 |
| 9 | `silver_deposit` through `EO::Town.keep_silver`: checks it reached a bank, and warns of a refused deposit or a short withdrawal | fix + swap | #54 |
| 10 | Deposit commands: `withdraw N silver`, 3 s waits, the Pinefar banker wait, the debt notice handled | swap | #54 |
| 11 | A free-to-play deposit is Lich's: `withdraw N note`, the note to the STOW default, stops when nothing is carried | swap | #54 |
| 12 | Free-to-play with no bank access: upstream crashed on a bad `msg` call; now prints and exits, for any deposit that came to nothing | fix + rule | #54 |
| 13 | A free-to-play keep-silver withdrawal can pull notes from STOW | swap | #54 |
| 14 | Free-to-play inside Bank is `Account.type == 'FREE'`, with no test-server exemption | swap | #54 |
| 15 | `f2p?` is `Bank.f2p?` (Infomon), not `Account.subscription` | swap | #54 |
| 16 | `silver_withdraw` through `Bank.withdraw` (see Known and open) | swap | #54 |
| 17 | `deposit_note` sends `deposit #<id>`, 3 s; nothing at Pinefar | swap | #54 |
| 18 | `read_note` returns 0, not nil, with no note | swap | #54 |
| 19 | Disk hook: a "disintegrates" line clears the handle only for the script's own disk, and waits a second at most; "arrives" always replaces it | rule | #54 |
| 20 | `wait_for_disk` no longer pushes the disk onto `sell_containers`; asks the feed on each call | swap + rule | #54 |
| 21 | `fresh_contents` skips LOOK IN for a carried container the feed knows | swap | #43, #52 |
| 22 | The `decurse` pulse is `Mana.pulse(315)` | swap | #21, #54 |
| 23 | Edge fixes: `find_trash` answers nil, not the raw lines; a nil `GameObj.npcs` is tolerated; `fwi?` is false for nil | fix | #4, #54 |

### Inventory, Hoard, Loot

| # | Change | Kind | PR |
|---|---|---|---|
| 24 | `drag` opens closed parents first (`Stash.open_path_to`) | swap + feature | #43, #52 |
| 25 | `drag` waits up to 3 s for the drag's own answer (taken, missing, too heavy) | rule | #31, #52 |
| 26 | `free_hand` exits when neither arm is usable (the branch could not be reached upstream) | fix | #31, #52 |
| 27 | "In hand" through `Stash`: an item with no id is never in hand | swap | #31, #43, #52 |
| 28 | `container_contents`: two retry messages gone; the "wide leather belt" answer dropped | message + rule | #54 |
| 29 | `open_single_container` asks the feed: OPEN only when closed, never LOOK IN, a locked one gets no command | swap | #43, #52 |
| 30 | A bag opened in the middle of a put is not remembered for closing | rule | #54 |
| 31 | A sheath is opened by the feed's flag; a refresh on every sheath STORE | swap | #43 |
| 32 | A bag found closed is not learned as an auto-closer under the feed; it is one the script opened within the minute and did not close | rule | #52, #54 |
| 33 | A put is skipped when the bag lacks the room by weight | feature | #41, #54 |
| 34 | A box is moved aside to make room before pausing for full bags | feature | #41, #54 |
| 35 | The weights are dropped after an unpause and at the end of the pass | feature | #54 |
| 36 | Withdrawn: the disk's item count and 500 lb check of #41 came out again in #65. A disk is full when the game refuses a box, as upstream | rule | #41, #65 |
| 37 | `wear` returns true where it returned nil; waits for a `^You` line | unclear | #54 |
| 38 | `open_locker`: 3 attempts (was 4), OPEN LOCKER once, retry messages gone | rule + message | #54 |
| 39 | The locker entrance message names the booth, not the room outside | message | #54 |
| 40 | Jar lookup escapes the name; shake compares ids exactly | fix | #54 |
| 41 | A premium manifest with a container it does not list no longer raises | fix | #54 |
| 42 | Box coins: a deposit that frees nothing stops the loop and keeps the box | fix | #54 |
| 43 | Coin charm: five tries, then exit; silver counted once | rule + fix | #54 |
| 44 | Ground box: an unknown GET COINS answer leaves the coins and carries on | fix | #54 |
| 45 | Silver read through `Currency`, at the start and end of every box | swap | #54 |
| 46 | `Loot.room` weighs the room first; `EO::Carry.observe` writes a `libeo_carry` profile | feature | #40, #54 |
| 47 | Skinning is skipped when the tool is not in hand (was bare-handed) | rule | #54 |
| 48 | Kneeling to skin gives up after 3 tries; standing after 5 | rule | #29, #54 |
| 49 | 604 before skinning is cast three times at most (was until it showed as up) | rule | #29 |
| 50 | The learned-unskinnable list is saved once and de-duplicated | rule | #54 |
| 51 | The heirloom name is matched literally; an empty item matches nothing (was everything) | fix | #54 |
| 52 | The loot policy is rebuilt from the settings on every call | unclear | #54 |
| 53 | Removed: `Loot.occassional_skinner`, `Loot.search`, `Loot.skin_obj_types`, `Hoard.locker_way_in`, `booth_room?`, `approach_step`, `take_step`, `lines_since`, `ELoot.wait_rt`, `word_wrap`, `f2p_silver_withdraw`, `Region.by_town`, `in_region`, `tag_for_town`, `coerce_setting_value`, `normalize_setting_name`, two constants | removed | #54 |

### Sell and the command line

| # | Change | Kind | PR |
|---|---|---|---|
| 54 | A `pay` that times out counts as "can't afford": a bank trip, then "Still couldn't afford" | rule | #54 |
| 55 | Pool return with no box arriving: not counted (upstream counted it) | fix | #54 |
| 56 | Pool give stops after "full" or "already open": no stray confirm | fix | #54 |
| 57 | `sell_item` reads a note only if the item left the hand | rule | #54 |
| 58 | `sell_item` no longer raises with no breakdown data | fix | #54 |
| 59 | `look on #table` at the locksmith is hidden | message | #54 |
| 60 | Three locksmith table errors collapsed into one | message | #54 |
| 61 | `;eloot settings <key> ...` is matched before the other verbs, and only at the start of the line: a setting or value with `pool` or `debug` in it is saved, not run as a pool trip or a debug toggle, and a line that merely contains "settings" (`;eloot list settings`) no longer reaches it | fix | #62 |
| 62 | Selling a bundle of skins stops when a skin is left in hand, or after three unanswered BUNDLE REMOVE commands (upstream repeated without end) | rule | #62 |
| 63 | A wear refused with "You can't wear that" returns `:cant` and the script goes on (upstream exited) | rule | #62 |
| 64 | With no skinning weapon listed and an empty right hand, eloot says so; it said it was using the right hand and skinned nothing | fix | #63 |
| 65 | A LOCKER INFO that got no answer is asked again (upstream kept the nothing for the run) | fix | #64 |
| 66 | Taking an item into "a hand" picks the right hand when it is free and usable, else the left; upstream picked the right whenever it was empty, so a crippled right arm made the drag fail after a five second wait | fix | #63 |
| 67 | The box moved aside (row 34) is taken from the box bag or an overflow bag and goes to the box bag or another overflow bag, never a worn container kept for something else | rule | #64 |
| 68 | A put the game did not refuse counts as stored once the item has left the hand or the floor it was on, whatever the container's message, even when the bag's contents are not seen again, as with a disk | fix | #65 |
| 69 | When libeo loads, for a character with eloot settings, it sends `flag righthand off`, `flag lefthand off` and `inventory full weapons`, reads Lich's READY and STOW lists when Lich has not, and sets eloot's entries in them (skinning weapons and sheaths, a hidden sheath by `pull my sheath`; overflow and appraisal bags). Any e-script that loads libeo causes it; upstream did this at the start of each eloot run only, which eloot still does | rule | #65 |
| 70 | Room for an item (row 34) is made before it is picked up, while it is still on the floor | rule | #65 |
| 71 | With use_disk on, a box moved aside to make room goes into the disk first, the heaviest of the bag; a disk that has refused a box gives up its lightest box to the box bag or an overflow bag first. A box the disk or the bag will not take goes back where it came from, and that disk or bag is not tried again in the pass. Upstream never moved a box into the disk | rule | #65 |
| 72 | A box on the floor heavier than the lightest box on a disk takes its place, that one going to the box bag or an overflow bag with room, whether or not the disk is full; a box that is not heavier is tried as one more on the disk, as upstream, and goes to a bag when the disk refuses it. Upstream never moved a box off a disk. Which disk is tried, and when a disk counts as full (the game refused a box), are upstream's | rule | #65 |
| 73 | The swap of row 72 is made only for a box still on the floor: one already in hand is tried on the disk and then the bags, as upstream | rule | #65 |
| 74 | With use_disk and use_disk_group on, the locksmith pool gathers boxes from group members' disks in the room as well as your bags and your own disk; upstream gathered only from your bags and disk, so boxes looting put on a group disk were left there | fix | #68 |
| 75 | A box the pool attendant refuses for want of silver ("You don't have enough silver on you!") is not counted into the pool or off the silver report; upstream matched only "You don't have that much", so the first answer's total stood and the refused box was counted | fix | #70 |
| 76 | `;eloot debug` and `;eloot debug file` print " debug is now true/false" (silent on main) | message | #72 |
| 77 | Overflow, appraisal, sheath and skinning weapon names are matched literally (`Regexp.escape`); main read the name as a pattern | rule | #65 |
| 78 | A box for a disk waits up to 5 s for the character's disk before it is known whether any disk can take it; main looked first | rule | #65 |
| 79 | With incremental tipping, boxes ready to be returned no longer count as waiting when the tip is worked out. The pool list's "It is ready to be RETURNED." line is a link in what the script reads, which upstream's pattern did not match, so every box in the list counted and the tip was higher than the setting meant | fix | |
| 80 | A box counts as in the pool once the worker takes it ("... takes your chest and says, ..."). Upstream counted it from the first answer, the one that names the total, so a confirm that got no answer still took the total off the silver report and a place in the pool count | fix | |
| 81 | A GIVE answered "Why don't you try that again with a box in your right hand?" ends there; upstream waited three seconds, sent the confirm and waited three more | fix | |
| 82 | A box the pool refuses for want of silver is put back in its bag, with a message, before the next box. Upstream left it in hand: every box after it was swapped out of the right hand and given with nothing in it, six seconds each, and none went in | fix | |
| 83 | A box on its way to a disk waits for your own disk first (up to five seconds, and only when it has not arrived), then looks whether any disk has room. Upstream looked first and did not wait with every disk marked full. The wait is first here because a full disk can still take the box in place of a lighter one | rule | |
| 84 | A creature whose skin "has been ruined with alchemical components" (an OSA ship captain) is learned as unskinnable at the first try. Upstream looks for that answer but does not wait for it, so it waits two seconds, learns nothing and tries again at every kill | fix | |

The command-line dispatch is the same text apart from the settings branch (row
61), the debug toggles (row 76) and the branch for a setup window that cannot
open. About 1,800 of the 1,900 lines in Sell are untouched.

## ebounty

ebounty still launches every script upstream did (bigshot, eherbs, eloot,
echild, escortgo2). Only reading eloot's settings and the bank transaction are
now done in-process.

| # | Change | Kind | PR |
|---|---|---|---|
| 1 | Lich minimum 5.19.0 -> 5.22.0, and 5.28.0 for the window with 2.0.0 as the pull request; 5.22.0 is checked at start, where the pull request checks 5.19.0 | rule | #51, #72 |
| 2 | `;ebounty settings` "recognized names" lists the profile's keys | message | #56 |
| 3 | Typo "configurtion" fixed | message | #56 |
| 4 | Unmapped-room message reworded | message | #56 |
| 5 | `EO.room_id`: anchored, stripped; the unknown-uid text changed. An unknown boundary room raises a guild error, which the heirloom search does not catch: the script ends on it | rule | #53, #56 |
| 6 | Containers ask the feed first; a locked one is never tried | swap | #43, #56 |
| 7 | Deposit through `keep_silver`: `deposit all` then `withdraw <keep> silver`; upstream sent a misspelt `withdrawl` | swap + fix | #56 |
| 8 | eloot's settings are read from its profile, before eloot has run | fix | #56 |
| 9 | Fog through `Fog.return`: 8 s room-change wait (was 0.5), 1020 waits 60 s, the Sunfist and Voln gates differ | swap | #56 |
| 10 | Script-list settings: empty entries skipped (upstream ran `Script.run("")`) | fix | #53, #56 |
| 11 | A task type that is refused echoes the reason | message | #56 |
| 12 | Empty exclusion entries ignored (upstream matched everything) | fix | #56 |
| 13 | "Who are you trying to ask" asks again in the same round, three times at most; upstream meant to and one ask was lost | fix | #50 |
| 14 | Retries of removal and expedite ask twice (was once) | rule | #56 |
| 15 | Only `EO::Guild::Error` is retried; anything else ends the script | rule | #56 |
| 16 | Guild messages and colours; the give-up text; Seldit's three lines became one | message | #56 |
| 17 | An unknown town on an assignment stops cleanly | fix | #56 |
| 18 | The 5-second wait for a guard to show now happens; upstream's loop never ran | fix | #50, #56 |
| 19 | The heirloom name at the guard: "some" stripped, literal, case-insensitive, read fresh | fix | #56 |
| 20 | Skins in a bundle and loose ones are counted together | rule | #50 |
| 21 | Skin pre-check: not measured while hidden, MEASURE silent, case-insensitive | rule + message | #56 |
| 22 | Gem pre-check case-insensitive | rule | #56 |
| 23 | Stance before forage and search is `Stance.change` | swap | #56 |
| 24 | Kneeling to forage gives up after 3 tries and forages anyway | rule | #29, #56 |
| 25 | Kneeling for the heirloom search gives up after 5 tries | rule | #29, #51 |
| 26 | The forage item falls back to the herb name (upstream raised a TypeError there) | fix | #56 |
| 27 | Near-herbalist turn-in gives by NPC id, with a settle | rule | #56 |
| 28 | The hurt check calls `Injured.able_to_search?` first, which sends `_injury` when the injuries changed | swap | #56 |
| 29 | "N of Q foraged" colour | message | #56 |
| 30 | The heirloom search searches rooms that have loot (upstream skipped them) | fix | #51 |
| 31 | 213 is stopped by the heirloom options, not the forage options | fix | #56 |
| 32 | `flag righthand off` is sent before the walk to town | rule | #56 |
| 33 | Shared helper spells: a forage `use_402` or heirloom `use_604` would now cast | rule | #56 |
| 34 | Garrote recovery and the Bard song stop on the "child already here" path | feature | #56 |
| 35 | Location names regex-escaped; the boundary list de-duplicated | rule | #56 |
| 36 | Removed from `EBounty`, `Task` and `EBounty.data`: about 40 methods and readers | removed | #51, #56 |
| 37 | A guard's rescue and lost-heirloom replies are answers; a guard who does not answer sends the visit to the next guard (upstream ended the visit there, and its pattern matched neither reply, so each ask waited out its timeout) | fix | #63 |
| 38 | The setup window's hint for the escort script says escortgo2, the default (upstream's window said ego) | message | #64 |

## ewaggle

Against the pull request the setup window and the command line are unchanged;
the rows below are what differs in target handling and the cast passes.

| # | Change | Kind | PR |
|---|---|---|---|
| 1 | Lich minimum 5.9.0 -> 5.22.0, and 5.28.0 in the header with 3.0.0 as the pull request (see row 17 for the check at start) | rule | #47, #72 |
| 2 | Hindered casts give up after 3 tries; only `cast_stackable` looks for `:hindered`. A refreshable, solid or disk spell that was hindered three times is left uncast for the run, with no message | rule | #55 |
| 3 | Mana bread for another target (the drop path) no longer passes `valid_spell?`, so an unknown 203 prints nothing; bread for oneself still does | rule | #55 |
| 4 | Sonic spells on self with a nil setting fall through to a plain cast | rule | #55 |
| 5 | Wracking with someone watching: waits for mana (upstream spun) | fix | #34 |
| 6 | Wracking after a walk that found nowhere to cast unseen: not cast (upstream cast it in the last room) | fix | #34 |
| 7 | `safe_to_wrack?` handles an empty room itself (upstream got the same answer through a nil no-op) | rule | #55 |
| 8 | The walk back after wander-to-wrack uses `EO.go2` | rule | #55 |
| 9 | The wander step handles dead ends and unmapped rooms itself (upstream got through on nil no-ops), and skips an exit whose scripted travel time is nil | rule | #55 |
| 10 | "Waiting" messages: form changed; printed after the bail check | message | #55 |
| 11 | The Symbol of Mana result match is nil-safe | fix | #55 |
| 12 | `reserve_mana` coerced with `to_i` | rule | #55 |
| 13 | Withdrawn: the armor-buff stamina check is upstream's condition | rule | #8 |
| 14 | Removed: `word_wrap`, `check_mana_col`, `check_mana_gos`, `check_mana_voln`, `col_move`, `safe_to_wrack` | removed | #47, #55 |
| 15 | Debug line dropped from SPELL ACTIVE parsing | message | #55 |
| 16 | A character the game does not answer SPELL ACTIVE for in time is skipped with a message (upstream cast every spell at them, as if they had none) | fix | #64 |
| 17 | The check at start is Lich's `Script.require_lich_version!("5.22.0")`, where upstream 3.0.0 checks 5.9.0 itself: the casting code libeo gives it needs 5.22.0 | rule | #72 |
| 18 | Wracking with someone watching (row 5): the wait for mana says so, "waiting for mana: someone here would see Sign of Wracking..."; it waited without a word | message | |
| 19 | Wracking under Council Punishment with spirit for the sign: waits for mana or the punishment's end, with a message. Upstream, and the library until 0.65.5, went round without pause, printing "waiting for mana or spirit..." each time | fix | |

## eherbs

The herb table is identical: all 247 entries match upstream by mechanical diff.

| # | Change | Kind | PR |
|---|---|---|---|
| 1 | Settings in `eherbs.yaml`, copied once from CharSettings | rule | #49 |
| 2 | `UserVars.herbsack` is no longer read once the profile has a value; it is still written | rule | #59 |
| 3 | A setup save no longer wipes cached prices | fix | #59 |
| 4 | The friendly message for an old Lich is removed | removed | #59 |
| 5 | Debug output removed. `;eherbs debug` says there are no debug lines and saves nothing, and the help no longer lists it | removed | #59 |
| 6 | `;eherbs test` removed | removed | #59 |
| 7 | Empty herbsack setting: an error and exit (upstream picked the first inventory item) | fix | #59 |
| 8 | Herbsack lookup case-insensitive and escaped | rule | #59 |
| 9 | Removed data keys and code: `EHerbs::Inventory`, `Utility.get_lines`, `Actions.f2p_*` and more | removed | #59 |
| 10 | The herbalist arrival check when buying during healing; buying waits out another script's walk | feature | #59 |
| 11 | Roundtime is waited out through `EO.settle`: the 0.2 s pauses are kept, and cast roundtime is waited too | rule | #59 |
| 12 | "Won't fit" raises everywhere a put happens; at cleanup the herb is stowed and the run finishes; uncaught from `check` | rule | #59 |
| 13 | The previous herb is put back before the sack is searched; fallback `stow #id` | rule | #59 |
| 14 | "Eaten enough" raises; message reworded; uncaught from `check` | message + rule | #59 |
| 15 | Kit detection per sack (upstream read a backpack as a kit) | fix | #59 |
| 16 | `;eherbs #id` for a room object uses the id | fix | #59 |
| 17 | Kit contents refresh the dose counts on every read | rule | #59 |
| 18 | The distiller needs the detected Liquid Extractor | rule | #59 |
| 19 | Stock targets no longer compound on reload | fix | #59 |
| 20 | Dose monitor, the bundle line: counts no longer written to a nil key | fix | #30 |
| 21 | `check_silver` through `Currency` | swap | #59 |
| 22 | Free-to-play detection through `Account.type` | swap | #59 |
| 23 | Deposit: `deposit all`, 3 s, warnings; free-to-play with no access is silent | swap | #59 |
| 24 | Withdraw: needs an explicit handover line; a debt is waited through | swap | #59 |
| 25 | Pinefar: no walk to Icemule when the banker is absent | removed | #59 |
| 26 | Note withdrawal: any refusal exits (upstream crashed on one) | fix + swap | #59 |
| 27 | Note deposit: `deposit #id` | swap | #59 |
| 28 | Free-to-play withdrawal: no 5-note cap (see Known and open for where notes go) | swap | #59 |
| 29 | The silver tally is refreshed after every buy and withdraw | rule | #59 |
| 30 | The cutthroat check before reading the menu is dropped | rule | #59 |
| 31 | One fewer ORDER when prices are read | rule | #59 |
| 32 | The not-enough-silver retry is capped at one | rule | #59 |
| 33 | Clearing full hands on ORDER only for a hand that holds something | fix | #59 |
| 34 | `bundle_all` really skips "can't bundle" names, calamia fruit included | fix | #59 |
| 35 | Error messages reworded (menu miss, no price, no herb for a category) | message | #59 |
| 36 | Cost rounding can differ by 1 silver | unclear | #59 |
| 37 | `check` with nothing found says so (upstream printed an empty table) | fix | #59 |
| 38 | Blood-only with no blood herb stops (upstream warned without end) | fix | #59 |
| 39 | `--spellcast` / `--ranged`: a severed left arm picks "severed limb" (upstream listed rightHand twice) | fix | #30 |
| 40 | An escort's limb wounds are read only from a line that names a leg, arm or hand (upstream's pattern matched any line with "arm" or "hand" in it) | fix | #30 |
| 41 | Deader on a living character prints "Healdown finished" and restores the hands | rule + message | #59 |
| 42 | Deader and escort in-hand match by substring; free-hand messages reworded | message | #59 |
| 43 | Healing a dead player ends on an unanswered pour or after 20 passes, saying so; bundling potions pours at most ten times and asks with a timeout (upstream repeated without end) | rule | #63 |
| 44 | Lich minimum 5.9.0 -> 5.22.0, and 5.28.0 with 3.0.0 as upstream; nothing checks the version at start (see row 4) | rule | #49, #72 |
| 45 | With no herbalist the map can reach (FWI counts only for a premium account or a set trinket), `stock` and `fill` stop before the bank and `--buy` heals from the sack; upstream withdrew silver and then failed to walk to the herbalist | fix | #68 |
| 46 | Where to stock is the nearest herbalist's location, then the nearest town's; upstream went by the town only | rule | #59 |
| 47 | `stock` reads the sack again (ANALYZE for a kit) on every run | rule | #59 |
| 48 | `;eherbs check in` a locked container in the room ends on an uncaught guild error; upstream printed and exited | rule | #59 |
| 49 | A container in the room that stays closed after one OPEN is read as empty; upstream tried without end | rule | #59 |
| 50 | A free-to-play withdrawal no longer uses a note already in hand: Lich's `Bank` looks in the STOW default, then the sack | swap | #59 |
| 51 | Bundling herbs waits five seconds for BUNDLE's answer, then puts that herb back and takes the next; upstream waited without end for one of five lines | rule | |

## ecleanse

The control flow of every action, the saved disarm list, the hooks and the setup
window are intact. The walks force go2, as upstream's did.

| # | Change | Kind | PR |
|---|---|---|---|
| 1 | Removed: `Ecleanse::Util.*`, most of `Action.*`, `CappedCollection`, Data readers | removed | #48, #58 |
| 2 | Cached Data is reloaded on `respond_to?(:policy)` | rule | #58 |
| 3 | Help row text "Setup window" | message | #58 |
| 4 | The stun, web, settle and 213/1011 choices are read once into a `Policy` | rule | #58 |
| 5 | Detection through `Combat::Messages`: four patterns lost their end anchor, webbing is stricter, every matching row emits, supplements can add rows | swap | #58 |
| 6 | Hook errors are caught (upstream lost detection for the rest of the run) | fix | #58 |
| 7 | The Wall of Thorns poison test needs the status flag and an unexpired debuff | rule | #10, #58 |
| 8 | The conditions table is a list: two afflictions at once are both seen to, a stun first, then a web or bind, then poison and disease. Upstream's Hash kept one action for all that were true, the last in its table. No cure or dispel is cast while stunned | fix | #58 |
| 9 | Cure and dispel spells are looked up live, not once at load | rule | #58 |
| 10 | Sigil of Determination is cast from inside the cast check: no pause, cast even at rank 3 | rule | #58 |
| 11 | Cleave and Thieve through `CMan.available?` and `CMan.use`: tries at 8-9 stamina, refuses on cooldown | swap | #24 |
| 12 | Acidic mist with the breeze unaffordable: does nothing (upstream cast the dispel at it) | fix | #58 |
| 13 | Berserk out of a web honours `use_berserk_webbed` | fix | #35 |
| 14 | Stun: mana pulses only for the candidates reached | rule | #58 |
| 15 | Magical debuffs with the dispel unaffordable: nothing happens | rule | #58 |
| 16 | Retreat from a root: 5 stand tries; targets again only if there was a target | rule + fix | #29, #58 |
| 17 | The 709 check goes by the creature's noun | fix | #58 |
| 18 | Wizard's Shield only when known | fix | #58 |
| 19 | 9811 cast only if affordable | rule | #58 |
| 20 | A bonded weapon back in hand: no `fill_hands` | fix | #58 |
| 21 | Kneeling to search for a lost weapon gives up after 5 tries and searches anyway | rule | #29 |
| 22 | A webbed weapon pried free: also waits roundtime and runs `ReadyList.check` | rule | #58 |
| 23 | Telekinetic recovery capped at 10 tries | rule | #29 |
| 24 | Sanctum clench: waits for the specific line, 10 tries | rule | #29, #58 |
| 25 | Vat room not on the map: a message, no pause (upstream ran go2 with no target) | fix | #58 |
| 26 | Hive SEARCH answers `:exhausted` straight after the third try | rule | #58 |
| 27 | Quiet commands are not sent again on "Roundtime" | rule | #58 |
| 28 | The servant's recovery stops the songs cast for the disarm (upstream left 1011 up, and 213 unless SENSE showed peace) | fix | #63 |
| 29 | In a room that is not on the map, a walk warns and runs go2 up to three times (`EO.go2`); upstream printed and did not walk | rule | #58 |

## escortgo2

Every route of upstream's table is present with the same commands.

| # | Change | Kind | PR |
|---|---|---|---|
| 1 | go2's globals and the Vaalor shortcut timing are restored at the end | fix | #56 |
| 2 | Platinum portal-edge deletion dropped. Platinum has since shut down, so nothing takes that branch | removed | #32, #56 |
| 3 | The ambush watch is a DownstreamHook; `$ego2_my_ambush`, `$ego2_staggered_ambush` and the `$ego2_debug` echoes are gone; the cry test is looser | swap + removed | #56 |
| 4 | Target learning gives up on no answer | rule | #56 |
| 5 | The "follow" answer is no longer tied to the NPC's noun | rule | #56 |
| 6 | Route `1216,1217`: one search per try (was two); haste first | rule | #56 |
| 7 | Route `1219,1220`: search timeout 5 s (was 3); one extra room check | rule | #56 |
| 8 | Route `1242,1241`: the leading room check is gone | rule | #56 |
| 9 | Routes `902,901`, `1236,1237`, `1239,1238`: added `waitrt?` | rule | #56 |
| 10 | 29 sneak edges: one more room check before hiding | rule | #56 |
| 11 | Routes `2547,*`: stand before the second check | rule | #56 |
| 12 | Route `1042,1041` (the misty trail): LOOK TRAIL up to three times, and not gone down when none shows the way (upstream went down and moved nowhere) | fix | #32 |
| 13 | Settings in `escortgo2.yaml`; the targetable lists written on exit | rule | #46, #56 |
| 14 | Unhide and cleanup also run on kill or error | rule | #56 |
| 15 | Messages reworded; the nine-line eherbs alert is one line | message | #56 |
| 16 | Lich minimum none -> 5.22.0, in the header only: nothing checks the version at start | rule | #46 |

## echild

| # | Change | Kind | PR |
|---|---|---|---|
| 1 | Settings in `echild.yaml` | rule | #45 |
| 2 | `;echild nodisable` sticks; a stored `false` migrates and starts with disablers off | fix | #45 |
| 3 | 706's creature exclusions removed | rule | #56 |
| 4 | Start-up disabler probe: no `justice status`, no town or target filter at the start | rule | #56 |
| 5 | JUSTICE STATUS is waited for five seconds, and no answer counts as justice (upstream waited without end) | rule | #32 |
| 6 | A custom disabler is used though the character knows no disabler of the table, within the mana reserve (upstream gave up first, saying no disablers were known) | fix | #32 |
| 7 | Task failed: walks back with `EO.go2`, after the current step finishes | rule | #56 |
| 8 | Standing up outside the Maaghara Labyrinth gives up after 5 tries | rule | #29 |
| 9 | `stop 1011` on exit moved to an `ensure` (may not complete on kill) | unclear | #56 |
| 10 | Finding the child: the wait message is gone; `--test:<noun>` is a regex; `$child_last_seen` is set later | rule + message | #56 |
| 11 | The reportee match is case-insensitive | rule | #56 |
| 12 | A bad room argument falls back to the nearest dropoff | fix | #56 |
| 13 | Messages; the hook renamed `_justice`; ties on mana cost by `min_by` | message | #56 |
| 14 | A number inside an option (`--disabler=617`, `--test:owl2`) is not taken as the destination room | fix | #62 |
| 15 | TARGET RANDOM waits five seconds for its answer, and learns only the hostile names the game refuses; upstream waited without end and learned every NPC in the room, the child included, and saved them | fix | #64 |
| 16 | Lich minimum none -> 5.22.0, in the header only: nothing checks the version at start | rule | #45 |
| 17 | In the Kraken's Fall Logging Colony, 60 s without the child sends the walk back a room and in again; upstream waited there without end | rule | #56 |
| 18 | The wound test before a disabler is Lich's `Injured.able_to_cast?` (see the shared table) | swap | #23, #56 |
| 19 | The help's last two lines say `;echild`; upstream's say `;echiled` | message | |

## ewander

| # | Change | Kind | PR |
|---|---|---|---|
| 1 | Settings in `ewander.yaml` | rule | #44 |
| 2 | The eloot wait runs before every step, the Confluence included | rule | #57 |
| 3 | A delay after any TARGET RANDOM that targets nothing | rule | #57 |
| 4 | Outside GSIV the Confluence no longer leaves status tags on | fix | #57 |
| 5 | GSIV Confluence: learned exits are wiped even if the room changed mid-check | rule | #57 |
| 6 | GSIV Confluence: a step starts over ten times at most (upstream retried without end) | rule | #36 |
| 7 | Either Confluence step does not move when LOOK is not answered or shows no exits | fix | #36 |
| 8 | Withdrawn: upstream slept the delay in an unknown room too | rule | #57 |
| 9 | `target_random!` takes its room snapshot later | rule | #57 |
| 10 | An exit whose scripted travel time is nil (closed by the map) is not stepped to; upstream's `is_a?(Proc)` did not match a StringProc, so it could step into one | fix | #62 |
| 11 | Lich minimum 5.11.0 -> 5.22.0, in the header only: nothing checks the version at start | rule | #44 |
