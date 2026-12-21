# How ALBERT should feel: micro-interactions and emotional design

Written 22 November 2026 (build 2). This is a synthesis of well-established design and behavioural literature, applied to ALBERT. No new user research went into it. The pilot is where these claims get tested.

## 1. What the literature says that applies here

| Idea | Source | What it means for ALBERT |
|---|---|---|
| **Trigger → rules → feedback → loops and modes** | Dan Saffer, *Microinteractions* (2013) | Every small moment has four parts. Feedback is where trust is won or lost: each action needs a visible, specific answer at the place the eye already is. |
| **Visceral, behavioural, reflective** | Don Norman, *Emotional Design* (2004) | Visceral: calm surfaces, one filled thing per screen. Behavioural: does it do what I meant, instantly and reversibly? Reflective: "this is my record and it is right." ALBERT's emotional payoff is reflective (ownership and certainty), not visceral delight. |
| **Gulfs of execution and evaluation** | Norman, *The Design of Everyday Things* | Say what will happen before it happens ("Log 2 mg now"), and say what happened after (the receipt). ALBERT already does this well. |
| **Undo beats confirmation** | Jef Raskin, *The Humane Interface* (2000); Aza Raskin, "Never Use a Warning When You Mean Undo" (2007) | A confirmation dialog for a reversible action trains people to tap through warnings. Confirm only what can't be undone; make everything else undoable. |
| **Response-time limits** | Jakob Nielsen (0.1 s / 1 s / 10 s); the Doherty threshold (~400 ms) | Under 0.1 s feels like the screen itself responding. A tap with no visible press state reads as "did it hear me?", which is the opposite of certainty. |
| **Peak-end rule** | Kahneman and others (1993) | A day is remembered by its peak and its end. ALBERT's end is "All done for today", which should feel closed, not celebrated. |
| **Calm technology** | Weiser and Brown (1996); Amber Case, *Calm Technology* (2015) | Use the periphery, inform without demanding, and make the minimum amount of technology solve the problem. A countdown pulls something into the centre that belongs in the periphery. |
| **Self-determination theory** | Deci and Ryan | Autonomy, competence and relatedness drive lasting use. ALBERT supports autonomy (never prescribes) and competence (an accurate record you can correct). It deliberately doesn't manufacture relatedness. |
| **Fogg behaviour model, B = MAP** | BJ Fogg, *Tiny Habits* (2019) | Make the behaviour easy and give a prompt at the right moment. Ability and prompt are ethical levers here. Manufactured motivation (rewards, pressure) is not. |
| **Hooked: variable reward** | Nir Eyal, *Hooked* (2014) | Named only to reject it (see §2). |
| **Dark-pattern taxonomy** | Harry Brignull, *Deceptive Patterns* (2023) | The checklist for §2. |

"Neurodesign" and "emotional persuasion" mostly repackage the above with neuroscience vocabulary. Where they add anything, it is attention and arousal management, which calm technology already covers. We borrow no technique on the strength of that label alone.

## 2. What ALBERT rejects, and why

| Pattern | Why it's out |
|---|---|
| Streaks, scores, badges, levels, "perfect week" | Loss aversion turns a medical routine into a game you can lose. A missed dose becomes a broken streak, which pressures people to log falsely, and that corrupts the record. |
| Variable rewards, surprise delight on logging | Compulsion loops (Eyal). A dose is not a slot machine. |
| Countdown timers on Undo or anything else | Artificial urgency. *Removed in this pass.* |
| Confirmations for reversible actions | Trains people to ignore the confirmations that matter. *Removed for dose removal in this pass.* |
| Red or orange "missed" alarms, question marks on past days | Anxiety about the past changes nothing about today. *Removed from Home in the last pass.* |
| Social proof ("most people log by 9 am"), comparisons | No norms; this is librarian, not oracle. |
| Notification escalation, re-engagement nags | Reminders are the person's own, one per dose, and never repeat to pull them back. |
| Celebration and confetti on "all done" | A grade in disguise, and false: ALBERT doesn't know whether the day went well, only what was recorded. |
| Any copy that implies a dose was right, wrong, enough or too much | Medical framing. |

## 3. Recommendations by moment, ranked by impact

| # | Moment | Change | Why | Status |
|---|---|---|---|---|
| 1 | **Removing / correcting** | Removing a dose acts at once and shows a receipt, "Removed from your record", with **Put back**. No confirmation dialog. | Raskin: undo over confirm. Removal is fully reversible now (Data › Removed entries), so the dialog was friction with no protection. | **Done** |
| 2 | **Receipt / Undo** | Remove the draining countdown bar and the Reduce Motion "Undo available for N seconds" text. The receipt still leaves after 10 s (20 s at large text, none with VoiceOver). | Calm technology: the timer was a visual clock ticking at you. Undo isn't the only way back: entries can be edited, reverted or removed and put back any time, so the time limit is a convenience, not a deadline. | **Done** |
| 3 | **Receipt feel** | Haptics by meaning: *success* when something is saved; a *light tap* for reversals (Undo, removal, put back); *warning* only for real problems. | Feedback should match semantic weight. Undoing isn't an achievement, and a success buzz on Undo is noise. | **Done** |
| 4 | **Home / logging** | The focal card and logged rows show a press state within 0.12 s: they dim, and with motion allowed they settle 1.5% smaller. No bounce. | Nielsen's 0.1 s rule. Previously these were `.plain` buttons with no press state, so a tap felt unheard until the sheet arrived. | **Done** |
| 5 | **All done** | Headline "All done for today." plus when the next dose is. No seal, no confetti. | Peak-end, honestly: closure, not reward. | Done in the Home pass |
| 6 | **First 3 seconds** | One sentence of status, one filled action, past days quiet. | Norman: visceral calm, behavioural clarity. | Done in the Home pass |
| 7 | **Weigh-in / supplement removal** | The same receipt with Put back instead of a confirmation. | Consistency with #1. | **Done** (Progress list and weigh-in screen; Supplements on Home and in their history) |
| 8 | **Log sheet** | After "Log 2 mg now" the sheet closes and the logged row on Home is briefly highlighted (it already is). Consider moving focus to it for VoiceOver users. | Continuity: the eye lands where the change happened. | Needs a VoiceOver device check first |
| 9 | **Your Record** | When opened from Home's "N without a record" line, land filtered to those days, not the whole timeline. | Fewer steps from question to answer. | Next; touches search state |
| 10 | **Setup** | The plan editor's live read-back ("Due today · Week 2 of 8") updates as you type. Keep it; consider a gentle cross-fade between states. | Feedforward. Already strong. | Optional polish |

## 4. Rules adopted

They are also in `docs/decisions.md`:
1. **Undo over confirm.** Confirm only what can't be reversed (Erase permanently, Delete peptide, Erase all data).
2. **No timers you can see.** Nothing on screen counts down at the person.
3. **Haptics carry meaning, not delight:** success, a light tap or a warning, and nothing else.
4. **Every tappable surface answers within 0.1 s,** and motion is optional (opacity works without it).
5. **Closure, not celebration.** The end of a day is a fact plus when the next thing is.
