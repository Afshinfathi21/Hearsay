# Data

Planned contents (nothing exists yet):

* The secret library: concepts grouped by category (object, action, situation, abstract concept, complex scenario) and
  difficulty, each with accepted answers and synonyms. Custom content uses the same format.
* `GlassRoomConfig`: a single resource holding every timing and rule number (prepare time, performance time, guess limit,
  scoring values) so they can be tuned without code changes.

Note: everything in the shipped game files can be read by every player, so the library is treated as a public "deck of
cards". Only the choice of the current secret is secret, and only the host and the performer ever receive it.
