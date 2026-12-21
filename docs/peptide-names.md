# Peptide names people use

ALBERT reads questions the way people talk ("when was my last Reta?", "how much Wolverine have I had?"). The names it knows live in `ios/AlbertCore/Sources/AlbertCore/PeptideNames.swift`; this page is the research behind them.

**Source:** an AI research assistant research of community usage (Reddit, X, forums, clinic and blog pages), 2026-11-24, checked by hand. **Names only:** no doses, claims, suppliers or links to sellers. Add a name only if people actually use it.

## The most common nicknames

| Nickname | Usually means | How common | Where it's used |
|---|---|---|---|
| Reta | Retatrutide | Very common | Reddit r/Retatrutide, X |
| Triple agonist | Retatrutide | Common | How people describe it, and how some label their vials (added 2026-11-25) |
| Elora | Eloralintide | Emerging | Added 2026-11-25. "Elo" is treated as ambiguous: offered, never assumed |
| Tirz | Tirzepatide | Very common | Reddit, X |
| Sema | Semaglutide | Very common | Reddit, X |
| BPC | BPC-157 | Very common | Forums, Reddit |
| TB | TB-500 | Very common | Forums, Reddit |
| Wolverine | BPC-157 + TB-500 | Very common | Clinics, Reddit |
| GLOW | GHK-Cu + BPC-157 + TB-500 | Common | Clinics, 2026 |
| KLOW | GLOW + KPV | Common | 2026 |
| Ipa | Ipamorelin | Very common | Forums |
| CJC | CJC-1295 | Very common | Forums |
| Tesa | Tesamorelin | Common | Community |
| Copper | GHK-Cu | Common | Community (ambiguous) |
| MT2 | Melanotan II | Common | Older forums |
| 1MQ | 5-Amino-1MQ | Common | Biohacker circles |
| AOD | AOD-9604 | Common | Forums |
| Cagri | Cagrilintide | Emerging | Reddit, trial discussion |
| GLP-3 | Retatrutide | Common, informal | Reddit |
| Triple G | Retatrutide | Occasional | Reddit |
| Rita | Retatrutide (codename) | Occasional | Reddit |
| CJC/Ipa | CJC-1295 + Ipamorelin | Very common stack name | Forums |

## Names that could mean more than one thing

ALBERT matches every reading of these and says so in the "Read as" chip (for example "“copper” = GHK-Cu, or anything named “copper”"). It never picks one silently.

| Nickname | Why it's risky | In ALBERT |
|---|---|---|
| Copper | Usually GHK-Cu, but can mean a copper supplement or another copper peptide. | Ambiguous |
| TB | Almost always TB-500, but can mean thymosin beta-4 more broadly. | Ambiguous |
| CJC | With-DAC or without-DAC; people often don't say which. | Ambiguous |
| GLP-3 | An informal name for retatrutide, not an official classification. | Matches retatrutide |
| Melanotan | Melanotan I or Melanotan II. | Ambiguous |
| MK | Almost always MK-677, but short enough to collide with other compounds. | Ambiguous |
| GLOW | In med-spa settings it can mean an IV or skin cocktail (GHK-Cu, glutathione, vitamin C) rather than the three-peptide blend. | Ambiguous |
| Rita | A trial codename for retatrutide, and also a first name. | Ambiguous |

## How ALBERT uses the names

- Matching is lowercase, and punctuation and spaces are ignored ("BPC 157" = "bpc157" = "BPC-157").
- A word matches a record that contains the word itself, its full name, or one of its longer aliases.
- A named blend matches an entry with the blend's name, and also its parts, because people log a blend as one entry or as its parts separately.
- Voice-dictation spellings ("reta true tide", "bpc one five seven") are included where they're commonly seen.
- When a known name isn't in the record, ALBERT says so by its full name: "No Tesamorelin in your record."

- **"Did you mean…?"** When a nickname fits more than one entry the person has logged ("wolverine" → BPC-157, TB-500 and a Wolverine entry; "copper" → GHK-Cu and a copper supplement), Your Record asks with a chip for each entry, plus "All of them". Picking one narrows the answer to that entry and shows "Only “Wolverine”". Plain words and names that fit one entry never ask.
- The full name never brings in an ambiguous nickname: asking for "GHK-Cu" doesn't match a supplement merely named "Copper".
