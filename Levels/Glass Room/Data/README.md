# Data

* `glass_room_config.tres` (`GlassRoomConfig`): every timing and rule number (timings, guess limit and mode, ticker,
  early end, secret filters, scoring values). Tune here, not in code.
* `secrets.json`: the secret library (105 secrets in 5 categories). Custom content uses the same format and is loaded from
  `GlassRoomConfig.custom_library_path`; invalid entries are skipped and reported.

Entry format:

```json
{"id": "sit_lost_keys", "text": "losing your keys", "category": "situation", "difficulty": 2,
 "answers": ["lost keys"],
 "groups": [["lost", "missing", "cant find"], ["key", "keys"]], "groups_required": 2}
```

* `category`: object, action, situation, abstract, scenario. `difficulty`: 1 to 3.
* `text` is shown to the performer and is always an accepted answer. `answers`: more accepted phrases (synonyms).
* `groups` (optional, for situations and scenarios): a guess matches when it hits `groups_required` groups (default all).
* Matching ignores case, accents, punctuation, articles, plurals and -ing/-ed, and allows 1 typo (4 to 7 letters) or 2
  (8 or more). A guess with more than 3 extra words is not matched against a whole answer (no list spamming).

Note: everything in the shipped game files can be read by every player, so the library is treated as a public "deck of
cards". Only the choice of the current secret is secret, and only the host and the performer ever receive it.
